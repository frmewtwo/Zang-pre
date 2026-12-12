import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:palette_generator/palette_generator.dart';

import '../theme/app_colors.dart';
import 'native_cover_provider.dart';
import 'adaptive_palette.dart';

/// Dominant colours already extracted, keyed by cover URL, so swiping back
/// through a carousel never re-decodes the same artwork.
final Map<(String, bool), Color> _dominantCache = {};

/// Extractions currently running, keyed the same way. Cards entering view
/// during a fling used to each start their own scan of the same URL (the
/// result cache is only written after success); concurrent callers now share
/// the one in-flight future and its single decode.
final Map<(String, bool), Future<Color?>> _dominantInFlight = {};

/// Bound on [_dominantCache]: a long session scrolling many rows otherwise
/// accumulates one entry per distinct URL forever. Oldest (insertion order)
/// evicted first; eviction only costs a re-scan if the URL returns.
const int _dominantCacheLimit = 512;

const adaptiveColourBlend = 0.36;
const adaptiveColourDuration = Duration(milliseconds: 600);
const detailAdaptiveColourDuration = Duration(milliseconds: 320);
const adaptiveColourCurve = Cubic(0, 0, 0.2, 1);
bool _licenseRegistered = false;

/// The dominant colour of [provider]'s artwork, cached under [cacheKey], or
/// null when it can't be read. Callers use small thumbnails: 96px for the
/// adaptive wash and 180px for decorative gradients.
Future<Color?> extractDominantColorFrom(
  ImageProvider provider, {
  required String cacheKey,
  bool adaptive = false,
}) async {
  final key = (cacheKey, adaptive);
  final cached = _dominantCache[key];
  if (cached != null) return cached;
  final running = _dominantInFlight[key];
  if (running != null) return running;
  final future = _extractDominantColor(provider, key, adaptive);
  _dominantInFlight[key] = future;
  try {
    return await future;
  } finally {
    if (identical(_dominantInFlight[key], future)) {
      _dominantInFlight.remove(key);
    }
  }
}

Future<Color?> _extractDominantColor(
  ImageProvider provider,
  (String, bool) key,
  bool adaptive,
) async {
  try {
    Color? c;
    if (adaptive) {
      final image = await _loadPaletteImage(provider);
      try {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (bytes != null) {
          // Pixel scanning/quantization never runs on the UI isolate: the
          // ARGB int crosses back, so the returned colour (and the cache
          // below) is exactly what the on-isolate scan produced.
          final argb = await compute(
            _adaptiveDominantColorArgb,
            bytes.buffer.asUint8List(),
          );
          if (argb != null) c = Color(argb);
        }
      } finally {
        image.dispose();
      }
    } else {
      // Same 180x270 sampling PaletteGenerator.fromImageProvider applied,
      // but the median-cut quantization runs in a background isolate via
      // the package's isolate-safe fromByteData entry point (rawRgba is
      // the byte format fromImage used internally, so the swatches picked
      // are identical, just computed off the UI isolate).
      final image = await _loadPaletteImage(
        provider,
        configuration: const ImageConfiguration(
          size: Size(180, 270),
          devicePixelRatio: 1.0,
        ),
      );
      try {
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (bytes != null) {
          final argb = await compute(_paletteDominantColorArgb, (
            bytes.buffer.asUint8List(),
            image.width,
            image.height,
          ));
          if (argb != null) c = Color(argb);
        }
      } finally {
        image.dispose();
      }
    }
    if (c != null) {
      _dominantCache[key] = c;
      while (_dominantCache.length > _dominantCacheLimit) {
        _dominantCache.remove(_dominantCache.keys.first);
      }
    }
    return c;
  } catch (_) {
    return null;
  }
}

/// Background-isolate entry point for [adaptiveDominantColor]: returns the
/// swatch as a raw ARGB int so only a plain value crosses the isolate
/// boundary.
int? _adaptiveDominantColorArgb(Uint8List rgba) =>
    adaptiveDominantColor(rgba)?.toARGB32();

