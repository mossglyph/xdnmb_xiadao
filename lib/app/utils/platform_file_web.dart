import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List> readLocalFileBytes(String path) {
  throw UnsupportedError('Web 端不支持直接通过本地磁盘路径读取文件');
}

Future<bool> triggerBrowserDownload(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) async {
  final jsData = bytes.toJS;
  final blob = web.Blob(
    [jsData].toJS,
    web.BlobPropertyBag(type: mimeType),
  );
  final objectUrl = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = objectUrl
    ..download = filename
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  Future.delayed(
    const Duration(seconds: 10),
    () => web.URL.revokeObjectURL(objectUrl),
  );
  return true;
}
