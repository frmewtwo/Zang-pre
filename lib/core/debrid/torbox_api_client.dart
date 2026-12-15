import 'package:dio/dio.dart';

enum TorboxFailure implements Exception { notCached, authError, networkError }

enum TorboxDeviceState { authorized, pending, expired }

typedef TorboxAccount = ({String? email, int? plan});
typedef TorboxDeviceToken = ({TorboxDeviceState state, String? apiKey});
typedef TorboxDeviceAuth = ({
  String deviceCode,
  String userCode,
  String verificationUrl,
  Duration interval,
  Duration lifetime,
});

class TorboxFile {
  const TorboxFile(this.id, this.name, this.size, {this.shortName});

  final int id;
  final String name;
  final int size;
  final String? shortName;
}

String? normalizeTorboxHash(String? hash) {
  final normalized = hash?.trim().toLowerCase();
  if (normalized == null) return null;
  if (RegExp(r'^[a-f0-9]{40}$').hasMatch(normalized)) return normalized;
  // Stremio also accepts base32 BTIH values.
  if (!RegExp(r'^[a-z2-7]{32}$').hasMatch(normalized)) return null;
  const alphabet = 'abcdefghijklmnopqrstuvwxyz234567';
  var bits = 0;
  var buffer = 0;
  final hex = StringBuffer();
  for (final digit in normalized.split('')) {
    buffer = (buffer << 5) | alphabet.indexOf(digit);
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      hex.write((buffer >> bits).toRadixString(16).padLeft(2, '0'));
      buffer &= (1 << bits) - 1;
    }
  }
  return hex.toString();
}

