import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart' hide ForumList;

import '../data/models/controller.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/text.dart';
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

final RegExp _hiddenTagBlockRegex = RegExp(r'\[h\].*?\[/h\]', dotAll: true);
final RegExp _whitespaceCollapseRegex = RegExp(r'\s+');
final RegExp _brTagRegex = RegExp(r'<br\s*/?>', caseSensitive: false);

String _normalizeTabPreviewText(String raw) => raw
    .replaceAll(_hiddenTagBlockRegex, '[反白]')
    .replaceAll(_whitespaceCollapseRegex, ' ')
    .trim();

String _htmlToSingleLineText(BuildContext context, String html) =>
    htmlToPlainText(context, html.replaceAll(_brTagRegex, ' '));

/// 提取宽屏串标签页的简洁摘要（优先使用有效标题，其次首楼正文纯文本，反白内容脱敏为「[反白]」）
String? formatThreadTabPreview({
  String? title,
  String? plainContent,
  bool hasImage = false,
  int maxLength = 80,
}) {
  final trimmedTitle = title != null ? _normalizeTabPreviewText(title) : '';
  if (trimmedTitle.isNotEmpty && trimmedTitle != '无标题') {
    return trimmedTitle.length > maxLength
        ? '${trimmedTitle.substring(0, maxLength)}…'
        : trimmedTitle;
  }

  final cleanedContent =
      plainContent != null ? _normalizeTabPreviewText(plainContent) : '';
  if (cleanedContent.isNotEmpty) {
    return cleanedContent.length > maxLength
        ? '${cleanedContent.substring(0, maxLength)}…'
        : cleanedContent;
  }

  if (hasImage) {
    return '分享图片';
  }

  return null;
}

void _jumpToWideTab(int index) {
  final pageState = PostListPage.pageKey.currentState;
  if (pageState != null) {
    pageState.jumpToPage(index);
  } else {
    ControllerStacksService.to.index = index;
  }
}

void _closeWideTab(int index) {
  final stacks = ControllerStacksService.to;
  if (stacks.length <= 1) return;
  stacks.removeStackAt(index);
  _jumpToWideTab(stacks.index);
}

void _closeOtherWideTabs(int keepIndex) {
  final stacks = ControllerStacksService.to;
  for (int i = stacks.length - 1; i >= 0; i--) {
    if (i != keepIndex && stacks.length > 1) {
      stacks.removeStackAt(i);
    }
  }
  _jumpToWideTab(stacks.index);
}

void _openNewDefaultWideTab() {
  final settings = SettingsService.to;
  openNewTab(ForumTypeController.fromForumData(forum: settings.initialForum));
}

void _reopenClosedWideTab() {
  final stacks = ControllerStacksService.to;
  final newIndex = stacks.reopenLastClosedTab();
  if (newIndex != null) {
    _jumpToWideTab(newIndex);
    showToast('已恢复最近关闭的标签页');
  }
}

