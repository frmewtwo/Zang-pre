import 'package:flutter/material.dart';

import '../app_mode.dart';
import '../cache/artwork_prefetch_scheduler.dart';
import '../di/injector.dart';
import '../playback/playback_prefs.dart';
import '../poster_source/custom_poster_prefs.dart';
import '../../l10n/l10n.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'artwork_resolution.dart';
import 'placement_slide.dart';
import 'reveal_item.dart';

/// An edge-bleed horizontal content row with an optional header and "See All" link.
///
/// Content scrolls lazily via [ListView.builder] so items off-screen are never
/// built. Left/right padding is 16 px; items spill off the right edge to signal
/// "more" (no right-side padding on the list itself).
///
/// When [itemKeys] is provided (one stable key per item, aligned with
/// [itemCount]), the row diffs items across rebuilds and glides moved cards
/// from their old slot instead of teleporting them — the same placement
/// animation as the library grid. Uniform-width rows only (a single
/// [itemWidth] plus the 12px gap); rows with per-index widths skip placement
/// and behave exactly as before.
class ContentRow extends StatefulWidget {
  const ContentRow({
    super.key,
    required this.title,
    this.overline,
    this.titleStyle,
    required this.itemCount,
    required this.itemBuilder,
    this.itemWidth = 124,
    this.itemWidthForIndex,
    this.itemHeight = 210,
    this.onSeeAll,
    this.itemKeys,
    this.prefetchUrl,
    this.prefetchHeaders,
    this.prefetchArtwork,
    // 300ms like the library grid: reads as a glide, not a snap.
    this.slideDuration = const Duration(milliseconds: 300),
  });

  final String title;
  final String? overline;
  final TextStyle? titleStyle;
  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final double itemWidth;
  final double Function(int index)? itemWidthForIndex;
  final double itemHeight;
  final VoidCallback? onSeeAll;
  final List<String>? itemKeys;

  /// Poster url for an index. When set, the next few posters past the one just
  /// built are fetched and decoded ahead of the swipe, so they are on screen
  /// the moment they scroll in. Null (the default) leaves the row as before.
  final String? Function(int index)? prefetchUrl;
  final Map<String, String>? Function(int index)? prefetchHeaders;

  /// Unified artwork resolution for an index (P0.3). When set, prefetching
  /// warms the exact provider/cache-key PosterCard will render — custom
  /// art, wide banners, Stremio variants and native-extension routing
  /// included — instead of the raw cover. Takes precedence over
  /// [prefetchUrl]/[prefetchHeaders], which remain for simple callers.
  final ArtworkResolution? Function(int index)? prefetchArtwork;
  final Duration slideDuration;

  @override
  State<ContentRow> createState() => _ContentRowState();
}

class _ContentRowState extends State<ContentRow> {
  /// Item key → where its card starts gliding from. Same shape as the library
  /// grid's map: ends at zero, which is always the true spot.
  final Map<String, Offset> _placing = {};

  @override
  void initState() {
    super.initState();
    // Poster-setting changes alter the resolved artwork for every card:
    // drop queued speculative loads for the old art and let rows re-queue
    // against the new resolution (P0.4 stale-request invalidation).
    PlaybackPrefs.posterRevision.addListener(_invalidatePrefetch);
    CustomPosterPrefs.revision.addListener(_invalidatePrefetch);
  }

  void _invalidatePrefetch() {
    _prefetched.clear();
    ArtworkPrefetchScheduler.global.invalidate();
  }

  @override
  void dispose() {
    PlaybackPrefs.posterRevision.removeListener(_invalidatePrefetch);
    CustomPosterPrefs.revision.removeListener(_invalidatePrefetch);
    super.dispose();
  }

  @override
  void didUpdateWidget(ContentRow old) {
    super.didUpdateWidget(old);
    final keys = widget.itemKeys;
    if (keys == null || widget.itemWidthForIndex != null) return;
    if (identical(keys, _prevKeys)) return;
    final step = widget.itemWidth + 12;
    final oldIndex = <String, int>{};
    for (var i = 0; i < _prevKeys.length; i++) {
      oldIndex.putIfAbsent(_prevKeys[i], () => i);
    }
    for (var i = 0; i < keys.length; i++) {
      final from = oldIndex[keys[i]];
      if (from == null || from == i) continue;
      // Everything moves along one axis here: left by the slots jumped.
      _placing[keys[i]] = Offset((from - i) * step, 0);
    }
    _placing.removeWhere((k, _) => !keys.contains(k));
    _prevKeys = keys;
  }

  List<String> _prevKeys = const [];

  // Indices already queued, so a rebuild never queues the same poster twice.
  final Set<int> _prefetched = {};

  void _prefetchAhead(int built) {
    if (widget.prefetchArtwork == null && widget.prefetchUrl == null) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // P0.4: during a fast fling the framework recommends deferring
    // expensive work — speculative decodes then queue at rock-bottom
    // priority instead of competing with the frames being flung past.
    // Visible cards still load themselves immediately either way.
    final deferred = Scrollable.recommendDeferredLoadingForContext(context);
    final priorityBoost = deferred ? 1000 : 0;
    // Skip the cards the lazy window already builds; warm the ones after it.
    for (var i = built + 3; i <= built + 8 && i < widget.itemCount; i++) {
      if (!_prefetched.add(i)) continue;
      final resolution = _resolvePrefetch(i, dpr);
      final url = resolution?.url;
      if (resolution == null || url == null || url.isEmpty) continue;
      final key = resolution.cacheKey;
      if (key == null) continue;
      final provider = resolution.provider;
      if (provider == null) continue;
      final ctx = context;
      // Bounded + deduplicated across all rows (P0.4): at most a handful
      // of speculative decodes run at once, nearest posters first, and a
      // poster queued by two rows is decoded once.
      ArtworkPrefetchScheduler.global.schedule(
        key,
        priorityBoost + (i - built),
        () => precacheImage(provider, ctx, onError: (_, _) {}),
      );
    }
  }

