import 'package:flutter/foundation.dart';

import 'backup.dart';

Future<String> runNativeBackupData(
  String saveDir,
  List<BackupData> list,
  ValueSetter<int> setCompleteNum,
) {
  throw UnsupportedError('Web 端请使用 JSON 备份导出');
}

Future<ExtractedBackupDir> unzipNativeBackupFile(String backupFile) {
  throw UnsupportedError('Web 端请使用 JSON 备份导入');
}
