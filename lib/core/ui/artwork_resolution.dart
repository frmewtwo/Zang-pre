import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';

import '../aniyomi/aniyomi_image_provider.dart';
import '../cache/app_image_cache.dart';
import '../mihon/mihon_image_provider.dart';
import '../models/media_item.dart';
import '../poster_source/custom_poster_prefs.dart';
import '../poster_source/custom_poster_source.dart';
import '../stremio/stremio_poster_shape.dart';

/// Internal header markers routing a cover through the native
/// (Cloudflare-carrying) Aniyomi/Mihon paths. They are app-internal
/// routing keys and must never be sent as network headers.
const String kAniyomiSourceHeader = 'x-ani-src';
const String kMihonSourceHeader = 'x-mihon-src';

/// The native-extension source id carried by [headers], if any.
/// Returns `('ani', id)` / `('mihon', id)` / null. Malformed/absent
/// values return null instead of throwing (a bad marker must never
/// grey-box a card).
({String kind, int id})? nativeSourceId(Map<String, String>? headers) {
  final ani = headers?[kAniyomiSourceHeader];
  if (ani != null) {
    final id = int.tryParse(ani);
    if (id != null) return (kind: 'ani', id: id);
  }
  final mihon = headers?[kMihonSourceHeader];
  if (mihon != null) {
    final id = int.tryParse(mihon);
    if (id != null) return (kind: 'mihon', id: id);
  }
  return null;
}

/// Headers safe to send on the wire for [url]: the original cover's
/// headers only when that exact URL is being loaded (matching
/// PosterCard's long-standing behaviour), with internal native-router
/// markers stripped so they never leak to a CDN/origin.
Map<String, String>? networkHeadersFor(
  String? url, {
  required String? imageUrl,
  required Map<String, String>? headers,
}) {
  if (url == null || url != imageUrl || headers == null) return null;
  final cleaned = <String, String>{
    for (final e in headers.entries)
      if (e.key != kAniyomiSourceHeader && e.key != kMihonSourceHeader)
        e.key: e.value,
  };
  return cleaned.isEmpty ? null : cleaned;
}

/// The one place that decides what artwork a poster card shows (P0.3).
///
/// Before this, [PosterCard] resolved custom/wide/Stremio/native art at
/// render time while `ContentRow` prefetched the raw `cover` URL — so the
/// warmed cache entry often was not the image finally displayed. Both
/// paths now resolve through here, producing the same URL, provider,
/// headers, decode width and cache identity for prefetch and render.
///
/// The resolution rules themselves are PosterCard's existing rules,
/// extracted verbatim: Stremio shape art first, then the wide banner
/// (only when no per-item wide override), then the cover; a custom-poster
/// URL (when enabled for the surface and not already known-broken)
/// overrides all of them; native Aniyomi/Mihon routing applies only to
/// the original cover URL.
class ArtworkResolution {
  const ArtworkResolution({
    required this.url,
    required this.originalUrl,
    required this.customUrl,
    required this.wide,
    required this.isStremio,
    required this.nativeSource,
    required this.networkHeaders,
    required this.imageUrl,
    required this.headers,
    required this.memCacheWidth,
  });

  /// Final URL to display, or null for the placeholder.
  final String? url;

  /// The non-custom artwork (wide/Stremio/cover) — the fallback when a
  /// custom URL fails.
  final String? originalUrl;

  /// Custom-poster-service URL actually in use, or null.
  final String? customUrl;

  final bool wide;
  final bool isStremio;

  /// `('ani'|'mihon', id)` when this art must route through the native
  /// Cloudflare-carrying provider, else null (network path).
  final ({String kind, int id})? nativeSource;

  /// Headers for the network load of [url] (markers stripped), or null.
  final Map<String, String>? networkHeaders;

  /// The card's original cover URL / headers, for fallback decisions.
  final String? imageUrl;
  final Map<String, String>? headers;

  /// Decode width in physical pixels for this cell.
  final int memCacheWidth;

  bool get usingCustomArt => customUrl != null;
  bool get isNative => nativeSource != null;

