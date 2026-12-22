import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
// ignore: implementation_imports
import 'package:flutter_cache_manager/src/cache_store.dart';
import 'package:get/get.dart';
import 'package:path/path.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/services/image.dart';
import '../data/services/settings.dart';
import 'extensions.dart';
import 'http_client.dart';
import 'toast.dart';

class _XdnmbCacheStore extends CacheStore {
  _XdnmbCacheStore(super.config);

  @override
  Future<void> putFile(CacheObject cacheObject) {
    assert(cacheObject.url != cacheObject.key);

    // 不保存图片 URL
    final newCacheObject = cacheObject.copyWith(url: cacheObject.key);

    return super.putFile(newCacheObject);
  }
}

class XdnmbImageCacheManager extends CacheManager with ImageCacheManager {
  static const String _key = 'xdnmbImageCache';

  static final Config _config = Config(
    _key,
    maxNrOfCacheObjects: SettingsService.to.cacheImageCount,
    fileService: HttpFileService(httpClient: XdnmbHttpClient()),
  );

  static final XdnmbImageCacheManager _manager =
      XdnmbImageCacheManager._internal();

  factory XdnmbImageCacheManager() => _manager;

  XdnmbImageCacheManager._internal()
      // ignore: invalid_use_of_visible_for_testing_member
      : super.custom(_config, cacheStore: _XdnmbCacheStore(_config));
}

BaseCacheManager? get xdnmbImageCacheManagerOrNull => XdnmbImageCacheManager();

const MethodChannel _mediaScannerChannel = MethodChannel('media_scanner');

Future<void> _refreshAndroidGallery(String path) async {
  try {
    await _mediaScannerChannel.invokeMethod('refreshGallery', {'path': path});
  } catch (e) {
    debugPrint('刷新相册媒体库失败：$e');
  }
}

Future<void> clearXdnmbImageCache() => XdnmbImageCacheManager().emptyCache();

Future<Uint8List?> loadPlatformImage(PostBase post) async {
  final manager = XdnmbImageCacheManager();
  try {
    final info = await manager.getFileFromCache(post.imageKey!);
    if (info != null) {
      debugPrint('缓存图片路径：${info.file.path}');
      return await info.file.readAsBytes();
    } else {
      showToast('读取缓存图片数据失败');
    }
  } catch (e) {
    showToast('读取缓存图片数据失败：$e');
  }

  return null;
}

Future<void> savePlatformPostImage(PostBase post) async {
  final image = ImageService.to;
  final savePath = ImageService.savePath;
  final manager = XdnmbImageCacheManager();

  try {
    final fileName = post.imageHashFileName()!;
    final info = await manager.getFileFromCache(post.imageKey!);
    if (info != null) {
      debugPrint('缓存图片路径：${info.file.path}');
      if (GetPlatform.isIOS) {
        if (image.hasPhotoLibraryPermission) {
          final result = await SaverGallery.saveFile(
              filePath: info.file.path,
              fileName: fileName,
              skipIfExists: true);
          if (result.isSuccess) {
            showToast('图片保存到相册成功');
          } else {
            showToast('图片保存到相册失败：${result.errorMessage}');
          }
        } else {
          showToast('没有图库权限无法保存图片');
        }
      } else if (image.hasStoragePermission && savePath != null) {
        final path = join(savePath, fileName);
        final file = io.File(path);
        if (await file.exists() &&
            await file.length() == await info.file.length()) {
          showToast('该图片已经保存在 $savePath');
          return;
        }

        await info.file.copy(path);
        if (GetPlatform.isAndroid) {
          await _refreshAndroidGallery(path);
        }

        showToast('图片保存在 $savePath');
      } else {
        showToast('没有存储权限无法保存图片');
      }
    } else {
      showToast('读取缓存图片数据失败');
    }
  } catch (e) {
    showToast('保存图片失败：$e');
  }
}

Future<bool> savePlatformImageData(
    Uint8List imageData, String filename) async {
  final image = ImageService.to;
  final savePath = ImageService.savePath;

  try {
    if (GetPlatform.isIOS) {
      if (image.hasPhotoLibraryPermission) {
        if (savePath != null) {
          final path = join(savePath, filename);
          final file = io.File(path);
          await file.writeAsBytes(imageData);

          try {
            final result = await SaverGallery.saveFile(
                filePath: file.path, fileName: filename, skipIfExists: true);
            if (result.isSuccess) {
              showToast('图片保存到相册成功');
              return true;
            } else {
              showToast('图片保存到相册失败：${result.errorMessage}');
              return false;
            }
          } catch (e) {
            showToast('保存图片失败：$e');
            return false;
          } finally {
            await file.delete();
          }
        } else {
          final result = await SaverGallery.saveImage(imageData,
              quality: 100, fileName: filename, skipIfExists: true);
          if (result.isSuccess) {
            showToast('图片保存到相册成功');
            return true;
          } else {
            showToast('图片保存到相册失败：${result.errorMessage}');
            return false;
          }
        }
      } else {
        showToast('没有图库权限无法保存图片');
        return false;
      }
    } else if (image.hasStoragePermission && savePath != null) {
      final path = join(savePath, filename);
      final file = io.File(path);
      await file.writeAsBytes(imageData);
      if (GetPlatform.isAndroid) {
        await _refreshAndroidGallery(path);
      }

      showToast('图片保存在 $savePath');
      return true;
    } else {
      showToast('没有存储权限无法保存图片');
      return false;
    }
  } catch (e) {
    showToast('保存图片失败：$e');
    return false;
  }
}
