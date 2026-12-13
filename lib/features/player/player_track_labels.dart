import '../../core/playback/subtitle_language.dart';

final _localeTag = RegExp(
  r'^([a-z]{2,3})(?:[-_]([a-z]{4}))?(?:[-_]([a-z]{2}|[0-9]{3}))?$',
  caseSensitive: false,
);

final _trackTypes = <String, RegExp>{
  'SDH': RegExp(r'\bSDH\b|deaf and hard of hearing', caseSensitive: false),
  'CC': RegExp(r'\bCC\b|\bclosed captions?\b', caseSensitive: false),
  'Forced': RegExp(r'\bforced\b', caseSensitive: false),
  'Signs & Songs': RegExp(
    r'\b(?:signs\s*(?:&|and|\+)\s*songs|songs\s*(?:&|and|\+)\s*signs)\b',
    caseSensitive: false,
  ),
  'Standard': RegExp(
    r'\b(?:standard|full|regular dialogue)\b',
    caseSensitive: false,
  ),
  'Commentary': RegExp(r'\bcommentary\b', caseSensitive: false),
};

final _regionalNames = <String, String>{
  'brazilian': 'pt-BR',
  'brazilian portuguese': 'pt-BR',
  'latin american': 'es-419',
  'latin american spanish': 'es-419',
  'latino': 'es-419',
  'simplified': 'zh-Hans',
  'simplified chinese': 'zh-Hans',
  'traditional': 'zh-Hant',
  'traditional chinese': 'zh-Hant',
};

final _channelLabel = RegExp(
  r'\s+(?:[257]\.[01]|mono|stereo|[0-9]+\s*ch)$',
  caseSensitive: false,
);

Language? _exactLanguage(String raw) => kSubtitleLanguages.where((language) {
  return [
    language.iso1,
    language.iso2,
    language.iso2t,
    language.name,
    ...language.native,
    ...language.aliases,
  ].any((name) => name.toLowerCase() == raw.toLowerCase());
}).firstOrNull;

String playerTrackLanguage(String? language, String? title) {
  for (final raw in [language, title]) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty ||
        const {'und', 'unknown', 'mul', 'zxx'}.contains(value.toLowerCase()))
      continue;
    final match = _localeTag.firstMatch(value);
    if (match != null &&
        (raw == language || _exactLanguage(match[1]!) != null) &&
        !_trackTypes.values.any((pattern) => pattern.hasMatch(value))) {
      final code = match[1]!.toLowerCase();
      final script = match[2]?.toLowerCase();
      final region = match[3]?.toUpperCase();
      return [
        _exactLanguage(code)?.name ?? code,
        if (script != null) '${script[0].toUpperCase()}${script.substring(1)}',
        if (region != null) region,
      ].join(' · ');
    }
    final regionTag = _regionalNames[value.toLowerCase()];
    if (regionTag != null) return playerTrackLanguage(regionTag, null);
    final normalized = _exactLanguage(value);
    if (normalized != null) return normalized.name;

    // Providers may put the language and track type in the same field.
    var undecorated = value;
    for (final pattern in _trackTypes.values) {
      undecorated = undecorated.replaceAll(pattern, '');
    }
    undecorated = undecorated.replaceAll(RegExp(r'[()\[\]]'), '').trim();
    undecorated = undecorated.replaceFirst(_channelLabel, '').trim();
    final decoratedRegion = _regionalNames[undecorated.toLowerCase()];
    if (decoratedRegion != null)
      return playerTrackLanguage(decoratedRegion, null);
    final inferred = _exactLanguage(undecorated);
    if (inferred != null) return inferred.name;
    final taggedTitle = _localeTag.firstMatch(undecorated);
    if (taggedTitle != null && _exactLanguage(taggedTitle[1]!) != null) {
      return playerTrackLanguage(undecorated, null);
    }
  }
  return 'Unknown language';
}

List<String> playerTrackBadges(
  String? title, {
  required bool subtitles,
  String? language,
}) {
  final metadata = '${title ?? ''} ${language ?? ''}';
  if (!subtitles) {
    return [if (_trackTypes['Commentary']!.hasMatch(metadata)) 'Commentary'];
  }
  final special = [
    for (final name in ['SDH', 'CC', 'Forced', 'Signs & Songs'])
      if (_trackTypes[name]!.hasMatch(metadata)) name,
  ];
  if (special.isNotEmpty) return special;
  return [if (_trackTypes['Standard']!.hasMatch(metadata)) 'Standard'];
}
