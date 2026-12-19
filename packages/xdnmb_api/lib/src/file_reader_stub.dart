import 'dart:typed_data';

Future<(String filename, Uint8List bytes)> readImageFileBytes(String path) {
  throw UnsupportedError('File path reading is not supported on Web');
}
