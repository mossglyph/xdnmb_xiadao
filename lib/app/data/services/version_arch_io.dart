import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:system_info2/system_info2.dart';

import '../../utils/url.dart';

String? resolvePlatformUpdateUrl() {
  if (GetPlatform.isLinux || GetPlatform.isMacOS || GetPlatform.isWindows) {
    return Urls.appLatestRelease;
  } else if (GetPlatform.isAndroid) {
    switch (SysInfo.kernelArchitecture) {
      case ProcessorArchitecture.x86_64:
        return Urls.appX8664Apk;
      case ProcessorArchitecture.arm:
        return Urls.appArmeabiv7aApk;
      case ProcessorArchitecture.arm64:
        return Urls.appArm64Apk;
      default:
        debugPrint('可能不支持下载更新的 Android CPU 架构：${SysInfo.kernelArchitecture}');
        return Urls.appFullApk;
    }
  } else {
    debugPrint('不支持下载更新的平台：${Platform.operatingSystem}');
    return null;
  }
}
