import 'package:zangetsu_source_bridge/stremio.dart';

import '../debrid/torbox_instant_service.dart';
import 'stremio_link_session.dart';

TorboxStream? stremioTorboxStream(StremioLinkChoice choice) {
  final stream = choice.stream;
  final hash = stream.infoHash;
  if (stream.kind != StremioStreamKind.torrent || hash == null) return null;
  final videoId = choice.ref.videoId;
  final suffix = videoId != null && videoId.startsWith('${choice.ref.itemId}:')
      ? videoId.substring(choice.ref.itemId.length + 1).split(':')
      : const <String>[];
  return (
    hash: hash,
    fileIndex: stream.fileIndex,
    filenameHint: stream.fileName,
    season: suffix.length == 2 ? int.tryParse(suffix.first) : null,
    episode: suffix.isNotEmpty ? int.tryParse(suffix.last) : null,
  );
}
