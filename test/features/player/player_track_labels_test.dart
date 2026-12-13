import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/features/player/player_track_labels.dart';

void main() {
  test('normalizes language codes and decorated provider labels', () {
    for (final language in ['en', ' ENG ', 'English CC', 'English Forced']) {
      expect(playerTrackLanguage(language, null), 'English');
    }
    expect(playerTrackLanguage('fre', null), playerTrackLanguage('fra', null));
    expect(playerTrackLanguage('pt_br', null), 'Portuguese · BR');
    expect(playerTrackLanguage('zh-Hant-TW', null), 'Chinese · Hant · TW');
    expect(playerTrackLanguage('zh-Hans', null), 'Chinese · Hans');
    expect(
      playerTrackLanguage(null, 'Traditional Chinese SDH'),
      'Chinese · Hant',
    );
    expect(
      playerTrackLanguage('Brazilian Portuguese', null),
      'Portuguese · BR',
    );
  });

  test('uses recognizable title metadata when language is missing', () {
    expect(playerTrackLanguage('und', 'English (SDH)'), 'English');
    expect(playerTrackLanguage(null, 'English (Signs & Songs)'), 'English');
    expect(playerTrackLanguage(null, 'Track 4'), 'Unknown language');
    expect(playerTrackLanguage('CC', 'English'), 'English');
    expect(playerTrackLanguage('ja', 'English CC'), 'Japanese');
  });

  test('classifies explicit types without guessing unknown tracks', () {
    for (final type in ['Standard', 'CC', 'SDH', 'Forced', 'Signs & Songs']) {
      expect(playerTrackBadges('English ($type)', subtitles: true), [type]);
    }
    expect(playerTrackBadges(null, subtitles: true, language: 'English CC'), [
      'CC',
    ]);
    expect(playerTrackBadges('English', subtitles: true), isEmpty);
    expect(playerTrackBadges('unforced', subtitles: true), isEmpty);
  });

  test('audio commentary shares the language group with regular audio', () {
    expect(playerTrackLanguage(null, 'English Commentary'), 'English');
    expect(playerTrackLanguage(null, 'English Commentary 5.1'), 'English');
    expect(playerTrackBadges('Director Commentary 5.1', subtitles: false), [
      'Commentary',
    ]);
    expect(playerTrackBadges('English 5.1', subtitles: false), isEmpty);
  });
}
