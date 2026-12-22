import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../widgets/desktop_interactions.dart';
import '../widgets/dialog.dart';
import '../widgets/listenable.dart';

class _WideLayoutSettings extends StatelessWidget {
  const _WideLayoutSettings();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.wideLayoutListenable,
      builder: (context, child) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('宽屏主界面布局模式'),
            subtitle: const Text('适用于安卓平板横屏、桌面端窗口与宽屏 H5'),
            trailing: DropdownButton<int>(
              value: settings.wideLayoutMode,
              alignment: Alignment.centerRight,
              underline: const SizedBox.shrink(),
              icon: const SizedBox.shrink(),
              style: textStyle,
              onChanged: (value) {
                if (value != null) {
                  settings.wideLayoutMode = value;
                }
              },
              items: const [
                DropdownMenuItem<int>(
                  value: 0,
                  alignment: Alignment.centerRight,
                  child: Text('主从分栏（左列表 + 右串详情）'),
                ),
                DropdownMenuItem<int>(
                  value: 1,
                  alignment: Alignment.centerRight,
                  child: Text('多列瀑布流（网格卡片 + 居中阅读）'),
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('宽屏显示顶部多标签栏'),
            subtitle: const Text('支持全部标签页下拉预览、鼠标中键关闭与右键菜单管理'),
            value: settings.showWideTabBar,
            onChanged: (value) => settings.showWideTabBar = value,
          ),
          SwitchListTile(
            title: const Text('宽屏展开左侧常驻导航栏'),
            value: settings.wideSidebarExpanded,
            onChanged: (value) => settings.wideSidebarExpanded = value,
          ),
          SwitchListTile(
            title: const Text('启用桌面端悬停交互'),
            subtitle: const Text('鼠标悬停预览引用串、临时显影反白内容与卡片快捷操作（不影响触屏端）'),
            value: settings.enableDesktopHover,
            onChanged: (value) => settings.enableDesktopHover = value,
          ),
          ListTile(
            title: const Text('快捷键与键鼠操作指南'),
            subtitle: const Text('查看常用快捷键、鼠标前进后退与按住滚轮滚屏说明（? / F1）'),
            trailing: const Icon(Icons.keyboard_outlined, size: 20.0),
            onTap: showShortcutCheatSheetDialog,
          ),
          ListTile(
            title: const Text('瀑布流单列卡片最大宽度'),
            subtitle: const Text('仅多列瀑布流模式生效；居中限宽展示（最多 4 列），宽度越大同屏列数越少'),
            trailing: Text('${settings.waterfallMaxCardWidth.toInt()} px'),
            onTap: () async {
              final width = await Get.dialog<double>(NumRangeDialog<double>(
                text: '最大宽度',
                initialValue: settings.waterfallMaxCardWidth,
                min: SettingsService.minWaterfallMaxCardWidth,
                max: SettingsService.maxWaterfallMaxCardWidth,
              ));
              if (width != null) {
                settings.waterfallMaxCardWidth = width;
              }
            },
          ),
          ListTile(
            title: const Text('瀑布流卡片最大预览行数'),
            subtitle: const Text('仅多列瀑布流模式生效；减少正文预览行数可降低信息密度'),
            trailing: Text('${settings.waterfallMaxLines} 行'),
            onTap: () async {
              final lines = await Get.dialog<int>(NumRangeDialog<int>(
                text: '最大行数',
                initialValue: settings.waterfallMaxLines,
                min: SettingsService.minWaterfallMaxLines,
                max: SettingsService.maxWaterfallMaxLines,
              ));
              if (lines != null) {
                settings.waterfallMaxLines = lines;
              }
            },
          ),
          ListTile(
            title: const Text('重置主从分栏左右宽度比例'),
            subtitle: const Text('仅主从分栏模式生效，恢复默认 42% / 58% 分栏比例'),
            trailing: Text('${(settings.splitPaneRatio * 100).round()}%'),
            onTap: () {
              settings.splitPaneRatio = 0.42;
              showToast('已恢复默认分栏宽度比例');
            },
          ),
        ],
      ),
    );
  }
}

class _EndDrawerContent extends StatelessWidget {
  // ignore: unused_element
  const _EndDrawerContent();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.endDrawerSettingListenable,
      builder: (context, child) => ListTile(
        title: const Text('右边侧边栏'),
        subtitle: const Text('仅窄屏单栏模式生效，宽屏固定使用左侧常驻导航栏'),
        trailing: DropdownButton<int>(
          value: settings.endDrawerSetting,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.endDrawerSetting = value;
            }
          },
          items: const [
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('版块'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('标签页'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoHideAppBar extends StatelessWidget {
  // ignore: unused_element
  const _AutoHideAppBar();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.autoHideAppBarListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('向下滑动时自动隐藏标题栏'),
        subtitle: const Text('仅窄屏单栏模式生效，宽屏分栏与瀑布流下标题栏始终常驻'),
        value: settings.autoHideAppBar,
        onChanged: (value) => settings.autoHideAppBar = value,
      ),
    );
  }
}

class _FloatingButton extends StatelessWidget {
  // ignore: unused_element
  const _FloatingButton();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.floatingButtonSettingListenable,
      builder: (context, child) => ListTile(
        title: const Text('右下角的悬浮球'),
        subtitle: const Text('宽屏串详情已内置底部回复栏时自动隐藏，版块发串也可通过顶部按钮或快捷键 N 触发'),
        trailing: DropdownButton<int>(
          value: settings.floatingButtonSetting,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.floatingButtonSetting = value;
            }
          },
          items: const [
            DropdownMenuItem<int>(
              value: 0,
              alignment: Alignment.centerRight,
              child: Text('始终显示'),
            ),
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('隐藏'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('向下滑动时隐藏'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerDragRatio extends StatelessWidget {
  // ignore: unused_element
  const _DrawerDragRatio();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.drawerEdgeDragWidthRatioListenable,
      builder: (context, child) => ListTile(
        title: const Text('划开侧边栏的范围占屏幕宽度的比例'),
        trailing: Text('${settings.drawerEdgeDragWidthRatio}'),
        onTap: () async {
          final ratio = await Get.dialog<double>(NumRangeDialog<double>(
              text: '比例',
              initialValue: settings.drawerEdgeDragWidthRatio,
              min: SettingsService.minDrawerEdgeDragWidthRatio,
              max: SettingsService.maxDrawerEdgeDragWidthRatio));

          if (ratio != null) {
            settings.drawerEdgeDragWidthRatio = ratio;
          }
        },
      ),
    );
  }
}

class _TransparentSystemNavigationBar extends StatelessWidget {
  // ignore: unused_element
  const _TransparentSystemNavigationBar();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.transparentSystemNavigationBarListListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('系统底部导航栏透明化'),
        subtitle: const Text('更改后需要重启应用'),
        value: settings.transparentSystemNavigationBar,
        onChanged: (value) => settings.transparentSystemNavigationBar = value,
      ),
    );
  }
}

