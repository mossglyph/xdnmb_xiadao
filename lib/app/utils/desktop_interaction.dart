import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../data/services/blacklist.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../widgets/buttons.dart';
import '../widgets/feed.dart';
import '../widgets/forum.dart';
import '../widgets/page.dart';
import '../widgets/thread.dart';
import 'navigation.dart';
import 'toast.dart';

/// 主从分栏模式下的活跃面板标识
enum ActivePane {
  master,
  detail,
}

/// 协调「中键点击后台新标签打开」与「按住滚轮拖动快速滚动 (Autoscroll)」：
/// - 在卡片/链接上按下中键但拖动距离 >= 阈值 → 判为自动滚屏，取消卡片中键打开；
/// - 在卡片/链接上按下中键且几乎未移动就松开 → 触发后台新标签打开，不进入锁定自动滚屏；
/// - 在非链接空白/阅读区按下并松开中键 → 进入 Windows 风格锁定自动滚屏。
class MiddleClickCoordinator {
  static bool _pointerDownOnLinkTarget = false;
  static bool _consumedByAutoscroll = false;
  static bool _handledByLinkTarget = false;

  static void beginLinkTargetPress() {
    _pointerDownOnLinkTarget = true;
    _consumedByAutoscroll = false;
    _handledByLinkTarget = false;
  }

  static void markConsumedByAutoscroll() {
    _consumedByAutoscroll = true;
  }

  static bool get isPointerDownOnLinkTarget => _pointerDownOnLinkTarget;

  static bool get wasConsumedByAutoscroll => _consumedByAutoscroll;

  static bool get wasHandledByLinkTarget => _handledByLinkTarget;

  /// 卡片/链接在 onPointerUp 时调用；返回 true 表示应当触发中键点击动作
  static bool completeLinkTargetPress() {
    final bool shouldTrigger =
        _pointerDownOnLinkTarget && !_consumedByAutoscroll;
    if (shouldTrigger) {
      _handledByLinkTarget = true;
    }
    _pointerDownOnLinkTarget = false;
    return shouldTrigger;
  }

  static void reset() {
    _pointerDownOnLinkTarget = false;
    _consumedByAutoscroll = false;
    _handledByLinkTarget = false;
  }
}

/// 桌面端 / 键鼠交互中枢：
/// - 追踪主从分栏下最符合直觉的目标面板（鼠标悬停优先 → 最后交互面板 → 右侧详情 / 左侧列表）；
/// - 统一调度全局快捷键、鼠标前进/后退与悬停浮层关闭。
class DesktopInteractionHub {
  DesktopInteractionHub._();

  static final DesktopInteractionHub instance = DesktopInteractionHub._();

  ActivePane? _hoveredPane;
  ActivePane _lastInteractedPane = ActivePane.detail;

  /// 当前正在打开快捷键速查表，防止重复叠加
  bool _isShortcutDialogOpen = false;

  /// 是否处于图片查看器 / 涂鸦等独立路由中（由页面在 initState/dispose 时登记）
  int _suppressMainShortcutsDepth = 0;

  /// 轻量单输入框快捷弹窗/浮层（如跳页 / 快捷查询）：输入框自动聚焦时按一次 Esc 即可直接关闭
  int _quickDismissOnEscapeDepth = 0;

  /// 主页面注册的 Esc 面板收起钩子（如收起分栏第 4 栏或常驻发新串面板）
  bool Function()? onEscapeSplitPanel;

  /// 所有活跃悬停浮层的统一关闭回调（滚动 / Esc / 前进后退时一并清理）
  final Set<VoidCallback> _hoverDismissCallbacks = <VoidCallback>{};

  /// 光标右键菜单关闭后的通知回调（供引用悬停预览在菜单关闭后恢复自动隐藏）
  final Set<VoidCallback> _contextMenuClosedCallbacks = <VoidCallback>{};

  /// 当前打开的光标右键上下文菜单深度（仅在此期间暂停引用悬停预览自动关闭）
  int _contextMenuDepth = 0;

  /// 活跃自动滚屏的取消回调（Esc 时优先退出自动滚屏）
  VoidCallback? activeAutoscrollCancel;

  bool get isContextMenuOpen => _contextMenuDepth > 0;

  void pushContextMenu() {
    _contextMenuDepth++;
  }

