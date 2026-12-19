import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import 'buttons.dart';
import 'forum_list.dart';
import 'guide.dart';
import 'tab_list.dart';

const double _drawerMaxWidth = 304.0;

class _DrawerHeader extends StatelessWidget {
  final bool isCompact;

  // ignore: unused_element
  const _DrawerHeader({this.isCompact = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onPrimary;

    return SizedBox(
      height: PostListAppBar.height + MediaQuery.paddingOf(context).top,
      child: DrawerHeader(
        decoration: BoxDecoration(
          color: theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary,
        ),
        margin: null,
        padding: const EdgeInsets.symmetric(horizontal: 10.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            if (!isCompact)
              Text(
                '霞岛EX',
                style: (theme.appBarTheme.titleTextStyle ??
                        theme.textTheme.titleLarge)
                    ?.apply(
                  color: theme.appBarTheme.foregroundColor ?? color,
                ),
              ),
            if (!isCompact) const Spacer(),
            const Flexible(child: DarkModeGuide(DarkModeButton())),
            Flexible(
              child: SearchGuide(
                SearchButton(iconColor: color, afterSearch: Get.back),
              ),
            ),
            Flexible(
              child: SettingsGuide(
                SettingsButton(iconColor: color, onTapPrelude: Get.back),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerBottom extends StatelessWidget {
  // ignore: unused_element
  const _DrawerBottom();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5.0),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            const Flexible(child: SponsorButton()),
            Flexible(child: HistoryGuide(HistoryButton(onTapEnd: Get.back))),
            Flexible(child: FeedGuide(FeedButton(onTapEnd: Get.back))),
          ],
        ),
      );
}

class AppDrawer extends StatelessWidget {
  final double width;

  const AppDrawer({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;

    return Obx(
      () => Drawer(
        width: settings.endDrawerSettingRx == 2
            ? min(width * 0.5, _drawerMaxWidth)
            : null,
        child: Column(
          children: [
            _DrawerHeader(isCompact: settings.endDrawerSettingRx == 2),
            Expanded(
              child: settings.endDrawerSettingRx == 1
                  ? TabList(onTapEnd: Get.back)
                  : ForumList(onTapEnd: Get.back),
            ),
            const Divider(height: 10.0, thickness: 1.0),
            const _DrawerBottom(),
            if (bottomPadding > 0.0) SizedBox(height: bottomPadding),
          ],
        ),
      ),
    );
  }
}

class _EndDrawerHeader extends StatelessWidget {
  // ignore: unused_element
  const _EndDrawerHeader();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final client = XdnmbClientService.to;
    final theme = Theme.of(context);
    final textStyle =
        (theme.appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge)?.apply(
      color: theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary,
    );

    return SizedBox(
      width: double.infinity,
      height: PostListAppBar.height + MediaQuery.paddingOf(context).top,
      child: DrawerHeader(
        decoration: BoxDecoration(
          color: theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary,
        ),
        margin: null,
        padding: const EdgeInsets.symmetric(horizontal: 10.0),
        child: Obx(
          () => settings.endDrawerSettingRx == 1
              ? Row(
                  children: [
                    Text('版块', style: textStyle),
                    const Spacer(),
                    ForumGroupToggleAllButton(
                      iconColor: theme.colorScheme.onPrimary,
                    ),
                    if (client.isReady.value)
                      ReorderForumsGuide(
                        IconButton(
                          onPressed: AppRoutes.toReorderForums,
                          icon: Icon(
                            Icons.swap_vert,
                            color: theme.colorScheme.onPrimary,
                          ),
                        ),
                      ),
                  ],
                )
              : Align(
                  alignment: Alignment.centerLeft,
                  child: Text('标签页', style: textStyle),
                ),
        ),
      ),
    );
  }
}

class AppEndDrawer extends StatelessWidget {
  final double width;

  const AppEndDrawer({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final padding = MediaQuery.paddingOf(context);
    final bottomPadding = padding.bottom > 0.0 ? padding.bottom : null;

    return Obx(
      () => Drawer(
        width: settings.endDrawerSettingRx == 1
            ? min(width * 0.5, _drawerMaxWidth)
            : null,
        child: Column(
          children: [
            const _EndDrawerHeader(),
            Expanded(
              child: settings.endDrawerSettingRx == 1
                  ? ForumList(
                      bottomPadding: bottomPadding, onTapEnd: Get.back)
                  : TabList(
                      bottomPadding: bottomPadding, onTapEnd: Get.back),
            ),
          ],
        ),
      ),
    );
  }
}