class _ShowPoCookieTag extends StatelessWidget {
  // ignore: unused_element
  const _ShowPoCookieTag();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showPoCookieTagListenable,
      builder: (context, child) => SwitchListTile(
        // autocorrect: false
        title: const Text('串内Po饼干左边显示Po标识'),
        // autocorrect: true
        value: settings.showPoCookieTag,
        onChanged: (value) => settings.showPoCookieTag = value,
      ),
    );
  }
}

class _PoCookieColor extends StatelessWidget {
  // ignore: unused_element
  const _PoCookieColor();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.poCookieColorListenable,
      builder: (context, child) => ListTile(
        // autocorrect: false
        title: const Text('Po饼干颜色'),
        // autocorrect: true
        trailing: ColorIndicator(
          HSVColor.fromColor(settings.poCookieColor),
          key: ValueKey<Color>(settings.poCookieColor),
          width: 25.0,
          height: 25.0,
        ),
        onTap: () {
          Color? color;
          Get.dialog(ConfirmCancelDialog(
            contentWidget: HueRingPicker(
              pickerColor: settings.poCookieColor,
              onColorChanged: (value) => color = value,
              enableAlpha: true,
              displayThumbColor: true,
            ),
            onConfirm: () {
              if (color != null) {
                settings.poCookieColor = color!;
              }

              Get.back();
            },
            onCancel: Get.back,
          ));
        },
      ),
    );
  }
}

class _ShowUserCookieNote extends StatelessWidget {
  // ignore: unused_element
  const _ShowUserCookieNote();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showUserCookieNoteListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('串饼干下方显示用户饼干的备注'),
        value: settings.showUserCookieNote,
        onChanged: (value) => settings.showUserCookieNote = value,
      ),
    );
  }
}

class _ShowUserCookieColor extends StatelessWidget {
  // ignore: unused_element
  const _ShowUserCookieColor();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showUserCookieColorListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('串饼干使用用户饼干的自定义颜色显示'),
        value: settings.showUserCookieColor,
        onChanged: (value) => settings.showUserCookieColor = value,
      ),
    );
  }
}

class _ShowRelativeTime extends StatelessWidget {
  // ignore: unused_element
  const _ShowRelativeTime();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showRelativeTimeListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('串时间使用相对时间'),
        subtitle: const Text('例如显示“几分钟前”而不是具体的时间'),
        value: settings.showRelativeTime,
        onChanged: (value) => settings.showRelativeTime = value,
      ),
    );
  }
}

class _ShowLatestPostTimeInFeed extends StatelessWidget {
  // ignore: unused_element
  const _ShowLatestPostTimeInFeed();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.showLatestPostTimeInFeedListenable,
      builder: (context, child) => ListTile(
        title: Text(
          '订阅界面里的串显示最后回复时间',
          style: TextStyle(
            color: settings.useHtmlFeed ? AppTheme.inactiveSettingColor : null,
          ),
        ),
        trailing: DropdownButton<int>(
          value: !settings.useHtmlFeed ? settings.showLatestPostTimeInFeed : 0,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: !settings.useHtmlFeed
              ? (value) {
                  if (value != null) {
                    settings.showLatestPostTimeInFeed = value;
                  }
                }
              : null,
          items: const [
            DropdownMenuItem<int>(
              value: 0,
              alignment: Alignment.centerRight,
              child: Text('不显示'),
            ),
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('显示具体时间'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('显示相对时间'),
            ),
          ],
        ),
      ),
    );
  }
}

class BasicUISettingsView extends StatelessWidget {
  const BasicUISettingsView({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('界面基本设置')),
        body: ResponsivePageBody(
          child: ListView(
            children: [
              const _WideLayoutSettings(),
              const Divider(height: 10.0, thickness: 1.0),
              const _EndDrawerContent(),
              const Divider(height: 10.0, thickness: 1.0),
              const _AutoHideAppBar(),
              const _FloatingButton(),
              if (GetPlatform.isMobile) const _DrawerDragRatio(),
              if (SettingsService.isAllowTransparentSystemNavigationBar)
                const _TransparentSystemNavigationBar(),
              const Divider(height: 10.0, thickness: 1.0),
              const _ShowPoCookieTag(),
              const _PoCookieColor(),
              const _ShowUserCookieNote(),
              const _ShowUserCookieColor(),
              const Divider(height: 10.0, thickness: 1.0),
              const _ShowRelativeTime(),
              const _ShowLatestPostTimeInFeed(),
            ],
          ),
        ),
      );
}