  void popContextMenu() {
    if (_contextMenuDepth > 0) {
      _contextMenuDepth--;
    }
    if (_contextMenuDepth == 0) {
      notifyContextMenuClosed();
    }
  }

  void registerHoverDismiss(VoidCallback cb) => _hoverDismissCallbacks.add(cb);

  void unregisterHoverDismiss(VoidCallback cb) =>
      _hoverDismissCallbacks.remove(cb);

  void registerContextMenuClosed(VoidCallback cb) =>
      _contextMenuClosedCallbacks.add(cb);

  void unregisterContextMenuClosed(VoidCallback cb) =>
      _contextMenuClosedCallbacks.remove(cb);

  void notifyContextMenuClosed() {
    if (_contextMenuClosedCallbacks.isEmpty) return;
    final list = _contextMenuClosedCallbacks.toList(growable: false);
    for (final cb in list) {
      cb();
    }
  }

  void pushQuickEscapeDismiss() => _quickDismissOnEscapeDepth++;

  void popQuickEscapeDismiss() {
    if (_quickDismissOnEscapeDepth > 0) {
      _quickDismissOnEscapeDepth--;
    }
  }

  bool get isQuickEscapeDismissActive => _quickDismissOnEscapeDepth > 0;

  bool dismissAllHoverOverlays() {
    if (_hoverDismissCallbacks.isEmpty) return false;
    final list = _hoverDismissCallbacks.toList(growable: false);
    for (final cb in list) {
      cb();
    }
    return true;
  }

  void pushMainShortcutsSuppression() => _suppressMainShortcutsDepth++;

  void popMainShortcutsSuppression() {
    if (_suppressMainShortcutsDepth > 0) {
      _suppressMainShortcutsDepth--;
    }
  }

  bool get isMainShortcutsSuppressed => _suppressMainShortcutsDepth > 0;

  ActivePane? get hoveredPane => _hoveredPane;

  ActivePane get lastInteractedPane => _lastInteractedPane;

  void setHoveredPane(ActivePane pane) {
    _hoveredPane = pane;
  }

  void clearHoveredPane(ActivePane pane) {
    if (_hoveredPane == pane) {
      _hoveredPane = null;
    }
  }

  void markPaneInteracted(ActivePane pane) {
    _lastInteractedPane = pane;
  }

  void resetPaneTrackingForTest() {
    _hoveredPane = null;
    _lastInteractedPane = ActivePane.detail;
    _quickDismissOnEscapeDepth = 0;
    _contextMenuDepth = 0;
  }

  /// 解析当前快捷键的目标控制器：
  /// - 单栏模式：始终返回当前标签页顶层控制器；
  /// - 主从分栏：
  ///   - `preferMaster = true`（如 Shift+F5 刷新左侧列表）：无论左侧是版块、订阅、历史还是标签列表，均直接返回 `master`；
  ///   - `preferThread = true`（如 R 回复、P 只看Po）：若右侧已开串则固定作用于右侧串；
  ///   - `preferForum = true`（如 N 发新串）：作用于左侧版块（若存在）；
  ///   - 通用操作（F5 刷新、Space/PageDown 滚屏、Home/End、G 跳页、[/] 翻页）：
  ///     严格遵循「鼠标悬停面板 → 最后点击交互面板 → 右侧串详情 → 左侧列表」。
  PostListController? resolveTargetController({
    bool preferThread = false,
    bool preferForum = false,
    bool preferMaster = false,
  }) {
    if (!Get.isRegistered<ControllerStacksService>()) return null;
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return null;

    if (!stacks.isSplitViewActive.value) {
      final top = PostListController.get();
      if (preferMaster) return top;
      if (preferThread && !top.isThreadType) return null;
      if (preferForum && !top.isForumType) return null;
      return top;
    }

    final part = stacks.partitionForSplitView();
    final master = part.master?.controller;
    final detail = part.details.isNotEmpty ? part.details.last.controller : null;

    if (preferMaster) {
      return master;
    }
    if (preferThread) {
      return detail;
    }
    if (preferForum) {
      return (master != null && master.canPost) ? master : null;
    }

    if (detail == null) return master;
    if (master == null) return detail;

    final effective = _hoveredPane ?? _lastInteractedPane;
    return effective == ActivePane.master ? master : detail;
  }

