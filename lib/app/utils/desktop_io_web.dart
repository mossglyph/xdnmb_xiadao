import 'dart:async';
import 'dart:js_interop';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'desktop_io.dart';

final StreamController<DesktopDragEvent> _dragController =
    StreamController<DesktopDragEvent>.broadcast();

final StreamController<DesktopImportedImage> _webPasteController =
    StreamController<DesktopImportedImage>.broadcast();

bool _initialized = false;
int _dragDepth = 0;

Future<Uint8List?> _readBlobBytes(web.Blob blob) async {
  try {
    final jsBuf = await blob.arrayBuffer().toDart;
    return jsBuf.toDart.asUint8List();
  } catch (e) {
    debugPrint('读取 Web Blob 失败：$e');
    return null;
  }
}

void ensureDesktopIOInitialized() {
  if (_initialized) return;
  _initialized = true;

  web.window.addEventListener(
    'paste',
    (web.Event rawEvent) {
      final event = rawEvent as web.ClipboardEvent;
      final items = event.clipboardData?.items;
      if (items == null) return;

      for (int i = 0; i < items.length; i++) {
        final item = items[i];
        if (item.type.startsWith('image/')) {
          final file = item.getAsFile();
          if (file != null) {
            event.preventDefault();
            unawaited(() async {
              final raw = await _readBlobBytes(file);
              if (raw == null) return;
              final name = file.name.isNotEmpty ? file.name : 'clipboard.png';
              final normalized = await normalizeUploadImageBytes(
                raw,
                filenameHint: name,
              );
              if (normalized != null) {
                _webPasteController.add(DesktopImportedImage(
                  bytes: normalized,
                  name: name,
                ));
              }
            }());
            return;
          }
        }
      }
    }.toJS,
  );

  web.window.addEventListener(
    'dragenter',
    (web.Event rawEvent) {
      final event = rawEvent as web.DragEvent;
      event.preventDefault();
      _dragDepth++;
      if (_dragDepth == 1) {
        _dragController.add(DesktopDragEvent(
          type: DesktopDragEventType.enter,
          position: Offset(
            event.clientX.toDouble(),
            event.clientY.toDouble(),
          ),
        ));
      }
    }.toJS,
  );

  web.window.addEventListener(
    'dragover',
    (web.Event rawEvent) {
      final event = rawEvent as web.DragEvent;
      event.preventDefault();
      _dragController.add(DesktopDragEvent(
        type: DesktopDragEventType.over,
        position: Offset(
          event.clientX.toDouble(),
          event.clientY.toDouble(),
        ),
      ));
    }.toJS,
  );

  web.window.addEventListener(
    'dragleave',
    (web.Event rawEvent) {
      final event = rawEvent as web.DragEvent;
      event.preventDefault();
      _dragDepth = (_dragDepth - 1).clamp(0, 999);
      if (_dragDepth == 0) {
        _dragController.add(const DesktopDragEvent(
          type: DesktopDragEventType.leave,
        ));
      }
    }.toJS,
  );

  web.window.addEventListener(
    'drop',
    (web.Event rawEvent) {
      final event = rawEvent as web.DragEvent;
      event.preventDefault();
      _dragDepth = 0;
      final pos = Offset(
        event.clientX.toDouble(),
        event.clientY.toDouble(),
      );
      final files = event.dataTransfer?.files;
      if (files == null || files.length == 0) {
        _dragController.add(const DesktopDragEvent(
          type: DesktopDragEventType.leave,
        ));
        return;
      }

      final List<web.File> captured = [];
      for (int i = 0; i < files.length; i++) {
        final f = files.item(i);
        if (f != null) captured.add(f);
      }

      unawaited(() async {
        final List<DesktopImportedImage> images = [];
        for (final file in captured) {
          if (file.type.startsWith('image/') ||
              isSupportedImagePath(file.name)) {
            final raw = await _readBlobBytes(file);
            if (raw != null) {
              final normalized = await normalizeUploadImageBytes(
                raw,
                filenameHint: file.name,
              );
              if (normalized != null) {
                images.add(DesktopImportedImage(
                  bytes: normalized,
                  name: file.name,
                ));
              }
            }
          }
        }
        _dragController.add(DesktopDragEvent(
          type: DesktopDragEventType.drop,
          position: pos,
          images: images,
        ));
      }());
    }.toJS,
  );
}

Future<DesktopImportedImage?> readPlatformClipboardImage() async => null;

Stream<DesktopDragEvent> get platformDragEvents {
  ensureDesktopIOInitialized();
  return _dragController.stream;
}

Stream<DesktopImportedImage> get platformWebPasteImages {
  ensureDesktopIOInitialized();
  return _webPasteController.stream;
}