class TorboxApiClient {
  TorboxApiClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              sendTimeout: const Duration(seconds: 8),
            ),
          );

  final Dio _dio;
  static const _base = 'https://api.torbox.app/v1/api';
  static const deviceUrl = 'https://torbox.app/oauth/device';

  Future<Response<dynamic>> _request(
    String path, {
    String? apiKey,
    String method = 'GET',
    Map<String, dynamic>? query,
    Object? body,
  }) async {
    try {
      return await _dio.request<dynamic>(
        '$_base/$path',
        data: body,
        queryParameters: query,
        options: Options(
          method: method,
          headers: {if (apiKey != null) 'Authorization': 'Bearer $apiKey'},
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
    } on DioException {
      throw TorboxFailure.networkError;
    }
  }

  Map<dynamic, dynamic> _envelope(Response<dynamic> response) {
    final data = response.data;
    return data is Map ? data : const {};
  }

  Object? _data(Response<dynamic> response) {
    final envelope = _envelope(response);
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw TorboxFailure.authError;
    }
    if (envelope['error'] == 'DOWNLOAD_NOT_CACHED') {
      throw TorboxFailure.notCached;
    }
    if (response.statusCode != 200 || envelope['success'] != true) {
      throw TorboxFailure.networkError;
    }
    return envelope['data'];
  }

  Future<TorboxAccount?> validateApiKey(String apiKey) async {
    final response = await _request('user/me', apiKey: apiKey);
    if (response.statusCode == 401) return null;
    final data = _data(response);
    if (data is! Map) throw TorboxFailure.networkError;
    return (email: _string(data['email']), plan: _int(data['plan']));
  }

  Future<TorboxDeviceAuth> startDeviceAuth({String app = 'Zangetsu'}) async {
    final data = _data(
      await _request('user/auth/device/start', query: {'app': app}),
    );
    if (data is! Map) throw TorboxFailure.networkError;
    final deviceCode = _string(data['device_code']);
    final userCode = _string(data['code'] ?? data['user_code']);
    if (deviceCode == null || userCode == null)
      throw TorboxFailure.networkError;
    final verification = Uri.tryParse(_string(data['verification_url']) ?? '');
    final expiresAt = DateTime.tryParse(_string(data['expires_at']) ?? '');
    return (
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUrl:
          verification?.scheme == 'https' && verification?.host == 'torbox.app'
          ? verification.toString()
          : deviceUrl,
      interval: Duration(seconds: (_int(data['interval']) ?? 5).clamp(2, 60)),
      lifetime:
          expiresAt?.difference(DateTime.now()) ??
          Duration(seconds: _int(data['expires_in']) ?? 600),
    );
  }

  Future<TorboxDeviceToken> pollDeviceAuth(String deviceCode) async {
    final response = await _request(
      'user/auth/device/token',
      method: 'POST',
      body: {'device_code': deviceCode},
    );
    final envelope = _envelope(response);
    final data = envelope['data'];
    final key = data is Map
        ? _string(data['access_token'] ?? data['api_key'])
        : null;
    if (response.statusCode == 200 &&
        envelope['success'] == true &&
        key != null) {
      return (state: TorboxDeviceState.authorized, apiKey: key);
    }
    final error = '${envelope['error']} ${envelope['detail']}'.toLowerCase();
    if (error.contains('expired') || response.statusCode == 410) {
      return (state: TorboxDeviceState.expired, apiKey: null);
    }
    if (error.contains('pending') ||
        error.contains('not authorized') ||
        error.contains('not been used') ||
        error.contains('not used yet') ||
        error.contains('scan the code') ||
        response.statusCode == 404 ||
        response.statusCode == 409 ||
        response.statusCode == 425 ||
        response.statusCode == 202 ||
        response.statusCode == 429 ||
        response.statusCode == 403) {
      return (state: TorboxDeviceState.pending, apiKey: null);
    }
    throw TorboxFailure.networkError;
  }

  Future<Set<String>> checkCached(String apiKey, List<String> hashes) async {
    final normalized = hashes
        .map(normalizeTorboxHash)
        .whereType<String>()
        .toSet()
        .toList();
    final cached = <String>{};
    for (var offset = 0; offset < normalized.length; offset += 80) {
      final chunk = normalized.skip(offset).take(80).toList();
      final data = _data(
        await _request(
          'torrents/checkcached',
          apiKey: apiKey,
          method: 'POST',
          query: {'format': 'object'},
          body: {'hashes': chunk},
        ),
      );
      if (data is! Map && data is! List) throw TorboxFailure.networkError;
      if (data is Map) {
        for (final entry in data.entries) {
          if (entry.value is! Map && entry.value != true) continue;
          final matched = normalizeTorboxHash(_string(entry.key));
          if (matched != null) cached.add(matched);
          _collectItemHashes(entry.value, cached);
        }
      } else if (data is List) {
        for (final item in data) {
          _collectItemHashes(item, cached);
        }
      }
    }
    return cached.intersection(normalized.toSet());
  }

  void _collectItemHashes(Object? item, Set<String> cached) {
    if (item is! Map) return;
    for (final entry in item.entries) {
      final field = entry.key
          .toString()
          .replaceAll(RegExp(r'[_-]'), '')
          .toLowerCase();
      if (!const {
        'hash',
        'alternativehash',
        'alternativehashes',
        'althash',
        'althashes',
      }.contains(field)) {
        continue;
      }
      final values = entry.value is List ? entry.value as List : [entry.value];
      cached.addAll(
        values
            .map((value) => normalizeTorboxHash(_string(value)))
            .whereType<String>(),
      );
    }
  }

  Future<int> createTorrent(
    String apiKey,
    String magnet, {
    bool addOnlyIfCached = true,
  }) async {
    final data = _data(
      await _request(
        'torrents/createtorrent',
        apiKey: apiKey,
        method: 'POST',
        body: FormData.fromMap({
          'magnet': magnet,
          'add_only_if_cached': addOnlyIfCached.toString(),
        }),
      ),
    );
    final id = data is Map ? _int(data['torrent_id']) : null;
    if (id == null) throw TorboxFailure.networkError;
    return id;
  }

  Future<List<TorboxFile>> getTorrent(String apiKey, int torrentId) async {
    final data = _data(
      await _request(
        'torrents/mylist',
        apiKey: apiKey,
        query: {'id': torrentId, 'bypass_cache': true},
      ),
    );
    final files = data is Map ? data['files'] : null;
    if (files is! List) throw TorboxFailure.networkError;
    return [
      for (final file in files)
        if (file is Map)
          TorboxFile(
            _int(file['id']) ?? -1,
            _string(file['name']) ?? '',
            _int(file['size']) ?? 0,
            shortName: _string(file['short_name']),
          )
        else
          const TorboxFile(-1, '', 0),
    ];
  }

  Future<String> requestDownloadLink(
    String apiKey, {
    required int torrentId,
    required int fileId,
  }) async {
    final data = _data(
      await _request(
        'torrents/requestdl',
        apiKey: apiKey,
        query: {
          'token': apiKey,
          'torrent_id': torrentId,
          'file_id': fileId,
          'zip_link': false,
        },
      ),
    );
    final url = _string(data);
    if (url == null) throw TorboxFailure.networkError;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        url.contains(apiKey) ||
        uri.queryParametersAll.values.any(
          (values) => values.contains(apiKey),
        )) {
      throw TorboxFailure.networkError;
    }
    return url;
  }
}

String? _string(Object? value) =>
    value is String && value.isNotEmpty ? value : null;
int? _int(Object? value) => value is int ? value : int.tryParse('$value');
