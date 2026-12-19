/// Web 端虚拟备份文件占位，避免各服务引入 `dart:io`
class WebHiveBackupFile {
  final String path;

  const WebHiveBackupFile(this.path);

  Future<bool> exists() async => false;

  Future<WebHiveBackupFile> copy(String targetPath) async =>
      WebHiveBackupFile(targetPath);

  Future<void> delete({bool recursive = false}) async {}
}

String _hiveFilename(String name) => '${name.toLowerCase()}.hive';

String hiveBackupName(String name) => '${name.toLowerCase()}_backup';

String hiveBackupFilePath(String name) => _hiveFilename(hiveBackupName(name));

String hiveBackupFilePathInDir(String dir, String name) =>
    '$dir/${_hiveFilename(hiveBackupName(name))}';

WebHiveBackupFile hiveFile(String name) =>
    WebHiveBackupFile(_hiveFilename(name));

WebHiveBackupFile hiveBackupFile(String name) =>
    WebHiveBackupFile(hiveBackupFilePath(name));

WebHiveBackupFile hiveBackupFileInDir(String dir, String name) =>
    WebHiveBackupFile(hiveBackupFilePathInDir(dir, name));

Future<void> deleteHiveBackupFile(String name) async {}

Future<void> deleteHiveBackupLockFile(String name) async {}

Future<WebHiveBackupFile> copyHiveFileToBackupDir(String dir, String name) =>
    hiveFile(name).copy(hiveBackupFilePathInDir(dir, name));

Future<WebHiveBackupFile> copyHiveBackupFile(String dir, String name) =>
    hiveBackupFileInDir(dir, name).copy(hiveBackupFilePath(name));