  static ArtworkResolution resolve({
    required String? imageUrl,
    String? wideImageUrl,
    Map<String, String>? headers,
    required bool landscapeMode,
    bool? wideOverride,
    MediaItem? logoItem,
    CustomPosterSurface? surface,
    bool customArtFailed = false,
    required double cellWidth,
    required double devicePixelRatio,
  }) {
    final wide = wideOverride ?? landscapeMode;
    final stremio = logoItem?.sourceId == 'stremio';
    final originalUrl = stremio
        ? stremioPosterImage(logoItem!, landscape: landscapeMode)
        : wideOverride == null && wide && wideImageUrl?.isNotEmpty == true
        ? wideImageUrl
        : imageUrl;
    final customUrl = customArtFailed || surface == null || logoItem == null
        ? null
        : CustomPosterSource.urlForItem(
            logoItem,
            surface: surface,
            shape: wide ? 'landscape' : 'poster',
          );
    final url = customUrl ?? originalUrl;
    final native = (customUrl == null && url == imageUrl && url != null)
        ? nativeSourceId(headers)
        : null;
    return ArtworkResolution(
      url: url,
      originalUrl: originalUrl,
      customUrl: customUrl,
      wide: wide,
      isStremio: stremio,
      nativeSource: native,
      networkHeaders: networkHeadersFor(
        url,
        imageUrl: imageUrl,
        headers: headers,
      ),
      imageUrl: imageUrl,
      headers: headers,
      memCacheWidth: (cellWidth * devicePixelRatio).round(),
    );
  }

  /// The next URL to try after [failedUrl] fails: the original art when a
  /// custom URL broke, then the next Stremio variant. Mirrors PosterCard's
  /// errorWidget chain so prefetch/render fallbacks cannot drift apart.
  String? fallbackAfter(String failedUrl, {required bool landscapeMode}) {
    if (originalUrl != null && originalUrl != failedUrl && usingCustomArt) {
      return originalUrl;
    }
    return null;
  }

  /// Stable identity shared by prefetch dedup and the rendered provider:
  /// kind + source id + URL + decode width. Two resolutions that would
  /// decode to the same pixels share a key; different art never collides.
  String cacheKeyFor(String url) {
    final kind = nativeSource?.kind ?? 'net';
    final suffix = nativeSource == null ? '' : ':${nativeSource!.id}';
    return '$kind$suffix:$url@$memCacheWidth';
  }

  String? get cacheKey => url == null ? null : cacheKeyFor(url!);

  /// Image provider for [url] under this resolution — native routing and
  /// decode width included. For the network path this matches what
  /// `CachedNetworkImage(memCacheWidth:)` decodes to (a ResizeImage over
  /// the cached provider), so a prefetched entry is the rendered entry.
  ImageProvider providerFor(String url) {
    final native = nativeSource;
    if (native != null && url == this.url) {
      return ResizeImage(
        native.kind == 'ani'
            ? AniyomiImage(native.id, url)
            : MihonImage(native.id, url),
        width: memCacheWidth,
      );
    }
    return ResizeImage(
      CachedNetworkImageProvider(
        url,
        headers: networkHeadersFor(url, imageUrl: imageUrl, headers: headers),
        cacheManager: AppImageCache.manager,
      ),
      width: memCacheWidth,
    );
  }

  ImageProvider? get provider => url == null ? null : providerFor(url!);
}

/// Renders-time resolution for [MediaItem]-backed cards: the shared entry
/// point used by both PosterCard (via its fields) and ContentRow prefetch.
ArtworkResolution resolveArtworkForItem(
  MediaItem item, {
  required bool landscapeMode,
  bool? wideOverride,
  CustomPosterSurface? surface,
  bool customArtFailed = false,
  required double cellWidth,
  required double devicePixelRatio,
}) {
  return ArtworkResolution.resolve(
    imageUrl: item.cover,
    wideImageUrl: item.banner,
    headers: item.coverHeaders,
    landscapeMode: landscapeMode,
    wideOverride: wideOverride,
    logoItem: item,
    surface: surface,
    customArtFailed: customArtFailed,
    cellWidth: cellWidth,
    devicePixelRatio: devicePixelRatio,
  );
}