  ArtworkResolution? _resolvePrefetch(int i, double dpr) {
    final artwork = widget.prefetchArtwork;
    if (artwork != null) return artwork(i);
    final url = widget.prefetchUrl;
    if (url == null) return null;
    final u = url(i);
    if (u == null || u.isEmpty) return null;
    final w = widget.itemWidthForIndex?.call(i) ?? widget.itemWidth;
    // Legacy callers resolve through the same machinery (native routing,
    // marker-stripped headers, ResizeImage/cache-key identity as rendered).
    return ArtworkResolution.resolve(
      imageUrl: u,
      headers: widget.prefetchHeaders?.call(i),
      landscapeMode: false,
      cellWidth: w,
      devicePixelRatio: dpr,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Baseline the key list on first build (didUpdateWidget never runs for
    // it). Mutating here triggers no rebuild — it only keeps the next diff
    // honest — and the next build recomputes from scratch anyway.
    final keys = widget.itemKeys;
    if (_prevKeys.isEmpty && keys != null && keys.isNotEmpty) {
      _prevKeys = keys;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _Header(
          title: widget.title,
          titleStyle: widget.titleStyle,
          overline: widget.overline,
          onSeeAll: widget.onSeeAll,
        ),
        SizedBox(
          height: widget.itemHeight,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // With a screen reader on, build every item (not just the lazy
            // window) so TalkBack can focus each one and the row auto-scrolls to
            // it — otherwise horizontal swipe navigation stalls at the first few.
            // Sighted users keep the lazy 600px window unchanged.
            cacheExtent: MediaQuery.of(context).accessibleNavigation
                ? double.infinity
                : 600,
            itemCount: widget.itemCount,
            // Keyed cells: each entry's element (image included) travels to
            // its new slot instead of a fresh card remounting there with a
            // fade-in. Null keys (rows that don't opt in) behave exactly as
            // before.
            findChildIndexCallback: (key) {
              final keys = widget.itemKeys;
              if (keys == null || key is! ValueKey<String>) return null;
              const prefix = 'cell:';
              final v = key.value;
              if (!v.startsWith(prefix)) return null;
              final i = keys.indexOf(v.substring(prefix.length));
              return i < 0 ? null : i;
            },
            itemBuilder: (context, index) {
              if (widget.prefetchUrl != null ||
                  widget.prefetchArtwork != null) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => mounted ? _prefetchAhead(index) : null,
                );
              }
              final keys = widget.itemKeys;
              final key = keys != null && index < keys.length
                  ? keys[index]
                  : null;
              final from = key == null
                  ? Offset.zero
                  : (_placing[key] ?? Offset.zero);
              return Padding(
                // The key lives on the slot widget itself: only direct sliver
                // children participate in key-based moves, so a key deeper
                // inside would remount (and replay the entrance) on every
                // shift.
                key: key == null ? null : ValueKey('cell:$key'),
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: SizedBox(
                  width:
                      widget.itemWidthForIndex?.call(index) ?? widget.itemWidth,
                  child: RepaintBoundary(
                    child: RevealItem(
                      index: index,
                      // The slide rides INSIDE the entrance wrapper for the
                      // same reason — and stays mounted (zero travel when
                      // still) so the subtree shape never changes and cached
                      // images never remount.
                      child: PlacementSlide(
                        from: from,
                        duration: widget.slideDuration,
                        onDone: key == null
                            ? () {}
                            : () => _placing.remove(key),
                        child: widget.itemBuilder(context, index),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    this.overline,
    this.onSeeAll,
    this.titleStyle,
  });

  final String title;
  final String? overline;
  final TextStyle? titleStyle;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final mobileTitleStyle = sl.isRegistered<AppMode>() && sl<AppMode>().isTv
        ? null
        : titleStyle;
    final heading = Text(
      title,
      style: mobileTitleStyle ?? AppText.headline,
      maxLines: mobileTitleStyle == null ? null : 1,
      overflow: mobileTitleStyle == null ? null : TextOverflow.ellipsis,
    );
    return Padding(
      // Top clears the previous row's posters so each section reads as its
      // own block; bottom is the tighter title-to-poster gap within this row.
      // The two are deliberately far apart — a header belongs to the row under
      // it, so the space above must beat the space below or the title reads as
      // a caption on the row above. Now that the poster title is a fixed two
      // lines, this gap is the same under every row instead of shifting with
      // how long the last title happened to be.
      //
      // A "See All" row carries its own 48dp tap target, so its vertical
      // padding is folded into that target instead of being added on top of it.
      padding: EdgeInsets.fromLTRB(
        16,
        onSeeAll == null ? 26 : 12,
        16,
        onSeeAll == null ? 14 : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (overline != null) ...[
            Text(overline!, style: AppText.overline),
            const SizedBox(height: 2),
          ],
          if (onSeeAll != null)
            Row(
              crossAxisAlignment: titleStyle == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.baseline,
              textBaseline: mobileTitleStyle == null
                  ? null
                  : TextBaseline.alphabetic,
              children: [
                Expanded(child: heading),
                // A 48dp target instead of the bare ~17dp text: the label
                // stays where it was, but the whole button is comfortably
                // tappable. TextButton also gives it the normal ripple.
                TextButton(
                  onPressed: onSeeAll,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: AppColors.accent,
                    textStyle: AppText.caption,
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  child: mobileTitleStyle == null
                      ? Text(context.l10n.seeAll2)
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: Text(
                            context.l10n.seeAll2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                ),
              ],
            )
          else
            heading,
        ],
      ),
    );
  }
}
