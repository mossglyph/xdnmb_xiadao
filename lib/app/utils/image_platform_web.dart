import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:mime/mime.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import 'extensions.dart';
import 'http_client.dart';
import 'platform_file.dart';
import 'toast.dart';

BaseCacheManager? get xdnmbImageCacheManagerOrNull => null;

Future<void> clearXdnmbImageCache() async {
  PaintingBinding.instance.imageCache.clear();
  PaintingBinding.instance.imageCache.clearLiveImages();
}

Future<Uint8List?> loadPlatformImage(PostBase post) async {
  final url = post.imageUrl;
  if (url == null) return null;
  try {
    final response = await XdnmbHttpClient().get(Uri.parse(url));
    if (response.statusCode == 200) {
      return response.bodyBytes;
    }
    showToast('下载图片数据失败：HTTP ${response.statusCode}');
  } catch (e) {
    showToast('读取图片数据失败：$e');
  }
  return null;
}

Future<void> savePlatformPostImage(PostBase post) async {
  final bytes = await loadPlatformImage(post);
  if (bytes == null) return;
  final fileName = post.imageHashFileName() ?? 'xdnmb_${post.id}';
  await savePlatformImageData(bytes, fileName);
}

Future<bool> savePlatformImageData(
    Uint8List imageData, String filename) async {
  try {
    final mime =
        lookupMimeType(filename, headerBytes: imageData) ?? 'image/jpeg';
    final ok = await triggerBrowserDownload(
      imageData,
      filename,
      mimeType: mime,
    );
    if (ok) {
      showToast('已开始下载图片：$filename');
    }
    return ok;
  } catch (e) {
    showToast('保存图片失败：$e');
    return false;
  }
}
