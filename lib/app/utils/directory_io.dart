import 'dart:io';

import 'package:get/get.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:xdg_directories/xdg_directories.dart';

import '../data/services/image.dart';

/// 文件夹名字
const String directoryName = 'xdnmb';

/// 数据库文件夹路径
late final String databaseDirectory;

/// 获取数据库文件夹路径，保存在 [databaseDirectory]
Future<void> getDatabasePath() async {
  if (GetPlatform.isAndroid || GetPlatform.isIOS || GetPlatform.isMacOS) {
    final directory = await getApplicationSupportDirectory();
    databaseDirectory = directory.path;
  } else if (GetPlatform.isLinux) {
    databaseDirectory = join(dataHome.path, directoryName);
  } else if (GetPlatform.isWindows) {
    final directory = await getApplicationSupportDirectory();
    databaseDirectory = join(directory.path, directoryName);
  } else {
    throw 'Unsupported platform: ${Platform.operatingSystem}';
  }

  final directory = Directory(databaseDirectory);
  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }
}

/// 图片文件夹名字
const String pictureDirectoryName = 'pictures';

/// 获取默认图片保存文件夹
Future<void> getDefaultSaveImagePath() async {
  if (ImageService.savePath == null &&
      !(GetPlatform.isIOS || GetPlatform.isMacOS)) {
    if (GetPlatform.isAndroid) {
      final picturesPath = (await getExternalStorageDirectories(
              type: StorageDirectory.pictures))![0]
          .path;
      ImageService.savePath = join(picturesPath, directoryName);
    } else if (GetPlatform.isLinux) {
      final picturesPath = getUserDirectory('PICTURES')?.path ??
          join(Platform.environment['HOME']!, 'Pictures');
      ImageService.savePath = join(picturesPath, directoryName);
    } else if (GetPlatform.isWindows) {
      final directory = await getApplicationDocumentsDirectory();
      ImageService.savePath = join(directory.path, pictureDirectoryName);
    } else {
      throw 'Unsupported platform: ${Platform.operatingSystem}';
    }
  } else if (GetPlatform.isIOS || GetPlatform.isMacOS) {
    final directory = GetPlatform.isIOS
        ? await getTemporaryDirectory()
        : await getApplicationDocumentsDirectory();
    ImageService.savePath = GetPlatform.isIOS
        ? directory.path
        : join(directory.path, pictureDirectoryName);
  }

  final directory = Directory(ImageService.savePath!);
  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }
}

const String backupDirectoryPrefix = 'xdnmbBackup';

Future<Directory> getBackupTempDirectory() async {
  final directory = await getTemporaryDirectory();
  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }

  return directory.createTemp(backupDirectoryPrefix);
}
