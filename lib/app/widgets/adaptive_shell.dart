import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models/controller.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import 'anchored_popover.dart';
import 'buttons.dart';
import 'desktop_interactions.dart';
import 'dialog.dart';
import 'feed.dart';
import 'forum.dart';
import 'forum_list.dart';
import 'forum_name.dart';
import 'history.dart';
import 'listenable.dart';
import 'tab_list.dart';
import 'tag.dart';
import 'tagged.dart';
import 'thread.dart';

/// 宽屏（安卓平板横屏 / 桌面端 / 宽屏 H5）常驻可折叠左侧导航栏
class WideSidebar extends StatefulWidget {
  const WideSidebar({super.key});

  @override
  State<WideSidebar> createState() => _WideSidebarState();
}

class _WideSidebarState extends State<WideSidebar> {
  /// 0: 版块列表, 1: 标签页列表
  int _sectionIndex = 0;

  void _openNewDefaultTab() {
    final settings = SettingsService.to;
    openNewTab(ForumTypeController.fromForumData(forum: settings.initialForum));
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final client = XdnmbClientService.to;
    final theme = Theme.of(context);
    final topPadding = MediaQuery.paddingOf(context).top;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final appBarBg =
        theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary;
    final onAppBar =
        theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;

    return Obx(() {
      final expanded = settings.wideSidebarExpandedRx;

      if (!expanded) {
        return Material(
          color: theme.cardColor,
          child: Container(
            width: 56.0,
            decoration: BoxDecoration(
              border: Border(
                right: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.35),
                  width: 1.0,
                ),
              ),
            ),
            child: Column(
              children: [
                Container(
                  height: PostListAppBar.height + topPadding,
                  padding: EdgeInsets.only(top: topPadding),
                  color: appBarBg,
                  alignment: Alignment.center,
                  child: IconButton(
                    tooltip: '展开侧边栏 (Ctrl+B)',
                    icon: Icon(Icons.menu, color: onAppBar),
                    onPressed: () => settings.wideSidebarExpanded = true,
                  ),
                ),
                const SizedBox(height: 6.0),
                IconButton(
                  tooltip: '版块列表',
                  icon: const Icon(Icons.dashboard_outlined),
                  onPressed: () {
                    setState(() => _sectionIndex = 0);
                    settings.wideSidebarExpanded = true;
                  },
                ),
                IconButton(
                  tooltip: '标签页列表',
                  icon: const Icon(Icons.tab_outlined),
                  onPressed: () {
                    setState(() => _sectionIndex = 1);
                    settings.wideSidebarExpanded = true;
                  },
                ),
                IconButton(
                  tooltip: '新建标签页 (Ctrl+T)',
                  icon: const Icon(Icons.add_box_outlined),
                  onPressed: _openNewDefaultTab,
                ),
                const Spacer(),
                const SearchButton(),
                const HistoryButton(),
                const FeedButton(),
                IconButton(
                  tooltip: '快捷键与键鼠指南 (? / F1)',
                  icon: const Icon(Icons.keyboard_outlined),
                  onPressed: showShortcutCheatSheetDialog,
                ),
                IconButton(
                  tooltip: Get.isDarkMode ? '切换日间模式' : '切换黑夜模式',
                  icon: Icon(
                    Get.isDarkMode
                        ? Icons.wb_sunny_outlined
                        : Icons.dark_mode_outlined,
                  ),
                  onPressed: () => settings.isDarkMode = !settings.isDarkMode,
                ),
                const SettingsButton(),
                SizedBox(height: bottomPadding > 0 ? bottomPadding : 8.0),
              ],
            ),
          ),
        );
      }

      return Material(
        color: theme.cardColor,
        child: Container(
          width: 260.0,
          decoration: BoxDecoration(
            border: Border(
              right: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.35),
                width: 1.0,
              ),
            ),
          ),
          child: Column(
            children: [
              Container(
                height: PostListAppBar.height + topPadding,
                padding: EdgeInsets.only(
                    top: topPadding, left: 10.0, right: 4.0),
                color: appBarBg,
                child: Row(
                  children: [
                    Text(
                      '霞岛EX',
                      style: (theme.appBarTheme.titleTextStyle ??
                              theme.textTheme.titleMedium)
                          ?.apply(color: onAppBar),
                    ),
                    const Spacer(),
                    const DarkModeButton(),
                    SearchButton(iconColor: onAppBar),
                    SettingsButton(iconColor: onAppBar),
                    IconButton(
                      tooltip: '快捷键与键鼠指南 (? / F1)',
                      icon: Icon(Icons.keyboard_outlined, color: onAppBar),
                      onPressed: showShortcutCheatSheetDialog,
                    ),
                    IconButton(
                      tooltip: '收起侧边栏 (Ctrl+B)',
                      icon: Icon(Icons.menu_open, color: onAppBar),
                      onPressed: () => settings.wideSidebarExpanded = false,
                    ),
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
                child: Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        segments: const [
                          ButtonSegment<int>(
                            value: 0,
                            label: Text('版块'),
                            icon: Icon(Icons.forum_outlined, size: 16.0),
                          ),
                          ButtonSegment<int>(
                            value: 1,
                            label: Text('标签页'),
                            icon: Icon(Icons.tab_outlined, size: 16.0),
                          ),
                        ],
                        selected: {_sectionIndex},
                        onSelectionChanged: (selection) {
                          setState(() => _sectionIndex = selection.first);
                        },
                      ),
                    ),
                    const SizedBox(width: 4.0),
                    if (_sectionIndex == 0) ...[
                      const ForumGroupToggleAllButton(
                        visualDensity: VisualDensity.compact,
                      ),
                      if (client.isReady.value)
                        const IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '版块排序与显隐管理',
                          icon: Icon(Icons.swap_vert, size: 20.0),
                          onPressed: AppRoutes.toReorderForums,
                        ),
                    ] else if (_sectionIndex == 1)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '新建标签页',
                        icon: const Icon(Icons.add, size: 20.0),
                        onPressed: _openNewDefaultTab,
                      ),
                  ],
                ),
              ),
              const Divider(height: 1.0, thickness: 1.0),
              Expanded(
                child: _sectionIndex == 0
                    ? ForumList(onTapEnd: () {})
                    : TabList(onTapEnd: () {}),
              ),
              const Divider(height: 1.0, thickness: 1.0),
              Padding(
                padding: EdgeInsets.only(
                  top: 2.0,
                  bottom: bottomPadding > 0 ? bottomPadding : 2.0,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Flexible(child: SponsorButton()),
                    Flexible(child: HistoryButton()),
                    Flexible(child: FeedButton()),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _CompactTabLabel extends StatelessWidget {
  final PostListController controller;
  final bool isSelected;

  const _CompactTabLabel({
    required this.controller,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
    );

    switch (controller.postListType) {
      case PostListType.thread:
      case PostListType.onlyPoThread:
        final threadController = controller as ThreadTypeController;
        return Obx(() {
          final forumId = threadController.mainPost?.forumId;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (forumId != null) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 80.0),
                  child: ForumName(
                    forumId: forumId,
                    maxLines: 1,
                    textStyle: style.copyWith(fontSize: 13.0),
                  ),
                ),
                const SizedBox(width: 4.0),
              ],
              Flexible(
                child: Text(
                  threadController.id.toPostNumber(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
          );
        });
      case PostListType.forum:
      case PostListType.timeline:
        final forumId = controller.id;
        return forumId != null
            ? ForumName(
                forumId: forumId,
                isTimeline: controller.isTimeline,
                maxLines: 1,
                textStyle: style,
              )
            : Text('版块', style: style);
      case PostListType.feed:
        return Text(
          (controller as FeedController).text(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
      case PostListType.history:
        return Text(
          (controller as HistoryController).text(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
      case PostListType.taggedPostList:
        return PostTag(
          controller: controller as TaggedPostListController,
          textStyle: style,
        );
    }
  }
}

/// 宽屏顶部多标签栏 + 一键切换「主从分栏 / 多列瀑布流」按钮
class WideTabBar extends StatefulWidget {
  static const double height = 42.0;

  const WideTabBar({super.key});

  @override
  State<WideTabBar> createState() => _WideTabBarState();
}

class _WideTabBarState extends State<WideTabBar> {
  final ScrollController _tabScrollController = ScrollController();

  @override
  void dispose() {
    _tabScrollController.dispose();
    super.dispose();
  }

  void _closeTab(int index) {
    final stacks = ControllerStacksService.to;
    if (stacks.length <= 1) return;
    stacks.removeStackAt(index);
    PostListPage.pageKey.currentState?.jumpToPage(stacks.index);
  }

  void _closeOtherTabs(int keepIndex) {
    final stacks = ControllerStacksService.to;
    for (int i = stacks.length - 1; i >= 0; i--) {
      if (i != keepIndex && stacks.length > 1) {
        stacks.removeStackAt(i);
      }
    }
    PostListPage.pageKey.currentState?.jumpToPage(stacks.index);
  }

  void _openNewDefaultTab() {
    final settings = SettingsService.to;
    openNewTab(ForumTypeController.fromForumData(forum: settings.initialForum));
  }

  void _reopenClosedTab() {
    final stacks = ControllerStacksService.to;
    final newIndex = stacks.reopenLastClosedTab();
    if (newIndex != null) {
      PostListPage.pageKey.currentState?.jumpToPage(newIndex);
      showToast('已恢复最近关闭的标签页');
    }
  }

  void _handleHorizontalWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_tabScrollController.hasClients) {
      return;
    }
    final delta = event.scrollDelta.dx != 0
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (!_tabScrollController.hasClients) return;
      final pos = _tabScrollController.position;
      if (pos.maxScrollExtent <= pos.minScrollExtent) return;
      final target =
          (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      _tabScrollController.jumpTo(target);
    });
  }

  void _showTabContextMenu(BuildContext context, Offset globalPos, int index) {
    final stacks = ControllerStacksService.to;
    showCursorContextMenu(
      context: context,
      globalPosition: globalPos,
      header: '标签页 ${index + 1}',
      items: [
        CursorContextMenuItem(
          icon: Icons.add_box_outlined,
          label: '新建标签页 (Ctrl+T)',
          onTap: _openNewDefaultTab,
        ),
        if (stacks.canReopenClosedTab)
          CursorContextMenuItem(
            icon: Icons.restore,
            label: '恢复已关闭标签页 (Ctrl+Shift+T)',
            onTap: _reopenClosedTab,
          ),
        if (stacks.length > 1)
          CursorContextMenuItem(
            icon: Icons.close,
            label: '关闭此标签页 (Ctrl+W)',
            dividerBefore: true,
            onTap: () => _closeTab(index),
          ),
        if (stacks.length > 1)
          CursorContextMenuItem(
            icon: Icons.tab_unselected_outlined,
            label: '关闭其他标签页',
            isDestructive: true,
            onTap: () => _closeOtherTabs(index),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final stacks = ControllerStacksService.to;
    final theme = Theme.of(context);
    final topPadding = MediaQuery.paddingOf(context).top;

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Container(
        height: WideTabBar.height + topPadding,
        padding: EdgeInsets.only(top: topPadding),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor.withValues(alpha: 0.35),
              width: 1.0,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Listener(
                onPointerSignal: _handleHorizontalWheel,
                child: Obx(() {
                  final count = stacks.length;
                  return ListenBuilder(
                    listenable: stacks.notifier,
                    builder: (context, _) => ListView.builder(
                      controller: _tabScrollController,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 4.0),
                      itemCount: count,
                      itemBuilder: (context, index) {
                        final isSelected = index == stacks.index;
                        final controller = PostListController.get(index);

                        return _WideTabChip(
                          controller: controller,
                          isSelected: isSelected,
                          canClose: count > 1,
                          onSelect: () => PostListPage.pageKey.currentState
                              ?.jumpToPage(index),
                          onClose: () => _closeTab(index),
                          onContextMenu: (pos) =>
                              _showTabContextMenu(context, pos, index),
                        );
                      },
                    ),
                  );
                }),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '新建标签页 (Ctrl+T)',
              icon: const Icon(Icons.add, size: 19.0),
              onPressed: _openNewDefaultTab,
            ),
            const WideLayoutModeToggleButton(),
            const SizedBox(width: 4.0),
          ],
        ),
      ),
    );
  }
}

class _WideTabChip extends StatefulWidget {
  final PostListController controller;
  final bool isSelected;
  final bool canClose;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final ValueChanged<Offset> onContextMenu;

  const _WideTabChip({
    required this.controller,
    required this.isSelected,
    required this.canClose,
    required this.onSelect,
    required this.onClose,
    required this.onContextMenu,
  });

  @override
  State<_WideTabChip> createState() => _WideTabChipState();
}

class _WideTabChipState extends State<_WideTabChip> {
  bool _hovered = false;
  bool _closeHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color bgColor = widget.isSelected
        ? theme.cardColor
        : (_hovered
            ? (isDark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.04))
            : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (!SettingsService.isDesktopHoverEnabledSafe) return;
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (_hovered || _closeHovered) {
          setState(() {
            _hovered = false;
            _closeHovered = false;
          });
        }
      },
      child: Listener(
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              (event.buttons & kMiddleMouseButton) != 0 &&
              widget.canClose) {
            widget.onClose();
          }
        },
        child: GestureDetector(
          onSecondaryTapUp: (details) =>
              widget.onContextMenu(details.globalPosition),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.0, vertical: 4.0),
            child: Material(
              color: bgColor,
              borderRadius: BorderRadius.circular(6.0),
              child: InkWell(
                borderRadius: BorderRadius.circular(6.0),
                onTap: widget.onSelect,
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 96.0,
                    maxWidth: 210.0,
                  ),
                  padding: const EdgeInsets.only(left: 10.0, right: 4.0),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6.0),
                    border: Border.all(
                      color: widget.isSelected
                          ? theme.colorScheme.primary.withValues(alpha: 0.55)
                          : (_hovered
                              ? theme.dividerColor.withValues(alpha: 0.45)
                              : theme.dividerColor.withValues(alpha: 0.2)),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: _CompactTabLabel(
                          controller: widget.controller,
                          isSelected: widget.isSelected,
                        ),
                      ),
                      if (widget.canClose) ...[
                        const SizedBox(width: 4.0),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (event) {
                            if (event.kind != PointerDeviceKind.mouse) return;
                            if (!_closeHovered) {
                              setState(() => _closeHovered = true);
                            }
                          },
                          onExit: (event) {
                            if (event.kind != PointerDeviceKind.mouse) return;
                            if (_closeHovered) {
                              setState(() => _closeHovered = false);
                            }
                          },
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10.0),
                            onTap: widget.onClose,
                            child: Container(
                              padding: const EdgeInsets.all(2.0),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _closeHovered
                                    ? theme.colorScheme.error
                                        .withValues(alpha: 0.16)
                                    : Colors.transparent,
                              ),
                              child: Icon(
                                Icons.close,
                                size: 14.0,
                                color: _closeHovered
                                    ? theme.colorScheme.error
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ] else
                        const SizedBox(width: 6.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一键切换「主从分栏」与「多列瀑布流」模式按钮
class WideLayoutModeToggleButton extends StatelessWidget {
  final Color? iconColor;

  const WideLayoutModeToggleButton({super.key, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return Obx(() {
      final isSplitMode = settings.wideLayoutModeRx == 0;
      return IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: isSplitMode
            ? '当前：主从分栏（Ctrl+\\ 切换为多列瀑布流）'
            : '当前：多列瀑布流（Ctrl+\\ 切换为主从分栏）',
        icon: Icon(
          isSplitMode
              ? Icons.vertical_split_outlined
              : Icons.dashboard_customize_outlined,
          size: 20.0,
          color: iconColor,
        ),
        onPressed: () {
          settings.wideLayoutMode = isSplitMode ? 1 : 0;
        },
      );
    });
  }
}

/// 主从分栏中间可拖拽调节宽度的分隔条（双击恢复默认比例）
class SplitPaneDivider extends StatefulWidget {
  final double totalWidth;

  const SplitPaneDivider({super.key, required this.totalWidth});

  @override
  State<SplitPaneDivider> createState() => _SplitPaneDividerState();
}

class _SplitPaneDividerState extends State<SplitPaneDivider> {
  bool _hovering = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final theme = Theme.of(context);
    final active = _hovering || _dragging;

    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: () => settings.splitPaneRatio = 0.42,
        onHorizontalDragStart: (_) => setState(() => _dragging = true),
        onHorizontalDragEnd: (_) => setState(() => _dragging = false),
        onHorizontalDragCancel: () => setState(() => _dragging = false),
        onHorizontalDragUpdate: (details) {
          if (widget.totalWidth <= 0) return;
          final deltaRatio = details.delta.dx / widget.totalWidth;
          settings.splitPaneRatio = settings.splitPaneRatioRx + deltaRatio;
        },
        child: SizedBox(
          width: 8.0,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: active ? 3.0 : 1.0,
              color: active
                  ? theme.colorScheme.primary
                  : theme.dividerColor.withValues(alpha: 0.45),
            ),
          ),
        ),
      ),
    );
  }
}

