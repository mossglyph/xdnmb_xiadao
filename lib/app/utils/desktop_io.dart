import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:mime/mime.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import 'desktop_io_web.dart' if (dart.library.io) 'desktop_io_io.dart'
    as platform;

/// 剪贴板粘贴或拖拽导入的图片数据
class DesktopImportedImage {
  final Uint8List bytes;
  final String? path;
  final String? name;

  const DesktopImportedImage({
    required this.bytes,
    this.path,
    this.name,
  });
}

enum DesktopDragEventType {
  enter,
  over,
  leave,
  drop,
}

/// 桌面端 / Web 端文件拖拽事件
class DesktopDragEvent {
  final DesktopDragEventType type;
  final Offset position;
  final List<String> paths;
  final List<DesktopImportedImage> images;

  const DesktopDragEvent({
    required this.type,
    this.position = Offset.zero,
    this.paths = const [],
    this.images = const [],
  });
}

/// 常见受支持的导入图片后缀（非 PNG/JPG/GIF 会在导入时自动转为 PNG）
const Set<String> supportedDropImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
};

bool isSupportedImagePath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0 || dot == path.length - 1) return false;
  final ext = path.substring(dot + 1).toLowerCase();
  return supportedDropImageExtensions.contains(ext);
}

Uint8List? _transcodeToPngIsolate(Uint8List rawBytes) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodePng(decoded));
}

/// 校验并将任意常见图片字节流归一化为 X 岛可上传格式（PNG / JPEG / GIF）。
/// - PNG / JPEG / GIF 原样透传（保留 GIF 动图与零额外压缩开销）；
/// - BMP（Windows 剪贴板截图 DIB）或 WebP 等自动转码为 PNG。
Future<Uint8List?> normalizeUploadImageBytes(
  Uint8List rawBytes, {
  String filenameHint = 'image',
}) async {
  if (rawBytes.isEmpty) return null;
  final mime = lookupMimeType(filenameHint, headerBytes: rawBytes);
  if (mime != null && ImageType.fromMimeType(mime) != null) {
    return rawBytes;
  }
  try {
    return await compute(_transcodeToPngIsolate, rawBytes);
  } catch (e) {
    debugPrint('图片转码失败：$e');
    return null;
  }
}

/// 桌面端 / Web 端剪贴板图片与文件拖拽统一桥接
abstract class DesktopIO {
  static void ensureInitialized() => platform.ensureDesktopIOInitialized();

  /// 从系统剪贴板读取图片（支持 Windows 截图 DIB/PNG 与资源管理器复制的图片文件）
  static Future<DesktopImportedImage?> readClipboardImage() =>
      platform.readPlatformClipboardImage();

  /// 文件拖拽事件流（Windows 原生 IDropTarget / Web HTML5 Drag & Drop）
  static Stream<DesktopDragEvent> get dragEvents => platform.platformDragEvents;

  /// Web 端 HTML5 paste 事件流（桌面端通过 PasteTextIntent 调用 [readClipboardImage]）
  static Stream<DesktopImportedImage> get webPasteImages =>
      platform.platformWebPasteImages;
}
