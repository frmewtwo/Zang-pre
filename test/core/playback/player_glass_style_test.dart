import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watch_app/core/playback/playback_prefs.dart';

void main() {
  test('defaults to Off with a closed box and on a fresh install', () async {
    expect(PlaybackPrefs().playerGlassStyle, PlayerGlassStyle.off);
    final directory = await Directory.systemTemp.createTemp('glass_prefs');
    addTearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });
    Hive.init(directory.path);
    await PlaybackPrefs.init();
    expect(PlaybackPrefs().playerGlassStyle, PlayerGlassStyle.off);
  });

  for (final style in PlayerGlassStyle.values) {
    test('${style.name} survives reopening the Hive box', () async {
      final directory = await Directory.systemTemp.createTemp('glass_prefs');
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      Hive.init(directory.path);
      await PlaybackPrefs.init();
      await PlaybackPrefs().setPlayerGlassStyle(style);

      await Hive.close();
      await PlaybackPrefs.init();
      expect(PlaybackPrefs().playerGlassStyle, style);
    });
  }

  const sixGiB = 6 * 1024 * 1024 * 1024;

  for (final style in [PlayerGlassStyle.auto, PlayerGlassStyle.liveBlur]) {
    test('${style.name} requires API 31, 6 GiB RAM and a non-TV device', () {
      PlayerGlassStyle resolve({
        int api = 31,
        int ram = sixGiB,
        bool lowRam = false,
        bool tv = false,
      }) => style.resolve(
        isTv: tv,
        isLowRam: lowRam,
        androidApi: api,
        totalRamBytes: ram,
      );

      expect(resolve(), PlayerGlassStyle.liveBlur);
      expect(resolve(api: 30), PlayerGlassStyle.lite);
      expect(resolve(ram: sixGiB - 1), PlayerGlassStyle.lite);
      expect(resolve(lowRam: true), PlayerGlassStyle.lite);
      expect(resolve(tv: true), PlayerGlassStyle.lite);
    });
  }

  test('Off and Lite stay fixed on capable platforms', () {
    for (final style in [PlayerGlassStyle.off, PlayerGlassStyle.lite]) {
      expect(style.resolve(isTv: false, supportsDesktopOrIosBlur: true), style);
    }
    expect(
      PlayerGlassStyle.auto.resolve(isTv: true, supportsDesktopOrIosBlur: true),
      PlayerGlassStyle.lite,
    );
  });
}
