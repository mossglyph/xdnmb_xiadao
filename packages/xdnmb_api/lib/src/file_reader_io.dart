import 'dart:io';
import 'dart:typed_data';

Future<(String filename, Uint8List bytes)> readImageFileBytes(
    String path) async {
  final file = File(path);
  final filename = file.uri.pathSegments.last;
  final data = await file.readAsBytes();
  return (filename, data);
}
