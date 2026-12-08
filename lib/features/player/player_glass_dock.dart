part of 'player_screen.dart';

class _GlassDock extends StatefulWidget {
  const _GlassDock({required this.screen});

  final _PlayerScreenState screen;

  @override
  State<_GlassDock> createState() => _GlassDockState();
}

class _GlassDockState extends State<_GlassDock> {
  final _lifecycle = ValueNotifier<AppLifecycleState?>(
    WidgetsBinding.instance.lifecycleState,
  );
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onStateChange: (state) => _lifecycle.value = state,
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = widget.screen;
    final controller = screen._c;
    final player = controller.player;
    final l10n = context.l10n;
    final prefs = sl<PlaybackPrefs>();

    return FutureBuilder<bool>(
      future: prefs.playerGlassBlur == PlaybackPrefs.playerGlassOff
          ? null
          : screen._glassBlurSupported,
      builder: (context, device) => ValueListenableBuilder(
        valueListenable: _lifecycle,
        builder: (context, lifecycle, _) => LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 280;
            final wide = constraints.maxWidth >= 560;
            final active = controller.state.active;
            final live = prefs.playerGlassBlur != PlaybackPrefs.playerGlassOff &&
                device.data == true &&
                lifecycle == AppLifecycleState.resumed &&
                active != null &&
                !active.isDrm;
            Widget glass(Widget child) => _GlassSurface(live: live, child: child);
            Widget button(IconData icon, String label, VoidCallback? action) =>
                IconButton(
                  color: Colors.white,
                  tooltip: label,
                  icon: Icon(icon),
                  onPressed: action == null ? null : () {
                    action();
                    screen._bumpControls();
                  },
                );

            return Stack(
              fit: StackFit.expand,
              children: [
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black54, Colors.transparent,
                          Colors.transparent, Colors.black54],
                        stops: [0, .32, .55, 1],
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 8),
                    child: Stack(children: [
                      Align(
                        alignment: AlignmentDirectional.topEnd,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            glass(Row(mainAxisSize: MainAxisSize.min, children: [
                              if (screen._pipSupported)
                                button(Icons.picture_in_picture_alt, l10n.pictureInPicture, screen._enterPip),
                              button(Icons.screen_rotation, l10n.orientationLock, screen._toggleOrientation),
                              if (screen._room.room != null)
                                button(Icons.groups, l10n.cast, () => screen.setState(() => screen._chatOpen = !screen._chatOpen)),
                              button(Icons.settings, l10n.settingsTitle, screen._openSettings),
                              button(Icons.lock, l10n.lockControls, screen._toggleLock),
                            ])),
                            const SizedBox(width: 8),
                            glass(button(Icons.arrow_back, l10n.back, screen._handlePlayerBack)),
                          ],
                        ),
                      ),
                      Align(
                        alignment: const Alignment(0, -.1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            glass(button(Icons.replay_10, l10n.rewind10Seconds,
                                () => controller.seekBy(const Duration(seconds: -10)))),
                            SizedBox(width: wide ? 56 : 22),
                            StreamBuilder<bool>(
                              stream: player.stream.playing,
                              initialData: player.state.playing,
                              builder: (context, snapshot) {
                                final playing = snapshot.data == true;
                                return glass(SizedBox(
                                  width: compact ? 54 : 64,
                                  height: compact ? 54 : 64,
                                  child: button(playing ? Icons.pause : Icons.play_arrow,
                                      playing ? l10n.pause : l10n.play, controller.togglePlay),
                                ));
                              },
                            ),
                            SizedBox(width: wide ? 56 : 22),
                            glass(button(Icons.forward_10, l10n.forward10Seconds,
                                () => controller.seekBy(const Duration(seconds: 10)))),
                          ],
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: StreamBuilder<Duration>(
                          stream: player.stream.duration,
                          initialData: player.state.duration,
                          builder: (context, snapshot) {
                            final duration = snapshot.data ?? Duration.zero;
                            return StreamBuilder<Duration>(
                              stream: screen._positionBySecond,
                              initialData: player.state.position,
                              builder: (context, snapshot) {
                                final position = snapshot.data ?? Duration.zero;
                                final rate = player.state.rate;
                                final remaining = duration - position;
                                final endsAt = remaining > Duration.zero && rate > 0
                                    ? TimeOfDay.fromDateTime(DateTime.now().add(
                                        Duration(milliseconds: (remaining.inMilliseconds / rate).round()),
                                      ))
                                    : null;
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (!compact) _title(context),
                                    if (endsAt != null && !compact)
                                      Align(
                                        alignment: AlignmentDirectional.centerEnd,
                                        child: Text(l10n.playerGlassEndsAt(
                                          MaterialLocalizations.of(context).formatTimeOfDay(
                                            endsAt, alwaysUse24HourFormat: true,
                                          ),
                                        ), style: const TextStyle(color: Colors.white)),
                                      ),
                                    if (duration > Duration.zero)
                                      PlayerSeekBar(
                                        controller: controller,
                                        duration: duration,
                                        onInteract: screen._bumpControls,
                                        showTimestamp: false,
                                      ),
                                    Row(
                                      children: [
                                        Flexible(
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: glass(Row(mainAxisSize: MainAxisSize.min, children: [
                                              button(Icons.skip_next, l10n.nextEpisode2, screen._onNextTap),
                                              button(Icons.aspect_ratio, _PlayerScreenState._fits[screen._fitIndex].$2, screen._cycleFit),
                                              button(Icons.closed_caption, l10n.audioSubs,
                                                  () => screen._openAudioSubsSheet(focus: AudioSubsFocus.subtitles)),
                                              button(Icons.audiotrack, l10n.audioSubs,
                                                  () => screen._openAudioSubsSheet(focus: AudioSubsFocus.audio)),
                                              button(Icons.swap_horiz, l10n.moreSources, screen._openSourceSheet),
                                              button(Icons.chevron_right, l10n.more, () => showModalBottomSheet<void>(
                                                context: context,
                                                builder: (sheet) => SafeArea(child: Wrap(children: [
                                                  ListTile(title: Text(l10n.moreSources), onTap: () {
                                                    Navigator.pop(sheet);
                                                    screen._openSourceSheet();
                                                  }),
                                                  ListTile(title: Text(l10n.audioSubs), onTap: () {
                                                    Navigator.pop(sheet);
                                                    screen._openAudioSubsSheet();
                                                  }),
                                                  ListTile(title: Text(l10n.quality), onTap: () {
                                                    Navigator.pop(sheet);
                                                    screen._openQualitySheet();
                                                  }),
                                                  ListTile(title: Text(l10n.more), onTap: () {
                                                    Navigator.pop(sheet);
                                                    screen._openWatchMorePanel();
                                                  }),
                                                ])),
                                              )),
                                            ])),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        glass(Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                          child: Text(
                                            '${_PlayerScreenState._fmtDur(position)} / ${_PlayerScreenState._fmtDur(duration)}',
                                            textDirection: TextDirection.ltr,
                                            style: const TextStyle(color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
                                          ),
                                        )),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ]),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _title(BuildContext context) {
    final screen = widget.screen;
    final controller = screen._c;
    final logo = screen._loadingLogo;
    final fallback = Text(screen.widget.showTitle, maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold));
    final index = controller.state.currentIndex;
    final episodes = controller.episodes;
    final episode = index >= 0 && index < episodes.length ? episodes[index] : null;
    final number = episode == null ? null : seasonEpisodeOf(episodes, episode) ?? episodeNumberInt(episode);
    final season = episode?.season;
    final l10n = context.l10n;
    final caption = [
      if (number != null)
        season == null ? l10n.playerGlassEpisode('$number') : l10n.continueSeasonEpisode(season, '$number'),
      if (episode != null)
        cleanNextEpisodeTitleText(episode: episode, index: index, showTitle: screen.widget.showTitle),
    ].where((part) => part.isNotEmpty).join(' • ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (logo == null)
          fallback
        else
          Image.network(logo, height: 44, width: 180, fit: BoxFit.contain,
              alignment: AlignmentDirectional.centerStart,
              errorBuilder: (_, _, _) => fallback,
              loadingBuilder: (_, child, progress) => progress == null ? child : fallback),
        if (!screen.widget.isMovie && caption.isNotEmpty)
          Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white)),
        if (controller.state.active != null)
          StreamBuilder(
            stream: controller.player.stream.track,
            initialData: controller.player.state.track,
            builder: (context, snapshot) {
              final tracks = snapshot.data;
              final audio = tracks?.audio;
              final subtitle = tracks?.subtitle.language?.trim();
              final badges = [
                if (audio?.codec case final codec? when codec.isNotEmpty)
                  codec.toUpperCase(),
                if (audio?.channelscount case final count? when count > 0)
                  '$count ch',
                if (subtitle != null && subtitle.isNotEmpty && subtitle != 'und')
                  subtitle.toUpperCase(),
              ];
              return Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final badge in badges)
                    DecoratedBox(
                      decoration: BoxDecoration(color: Colors.white,
                          borderRadius: BorderRadius.circular(6)),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text(badge, style: const TextStyle(color: Colors.black, fontSize: 11))),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _GlassSurface extends StatelessWidget {
  const _GlassSurface({required this.live, required this.child});

  final bool live;
  final Widget child;
  static const radius = BorderRadius.all(Radius.circular(100));
  static const rim = BoxDecoration(
    borderRadius: radius,
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0x66FFFFFF), Color(0x29FFFFFF), Color(0x47FFFFFF)],
    ),
  );
  static const tint = BoxDecoration(
    borderRadius: radius,
    color: Color(0x59212B39),
  );

  @override
  Widget build(BuildContext context) {
    final surface = CustomPaint(
      foregroundPainter: const _GlassRim(),
      child: DecoratedBox(decoration: tint, child: child),
    );
    return live
        ? ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 9, sigmaY: 9), child: surface),
          )
        : surface;
  }
}

class _GlassRim extends CustomPainter {
  const _GlassRim();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = _GlassSurface.rim.gradient!.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassRim oldDelegate) => false;
}