  /// 判断当前焦点是否位于可编辑文本输入框内
  static bool isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// 判断主修饰键（macOS 为 Cmd，其余平台为 Ctrl，且未按 Alt）
  static bool isPrimaryModifierPressed() {
    final kb = HardwareKeyboard.instance;
    if (kb.isAltPressed) return false;
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      return kb.isMetaPressed && !kb.isControlPressed;
    }
    return kb.isControlPressed || kb.isMetaPressed;
  }

  /// 判断快捷键是否被 Ctrl / Cmd 任意之一按下（用于 Ctrl+Click 等跨平台判断）
  static bool isCtrlOrMetaPressed() {
    final kb = HardwareKeyboard.instance;
    return kb.isControlPressed || kb.isMetaPressed;
  }

  /// 根 Navigator 是否有推入的二级页面、弹窗或弹出菜单
  bool hasRootRouteAboveHome() {
    final nav = Get.key.currentState;
    return nav != null && nav.canPop();
  }

  /// 当前标签页嵌套 Navigator 是否有弹窗（如引用卡片、确认对话框）
  bool hasTabPopupOpen([int? index]) {
    if (!Get.isRegistered<ControllerStacksService>()) return false;
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return false;
    final targetIndex = index ?? stacks.index;
    if (targetIndex < 0 || targetIndex >= stacks.length) return false;
    return TabPopupTracker.hasPopup(stacks.getKeyId(targetIndex));
  }

  /// 统一后退（鼠标侧键 Back / Alt+← / Cmd+[）
  bool handleBackNavigation() {
    if (activeAutoscrollCancel != null) {
      activeAutoscrollCancel!.call();
      return true;
    }
    dismissAllHoverOverlays();

    final rootNav = Get.key.currentState;
    if (rootNav != null && rootNav.canPop()) {
      rootNav.maybePop();
      return true;
    }

    if (hasTabPopupOpen()) {
      postListBack();
      return true;
    }

    if (!Get.isRegistered<ControllerStacksService>()) return false;
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return false;

    if (stacks.goBack()) {
      return true;
    }

    // 分栏无更早历史但右侧常驻发新串面板打开时，后退也可收起
    if (onEscapeSplitPanel?.call() ?? false) {
      return true;
    }
    return false;
  }

  /// 统一前进（鼠标侧键 Forward / Alt+→ / Cmd+]）
  bool handleForwardNavigation() {
    if (activeAutoscrollCancel != null) {
      activeAutoscrollCancel!.call();
      return true;
    }
    dismissAllHoverOverlays();

    // 有顶层二级页或弹窗时不穿透触发底层标签页前进
    if (hasRootRouteAboveHome() || hasTabPopupOpen()) {
      return false;
    }

    if (!Get.isRegistered<ControllerStacksService>()) return false;
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return false;
    return stacks.goForward();
  }

  /// 刷新指定控制器
  void refreshController(PostListController? controller) {
    if (controller == null) return;
    if (controller.isThreadType) {
      controller.refresh();
    } else {
      controller.refreshPage(controller.page);
    }
  }

  /// 平滑滚屏指定距离（PageUp / PageDown / Space）；在串底继续向下时触发加载更多
  void scrollControllerByFraction(
    PostListController? controller,
    double viewportFraction,
  ) {
    final sc = controller?.scrollController;
    if (sc == null || !sc.hasClients) return;
    final pos = sc.position;
    final double step = pos.viewportDimension * viewportFraction;
    if (viewportFraction > 0 &&
        pos.pixels >= pos.maxScrollExtent - 2.0 &&
        controller is ThreadTypeController) {
      controller.loadMore();
      return;
    }
    final double target =
        (pos.pixels + step).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() < 0.5) return;
    sc.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  void scrollControllerToTop(PostListController? controller) {
    final sc = controller?.scrollController;
    if (sc == null || !sc.hasClients) return;
    sc.animateTo(
      sc.position.minScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void scrollControllerToBottom(PostListController? controller) {
    final sc = controller?.scrollController;
    if (sc == null || !sc.hasClients) return;
    sc.animateTo(
      sc.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  void _stepPage(PostListController? controller, int delta) {
    if (controller == null) return;
    if (!(controller.isThreadType ||
        controller.isForumType ||
        (controller.isFeed && (controller as FeedController).isFeedPage))) {
      return;
    }
    final int? maxPage = maxPageForController(controller);
    final int next = maxPage != null
        ? (controller.page + delta).clamp(1, maxPage)
        : max(1, controller.page + delta);
    if (next == controller.page) {
      showToast(delta < 0 ? '已经是第一页' : '已经是最后一页');
      return;
    }
    controller.refreshPage(next);
  }

  void _toggleOnlyPo(ThreadTypeController controller) {
    final blacklist = BlacklistService.to;
    final mainPost = controller.mainPost;
    if (blacklist.hasPost(controller.id) ||
        (mainPost != null && blacklist.hasUser(mainPost.userHash))) {
      return;
    }
    final ThreadTypeController? nextController;
    if (controller.isThread) {
      nextController = OnlyPoThreadController(
        id: controller.id,
        page: 1,
        mainPost: mainPost,
      );
    } else if (controller.isOnlyPoThread) {
      nextController = ThreadController(
        id: controller.id,
        page: 1,
        mainPost: mainPost,
      );
    } else {
      nextController = null;
    }
    if (nextController != null) {
      ControllerStacksService.to.replaceLastController(nextController);
    }
  }

  void _switchTabDelta(int delta) {
    final stacks = ControllerStacksService.to;
    if (stacks.length <= 1) return;
    final next = (stacks.index + delta) % stacks.length;
    final target = next < 0 ? next + stacks.length : next;
    PostListPage.pageKey.currentState?.jumpToPage(target);
  }

  void _switchTabTo(int index) {
    final stacks = ControllerStacksService.to;
    if (stacks.length == 0) return;
    final target = index.clamp(0, stacks.length - 1);
    PostListPage.pageKey.currentState?.jumpToPage(target);
  }

  void _closeCurrentTab() {
    final stacks = ControllerStacksService.to;
    if (stacks.length <= 1) {
      showToast('已是最后一个标签页');
      return;
    }
    stacks.removeStackAt(stacks.index);
    PostListPage.pageKey.currentState?.jumpToPage(stacks.index);
  }

  void _reopenClosedTab() {
    final stacks = ControllerStacksService.to;
    final newIdx = stacks.reopenLastClosedTab();
    if (newIdx != null) {
      PostListPage.pageKey.currentState?.jumpToPage(newIdx);
      showToast('已恢复最近关闭的标签页');
    } else {
      showToast('没有可恢复的已关闭标签页');
    }
  }

  void _openNewDefaultTab() {
    if (!Get.isRegistered<SettingsService>()) return;
    openNewTab(
      ForumTypeController.fromForumData(forum: SettingsService.to.initialForum),
    );
  }

  Future<void> showShortcutCheatSheet(
      Future<void> Function() openDialogCallback) async {
    if (_isShortcutDialogOpen) return;
    _isShortcutDialogOpen = true;
    try {
      await openDialogCallback();
    } finally {
      _isShortcutDialogOpen = false;
    }
  }

  /// 全局键盘事件入口（配合 `HardwareKeyboard.instance.addHandler`）
  bool handleKeyEvent(
    KeyEvent event, {
    required VoidCallback onOpenShortcutSheet,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return false;
    }

    final key = event.logicalKey;
    final kb = HardwareKeyboard.instance;
    final bool isDown = event is KeyDownEvent;
    final bool isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final bool isPrimary = isPrimaryModifierPressed();
    final bool isAlt = kb.isAltPressed;
    final bool isShift = kb.isShiftPressed;
    final bool inInput = isTextInputFocused();

    // 1. Esc 优先取消自动滚屏
    if (isDown && key == LogicalKeyboardKey.escape) {
      if (activeAutoscrollCancel != null) {
        activeAutoscrollCancel!.call();
        return true;
      }
      if (dismissAllHoverOverlays()) {
        return true;
      }
    }

    // 2. 跨路由通用前进/后退：Alt+←/→（macOS 兼容 Cmd+[/]）
    if (isDown &&
        ((isAlt && !kb.isControlPressed && !kb.isMetaPressed && !isShift) ||
            (isMac && isPrimary && !isShift))) {
      if ((isAlt && key == LogicalKeyboardKey.arrowLeft) ||
          (isMac && isPrimary && key == LogicalKeyboardKey.bracketLeft)) {
        return handleBackNavigation();
      }
      if ((isAlt && key == LogicalKeyboardKey.arrowRight) ||
          (isMac && isPrimary && key == LogicalKeyboardKey.bracketRight)) {
        return handleForwardNavigation();
      }
    }

    // 3. 图片查看器 / 涂鸦等独立路由自行处理快捷键，不抢占
    if (isMainShortcutsSuppressed) {
      return false;
    }

    // 4. 顶层二级页面或弹窗：支持 Esc 关闭非输入态的二级页面（如设置、草稿箱、黑名单等）
    if (hasRootRouteAboveHome()) {
      if (isDown && key == LogicalKeyboardKey.escape) {
        if (inInput && !isQuickEscapeDismissActive) {
          FocusManager.instance.primaryFocus?.unfocus();
          return true;
        }
        // 让 ModalRoute/Dialog 自行处理或通过 maybePop 安全返回
        final route = Get.key.currentState;
        if (route != null && route.canPop()) {
          route.maybePop();
          return true;
        }
      }
      return false;
    }

    // 5. 标签页内弹窗（如引用预览 Dialog、跳页 Dialog 等）
    if (hasTabPopupOpen()) {
      if (isDown && key == LogicalKeyboardKey.escape) {
        if (inInput && !isQuickEscapeDismissActive) {
          FocusManager.instance.primaryFocus?.unfocus();
          return true;
        }
        postListBack();
        return true;
      }
      return false;
    }

    if (!Get.isRegistered<ControllerStacksService>() ||
        !ControllerStacksService.to.isReady.value ||
        !Get.isRegistered<SettingsService>() ||
        !SettingsService.to.isReady.value) {
      return false;
    }

    // 6. 仅按下 F5 / F1
    if (isDown && key == LogicalKeyboardKey.f5 && !isAlt) {
      if (isShift && ControllerStacksService.to.isSplitViewActive.value) {
        refreshController(resolveTargetController(preferMaster: true));
      } else {
        refreshController(resolveTargetController());
      }
      return true;
    }
    if (isDown && key == LogicalKeyboardKey.f1) {
      onOpenShortcutSheet();
      return true;
    }

    // 7. 主界面 Esc 分层关闭
    if (isDown && key == LogicalKeyboardKey.escape) {
      if (inInput) {
        FocusManager.instance.primaryFocus?.unfocus();
        return true;
      }
      if (onEscapeSplitPanel?.call() ?? false) {
        return true;
      }
      if (ControllerStacksService.to.goBack()) {
        return true;
      }
      return false;
    }

    // 7.5 跨平台 Ctrl+Tab / Ctrl+Shift+Tab / Ctrl+PgUp / Ctrl+PgDn 切换标签页
    // （macOS 上 Cmd+Tab 会被系统切换器拦截，因此不依赖 isPrimary）
    if (kb.isControlPressed && !isAlt && !kb.isMetaPressed) {
      if (isDown && key == LogicalKeyboardKey.tab) {
        _switchTabDelta(isShift ? -1 : 1);
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.pageDown && !isShift) {
        _switchTabDelta(1);
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.pageUp && !isShift) {
        _switchTabDelta(-1);
        return true;
      }
    }

    // 8. Ctrl/Cmd 组合快捷键（即使在输入框内，不冲突的功能键同样可用）
    if (isPrimary) {
      if (isDown && key == LogicalKeyboardKey.keyR && !isShift) {
        refreshController(resolveTargetController());
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.keyT && !isShift) {
        _openNewDefaultTab();
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.keyT && isShift) {
        _reopenClosedTab();
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.keyW && !isShift) {
        _closeCurrentTab();
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.keyB && !isShift) {
        final settings = SettingsService.to;
        settings.wideSidebarExpanded = !settings.wideSidebarExpanded;
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.backslash && !isShift) {
        if (!ControllerStacksService.to.isWideViewport.value) {
          return false;
        }
        final settings = SettingsService.to;
        settings.wideLayoutMode = settings.wideLayoutMode == 0 ? 1 : 0;
        showToast(
          settings.wideLayoutMode == 0 ? '已切换为主从分栏' : '已切换为多列瀑布流',
        );
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.keyK && !isShift) {
        showQuickSearchDialog();
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.keyG && !isShift) {
        final target = resolveTargetController();
        if (target != null) {
          showJumpPageForController(target);
        }
        return true;
      }
      if (isDown && key == LogicalKeyboardKey.comma && !isShift) {
        AppRoutes.toSettings();
        return true;
      }
      if (isDown &&
          (key == LogicalKeyboardKey.equal ||
              key == LogicalKeyboardKey.add ||
              key == LogicalKeyboardKey.numpadAdd)) {
        SettingsService.to.adjustPostFontSize(1.0);
        return true;
      }
      if (isDown &&
          (key == LogicalKeyboardKey.minus ||
              key == LogicalKeyboardKey.numpadSubtract)) {
        SettingsService.to.adjustPostFontSize(-1.0);
        return true;
      }
      if (isDown &&
          (key == LogicalKeyboardKey.digit0 ||
              key == LogicalKeyboardKey.numpad0) &&
          !isShift) {
        SettingsService.to.adjustPostFontSize(0.0, reset: true);
        return true;
      }
      // Ctrl+1..8 直达标签页，Ctrl+9 直达最后一个标签页
      if (isDown && !isShift) {
        final digitIdx = _digitKeyToTabIndex(key);
        if (digitIdx != null) {
          if (digitIdx == 8) {
            _switchTabTo(ControllerStacksService.to.length - 1);
          } else if (digitIdx < ControllerStacksService.to.length) {
            _switchTabTo(digitIdx);
          }
          return true;
        }
      }
      return false;
    }

    // 9. 以下为无修饰键（或仅 Shift）单键快捷键，文本输入时绝不拦截
    if (inInput || isAlt || kb.isControlPressed || kb.isMetaPressed) {
      return false;
    }

    // 允许长按连发（KeyDown + KeyRepeat）的翻屏键
    if (key == LogicalKeyboardKey.pageDown) {
      scrollControllerByFraction(resolveTargetController(), 0.88);
      return true;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      scrollControllerByFraction(resolveTargetController(), -0.88);
      return true;
    }
    if (key == LogicalKeyboardKey.space) {
      scrollControllerByFraction(
        resolveTargetController(),
        isShift ? -0.82 : 0.82,
      );
      return true;
    }

    if (!isDown) return false;

    if (key == LogicalKeyboardKey.home && !isShift) {
      scrollControllerToTop(resolveTargetController());
      return true;
    }
    if (key == LogicalKeyboardKey.end && !isShift) {
      scrollControllerToBottom(resolveTargetController());
      return true;
    }
    if (key == LogicalKeyboardKey.bracketLeft && !isShift) {
      _stepPage(resolveTargetController(), -1);
      return true;
    }
    if (key == LogicalKeyboardKey.bracketRight && !isShift) {
      _stepPage(resolveTargetController(), 1);
      return true;
    }
    if (key == LogicalKeyboardKey.keyG && !isShift) {
      final target = resolveTargetController();
      if (target != null) {
        showJumpPageForController(target);
      }
      return true;
    }
    if (key == LogicalKeyboardKey.slash && !isShift) {
      showQuickSearchDialog();
      return true;
    }
    if (key == LogicalKeyboardKey.question ||
        (key == LogicalKeyboardKey.slash && isShift)) {
      onOpenShortcutSheet();
      return true;
    }
    if (key == LogicalKeyboardKey.keyR && !isShift) {
      final thread = resolveTargetController(preferThread: true);
      if (thread != null && thread.canPost) {
        BottomSheetController.editPostController.showForPostList(thread);
        return true;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.keyN && !isShift) {
      final forum = resolveTargetController(preferForum: true);
      if (forum != null && forum.canPost) {
        BottomSheetController.editPostController.showForPostList(forum);
        return true;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.keyP && !isShift) {
      final thread = resolveTargetController(preferThread: true);
      if (thread is ThreadTypeController) {
        _toggleOnlyPo(thread);
        return true;
      }
      return false;
    }

    return false;
  }

  static int? _digitKeyToTabIndex(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit1) return 0;
    if (key == LogicalKeyboardKey.digit2) return 1;
    if (key == LogicalKeyboardKey.digit3) return 2;
    if (key == LogicalKeyboardKey.digit4) return 3;
    if (key == LogicalKeyboardKey.digit5) return 4;
    if (key == LogicalKeyboardKey.digit6) return 5;
    if (key == LogicalKeyboardKey.digit7) return 6;
    if (key == LogicalKeyboardKey.digit8) return 7;
    if (key == LogicalKeyboardKey.digit9) return 8;
    return null;
  }
}
