/// 文件夹名字
const String directoryName = 'xdnmb';

/// Web 端使用 IndexedDB，不需要本地目录路径
String databaseDirectory = '';

Future<void> getDatabasePath() async {
  databaseDirectory = '';
}

const String pictureDirectoryName = 'pictures';

/// Web 端通过浏览器下载保存图片，无需默认本地目录
Future<void> getDefaultSaveImagePath() async {}

const String backupDirectoryPrefix = 'xdnmbBackup';
