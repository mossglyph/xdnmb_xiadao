import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';

import 'backup.dart';
import 'directory_io.dart';
import 'file_io.dart';
import 'time.dart';

Future<String> runNativeBackupData(
  String saveDir,
  List<BackupData> list,
  ValueSetter<int> setCompleteNum,
) async {
  final directory = await getBackupTempDirectory();
  final filename = join(saveDir, 'xdnmb_backup_${filenameFromTime()}.zip');

  try {
    for (var i = 0; i < list.length; i++) {
      setCompleteNum(i);
      debugPrint('正在备份 ${list[i].title}');
      await list[i].backup(directory.path);
    }

    final encoder = ZipFileEncoder();
    await encoder.zipDirectory(directory,
        filename: filename, followLinks: false);
  } finally {
    BackupData.isBackup = true;
    await directory.delete(recursive: true);
  }

  setCompleteNum(list.length);
  return filename;
}

Future<ExtractedBackupDir> unzipNativeBackupFile(String backupFile) async {
  final directory = await getBackupTempDirectory();
  await extractFileToDisk(backupFile, directory.path);
  return ExtractedBackupDir(directory.path, () => directory.deleteIfExist());
}