/// Background-isolate entry point for the non-adaptive palette branch:
/// median-cut quantization plus the vibrant/dominant/dark-vibrant/muted
/// preference order, exactly as [extractDominantColorFrom] applied it
/// on-isolate before.
Future<int?> _paletteDominantColorArgb((Uint8List, int, int) args) async {
  final (rgba, width, height) = args;
  final pal = await PaletteGenerator.fromByteData(
    EncodedImage(ByteData.sublistView(rgba), width: width, height: height),
    maximumColorCount: 8,
  );
  final color =
      pal.vibrantColor?.color ??
      pal.dominantColor?.color ??
      pal.darkVibrantColor?.color ??
      pal.mutedColor?.color;
  return color?.toARGB32();
}

Future<ui.Image> _loadPaletteImage(
  ImageProvider provider, {
  ImageConfiguration configuration = const ImageConfiguration(),
}) async {
  final completer = Completer<ui.Image>();
  final stream = provider.resolve(configuration);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      try {
        if (!completer.isCompleted) completer.complete(info.image.clone());
      } finally {
        info.dispose();
      }
    },
    onError: (Object error, StackTrace? stack) {
      if (!completer.isCompleted) completer.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  try {
    return await completer.future.timeout(const Duration(seconds: 15));
  } finally {
    stream.removeListener(listener);
  }
}

/// Background colours use the most common balanced swatch, not a vivid accent.
Future<Color?> extractAdaptiveColor(String url, Map<String, String>? headers) {
  if (!_licenseRegistered) {
    _licenseRegistered = true;
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([
        'Adaptive Palette',
      ], await rootBundle.loadString('assets/licenses/adaptive_palette.txt'));
    });
  }
  return extractDominantColorFrom(
    ResizeImage(
      nativeCoverProvider(url, headers),
      width: 96,
      height: 96,
      policy: ResizeImagePolicy.fit,
    ),
    cacheKey: url,
    adaptive: true,
  );
}

/// Palette sampling uses the same TMDB size the reference displays: w500
/// posters and w1280 backdrops. The screen still shows the original artwork;
/// only the palette copy is resized, so compression cannot flip the swatch.
String adaptiveSampleUrl(String url, {required bool backdrop}) {
  final trimmed = url.trim();
  if (!trimmed.contains('image.tmdb.org/t/p/')) return trimmed;
  final size = backdrop ? 'w1280' : 'w500';
  return trimmed.replaceFirst(
    RegExp(r'image\.tmdb\.org/t/p/[^/]+/'),
    'image.tmdb.org/t/p/$size/',
  );
}

/// The dominant colour of [url]'s artwork (covers routed through the native
/// provider so Cloudflare-walled sources work too), or null when unread.
Future<Color?> extractDominantColor(String url, Map<String, String>? headers) =>
    extractDominantColorFrom(
      ResizeImage(nativeCoverProvider(url, headers), width: 180),
      cacheKey: url,
    );

/// Lift dark chromatic tints before blending; neutral colours stay neutral.
Color tintFromDominant(Color dominant, {double blend = 0.42}) {
  final hsl = HSLColor.fromColor(dominant);
  final colour = hsl.saturation == 0
      ? dominant
      : hsl.withLightness(hsl.lightness.clamp(0.45, 0.8)).toColor();
  return Color.lerp(AppColors.bg, colour, blend)!;
}

/// Full-bleed animated colour wash for a screen's background. Sits as the
/// bottom child of the screen's body Stack; [notifier] carries the current
/// poster tint (null → the normal theme background) and colour changes morph
/// with the screen's background transition.
class PosterTintLayer extends StatelessWidget {
  const PosterTintLayer({
    super.key,
    required this.notifier,
    this.duration = adaptiveColourDuration,
  });

  final ValueNotifier<Color?> notifier;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: ValueListenableBuilder<Color?>(
            valueListenable: notifier,
            builder: (context, tint, _) => AnimatedContainer(
              duration: duration,
              curve: adaptiveColourCurve,
              color: tint ?? AppColors.bg,
            ),
          ),
        ),
      ),
    );
  }
}
