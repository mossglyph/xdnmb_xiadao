import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:showcaseview/showcaseview.dart';

import '../data/services/settings.dart';

abstract class Guide {
  static bool isShowForumGuides = false;

  static bool isShowDrawerGuides = false;

  static bool isShowEndDrawerGuides = false;

  static bool canShowGuide(BuildContext context) =>
      SettingsService.shouldShowGuide &&
      context.findAncestorStateOfType<ShowCaseWidgetState>() != null;

  static List<GlobalKey> get forumGuides => [
        if (AppBarMenuGuide._key.currentState?.mounted ?? false)
          AppBarMenuGuide._key,
        if (AppBarTitleGuide._key.currentState?.mounted ?? false)
          AppBarTitleGuide._key,
        if (AppBarPageButtonGuide._key.currentState?.mounted ?? false)
          AppBarPageButtonGuide._key,
        if (AppBarPopupMenuGuide._key.currentState?.mounted ?? false)
          AppBarPopupMenuGuide._key,
        if (ThreadGuide._key.currentState?.mounted ?? false) ThreadGuide._key,
        if (FloatingButtonGuide._key.currentState?.mounted ?? false)
          FloatingButtonGuide._key,
      ];

  static List<GlobalKey> get drawerGuides => [
        if (TabListGuide._key.currentState?.mounted ?? false) TabListGuide._key,
        if (ForumListGuide._key.currentState?.mounted ?? false)
          ForumListGuide._key,
        if (DarkModeGuide._key.currentState?.mounted ?? false)
          DarkModeGuide._key,
        if (SearchGuide._key.currentState?.mounted ?? false) SearchGuide._key,
        if (SettingsGuide._key.currentState?.mounted ?? false)
          SettingsGuide._key,
        if (HistoryGuide._key.currentState?.mounted ?? false) HistoryGuide._key,
        if (FeedGuide._key.currentState?.mounted ?? false) FeedGuide._key,
      ];

  static List<GlobalKey> get endDrawerGuides => [
        if (ForumListGuide._key.currentState?.mounted ?? false)
          ForumListGuide._key,
        if (TabListGuide._key.currentState?.mounted ?? false) TabListGuide._key,
        if (ReorderForumsGuide._key.currentState?.mounted ?? false)
          ReorderForumsGuide._key,
      ];
}

class AppBarMenuGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarMenuGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!Guide.canShowGuide(context)) {
      return child;
    }
    final settings = SettingsService.to;

    return Obx(
      () {
        final text = settings.endDrawerSettingRx == 1 ? '标签页列表' : '版块列表';

        // autocorrect: false
        return Showcase(
          key: _key,
          title: '$text菜单',
          description: '点击打开$text',
          child: child,
        );
        // autocorrect: true
      },
    );
  }
}

class AppBarTitleGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarTitleGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '标题栏',
          description: '点击刷新页面',
          child: child,
        )
      : child;
}

class AppBarPageButtonGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarPageButtonGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(key: _key, title: '页数', description: '点击可以跳转页数', child: child)
      : child;
}

class AppBarPopupMenuGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarPopupMenuGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(key: _key, title: '菜单', description: '点击打开功能菜单', child: child)
      : child;
}

class ThreadGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  static bool get exist => _key.currentState?.mounted ?? false;

  final Widget child;

  const ThreadGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '主串', description: '点击查看串的内容，长按打开功能菜单', child: child)
      : child;
}

class FloatingButtonGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const FloatingButtonGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(key: _key, title: '发串', description: '点击发串或回串', child: child)
      : child;
}

class TabListGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  static final GlobalKey _key2 = GlobalKey();

  final Widget child;

  const TabListGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!Guide.canShowGuide(context)) {
      return child;
    }
    final settings = SettingsService.to;

    return Obx(() {
      final text = settings.endDrawerSettingRx == 1
          ? '从左向右划可以打开标签页列表，'
          : '从右向左划可以打开标签页列表，';

      // autocorrect: false
      return Showcase(
        key: _key.currentState == null ? _key : _key2,
        title: '标签页列表',
        description: '$text点击切换标签页',
        child: child,
      );
      // autocorrect: true
    });
  }
}

class DarkModeGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const DarkModeGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '黑夜模式', description: '点击切换白天/黑夜模式', child: child)
      : child;
}

class SearchGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const SearchGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '查询',
          description: '现在搜索坏了，只有查询串号和标签的功能',
          child: child)
      : child;
}

class SettingsGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const SettingsGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '设置',
          description: '点击打开设置页面，里面可以管理饼干',
          child: child)
      : child;
}

class HistoryGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const HistoryGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '历史记录', description: '点击查看浏览、发串和回复记录', child: child)
      : child;
}

class FeedGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const FeedGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '订阅/标签', description: '点击查看订阅和标签', child: child)
      : child;
}

class ForumListGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const ForumListGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!Guide.canShowGuide(context)) {
      return child;
    }
    final settings = SettingsService.to;

    return Obx(() {
      final text = settings.endDrawerSettingRx == 1
          ? '从右向左划可以打开版块列表，'
          : '从左向右划可以打开版块列表，';

      // autocorrect: false
      return Showcase(
        key: _key,
        title: '版块列表',
        description: '$text点击进入版块，长按打开功能菜单',
        child: child,
      );
      // autocorrect: true
    });
  }
}

class ReorderForumsGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const ReorderForumsGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '版块管理',
          description: '点击可以设置版块顺序和显示/隐藏版块',
          child: child)
      : child;
}
