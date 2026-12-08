import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/nuvio/nuvio_models.dart';

void main() {
  group('NuvioManifestParser', () {
    test('retains hasSettings without an inline schema', () {
      final parsed = NuvioManifestParser.parse(
        '{"scrapers":[{"id":"sample","filename":"sample.js","hasSettings":true}]}',
        manifestUrl: 'https://repo.test/manifest.json',
      );
      final scraper = parsed.scrapers.single;
      expect(scraper.hasSettings, isTrue);
      expect(scraper.settings, isEmpty);
      expect(NuvioScraper.fromMap(scraper.toMap()), scraper);
    });

    test('parses settings aliases and round-trips placeholders', () {
      const aliases = {
        'input': NuvioSettingType.text,
        'url': NuvioSettingType.text,
        'textarea': NuvioSettingType.text,
        'switch': NuvioSettingType.toggle,
        'checkbox': NuvioSettingType.toggle,
        'secret': NuvioSettingType.password,
        'token': NuvioSettingType.password,
        'header': NuvioSettingType.info,
        'heading': NuvioSettingType.info,
        'section': NuvioSettingType.info,
        'note': NuvioSettingType.info,
        'description': NuvioSettingType.info,
      };
      final fields = NuvioSetting.parse([
        for (final type in aliases.keys)
          {
            'type': type,
            'label': type,
            if (aliases[type] != NuvioSettingType.info) 'key': type,
            if (type == 'input') 'placeholder': 'Example address',
          },
      ]);
      expect(fields.map((field) => field.type), aliases.values);
      expect(fields.first.placeholder, 'Example address');
      expect(
        NuvioSetting.parse(fields.map((field) => field.toMap()).toList()),
        fields,
      );
    });

    test('parses keyless notes, select options, and toggle defaults', () {
      final fields = NuvioSetting.parse([
        {'type': 'info', 'label': 'First note'},
        {'type': 'info', 'label': 'Second note', 'description': 'Details'},
        {
          'key': 'region',
          'type': 'select',
          'options': [{'value': 'gb', 'label': 'United Kingdom'}],
          'defaultValue': 'gb',
        },
        {
          'key': 'quality',
          'type': 'select',
          'options': {'hd': 'HD'},
        },
        {'key': 'enabled', 'type': 'toggle', 'defaultValue': true},
        {'type': 'text', 'label': 'Invalid keyless input'},
      ]);
      expect(fields.map((field) => field.type), [
        NuvioSettingType.info,
        NuvioSettingType.info,
        NuvioSettingType.select,
        NuvioSettingType.select,
        NuvioSettingType.toggle,
      ]);
      expect(fields.first.key, isEmpty);
      expect(fields.first.normalize('ignored'), isNull);
      expect(fields[1].description, 'Details');
      expect(fields[2].options, {'gb': 'United Kingdom'});
      expect(fields[2].defaultValue, 'gb');
      expect(fields[3].options, {'hd': 'HD'});
      expect(fields[4].defaultValue, isTrue);
      expect(NuvioSetting.parse(fields.map((field) => field.toMap()).toList()), fields);
    });

    test('parses object manifest with relative and absolute filename URLs', () {
      const manifestUrl =
          'https://raw.githubusercontent.com/yoruix/nuvio-providers/main/manifest.json';
      const raw = '''
      {
        "name": "Yoruix Repo",
        "version": "1.2.0",
        "author": "yoruix",
        "description": "Sample repo",
        "scrapers": [
          {
            "id": "vidsrc",
            "name": "VidSrc",
            "filename": "providers/vidsrc.js",
            "version": "1.0.3",
            "supportedTypes": ["movie", "series"],
            "enabled": true
          },
          {
            "id": "cdn-abs",
            "name": "CDN Direct",
            "filename": "https://cdn.example.com/scripts/direct.js",
            "version": "2.0.0",
            "supportedTypes": ["tv"],
            "enabled": false
          }
        ]
      }
      ''';

      final parsed = NuvioManifestParser.parse(raw, manifestUrl: manifestUrl);
      expect(parsed.repo.name, 'Yoruix Repo');
      expect(parsed.repo.version, '1.2.0');
      expect(parsed.repo.author, 'yoruix');
      expect(parsed.repo.manifestUrl, manifestUrl);
      expect(parsed.scrapers, hasLength(2));

      final s0 = parsed.scrapers[0];
      expect(s0.manifestId, 'vidsrc');
      expect(s0.uid, '${parsed.repo.id}:vidsrc');
      expect(
        s0.scriptUrl,
        'https://raw.githubusercontent.com/yoruix/nuvio-providers/main/providers/vidsrc.js',
      );
      expect(s0.enabled, isTrue);
      expect(s0.supportsMediaType('movie'), isTrue);
      expect(s0.supportsMediaType('tv'), isTrue);
      expect(s0.supportsMediaType('series'), isTrue);

      final s1 = parsed.scrapers[1];
      expect(s1.scriptUrl, 'https://cdn.example.com/scripts/direct.js');
      expect(s1.enabled, isFalse);
      expect(s1.supportsMediaType('series'), isTrue);
      expect(s1.supportsMediaType('movie'), isFalse);
    });

    test('parses root JSON array manifest and missing optional fields', () {
      const manifestUrl = 'https://example.com/nuvio/manifest.json';
      const raw = '''
      [
        {
          "name": "Minimal",
          "filename": "./min.js"
        }
      ]
      ''';

      final parsed = NuvioManifestParser.parse(raw, manifestUrl: manifestUrl);
      expect(parsed.repo.name, 'example.com');
      expect(parsed.scrapers, hasLength(1));
      final s = parsed.scrapers.single;
      expect(s.name, 'Minimal');
      expect(s.manifestId, 'minimal');
      expect(s.version, '');
      expect(s.supportedTypes, isEmpty);
      expect(s.enabled, isTrue);
      expect(s.supportsMediaType('movie'), isTrue);
      expect(s.supportsMediaType('tv'), isTrue);
      expect(s.scriptUrl, 'https://example.com/nuvio/min.js');
    });

    test('deduplicates duplicate scraper IDs inside one manifest', () {
      const raw = '''
      {
        "name": "Dupes",
        "scrapers": [
          {"id": "dup", "name": "First", "filename": "a.js"},
          {"id": "dup", "name": "Second", "filename": "b.js"}
        ]
      }
      ''';

      final parsed = NuvioManifestParser.parse(
        raw,
        manifestUrl: 'https://repo.example.com/manifest.json',
      );
      expect(parsed.scrapers, hasLength(1));
      expect(parsed.scrapers.single.name, 'First');
    });

    test(
      'assigns collision-safe uid across two repos with same scraper ID',
      () {
        const raw = '[{"id":"shared","name":"Shared","filename":"s.js"}]';
        final a = NuvioManifestParser.parse(
          raw,
          manifestUrl: 'https://one.example.com/manifest.json',
        );
        final b = NuvioManifestParser.parse(
          raw,
          manifestUrl: 'https://two.example.com/manifest.json',
        );
        expect(a.scrapers.single.manifestId, b.scrapers.single.manifestId);
        expect(a.repo.id, isNot(equals(b.repo.id)));
        expect(a.scrapers.single.uid, isNot(equals(b.scrapers.single.uid)));
      },
    );

    test(
      'throws NuvioManifestException on malformed JSON or empty scrapers',
      () {
        expect(
          () => NuvioManifestParser.parse(
            '{bad json',
            manifestUrl: 'https://example.com/manifest.json',
          ),
          throwsA(isA<NuvioManifestException>()),
        );
        expect(
          () => NuvioManifestParser.parse(
            '{"name":"Empty","scrapers":[]}',
            manifestUrl: 'https://example.com/manifest.json',
          ),
          throwsA(isA<NuvioManifestException>()),
        );
        expect(
          () => NuvioManifestParser.parse(
            '[]',
            manifestUrl: 'ftp://invalid.example.com/manifest.json',
          ),
          throwsA(isA<NuvioManifestException>()),
        );
      },
    );
  });
}
