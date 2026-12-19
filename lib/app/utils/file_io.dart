import 'dart:io';

extension FileExtension on FileSystemEntity {
  Future<void> deleteIfExist() async {
    if (await exists()) {
      await delete(recursive: true);
    }
  }
}
