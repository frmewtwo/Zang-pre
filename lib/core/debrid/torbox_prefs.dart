import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';

class TorboxPrefs {
  TorboxPrefs(this._box, [this._storage = const FlutterSecureStorage()]);

  static const boxName = 'torbox_prefs';
  static const _keyName = 'torbox_instant_api_key';

  final Box<dynamic> _box;
  final FlutterSecureStorage _storage;
  String? _apiKey;

  String? get apiKey => _apiKey;
  bool get enabled => _box.get('enabled') == true;
  bool get excludeUncachedP2p => _box.get('excludeUncachedP2p') == true;
  int get prepareLinksLimit {
    final value = _box.get('prepareLinksLimit', defaultValue: 1);
    return value is int ? value.clamp(0, 3) : 1;
  }

  Future<void> load() async {
    try {
      _apiKey = await _storage.read(key: _keyName);
    } on Exception {
      // Keep the persisted P2P guard active if secure storage is unavailable.
      _apiKey = null;
    }
  }

  Future<void> connect(String key) async {
    await _storage.write(key: _keyName, value: key);
    _apiKey = key;
    await setEnabled(true);
  }

  Future<void> disconnect() async {
    await _storage.delete(key: _keyName);
    _apiKey = null;
    await setEnabled(false);
  }

  Future<void> setEnabled(bool value) => _box.put('enabled', value);
  Future<void> setExcludeUncachedP2p(bool value) =>
      _box.put('excludeUncachedP2p', value);
  Future<void> setPrepareLinksLimit(int value) =>
      _box.put('prepareLinksLimit', value.clamp(0, 3));
}
