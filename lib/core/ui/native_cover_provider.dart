import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';

import '../aniyomi/aniyomi_image_provider.dart';
import '../cache/app_image_cache.dart';
import '../mihon/mihon_image_provider.dart';
import 'artwork_resolution.dart';

/// Central cover-image provider dispatcher for the shared card/hero widgets.
///
/// Routes Cloudflare-walled **Aniyomi** (`x-ani-src`) and **Mihon**
/// (`x-mihon-src`) covers through their native, `cf_clearance`-carrying image
/// path ([AniyomiImage] / [MihonImage]); every other source falls back to the
/// normal [CachedNetworkImageProvider]. The markers are internal header keys and
/// are never sent over the network.
ImageProvider nativeCoverProvider(String url, Map<String, String>? headers) {
  final native = nativeSourceId(headers);
  if (native != null) {
    return native.kind == 'ani'
        ? AniyomiImage(native.id, url)
        : MihonImage(native.id, url);
  }
  return AppImageCache.imageProvider(
    url,
    headers: networkHeadersFor(url, imageUrl: url, headers: headers),
  );
}
