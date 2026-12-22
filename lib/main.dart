import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';

import 'app/data/services/persistent.dart';
import 'app/data/services/services.dart';
import 'app/data/services/settings.dart';
import 'app/modules/post_list.dart';
import 'app/routes/routes.dart';
import 'app/utils/directory.dart';
import 'app/utils/hive.dart';
import 'app/utils/http_client.dart';
import 'app/utils/isar.dart';
import 'app/utils/theme.dart';
import 'app/widgets/desktop_interactions.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await addPlatformCerts();
  await XdnmbHttpClient.setUserAgent();

  await getDatabasePath();
  try {
    await initHive();
    await initIsar();
    debugPrint('初始化数据库成功');
  } catch (e) {
    debugPrint('初始化数据库失败：$e');
    return;
  }
  await SettingsService.getSettings();
  await PersistentDataService.getData();

  runApp(const _XdnmbApp());
}

/// 跨平台滚动行为，同时支持触屏、鼠标拖拽、触控板与手写笔
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };
}

/// xdnmb 应用
class _XdnmbApp extends StatelessWidget {
  const _XdnmbApp();

  @override
  Widget build(BuildContext context) => GetMaterialApp(
        title: '霞岛EX',
        scrollBehavior: const AppScrollBehavior(),
        initialBinding: servicesBindings(),
        initialRoute: AppRoutes.home,
        onGenerateInitialRoutes: (initialRoute) =>
            [MaterialPageRoute(builder: (context) => const PostListView())],
        onGenerateRoute: onGenerateRoute,
        theme: AppTheme.theme,
        darkTheme: AppTheme.darkTheme,
        builder: (context, child) => DesktopGlobalInputWrapper(
          child: EasyLoading.init()(context, child),
        ),
        // Flutter 官方的翻译
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // 支持的 locale
        supportedLocales: const [
          Locale.fromSubtags(languageCode: 'zh'),
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
          Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN'),
          Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
          Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hant', countryCode: 'HK'),
          Locale('en', ''),
          Locale('en', 'US'),
        ],
        debugShowCheckedModeBanner: false,
      );
}
