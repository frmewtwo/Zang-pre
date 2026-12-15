import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/debrid/torbox_api_client.dart';
import '../../core/debrid/torbox_instant_service.dart';
import '../../core/di/injector.dart';
import '../../core/ui/settings_search_target.dart';
import '../../core/ui/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'settings_scaffold.dart';

class TorboxSettingsScreen extends StatefulWidget {
  const TorboxSettingsScreen({super.key});

  @override
  State<TorboxSettingsScreen> createState() => _TorboxSettingsScreenState();
}

class _TorboxSettingsScreenState extends State<TorboxSettingsScreen> {
  final _torbox = sl<TorboxInstantService>();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_torbox.isConnected && _torbox.account == null) {
      unawaited(
        _run(() async {
          await _torbox.testConnection();
        }),
      );
    }
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final l10n = context.l10n;
    try {
      await action();
    } on TorboxFailure catch (failure) {
      _message(
        failure == TorboxFailure.authError
            ? l10n.torboxInvalidKey
            : l10n.torboxConnectionFailed,
      );
    } on Exception {
      _message(l10n.torboxConnectionFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(String key) async {
    final l10n = context.l10n;
    if (!await _torbox.connect(key)) _message(l10n.torboxInvalidKey);
  }

  Future<void> _signIn() => _run(() async {
    final auth = await _torbox.api.startDeviceAuth();
    if (!mounted) return;
    final key = await showDialog<String>(
      context: context,
      builder: (_) => _DeviceAuthDialog(api: _torbox.api, auth: auth),
    );
    if (key != null && mounted) await _connect(key);
  });

  Future<void> _enterApiKey() => _run(() async {
    final key = await showDialog<String>(
      context: context,
      builder: (_) => const _ApiKeyDialog(),
    );
    if (key != null && mounted) await _connect(key);
  });

  SettingsTile _picker<T extends Object>({
    required IconData icon,
    required String title,
    required T selected,
    required Map<T, String> options,
    required Future<void> Function(T) save,
  }) => SettingsTile(
    icon: icon,
    title: title,
    subtitle: options[selected],
    onTap: _busy
        ? null
        : () => _run(() async {
            final value = await showDialog<T>(
              context: context,
              builder: (context) => SimpleDialog(
                title: Text(title),
                children: [
                  for (final option in options.entries)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, option.key),
                      child: Row(
                        children: [
                          Icon(
                            option.key == selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                          ),
                          const SizedBox(width: 12),
                          Flexible(child: Text(option.value)),
                        ],
                      ),
                    ),
                ],
              ),
            );
            if (value != null && value != selected) await save(value);
          }),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final connected = _torbox.isConnected;
    final account = _torbox.account;
    final plan = switch (account?.plan) {
      0 => l10n.torboxPlanFree,
      1 => 'Essential',
      2 => 'Pro',
      3 => 'Standard',
      _ => null,
    };
    final enabled = connected && _torbox.prefs.enabled;
    final guard = _torbox.prefs.excludeUncachedP2p;
    final prefs = _torbox.prefs;
    final rangeOptions = {
      'any': l10n.any,
      'exclude': l10n.torboxFilterExclude,
      'prefer': l10n.torboxFilterPrefer,
      'only': l10n.torboxFilterOnly,
    };
    return SettingsScaffold(
      title: l10n.torboxInstant,
      body: SettingsSearchList(
        padding: const EdgeInsets.only(top: 4, bottom: 28),
        children: [
          if (_busy) const LinearProgressIndicator(),
          SettingsSectionLabel(l10n.torboxAccount, first: true),
          SettingsCard(
            children: [
              if (connected) ...[
                SettingsTile(
                  icon: Icons.person_outline,
                  title: l10n.connected,
                  subtitle: [
                    account?.email,
                    plan,
                  ].whereType<String>().join(' · '),
                ),
                SettingsTile(
                  icon: Icons.network_check_rounded,
                  title: l10n.torboxTestConnection,
                  onTap: _busy
                      ? null
                      : () => _run(() async {
                          final success = await _torbox.testConnection();
                          _message(
                            success ? l10n.connected : l10n.torboxInvalidKey,
                          );
                        }),
                ),
                SettingsTile(
                  icon: Icons.link_off_rounded,
                  title: l10n.disconnect,
                  destructive: true,
                  onTap: _busy ? null : () => _run(_torbox.disconnect),
                ),
              ] else ...[
                SettingsTile(
                  icon: Icons.login_rounded,
                  title: l10n.torboxSignIn,
                  onTap: _busy ? null : _signIn,
                ),
                SettingsTile(
                  icon: Icons.key_rounded,
                  title: l10n.torboxEnterKey,
                  onTap: _busy ? null : _enterApiKey,
                ),
              ],
            ],
          ),
          SettingsSectionLabel(l10n.torboxInstantPlayback),
          SettingsCard(
            children: [
              _toggle(
                icon: Icons.bolt_rounded,
                title: l10n.torboxEnable,
                value: enabled,
                onChanged: connected && !_busy
                    ? (value) => _run(() => _torbox.prefs.setEnabled(value))
                    : null,
              ),
              _toggle(
                icon: Icons.shield_outlined,
                title: l10n.torboxExcludeP2p,
                subtitle: l10n.torboxExcludeP2pDescription,
                value: guard,
                onChanged: _busy
                    ? null
                    : (value) => _run(
                        () => _torbox.prefs.setExcludeUncachedP2p(value),
                      ),
              ),
              _picker(
                icon: Icons.speed_rounded,
                title: l10n.torboxPrepareLinks,
                selected: prefs.prepareLinksLimit,
                options: {
                  0: l10n.off,
                  for (var count = 1; count <= 3; count++) count: '$count',
                },
                save: prefs.setPrepareLinksLimit,
              ),
            ],
          ),
          SettingsSectionLabel(l10n.torboxStreamFilters),
          SettingsCard(
            children: [
              _picker(
                icon: Icons.sort_rounded,
                title: l10n.sortBy,
                selected: prefs.streamSortMode,
                options: {
                  'default': l10n.defaultLabel,
                  'quality': l10n.quality,
                  'size_desc': l10n.torboxLargestFirst,
                  'size_asc': l10n.torboxSmallestFirst,
                },
                save: prefs.setStreamSortMode,
              ),
              _picker(
                icon: Icons.high_quality_outlined,
                title: l10n.torboxMinQuality,
                selected: prefs.minQuality,
                options: {
                  'any': l10n.any,
                  '720p': '720p',
                  '1080p': '1080p',
                  '2160p': '2160p',
                },
                save: prefs.setMinQuality,
              ),
              _picker(
                icon: Icons.format_list_numbered_rounded,
                title: l10n.torboxMaxResults,
                selected: prefs.maxResults,
                options: {0: l10n.torboxUnlimited, 5: '5', 10: '10', 20: '20'},
                save: prefs.setMaxResults,
              ),
              _picker(
                icon: Icons.movie_filter_outlined,
                title: 'Dolby Vision',
                selected: prefs.dolbyVisionFilter,
                options: rangeOptions,
                save: prefs.setDolbyVisionFilter,
              ),
              _picker(
                icon: Icons.hdr_on_outlined,
                title: 'HDR',
                selected: prefs.hdrFilter,
                options: rangeOptions,
                save: prefs.setHdrFilter,
              ),
              _picker(
                icon: Icons.video_settings_outlined,
                title: l10n.torboxCodec,
                selected: prefs.codecFilter,
                options: {
                  'any': l10n.any,
                  'hevc': 'HEVC (H.265)',
                  'avc': 'AVC (H.264)',
                  'av1': 'AV1',
                },
                save: prefs.setCodecFilter,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _toggle({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => SettingsTile(
    icon: icon,
    title: title,
    subtitle: subtitle,
    subtitleMaxLines: null,
    onTap: onChanged == null ? null : () => onChanged(!value),
    trailing: ExcludeFocus(
      child: Switch.adaptive(value: value, onChanged: onChanged),
    ),
  );
}

class _ApiKeyDialog extends StatefulWidget {
  const _ApiKeyDialog();

  @override
  State<_ApiKeyDialog> createState() => _ApiKeyDialogState();
}

class _ApiKeyDialogState extends State<_ApiKeyDialog> {
  final _key = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    void submit() {
      final value = _key.text.trim();
      if (value.isNotEmpty) Navigator.pop(context, value);
    }

    return AlertDialog(
      title: Text(l10n.torboxEnterKey),
      content: TextField(
        controller: _key,
        autofocus: true,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        onSubmitted: (_) => submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(onPressed: submit, child: Text(l10n.ok)),
      ],
    );
  }
}

class _DeviceAuthDialog extends StatefulWidget {
  const _DeviceAuthDialog({required this.api, required this.auth});

  final TorboxApiClient api;
  final TorboxDeviceAuth auth;

  @override
  State<_DeviceAuthDialog> createState() => _DeviceAuthDialogState();
}

class _DeviceAuthDialogState extends State<_DeviceAuthDialog> {
  Timer? _pollTimer;
  Timer? _expiryTimer;
  bool _expired = false;
  bool _networkError = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _schedulePoll();
    _expiryTimer = Timer(widget.auth.lifetime, _expire);
  }

  void _expire() {
    _pollTimer?.cancel();
    setState(() => _expired = true);
  }

  void _schedulePoll() {
    _pollTimer = Timer(widget.auth.interval, _poll);
  }

  Future<void> _poll() async {
    try {
      final token = await widget.api.pollDeviceAuth(widget.auth.deviceCode);
      if (!mounted || _expired || ModalRoute.of(context)?.isCurrent != true)
        return;
      if (token.state == TorboxDeviceState.authorized) {
        Navigator.pop(context, token.apiKey);
        return;
      }
      if (token.state == TorboxDeviceState.expired) {
        _expire();
        return;
      }
      if (_networkError) setState(() => _networkError = false);
    } on TorboxFailure {
      if (!mounted || _expired) return;
      setState(() => _networkError = true);
    }
    _schedulePoll();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _expiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.torboxSignIn),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.torboxDeviceInstructions),
          const SizedBox(height: 12),
          SelectableText(
            widget.auth.userCode,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const SelectableText(TorboxApiClient.deviceUrl),
          TextButton.icon(
            autofocus: true,
            onPressed: () async {
              await Clipboard.setData(
                const ClipboardData(text: TorboxApiClient.deviceUrl),
              );
              if (mounted) setState(() => _copied = true);
            },
            icon: const Icon(Icons.copy_rounded),
            label: Text(_copied ? l10n.torboxLinkCopied : l10n.torboxCopyLink),
          ),
          const SizedBox(height: 8),
          if (!_expired) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            _expired
                ? l10n.torboxDeviceExpired
                : _networkError
                ? l10n.torboxConnectionFailed
                : l10n.torboxDeviceWaiting,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_expired ? l10n.done : l10n.cancel),
        ),
      ],
    );
  }
}
