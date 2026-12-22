import 'package:hive_ce_flutter/hive_flutter.dart';

import '../data/models/hive.dart';
import 'backup.dart';

late Box<Map> webBrowseHistoryBox;
late Box<Map> webPostHistoryBox;
late Box<Map> webReplyHistoryBox;
late Box<Map> webReferencesBox;
late Box<Map> webTaggedPostsBox;

Future<void> initIsar([int? extraSizeMiB]) async {
  webBrowseHistoryBox = await Hive.openBox<Map>(HiveBoxName.webBrowseHistory);
  webPostHistoryBox = await Hive.openBox<Map>(HiveBoxName.webPostHistory);
  webReplyHistoryBox = await Hive.openBox<Map>(HiveBoxName.webReplyHistory);
  webReferencesBox = await Hive.openBox<Map>(HiveBoxName.webReferences);
  webTaggedPostsBox = await Hive.openBox<Map>(HiveBoxName.webTaggedPosts);
}

class IsarBackupData extends BackupData {
  @override
  String get title => '历史记录、标签及其他数据';

  IsarBackupData();

  @override
  Future<void> backup(String dir) async {
    progress = 1.0;
  }
}

class IsarRestoreOperator implements CommonRestoreOperator {
  static Future<void> openIsar() async {}

  static Future<bool> backupIsarExist(String dir) async => false;

  static Future<void> openBackupIsar() async {}

  const IsarRestoreOperator();

  @override
  Future<void> beforeRestore(String dir) async {}

  @override
  Future<void> afterRestore(String dir) async {}
}