/// 宽屏（安卓平板横屏 / 桌面端 / 宽屏 H5）常驻可折叠左侧版块导航栏
class WideSidebar extends StatelessWidget {
  const WideSidebar({super.key});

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
      final showTopTabBar = settings.showWideTabBarRx;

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
                  onPressed: () => settings.wideSidebarExpanded = true,
                ),
                if (!showTopTabBar) ...[
                  const WideTabsOverviewButton(
                    placement: PopoverPlacement.right,
                    compactRail: true,
                  ),
                  const WideLayoutModeToggleButton(),
                ],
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
                child: IconButtonTheme(
                  data: IconButtonThemeData(
                    style: IconButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6.0),
                      minimumSize: const Size(34.0, 34.0),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          '霞岛EX',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: (theme.appBarTheme.titleTextStyle ??
                                  theme.textTheme.titleMedium)
                              ?.apply(color: onAppBar),
                        ),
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
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12.0, 4.0, 6.0, 4.0),
                child: Row(
                  children: [
                    Icon(
                      Icons.forum_outlined,
                      size: 17.0,
                      color: theme.iconTheme.color?.withValues(alpha: 0.8),
                    ),
                    const SizedBox(width: 6.0),
                    Text(
                      '版块',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (!showTopTabBar) ...[
                      const WideTabsOverviewButton(
                        placement: PopoverPlacement.below,
                      ),
                      const WideLayoutModeToggleButton(),
                    ],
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
                  ],
                ),
              ),
              const Divider(height: 1.0, thickness: 1.0),
              Expanded(
                child: ForumList(onTapEnd: () {}),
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

/// 全部标签页下拉按钮：点击弹出锚定气泡展示带首楼正文预览的垂直标签页列表
class WideTabsOverviewButton extends StatelessWidget {
  final PopoverPlacement placement;
  final bool compactRail;

  const WideTabsOverviewButton({
    super.key,
    this.placement = PopoverPlacement.below,
    this.compactRail = false,
  });

  void _openTabsPopover(BuildContext context) {
    showAnchoredPopover<void>(
      anchorContext: context,
      width: 340.0,
      maxHeight: 460.0,
      placement: placement,
      builder: (popoverContext) => _WideTabsPopoverContent(
        onClose: () => Navigator.of(popoverContext).pop(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stacks = ControllerStacksService.to;
    final theme = Theme.of(context);
    final fgColor = theme.iconTheme.color ??
        theme.textTheme.bodyMedium?.color ??
        theme.colorScheme.onSurface;

    return Obx(() {
      final count = stacks.length;

      final Widget countBadge = Container(
        constraints: const BoxConstraints(minWidth: 19.0, minHeight: 18.0),
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 1.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4.0),
          border: Border.all(
            color: fgColor.withValues(alpha: 0.55),
            width: 1.2,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          '$count',
          style: (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
            fontSize: 11.0,
            fontWeight: FontWeight.w600,
            color: fgColor,
            height: 1.1,
          ),
        ),
      );

      if (compactRail) {
        return IconButton(
          tooltip: '全部标签页（$count）',
          onPressed: () => _openTabsPopover(context),
          icon: countBadge,
        );
      }

      return Tooltip(
        message: '全部标签页（$count）',
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(6.0),
          child: InkWell(
            borderRadius: BorderRadius.circular(6.0),
            onTap: () => _openTabsPopover(context),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 6.0, vertical: 5.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  countBadge,
                  const SizedBox(width: 2.0),
                  Icon(
                    Icons.keyboard_arrow_down,
                    size: 17.0,
                    color: fgColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _WideTabsPopoverContent extends StatelessWidget {
  final VoidCallback onClose;

  const _WideTabsPopoverContent({required this.onClose});

  @override
  Widget build(BuildContext context) {
    final stacks = ControllerStacksService.to;
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Obx(() {
          final count = stacks.length;
          return ListenBuilder(
            listenable: stacks.notifier,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.fromLTRB(14.0, 6.0, 6.0, 6.0),
              child: Row(
                children: [
                  Icon(
                    Icons.tab_outlined,
                    size: 17.0,
                    color: theme.iconTheme.color?.withValues(alpha: 0.8),
                  ),
                  const SizedBox(width: 6.0),
                  Text(
                    '全部标签页 ($count)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  if (stacks.canReopenClosedTab)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '恢复已关闭标签页 (Ctrl+Shift+T)',
                      icon: const Icon(Icons.restore, size: 18.0),
                      onPressed: () {
                        _reopenClosedWideTab();
                        onClose();
                      },
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '新建标签页 (Ctrl+T)',
                    icon: const Icon(Icons.add, size: 19.0),
                    onPressed: () {
                      _openNewDefaultWideTab();
                      onClose();
                    },
                  ),
                  if (count > 1)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '关闭其他标签页',
                      icon: const Icon(Icons.tab_unselected_outlined, size: 18.0),
                      onPressed: () {
                        _closeOtherWideTabs(stacks.index);
                        onClose();
                      },
                    ),
                ],
              ),
            ),
          );
        }),
        const Divider(height: 1.0, thickness: 1.0),
        Flexible(
          child: TabList(
            centerContent: false,
            onTapEnd: onClose,
          ),
        ),
      ],
    );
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
          final mainPost = threadController.mainPost;
          final forumId = mainPost?.forumId;
          final preview = formatThreadTabPreview(
            title: mainPost?.title,
            plainContent: mainPost != null
                ? _htmlToSingleLineText(context, mainPost.content)
                : null,
            hasImage: mainPost?.hasImage ?? false,
          );
          final labelText = preview ?? threadController.id.toPostNumber();
          final forumColor =
              theme.textTheme.bodySmall?.color?.withValues(alpha: 0.72) ??
                  theme.hintColor;

          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (forumId != null) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 68.0),
                  child: ForumName(
                    forumId: forumId,
                    maxLines: 1,
                    textStyle: style.copyWith(
                      fontSize: 12.0,
                      fontWeight: FontWeight.normal,
                      color: forumColor,
                    ),
                  ),
                ),
                const SizedBox(width: 5.0),
              ],
              Flexible(
                child: Text(
                  labelText,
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
          onTap: _openNewDefaultWideTab,
        ),
        if (stacks.canReopenClosedTab)
          CursorContextMenuItem(
            icon: Icons.restore,
            label: '恢复已关闭标签页 (Ctrl+Shift+T)',
            onTap: _reopenClosedWideTab,
          ),
        if (stacks.length > 1)
          CursorContextMenuItem(
            icon: Icons.close,
            label: '关闭此标签页 (Ctrl+W)',
            dividerBefore: true,
            onTap: () => _closeWideTab(index),
          ),
        if (stacks.length > 1)
          CursorContextMenuItem(
            icon: Icons.tab_unselected_outlined,
            label: '关闭其他标签页',
            isDestructive: true,
            onTap: () => _closeOtherWideTabs(index),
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
                          onSelect: () => _jumpToWideTab(index),
                          onClose: () => _closeWideTab(index),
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
              onPressed: _openNewDefaultWideTab,
            ),
            const WideTabsOverviewButton(placement: PopoverPlacement.below),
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

  String _buildThreadTooltip(
    BuildContext context,
    ThreadTypeController threadController,
  ) {
    final postNumber = threadController.id.toPostNumber();
    final mainPost = threadController.mainPost;
    if (mainPost == null) {
      return postNumber;
    }

    final title = _normalizeTabPreviewText(mainPost.title);
    final hasValidTitle = title.isNotEmpty && title != '无标题';
    final plainBody = _normalizeTabPreviewText(
      _htmlToSingleLineText(context, mainPost.content),
    );
    final bodyPreview = plainBody.length > 120
        ? '${plainBody.substring(0, 120)}…'
        : plainBody;

    if (hasValidTitle && bodyPreview.isNotEmpty) {
      return '$postNumber · $title\n$bodyPreview';
    }
    if (hasValidTitle) {
      return '$postNumber · $title';
    }
    if (bodyPreview.isNotEmpty) {
      return '$postNumber\n$bodyPreview';
    }
    if (mainPost.hasImage) {
      return '$postNumber\n分享图片';
    }
    return postNumber;
  }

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

    final Widget chip = MouseRegion(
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
                    maxWidth: 220.0,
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

    if (widget.controller.isThreadType) {
      final threadController = widget.controller as ThreadTypeController;
      return Obx(
        () => Tooltip(
          message: _buildThreadTooltip(context, threadController),
          waitDuration: const Duration(milliseconds: 500),
          child: chip,
        ),
      );
    }

    return chip;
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
          final nextMode = isSplitMode ? 1 : 0;
          settings.wideLayoutMode = nextMode;
          showToast(
            nextMode == 0 ? '已切换为主从分栏' : '已切换为多列瀑布流',
          );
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
