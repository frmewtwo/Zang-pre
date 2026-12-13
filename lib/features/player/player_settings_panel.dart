part of 'player_screen.dart';

enum _PlayerSettingsPage {
  speed,
  quality,
  subtitles,
  audio,
  sleep,
  aspect,
  ambient,
  decoder,
  enhance,
  color,
  stream,
  online,
  translate,
  subtitleStyle,
  subtitleLanguage,
  audioLanguage,
}

class PlayerSettingsPanel extends StatefulWidget {
  const PlayerSettingsPanel._(this.screen, this.initialPage, this.animation);

  final Animation<double> animation;
  final _PlayerScreenState screen;
  final _PlayerSettingsPage? initialPage;

  @override
  State<PlayerSettingsPanel> createState() => _PlayerSettingsPanelState();
}

class _PlayerSettingsPanelState extends State<PlayerSettingsPanel> {
  _PlayerScreenState get screen => widget.screen;
  PlayerCubit get controller => screen._c;
  PlaybackPrefs get prefs => sl<PlaybackPrefs>();
  late final _pages = <_PlayerSettingsPage>[
    if (widget.initialPage case final page?) page,
  ];
  _PlayerSettingsPage? get page => _pages.lastOrNull;
  Timer? _refreshTimer;
  late final AppLifecycleListener _lifecycle;
  AppLifecycleState? _lifecycleState = WidgetsBinding.instance.lifecycleState;
  String? _trackLanguage;
  String? _visibleSleepValue;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _lifecycleState = state;
        _refresh();
      },
    );
    if (page == _PlayerSettingsPage.subtitles) {
      unawaited(controller.loadAddonSubtitles());
    }
    _refreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (page == null && _visibleSleepValue != _sleepLabel) _refresh();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _open(_PlayerSettingsPage page) {
    setState(() => _pages.add(page));
    if (page == _PlayerSettingsPage.subtitles) {
      unawaited(controller.loadAddonSubtitles());
    }
  }

  Widget _glass(Widget child) => FutureBuilder<bool>(
    future: prefs.playerGlassBlur == PlaybackPrefs.playerGlassOff
        ? null
        : screen._glassBlurSupported,
    builder: (context, snapshot) => _GlassSurface(
      live: _playerLiquidGlassLive(
        prefs,
        snapshot.data,
        _lifecycleState,
        controller.state.active,
      ),
      scale: const AlwaysStoppedAnimation(1.0),
      child: child,
    ),
  );

  void _back() {
    if (_pages.isEmpty) {
      Navigator.pop(context);
    } else {
      FocusScope.of(context).unfocus();
      setState(() => _pages.removeLast());
    }
  }

  void _exitTo(VoidCallback action) {
    Navigator.pop(context, action);
  }

  String _title(_PlayerSettingsPage page) => switch (page) {
    _PlayerSettingsPage.speed => context.l10n.playbackSpeed,
    _PlayerSettingsPage.quality => context.l10n.quality,
    _PlayerSettingsPage.subtitles => context.l10n.subtitles,
    _PlayerSettingsPage.audio => context.l10n.audio,
    _PlayerSettingsPage.sleep => context.l10n.sleepTimer,
    _PlayerSettingsPage.aspect => 'Aspect ratio',
    _PlayerSettingsPage.ambient => 'Ambient glow',
    _PlayerSettingsPage.decoder => context.l10n.videoDecoder,
    _PlayerSettingsPage.enhance => 'Video enhance',
    _PlayerSettingsPage.color => 'Color profile',
    _PlayerSettingsPage.stream => 'Stream info',
    _PlayerSettingsPage.online => context.l10n.searchSubtitlesOnline,
    _PlayerSettingsPage.translate => context.l10n.translateSubtitlesTo,
    _PlayerSettingsPage.subtitleStyle => context.l10n.subtitleStyle,
    _PlayerSettingsPage.subtitleLanguage ||
    _PlayerSettingsPage.audioLanguage => _trackLanguage ?? '',
  };

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final media = MediaQuery.of(context);
    return ValueListenableBuilder<EdgeInsets?>(
      valueListenable: screen._androidPlayerBars,
      builder: (context, _, _) => _layout(context, media, landscape),
    );
  }

  Widget _layout(BuildContext context, MediaQueryData media, bool landscape) {
    final safe = screen._playerInsets(media);
    final left = prefs.playerSettingsSide == 'left';
    final centered = prefs.playerSettingsSide == 'center';
    final amoled = ThemeController.amoled;
    final background = amoled ? ThemeController.amoledBg : AppColors.bg;
    final scheme = Theme.of(context).colorScheme;
    final foreground = amoled ? Colors.white : scheme.onSurface;
    final accent = AppColors.accent;
    final motion = widget.animation.drive(
      CurveTween(curve: Curves.easeOutCubic),
    );
    final panelTheme = Theme.of(context).copyWith(
      colorScheme: scheme.copyWith(primary: accent, onSurface: foreground),
    );
    final width = centered
        ? (media.size.width * .42).clamp(300.0, 380.0).toDouble()
        : (media.size.width * .36).clamp(272.0, 336.0).toDouble();
    final availableHeight = math.max(
      0.0,
      media.size.height - safe.vertical - 24,
    );
    final height = landscape
        ? availableHeight * (centered ? .86 : 1)
        : math.min(media.size.height * .72, availableHeight);
    final keyboard = math.max(0.0, media.viewInsets.bottom - safe.bottom);

    return PopScope(
      canPop: _pages.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _pages.isNotEmpty) _back();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: ColoredBox(color: Colors.black.withValues(alpha: .32)),
            ),
          ),
          Padding(
            padding: safe + EdgeInsets.fromLTRB(12, 12, 12, 12 + keyboard),
            child: Align(
              alignment: landscape
                  ? (centered
                        ? Alignment.center
                        : left
                        ? Alignment.centerLeft
                        : Alignment.centerRight)
                  : Alignment.bottomCenter,
              child: FadeTransition(
                opacity: motion,
                child: SlideTransition(
                  position: motion.drive(
                    Tween(
                      begin: landscape
                          ? (centered
                                ? Offset(0, 16 / math.max(1.0, height))
                                : Offset((left ? -28 : 28) / width, 0))
                          : const Offset(0, .06),
                      end: Offset.zero,
                    ),
                  ),
                  child: RepaintBoundary(
                    child: SettingsPresentation(
                      child: Theme(
                        data: panelTheme,
                        child: Material(
                          color: background,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(26),
                            side: BorderSide(
                              color: foreground.withValues(alpha: .10),
                            ),
                          ),
                          child: SizedBox(
                            width: landscape ? width : double.infinity,
                            height: height,
                            child: Column(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    12,
                                    6,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          page == null
                                              ? 'Player settings'
                                              : _title(page!),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: foreground,
                                            fontSize: 17,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      _glass(
                                        SizedBox.square(
                                          dimension: 38,
                                          child: IconButton(
                                            tooltip: page == null
                                                ? MaterialLocalizations.of(
                                                    context,
                                                  ).closeButtonTooltip
                                                : MaterialLocalizations.of(
                                                    context,
                                                  ).backButtonTooltip,
                                            onPressed: _back,
                                            style: IconButton.styleFrom(
                                              foregroundColor: accent,
                                              backgroundColor: accent
                                                  .withValues(alpha: .12),
                                              side: BorderSide(
                                                color: accent.withValues(
                                                  alpha: .28,
                                                ),
                                              ),
                                            ),
                                            icon: Icon(
                                              page == null
                                                  ? Icons.close
                                                  : Icons.chevron_left,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(child: Builder(builder: _body)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, List<Widget> children) {
    final amoled = ThemeController.amoled;
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Material(
      color: amoled
          ? const Color(0xff121218)
          : SettingsPresentation.cardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: amoled
              ? const Color(0xff22222c)
              : foreground.withValues(alpha: .10),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 64,
                color: foreground.withValues(alpha: amoled ? .07 : .08),
              ),
            children[i],
          ],
        ],
      ),
    );
  }

  Widget _row(
    String title, {
    String? value,
    IconData? icon,
    bool lead = false,
    bool? selected,
    bool? toggle,
    VoidCallback? action,
  }) => Builder(
    builder: (context) {
      final foreground = Theme.of(context).colorScheme.onSurface;
      final accent = AppColors.accent;
      return ListTile(
        minTileHeight: 48,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        dense: true,
        onTap: action,
        leading: icon == null
            ? null
            : Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: lead
                      ? accent.withValues(alpha: .16)
                      : ThemeController.amoled
                      ? const Color(0xff22222a)
                      : AppColors.surface2,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: lead ? accent : foreground),
              ),
        title: Text(
          title,
          style: TextStyle(
            color: foreground,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: value == null
            ? null
            : Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground.withValues(alpha: .65),
                  fontSize: 12,
                ),
              ),
        trailing: toggle != null
            ? Switch(
                value: toggle,
                onChanged: action == null ? null : (_) => action(),
              )
            : selected == true
            ? Icon(Icons.check, color: accent, size: 20)
            : selected == null && action != null
            ? Icon(
                Icons.chevron_right,
                color: foreground.withValues(alpha: .55),
                size: 20,
              )
            : null,
      );
    },
  );

  Widget _section(BuildContext context, String title, List<Widget> rows) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
              child: Row(
                children: [
                  Container(
                    width: 3,
                    height: 14,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            _group(context, rows),
          ],
        ),
      );

  Widget _pageRow(
    _PlayerSettingsPage page,
    IconData icon,
    String? value, {
    bool lead = false,
  }) => _row(
    _title(page),
    value: value,
    icon: icon,
    lead: lead,
    action: () => _open(page),
  );

  static const _ambientModes = ['Off', 'Portrait', 'Landscape', 'Both'];
  static const _decoders = {
    'auto': 'Auto',
    'copy': 'Hardware+',
    'direct': 'Hardware',
    'sw': 'Software',
  };
  int get _ambient =>
      (prefs.ambientPlayer ? 1 : 0) + (prefs.ambientLandscape ? 2 : 0);

  String get _sleepLabel {
    if (screen._sleepEndOfEpisode) return context.l10n.endOfEpisode;
    final end = screen._sleepEndsAt;
    if (end == null) return context.l10n.off;
    final seconds = math.max(0, end.difference(DateTime.now()).inSeconds);
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _root(BuildContext context) {
    final state = controller.player.state;
    final track = state.track;
    _visibleSleepValue = _sleepLabel;
    final subtitles = track.subtitle.id == 'no'
        ? context.l10n.off
        : track.subtitle.title ?? track.subtitle.language ?? context.l10n.auto;
    final video = controller.selectedVideoTrack;
    final quality =
        controller.state.activeQuality?.quality ??
        (video?.h == null ? context.l10n.auto : '${video!.h}p');
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
      children: [
        _section(context, context.l10n.playback, [
          _pageRow(
            _PlayerSettingsPage.speed,
            Icons.speed,
            '${state.rate}x',
            lead: true,
          ),
          if (controller.state.qualities.length > 1 ||
              controller.mediaVideoTracks.length > 1)
            _pageRow(
              _PlayerSettingsPage.quality,
              Icons.high_quality_outlined,
              quality,
            ),
          _pageRow(
            _PlayerSettingsPage.subtitles,
            Icons.closed_caption_outlined,
            subtitles,
          ),
          _pageRow(
            _PlayerSettingsPage.audio,
            Icons.headphones,
            track.audio.title ?? track.audio.language ?? context.l10n.auto,
          ),
          _pageRow(
            _PlayerSettingsPage.sleep,
            Icons.bedtime_outlined,
            _visibleSleepValue,
          ),
        ]),
        _section(context, 'Display & Video', [
          _pageRow(
            _PlayerSettingsPage.aspect,
            Icons.aspect_ratio,
            _PlayerScreenState._fits[screen._fitIndex].$2,
            lead: true,
          ),
          _pageRow(
            _PlayerSettingsPage.ambient,
            Icons.light_mode_outlined,
            _ambientModes[_ambient],
          ),
          _row(
            context.l10n.playerRespectNotch,
            icon: Icons.crop_free,
            toggle: prefs.playerRespectNotch,
            action: () {
              unawaited(prefs.setPlayerRespectNotch(!prefs.playerRespectNotch));
              screen.setState(() {});
              _refresh();
            },
          ),
          _pageRow(
            _PlayerSettingsPage.enhance,
            Icons.auto_awesome_outlined,
            ShaderPresets.styleById(prefs.videoShaderStyle).label,
          ),
          _pageRow(
            _PlayerSettingsPage.color,
            Icons.palette_outlined,
            _colorLabel,
          ),
        ]),
        _section(context, 'Engine & Tools', [
          _pageRow(
            _PlayerSettingsPage.decoder,
            Icons.memory,
            _decoders[controller.decoderMode],
            lead: true,
          ),
          if (screen._canSwitchToNative)
            _row(
              'Switch player',
              value: 'Switch to native',
              icon: Icons.swap_horiz,
              action: () => _exitTo(screen._switchToNativePlayer),
            ),
          if (sl.isRegistered<CastController>() &&
              sl<CastController>().castSupported)
            _row(
              context.l10n.cast,
              icon: Icons.cast,
              action: () => _exitTo(sl<CastController>().pickDevice),
            ),
          if (screen._pipSupported)
            _row(
              context.l10n.pictureInPicture,
              icon: Icons.picture_in_picture_alt,
              action: () => _exitTo(screen._enterPip),
            ),
          if (screen._minimizeAction case final minimize?)
            _row(
              'Minimize player',
              icon: Icons.keyboard_arrow_down,
              action: () => _exitTo(minimize),
            ),
          _row(
            'Screenshot',
            icon: Icons.photo_camera_outlined,
            action: () => _exitTo(screen._captureScreenshot),
          ),
          _pageRow(_PlayerSettingsPage.stream, Icons.info_outline, null),
          if (screen._presentation == PlayerPresentation.watchPage)
            _row(
              'Fullscreen',
              icon: Icons.fullscreen,
              action: () =>
                  _exitTo(() => screen._enterFullscreen(portrait: true)),
            ),
          _row(
            'All app settings',
            icon: Icons.settings_outlined,
            action: () => _exitTo(screen._openSettings),
          ),
        ]),
      ],
    );
  }

  Widget _choice(
    String title,
    bool selected,
    FutureOr<void> Function() apply, {
    String? detail,
  }) => _row(
    title,
    value: detail,
    selected: selected,
    action: () async {
      await apply();
      _refresh();
    },
  );

  Widget _options(BuildContext context, List<Widget> rows) => ListView(
    key: ValueKey(page),
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 14),
    children: [_group(context, rows)],
  );

  String _languageLabel(String? code) {
    final raw = code?.trim() ?? '';
    if (raw.isEmpty || raw == 'und') return 'Unknown language';
    final base = raw.split(RegExp('[-_]')).first;
    return languageOfSource(raw)?.name ?? languageOfSource(base)?.name ?? base;
  }

  Widget _trackPage(BuildContext context, _PlayerSettingsPage active) {
    final subtitles =
        active == _PlayerSettingsPage.subtitles ||
        active == _PlayerSettingsPage.subtitleLanguage;
    final detail =
        active == _PlayerSettingsPage.subtitleLanguage ||
        active == _PlayerSettingsPage.audioLanguage;
    return BlocBuilder<PlayerCubit, PlayerState>(
      bloc: controller,
      builder: (context, state) => StreamBuilder<Track>(
        stream: controller.player.stream.track,
        builder: (context, snapshot) {
          final selected = snapshot.data ?? controller.player.state.track;
          final groups =
              <
                String,
                List<
                  ({
                    String? title,
                    String? detail,
                    bool selected,
                    Future<void> Function() pick,
                  })
                >
              >{};
          void add(
            String? language,
            String? title,
            String? detail,
            bool selected,
            Future<void> Function() pick,
          ) {
            groups.putIfAbsent(_languageLabel(language), () => []).add((
              title: title,
              detail: detail,
              selected: selected,
              pick: pick,
            ));
          }

          if (subtitles) {
            for (final track in controller.mediaSubtitleTracks) {
              add(
                track.language ?? track.title,
                track.title,
                null,
                selected.subtitle.id == track.id,
                () => controller.setSubtitle(track),
              );
            }
            for (final track in controller.softSubs) {
              add(
                track.lang,
                track.label,
                track.providerName,
                controller.isSoftSubtitleSelected(track, selected.subtitle.id),
                () async {
                  screen._castSubtitle = track;
                  await controller.setSoftSub(track);
                  await screen._maybeRecast();
                },
              );
            }
          } else {
            for (final track in controller.mediaAudioTracks) {
              add(
                track.language ?? track.title,
                track.title,
                controller.audioDetail(track),
                selected.audio.id == track.id,
                () => controller.setAudioTrack(track),
              );
            }
          }
          final rows = <Widget>[
            if (!detail && subtitles)
              _choice(context.l10n.off, selected.subtitle.id == 'no', () async {
                screen._castSubtitle = null;
                await controller.subtitlesOff();
                await screen._maybeRecast();
              }),
            if (!detail && !subtitles && controller.categories.length > 1)
              for (final category in controller.categories)
                _choice(
                  category.toUpperCase(),
                  controller.activeCategory == category,
                  () async {
                    await controller.switchCategory(category);
                    await screen._maybeRecast();
                  },
                ),
            for (final entry in groups.entries)
              if (detail
                  ? entry.key == _trackLanguage
                  : entry.value.length == 1)
                for (final (i, track) in entry.value.indexed)
                  _choice(
                    !detail && subtitles
                        ? entry.key
                        : (track.title?.trim().isNotEmpty ?? false)
                        ? track.title!
                        : !detail
                        ? entry.key
                        : 'Track ${i + 1}',
                    track.selected,
                    track.pick,
                    detail: !detail && subtitles ? '1 track' : track.detail,
                  )
              else if (!detail)
                _row(
                  entry.key,
                  value:
                      '${entry.value.length} tracks${entry.value.any((t) => t.selected) ? ' · Active' : ''}',
                  action: () {
                    _trackLanguage = entry.key;
                    _open(
                      subtitles
                          ? _PlayerSettingsPage.subtitleLanguage
                          : _PlayerSettingsPage.audioLanguage,
                    );
                  },
                ),
            if (!detail && subtitles) ...[
              if (controller.sourceId == stremioSourceId)
                _row(
                  state.loadingAddonSubtitles
                      ? 'Loading addon subtitles…'
                      : 'Reload addon subtitles',
                  action: state.loadingAddonSubtitles
                      ? null
                      : () => controller.loadAddonSubtitles(retry: true),
                ),
              _row(
                context.l10n.loadFromFile,
                action: screen._loadSubtitleFromFile,
              ),
              _DelayAdjuster(
                label: context.l10n.subtitleDelay,
                initial: controller.subtitleDelay,
                onChanged: controller.setSubtitleDelay,
                sync: (
                  capture: controller.captureSubSync,
                  clear: controller.clearSubSync,
                  currentMs: () => controller.subtitleDelay.inMilliseconds,
                  voiceOn: () => controller.subSyncVoiceMs != null,
                  textOn: () => controller.subSyncTextMs != null,
                ),
              ),
              _row(
                context.l10n.styledSubtitlesLibass,
                toggle: controller.styledSubtitlesOn,
                action: () {
                  controller.toggleStyledSubtitles();
                  _refresh();
                },
              ),
            ],
            if (!detail && !subtitles) ...[
              _DelayAdjuster(
                label: context.l10n.audioDelay,
                initial: controller.audioDelay,
                onChanged: controller.setAudioDelay,
              ),
              _row(
                context.l10n.audioNormalization,
                toggle: prefs.audioNormalize,
                action: () async {
                  await controller.toggleAudioNormalize();
                  _refresh();
                },
              ),
            ],
          ];
          return Stack(
            children: [
              ListView(
                key: ValueKey(active),
                padding: EdgeInsets.fromLTRB(12, 6, 12, subtitles ? 72 : 14),
                children: [_group(context, rows)],
              ),
              if (subtitles)
                Positioned(
                  bottom: 12,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: _glass(
                      SizedBox(
                        height: 42,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _pillAction(
                              'Style',
                              _PlayerSettingsPage.subtitleStyle,
                            ),
                            _pillAction('Online', _PlayerSettingsPage.online),
                            if (controller.canTranslateSub ||
                                controller.softSubs.isNotEmpty)
                              _pillAction(
                                'Translate',
                                _PlayerSettingsPage.translate,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _pillAction(String label, _PlayerSettingsPage page) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurface,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(0, 42),
    ),
    onPressed: () => _open(page),
    child: Text(label),
  );

  Widget _body(BuildContext context) {
    final active = page;
    if (active == null) {
      return BlocBuilder<PlayerCubit, PlayerState>(
        bloc: controller,
        builder: (context, _) => StreamBuilder<Track>(
          stream: controller.player.stream.track,
          builder: (context, _) => _root(context),
        ),
      );
    }
    if (active == _PlayerSettingsPage.audio ||
        active == _PlayerSettingsPage.audioLanguage ||
        active == _PlayerSettingsPage.subtitles ||
        active == _PlayerSettingsPage.subtitleLanguage) {
      return _trackPage(context, active);
    }
    if (active == _PlayerSettingsPage.online) {
      return screen._onlineSubtitleContent(onApplied: _back);
    }
    if (active == _PlayerSettingsPage.subtitleStyle) {
      return _SubtitleStyleSheet(
        controller: controller,
        onInteract: _refresh,
        inPlayerPanel: true,
      );
    }
    if (active == _PlayerSettingsPage.color) {
      return _ColorSheet(controller: controller, onInteract: _refresh);
    }

    if (active == _PlayerSettingsPage.speed) {
      return StreamBuilder<double>(
        stream: controller.player.stream.rate,
        builder: (context, snapshot) => _options(context, [
          for (final rate in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
            _choice(
              '${rate}x',
              (snapshot.data ?? controller.player.state.rate) == rate,
              () => controller.setRateRemembered(rate),
            ),
        ]),
      );
    }
    return _options(context, switch (active) {
      _PlayerSettingsPage.quality => [
        if (controller.state.qualities.length > 1) ...[
          _choice(
            context.l10n.auto,
            controller.state.activeQuality == null,
            () => controller.chooseQuality(null),
          ),
          for (final quality in controller.state.qualities)
            _choice(
              quality.quality,
              controller.state.activeQuality?.url == quality.url,
              () => controller.chooseQuality(quality),
            ),
        ] else
          for (final track in controller.mediaVideoTracks)
            _choice(
              '${track.h}p',
              controller.selectedVideoTrack?.id == track.id,
              () => controller.selectVideoTrack(track),
            ),
      ],
      _PlayerSettingsPage.aspect => [
        for (var i = 0; i < _PlayerScreenState._fits.length; i++)
          _choice(
            _PlayerScreenState._fits[i].$2,
            screen._fitIndex == i,
            () => screen.setState(() => screen._fitIndex = i),
          ),
      ],
      _PlayerSettingsPage.sleep => [
        _choice(
          context.l10n.off,
          !screen._sleepActive,
          () => screen._setSleep(null),
        ),
        for (final minutes in const [15, 30, 45, 60])
          _choice(
            context.l10n.timerMinutes(minutes),
            screen._sleepPresetMinutes == minutes,
            () => screen._setSleep(Duration(minutes: minutes)),
          ),
        _choice(
          context.l10n.endOfEpisode,
          screen._sleepEndOfEpisode,
          () => screen._setSleep(null, endOfEpisode: true),
        ),
        _row(
          context.l10n.closeAppWhenTimerEnds,
          toggle: screen._sleepCloseApp,
          action: () =>
              setState(() => screen._sleepCloseApp = !screen._sleepCloseApp),
        ),
      ],
      _PlayerSettingsPage.ambient => [
        for (var i = 0; i < _ambientModes.length; i++)
          _choice(_ambientModes[i], _ambient == i, () async {
            await prefs.setAmbientPlayer((i & 1) != 0);
            await prefs.setAmbientLandscape((i & 2) != 0);
            if (screen.mounted) {
              screen._syncAmbientSampler();
              screen.setState(() {});
            }
          }),
      ],
      _PlayerSettingsPage.decoder => [
        for (final mode in _decoders.entries)
          _choice(
            mode.value,
            controller.decoderMode == mode.key,
            () => controller.setDecoder(mode.key),
          ),
      ],
      _PlayerSettingsPage.enhance => [
        if (!ShaderPresets.downloaded)
          _row(
            context.l10n.downloadInSettings,
            value: context.l10n.getTheAnime4KShaders06MBThenTurnItOn,
            action: () => _exitTo(screen._openSettings),
          )
        else ...[
          for (final style in ShaderPresets.styles)
            _choice(
              style.label,
              style.id == prefs.videoShaderStyle,
              () => controller.setShaderStyle(style.id),
              detail: style.description,
            ),
          for (final tier in ShaderPresets.tiers)
            _choice(
              ShaderPresets.tierLabel(tier),
              tier == prefs.videoShaderTier,
              () => controller.setShaderTier(tier),
              detail: ShaderPresets.tierDescription(tier),
            ),
        ],
      ],
      _PlayerSettingsPage.translate => [
        for (final language in kSubtitleLanguages)
          _choice(
            language.name,
            language.iso1 == prefs.translateSubtitleTo,
            () {
              unawaited(prefs.setTranslateSubtitleTo(language.iso1));
              controller.translateCurrentSub(language.iso1);
            },
          ),
      ],
      _PlayerSettingsPage.stream => _streamRows(),
      _ => const [],
    });
  }

  List<Widget> _streamRows() {
    final state = controller.player.state;
    final video = state.track.video;
    final source = controller.state.active;
    return [
      if (state.width != null && state.height != null)
        _row('Resolution', value: '${state.width} × ${state.height}'),
      if (video.codec case final codec?) _row('Video codec', value: codec),
      if (state.track.audio.codec case final codec?)
        _row('Audio codec', value: codec),
      if (video.fps case final fps?)
        _row('Frame rate', value: '${fps.toStringAsFixed(2)} fps'),
      if (video.bitrate case final bitrate?)
        _row('Bitrate', value: '${(bitrate / 1000).round()} kbps'),
      if (source != null) _row('Source', value: Uri.tryParse(source.url)?.host),
    ];
  }

  String _sourceLocation(String url) {
    final host = Uri.tryParse(url)?.host;
    return host == null || host.isEmpty ? 'Local file' : host;
  }

  String get _colorLabel {
    final profile = ColorProfiles.all
        .where(
          (profile) =>
              profile.brightness == prefs.colorBrightness &&
              profile.contrast == prefs.colorContrast &&
              profile.saturation == prefs.colorSaturation &&
              profile.gamma == prefs.colorGamma &&
              profile.hue == prefs.colorHue,
        )
        .firstOrNull;
    return profile?.label ?? 'Custom';
  }
}