/// 主从分栏右侧尚未打开串时的引导占位视图（Telegram 风格极简提示 + 快捷入口）
class EmptyDetailPane extends StatelessWidget {
  final VoidCallback? onComposeNewThread;

  const EmptyDetailPane({super.key, this.onComposeNewThread});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hintColor = theme.textTheme.bodyMedium?.color?.withValues(alpha: 0.65);
    final pillBg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.black.withValues(alpha: 0.045);

    return Material(
      color: isDark ? theme.cardColor : theme.scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420.0),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.forum_outlined,
                  size: 52.0,
                  color: AppTheme.headerColor.withValues(alpha: 0.55),
                ),
                const SizedBox(height: 14.0),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8.0,
                  ),
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(20.0),
                  ),
                  child: Text(
                    '从左侧列表选择任意串开始并排阅读',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: hintColor,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 18.0),
                Wrap(
                  spacing: 10.0,
                  runSpacing: 10.0,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onComposeNewThread != null)
                      ElevatedButton.icon(
                        onPressed: onComposeNewThread,
                        icon: const Icon(Icons.edit_outlined, size: 17.0),
                        label: const Text('在此版块发新串'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => showNoticeDialog(isAutoUpdate: true),
                      icon: const Icon(Icons.campaign_outlined, size: 17.0),
                      label: const Text('查看岛内公告'),
                    ),
                  ],
                ),
                const SizedBox(height: 14.0),
                Text(
                  '拖拽中间分隔线可调节分栏宽度 · 打开串后底部即可直接快捷回复并在右侧展开表情栏',
                  style: theme.textTheme.bodySmall?.copyWith(color: hintColor),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
