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
  final _scrollPositions = PageStorageBucket();
  String? _trackLanguage;
  String? _visibleSleepValue;

  @override
  void initState() {
    super.initState();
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
    final background = SettingsPresentation.sheetColor(context);
    final foreground = Theme.of(context).colorScheme.onSurface;
    final motion = widget.animation.drive(
      CurveTween(curve: Curves.easeOutCubic),
    );
    final width = (media.size.width * (centered ? .48 : .42))
        .clamp(304.0, 420.0)
        .toDouble();
    final availableHeight = math.max(
      0.0,
      media.size.height - safe.vertical - 24,
    );
    final height = landscape
        ? availableHeight * (centered ? .86 : 1)
        : math.min(media.size.height * .86, availableHeight);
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
                      child: SettingsControls(
                        child: Material(
                          color: background,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: landscape
                                ? BorderRadius.circular(24)
                                : const BorderRadius.vertical(
                                    top: Radius.circular(24),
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
                                          style: AppText.headline.copyWith(
                                            color: foreground,
                                            fontSize: 17,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      FloatingGlassCircleButton(
                                        opaqueFallback: true,
                                        size: 48,
                                        tooltip: page == null
                                            ? MaterialLocalizations.of(
                                                context,
                                              ).closeButtonTooltip
                                            : MaterialLocalizations.of(
                                                context,
                                              ).backButtonTooltip,
                                        onPressed: _back,
                                        icon: page == null
                                            ? Icons.close
                                            : Icons.arrow_back,
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: PageStorage(
                                    bucket: _scrollPositions,
                                    child: TweenAnimationBuilder<double>(
                                      key: ValueKey(page),
                                      duration:
                                          PerformancePrefs.enabled ||
                                              media.disableAnimations
                                          ? Duration.zero
                                          : const Duration(milliseconds: 150),
                                      curve: Curves.easeOutCubic,
                                      tween: Tween(begin: .75, end: 1),
                                      builder: (_, opacity, child) => Opacity(
                                        opacity: opacity,
                                        child: child,
                                      ),
                                      child: Builder(builder: _body),
                                    ),
                                  ),
                                ),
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

  static const _contentPadding = EdgeInsets.fromLTRB(16, 8, 16, 20);

  Widget _group(List<Widget> children) =>
      SettingsCard(margin: EdgeInsets.zero, children: children);

  Widget _row(
    String title, {
    String? value,
    IconData? icon,
    bool lead = false,
    bool? selected,
    bool? toggle,
    List<String> badges = const [],
    VoidCallback? action,
  }) => Builder(
    builder: (context) {
      final accent = SettingsPresentation.accent(
        context,
        SettingsPresentation.cardColor(context),
      );
      final trailing = toggle != null
          ? Switch(
              value: toggle,
              onChanged: action == null ? null : (_) => action(),
            )
          : selected == true
          ? Icon(Icons.check_rounded, color: accent, size: 20)
          : selected == false
          ? const SizedBox(width: 20)
          : null;
      if (icon != null) {
        return SettingsTile(
          icon: icon,
          title: title,
          subtitle: value,
          subtitleMaxLines: 2,
          iconAccent: lead,
          onTap: action,
          trailing: trailing,
        );
      }
      return ListTile(
        minTileHeight: 64,
        selected: selected ?? false,
        selectedColor: accent,
        subtitleTextStyle: AppText.body.copyWith(
          color: SettingsPresentation.subtitleColor(context),
          fontSize: 13,
        ),
        title: Text(title, style: AppText.headline.copyWith(fontSize: 15)),
        subtitle: value == null && badges.isEmpty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (value != null) Text(value),
                  if (badges.isNotEmpty)
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final badge in badges)
                          SettingsStatusBadge(label: badge),
                      ],
                    ),
                ],
              ),
        trailing:
            trailing ??
            (action != null ? const Icon(Icons.chevron_right, size: 20) : null),
        onTap: action,
      );
    },
  );

  Widget _section(String title, List<Widget> rows, {bool first = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSectionLabel(title, first: first),
          _group(rows),
        ],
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
      key: const PageStorageKey('player-settings-root'),
      padding: _contentPadding,
      children: [
        _section(context.l10n.playback, [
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
            _PlayerSettingsPage.audio,
            Icons.headphones,
            track.audio.title ?? track.audio.language ?? context.l10n.auto,
          ),
          _pageRow(
            _PlayerSettingsPage.subtitles,
            Icons.closed_caption_outlined,
            subtitles,
          ),
          _pageRow(
            _PlayerSettingsPage.sleep,
            Icons.bedtime_outlined,
            _visibleSleepValue,
          ),
        ], first: true),
        _section('Display & Video', [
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
          if (screen._presentation == PlayerPresentation.watchPage)
            _row(
              'Fullscreen',
              icon: Icons.fullscreen,
              action: () =>
                  _exitTo(() => screen._enterFullscreen(portrait: true)),
            ),
          _row(
            'Rotate',
            icon: Icons.screen_rotation,
            action: () => _exitTo(screen._toggleOrientation),
          ),
        ]),
        _section('Engine & Tools', [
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
    List<String> badges = const [],
  }) => _row(
    title,
    value: detail,
    badges: badges,
    selected: selected,
    action: () async {
      await apply();
      _refresh();
    },
  );

  Widget _options(BuildContext context, List<Widget> rows) => ListView(
    key: PageStorageKey(page),
    padding: _contentPadding,
    children: [_group(rows)],
  );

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
                    List<String> badges,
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
            final group = playerTrackLanguage(language, title);
            groups.putIfAbsent(group, () => []).add((
              badges: playerTrackBadges(
                title,
                subtitles: subtitles,
                language: language,
              ),
              title: title,
              detail: detail,
              selected: selected,
              pick: pick,
            ));
          }

          if (subtitles) {
            for (final track in controller.mediaSubtitleTracks) {
              add(
                track.language,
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
                track.language,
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
              if (!detail)
                _row(
                  entry.key,
                  value: entry.value.length == 1
                      ? '1 track'
                      : '${entry.value.length} tracks',
                  badges: [
                    for (final track in entry.value.where(
                      (track) => track.selected,
                    ))
                      if (track.badges.isEmpty)
                        'Selected'
                      else
                        '${track.badges.join(' · ')} selected',
                  ],
                  action: () {
                    _trackLanguage = entry.key;
                    _open(
                      subtitles
                          ? _PlayerSettingsPage.subtitleLanguage
                          : _PlayerSettingsPage.audioLanguage,
                    );
                  },
                )
              else if (entry.key == _trackLanguage)
                for (final (i, track) in entry.value.indexed)
                  _choice(
                    (track.title?.trim().isNotEmpty ?? false)
                        ? track.title!
                        : 'Track ${i + 1}',
                    track.selected,
                    track.pick,
                    detail: track.detail,
                    badges: track.badges,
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
          return ListView(
            key: PageStorageKey((active, detail ? _trackLanguage : null)),
            padding: _contentPadding,
            children: [
              if (subtitles && !detail) ...[
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FloatingGlassCircleButton(
                      opaqueFallback: true,
                      size: 48,
                      icon: Icons.palette_outlined,
                      tooltip: context.l10n.subtitleStyle,
                      onPressed: () => _open(_PlayerSettingsPage.subtitleStyle),
                    ),
                    FloatingGlassCircleButton(
                      opaqueFallback: true,
                      size: 48,
                      icon: Icons.search,
                      tooltip: context.l10n.searchSubtitlesOnline,
                      onPressed: () => _open(_PlayerSettingsPage.online),
                    ),
                    if (controller.canTranslateSub ||
                        controller.softSubs.isNotEmpty)
                      FloatingGlassCircleButton(
                        opaqueFallback: true,
                        size: 48,
                        icon: Icons.translate,
                        tooltip: context.l10n.translateSubtitlesTo,
                        onPressed: () => _open(_PlayerSettingsPage.translate),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              _group(rows),
            ],
          );
        },
      ),
    );
  }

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
      return SubtitleStyleEditor(
        controller: controller,
        onInteract: () {},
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
