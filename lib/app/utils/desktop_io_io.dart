import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'desktop_io.dart';

const MethodChannel _channel = MethodChannel('xiadaoex/desktop_io');

final StreamController<DesktopDragEvent> _dragController =
    StreamController<DesktopDragEvent>.broadcast();

final StreamController<DesktopImportedImage> _webPasteController =
    StreamController<DesktopImportedImage>.broadcast();

bool _initialized = false;

void ensureDesktopIOInitialized() {
  if (_initialized) return;
  _initialized = true;

  if (!Platform.isWindows) return;

  _channel.setMethodCallHandler((call) async {
    final args = call.arguments;
    if (args is! Map) return null;

    final double x = (args['x'] as num?)?.toDouble() ?? 0.0;
    final double y = (args['y'] as num?)?.toDouble() ?? 0.0;
    final pos = Offset(x, y);

    switch (call.method) {
      case 'onDragEnter':
        _dragController.add(DesktopDragEvent(
          type: DesktopDragEventType.enter,
          position: pos,
        ));
        break;
      case 'onDragOver':
        _dragController.add(DesktopDragEvent(
          type: DesktopDragEventType.over,
          position: pos,
        ));
        break;
      case 'onDragLeave':
        _dragController.add(const DesktopDragEvent(
          type: DesktopDragEventType.leave,
        ));
        break;
      case 'onDrop':
        final rawPaths = args['paths'];
        final List<String> paths = rawPaths is List
            ? rawPaths.whereType<String>().toList(growable: false)
            : const [];
        _dragController.add(DesktopDragEvent(
          type: DesktopDragEventType.drop,
          position: pos,
          paths: paths,
        ));
        break;
    }
    return null;
  });
}

Future<DesktopImportedImage?> readPlatformClipboardImage() async {
  ensureDesktopIOInitialized();
  if (!Platform.isWindows) return null;

  try {
    final dynamic result = await _channel.invokeMethod('readClipboardImage');
    if (result is! Map) return null;

    final String? path = result['path'] as String?;
    if (path != null && path.isNotEmpty) {
      if (!isSupportedImagePath(path)) return null;
      final file = File(path);
      if (!await file.exists()) return null;
      final raw = await file.readAsBytes();
      final normalized =
          await normalizeUploadImageBytes(raw, filenameHint: p.basename(path));
      if (normalized == null) return null;
      return DesktopImportedImage(
        bytes: normalized,
        path: path,
        name: p.basename(path),
      );
    }

    final dynamic bytesObj = result['bytes'];
    if (bytesObj is Uint8List && bytesObj.isNotEmpty) {
      final normalized = await normalizeUploadImageBytes(
        bytesObj,
        filenameHint: (result['name'] as String?) ?? 'clipboard.png',
      );
      if (normalized == null) return null;
      return DesktopImportedImage(
        bytes: normalized,
        name: (result['name'] as String?) ?? 'clipboard.png',
      );
    }
  } on MissingPluginException {
    return null;
  } catch (e) {
    debugPrint('读取剪贴板图片失败：$e');
  }
  return null;
}

Stream<DesktopDragEvent> get platformDragEvents {
  ensureDesktopIOInitialized();
  return _dragController.stream;
}

Stream<DesktopImportedImage> get platformWebPasteImages =>
    _webPasteController.stream;
