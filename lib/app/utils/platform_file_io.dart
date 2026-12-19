import 'dart:io';
import 'dart:typed_data';

Future<Uint8List> readLocalFileBytes(String path) => File(path).readAsBytes();

Future<bool> triggerBrowserDownload(
  Uint8List bytes,
  String filename, {
  String mimeType = 'application/octet-stream',
}) async =>
    false;
