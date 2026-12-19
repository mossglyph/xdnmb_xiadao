import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'backup_web.dart' if (dart.library.io) 'backup_io.dart' as platform;

class ExtractedBackupDir {
  final String path;
  final Future<void> Function() _cleanup;

  const ExtractedBackupDir(this.path, this._cleanup);

  Future<void> dispose() => _cleanup();
}

abstract class BackupRestoreBase {
  final ValueNotifier<double> _progressListenable = ValueNotifier(0.0);

  String get title;

  String? get subTitle => null;

  ValueListenable<double> get progressListenable => _progressListenable;

  double get progress => _progressListenable.value.clamp(0.0, 1.0);

  set progress(double progress) =>
      _progressListenable.value = progress.clamp(0.0, 1.0);

  BackupRestoreBase();
}

abstract class BackupData extends BackupRestoreBase {
  static bool isBackup = false;

  static Future<String> backupData(String saveDir, List<BackupData> list,
          ValueSetter<int> setCompleteNum) =>
      platform.runNativeBackupData(saveDir, list, setCompleteNum);

  Future<void> backup(String dir);

  BackupData();
}

abstract class CommonRestoreOperator {
  const CommonRestoreOperator();

  Future<void> beforeRestore(String dir) async {}

  Future<void> afterRestore(String dir) async {}
}

abstract class RestoreData extends BackupRestoreBase {
  static bool isRestored = false;

  static Future<ExtractedBackupDir> unzipBackupFile(String backupFile) =>
      platform.unzipNativeBackupFile(backupFile);

  static Future<List<(RestoreData, Object)>> restoreData(String backupDir,
      List<RestoreData> list, ValueSetter<int> setCompleteNum) async {
    final operatorSet = HashSet.of(list
        .map((data) => data.commonOperator)
        .whereType<CommonRestoreOperator>());
    debugPrint('operator 数量：${operatorSet.length}');

    try {
      for (final operator in operatorSet) {
        await operator.beforeRestore(backupDir);
      }

      final errors = <(RestoreData, Object)>[];
      for (var i = 0; i < list.length; i++) {
        try {
          setCompleteNum(i);

          debugPrint('正在恢复 ${list[i].title}');
          await list[i].restore(backupDir);
        } catch (e) {
          debugPrint('恢复 ${list[i].title} 出现错误：$e');
          errors.add((list[i], e));
        }
      }
      setCompleteNum(list.length);

      return errors;
    } finally {
      isRestored = true;
      for (final operator in operatorSet) {
        await operator.afterRestore(backupDir);
      }
    }
  }

  CommonRestoreOperator? get commonOperator => null;

  Future<bool> canRestore(String dir);

  Future<void> restore(String dir);

  RestoreData();
}
