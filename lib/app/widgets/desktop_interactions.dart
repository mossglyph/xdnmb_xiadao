import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;

import '../data/services/settings.dart';
import '../utils/desktop_interaction.dart';
import '../utils/desktop_io.dart';
import '../utils/platform_file.dart';
import '../utils/toast.dart';
import 'anchored_popover.dart';
import 'reference.dart';

/// 根层全局桌面输入包装器：
/// - 监听鼠标侧键前进 / 后退 (`kBackMouseButton` / `kForwardMouseButton`)；
/// - 接管 `HardwareKeyboard` 全局快捷键；
/// - 提供快捷键速查表入口。
class DesktopGlobalInputWrapper extends StatefulWidget {
  final Widget child;

  const DesktopGlobalInputWrapper({super.key, required this.child});

  @override
  State<DesktopGlobalInputWrapper> createState() =>
      _DesktopGlobalInputWrapperState();
}

class _DesktopGlobalInputWrapperState extends State<DesktopGlobalInputWrapper> {
  @override
  void initState() {
    super.initState();
    DesktopIO.ensureInitialized();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    return DesktopInteractionHub.instance.handleKeyEvent(
      event,
      onOpenShortcutSheet: showShortcutCheatSheetDialog,
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    if ((event.buttons & kBackMouseButton) != 0) {
      DesktopInteractionHub.instance.handleBackNavigation();
    } else if ((event.buttons & kForwardMouseButton) != 0) {
      DesktopInteractionHub.instance.handleForwardNavigation();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      child: widget.child,
    );
  }
}

/// 打开快捷键与键鼠操作速查弹窗（`?` / `F1` 或设置页入口）
Future<void> showShortcutCheatSheetDialog() {
  return DesktopInteractionHub.instance.showShortcutCheatSheet(() async {
    await Get.dialog<void>(const ShortcutCheatSheetDialog());
  });
}

class ShortcutCheatSheetDialog extends StatelessWidget {
  const ShortcutCheatSheetDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final mod = isMac ? 'Cmd' : 'Ctrl';

    final sections = <({String title, List<(String keys, String desc)> items})>[
      (
        title: '导航与标签页',
        items: [
          (isMac ? 'Cmd + [ / ] 或鼠标侧键' : 'Alt + ← / → 或鼠标侧键', '后退 / 前进历史记录'),
          ('Esc', '逐层失焦、收起浮层/面板或返回上一级'),
          ('$mod + T / $mod + W', '新建 / 关闭当前标签页'),
          ('$mod + Shift + T', '恢复最近关闭的标签页'),
          ('Ctrl + Tab / Shift+Tab / PgUp / PgDn', '切换下 / 上一个标签页'),
          ('$mod + 1 ~ 8 / 9', '直达第 N 个 / 最后一个标签页'),
          ('中键 / $mod + 左键', '版块、串卡片、引用在后台新标签页打开；中键点标签关闭'),
        ],
      ),
      (
        title: '浏览、滚轮与翻页',
        items: [
          ('F5 / $mod + R', '刷新当前活跃面板（Shift+F5 强制刷新左侧列表）'),
          ('Space / Shift+Space', '向下 / 向上翻屏（串底继续翻可加载新回复）'),
          ('PageUp / PageDown / Home / End', '翻页 / 回到顶部 / 跳到底部'),
          ('按住滚轮拖动 / 空白处单击滚轮', 'Windows 风格快速自动滚屏（移动控制速度）'),
          ('串底继续向下滚轮', '自动拉取最新回复'),
          ('G / $mod + G', '打开跳页浮层'),
          ('[ / ]', '跳转上一页 / 下一页'),
          ('$mod + 滚轮 或 $mod + +/-/0', '放大 / 缩小 / 重置串阅读字号'),
        ],
      ),
      (
        title: '发串、工作区与图片查看',
        items: [
          ('R / N / P', '快捷回复当前串 / 发表新串 / 切换只看 Po'),
          ('$mod + Enter', '发送回串或新串'),
          ('$mod + V / 拖入图片文件', '在编辑器中直接粘贴截图或拖拽上传图片'),
          ('$mod + K 或 /', '快捷查询串号或标签'),
          ('$mod + B / $mod + \\', '折叠侧边栏 / 切换主从分栏与瀑布流'),
          ('$mod + , / ? / F1', '打开设置 / 打开本速查表'),
          ('图片查看器：←/→、↑/↓、+/-、0/1/W/H/R/M', '串内切图 / 放大平移 / 缩放适配 / 旋转镜像'),
        ],
      ),
    ];

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 600.0,
          maxHeight: 620.0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18.0, 14.0, 8.0, 10.0),
              child: Row(
                children: [
                  Icon(
                    Icons.keyboard_outlined,
                    size: 20.0,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8.0),
                  Text(
                    '快捷键与键鼠操作指南',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭 (Esc)',
                    icon: const Icon(Icons.close, size: 20.0),
                    onPressed: () => Get.back(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1.0),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18.0, 12.0, 18.0, 16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (int i = 0; i < sections.length; i++) ...[
                      if (i > 0) const SizedBox(height: 14.0),
                      Text(
                        sections[i].title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6.0),
                      for (final (keys, desc) in sections[i].items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7.0,
                                  vertical: 2.0,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.dividerColor
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5.0),
                                  border: Border.all(
                                    color: theme.dividerColor
                                        .withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Text(
                                  keys,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10.0),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 2.0),
                                  child: Text(
                                    desc,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 按住鼠标滚轮（中键）快速自动滚屏包装器：
/// - 在卡片/链接上按下中键但移动距离 >= 8px → 进入按住滚屏模式（松开停止），取消卡片新标签打开；
/// - 在串正文/空白区按住中键移动 → 按住滚屏模式（松开停止）；
/// - 在串正文/空白区单击中键 → 进入锁定自动滚屏模式（移动鼠标调速，再次点击/滚轮/Esc 退出）。
class MiddleClickAutoscrollWrapper extends StatefulWidget {
  final ScrollController scrollController;
  final VoidCallback? onReachBottomLoadMore;
  final Widget child;

  const MiddleClickAutoscrollWrapper({
    super.key,
    required this.scrollController,
    this.onReachBottomLoadMore,
    required this.child,
  });

  /// 纯函数：根据鼠标与锚点纵向偏移量计算每秒滚动像素（带 12px 死区与二次加速）
  @visibleForTesting
  static double computePixelsPerSecond(double dy) {
    const double deadZone = 12.0;
    final double absDy = dy.abs();
    if (absDy < deadZone) return 0.0;
    final double effective = absDy - deadZone;
    final double speed =
        (effective * 5.5 + effective * effective * 0.045).clamp(0.0, 4800.0);
    return dy >= 0 ? speed : -speed;
  }

  @override
  State<MiddleClickAutoscrollWrapper> createState() =>
      _MiddleClickAutoscrollWrapperState();
}

class _MiddleClickAutoscrollWrapperState
    extends State<MiddleClickAutoscrollWrapper>
    with SingleTickerProviderStateMixin {
  static const double _dragActivateDistance = 8.0;

  late final Ticker _ticker;
  late final VoidCallback _cancelHandle = _stopAutoscroll;
  Duration? _lastElapsed;

  bool _middlePressed = false;
  bool _isActive = false;
  bool _isSticky = false;
  bool _startedOnLink = false;
  Offset _originGlobal = Offset.zero;
  Offset _currentGlobal = Offset.zero;
  OverlayEntry? _anchorOverlay;
  DateTime? _bottomHoldStartedAt;
  bool _bottomLoadTriggered = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _stopAutoscroll();
    _ticker.dispose();
    super.dispose();
  }

  bool get _canScrollVertically {
    if (!widget.scrollController.hasClients) return false;
    final pos = widget.scrollController.position;
    return pos.maxScrollExtent > pos.minScrollExtent + 1.0;
  }

  void _startAutoscroll({required bool sticky}) {
    if (_isActive) {
      _isSticky = sticky;
      _anchorOverlay?.markNeedsBuild();
      return;
    }
    DesktopInteractionHub.instance.dismissAllHoverOverlays();
    _isActive = true;
    _isSticky = sticky;
    _lastElapsed = null;
    _bottomHoldStartedAt = null;
    _bottomLoadTriggered = false;
    DesktopInteractionHub.instance.activeAutoscrollCancel = _cancelHandle;
    _insertOverlay();
    if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _stopAutoscroll() {
    _middlePressed = false;
    _isActive = false;
    _isSticky = false;
    _startedOnLink = false;
    _lastElapsed = null;
    _bottomHoldStartedAt = null;
    _bottomLoadTriggered = false;
    if (_ticker.isActive) {
      _ticker.stop();
    }
    _anchorOverlay?.remove();
    _anchorOverlay = null;
    if (identical(
      DesktopInteractionHub.instance.activeAutoscrollCancel,
      _cancelHandle,
    )) {
      DesktopInteractionHub.instance.activeAutoscrollCancel = null;
    }
  }

  void _insertOverlay() {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _anchorOverlay?.remove();
    _anchorOverlay = OverlayEntry(
      builder: (overlayContext) {
        final theme = Theme.of(overlayContext);
        final isDark = theme.brightness == Brightness.dark;
        final double dy = _currentGlobal.dy - _originGlobal.dy;
        final int dir = dy.abs() < 12.0 ? 0 : (dy > 0 ? 1 : -1);
        final MouseCursor cursor = dir == 0
            ? SystemMouseCursors.allScroll
            : (dir > 0
                ? SystemMouseCursors.resizeDown
                : SystemMouseCursors.resizeUp);

        final Widget badge = IgnorePointer(
          child: Container(
            width: 32.0,
            height: 32.0,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (isDark ? const Color(0xFF2B2F36) : Colors.white)
                  .withValues(alpha: 0.92),
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.8),
                width: 1.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 8.0,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.keyboard_arrow_up,
                  size: 11.0,
                  color: dir < 0
                      ? theme.colorScheme.primary
                      : theme.iconTheme.color?.withValues(alpha: 0.55),
                ),
                Container(
                  width: 4.0,
                  height: 4.0,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary,
                  ),
                ),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 11.0,
                  color: dir > 0
                      ? theme.colorScheme.primary
                      : theme.iconTheme.color?.withValues(alpha: 0.55),
                ),
              ],
            ),
          ),
        );

        return Stack(
          children: [
            if (_isActive)
              Positioned.fill(
                child: MouseRegion(
                  cursor: cursor,
                  opaque: true,
                  hitTestBehavior: HitTestBehavior.opaque,
                  onHover: _isSticky
                      ? (event) {
                          _currentGlobal = event.position;
                          _anchorOverlay?.markNeedsBuild();
                        }
                      : null,
                  child: _isSticky
                      ? Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (_) => _stopAutoscroll(),
                          onPointerSignal: (_) => _stopAutoscroll(),
                        )
                      : const SizedBox.expand(),
                ),
              ),
            Positioned(
              left: _originGlobal.dx - 16.0,
              top: _originGlobal.dy - 16.0,
              child: badge,
            ),
          ],
        );
      },
    );
    overlay.insert(_anchorOverlay!);
  }

  void _onTick(Duration elapsed) {
    if (!_isActive || !mounted || !widget.scrollController.hasClients) {
      _stopAutoscroll();
      return;
    }
    final prev = _lastElapsed;
    _lastElapsed = elapsed;
    if (prev == null) return;

    final double dt = (elapsed - prev).inMicroseconds / 1000000.0;
    if (dt <= 0 || dt > 0.2) return;

    final double dy = _currentGlobal.dy - _originGlobal.dy;
    final double speed =
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(dy);
    if (speed == 0.0) {
      _bottomHoldStartedAt = null;
      return;
    }

    final pos = widget.scrollController.position;
    final double target = (pos.pixels + speed * dt).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((target - pos.pixels).abs() > 0.01) {
      widget.scrollController.jumpTo(target);
      _bottomHoldStartedAt = null;
      _bottomLoadTriggered = false;
    } else if (speed > 0 &&
        pos.pixels >= pos.maxScrollExtent - 1.0 &&
        widget.onReachBottomLoadMore != null) {
      final now = DateTime.now();
      _bottomHoldStartedAt ??= now;
      if (!_bottomLoadTriggered &&
          now.difference(_bottomHoldStartedAt!).inMilliseconds >= 350) {
        _bottomLoadTriggered = true;
        widget.onReachBottomLoadMore!.call();
      }
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    if (_isSticky) {
      _stopAutoscroll();
      return;
    }
    if ((event.buttons & kMiddleMouseButton) == 0) return;

    _middlePressed = true;
    _originGlobal = event.position;
    _currentGlobal = event.position;
    _startedOnLink = MiddleClickCoordinator.isPointerDownOnLinkTarget;
    if (!_startedOnLink) {
      MiddleClickCoordinator.reset();
    }

    // 非链接区域且可滚动时，按下立即显示锚点并启动按住滚屏
    if (!_startedOnLink && _canScrollVertically) {
      _startAutoscroll(sticky: false);
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_middlePressed) return;
    _currentGlobal = event.position;

    if (!_isActive &&
        (event.position - _originGlobal).distance >= _dragActivateDistance &&
        _canScrollVertically) {
      MiddleClickCoordinator.markConsumedByAutoscroll();
      _startAutoscroll(sticky: false);
      return;
    }

    if (_isActive) {
      _anchorOverlay?.markNeedsBuild();
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!_middlePressed) return;
    _middlePressed = false;
    final double moved = (event.position - _originGlobal).distance;

    if (_isActive) {
      if (moved < _dragActivateDistance &&
          !_startedOnLink &&
          !MiddleClickCoordinator.wasHandledByLinkTarget) {
        // 单击滚轮（几乎未拖动且非链接）：切为锁定自动滚屏
        _startAutoscroll(sticky: true);
      } else {
        // 按住拖动后松开：立即停止
        _stopAutoscroll();
      }
    }
    MiddleClickCoordinator.reset();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_middlePressed || _isActive) {
      _stopAutoscroll();
      MiddleClickCoordinator.reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}

/// 桌面端 `>>No.xxxx` 引用悬停轻量预览浮层控制器（全局单例，同时仅展示一个）
class HoverReferencePreviewController {
  HoverReferencePreviewController._();

  static final HoverReferencePreviewController instance =
      HoverReferencePreviewController._();

  static const Duration _openDelay = Duration(milliseconds: 280);
  static const Duration _closeDelay = Duration(milliseconds: 220);

  OverlayEntry? _entry;
  Timer? _openTimer;
  Timer? _closeTimer;
  int? _activePostId;
  int? _pendingPostId;
  bool _hoveringTrigger = false;
  bool _hoveringPopover = false;
  bool _deferredCloseAfterPopup = false;

  bool get isShowing => _entry != null;

  void _onContextMenuClosed() {
    if (!_deferredCloseAfterPopup || _entry == null) return;
    _deferredCloseAfterPopup = false;
    if (!_hoveringTrigger && !_hoveringPopover) {
      scheduleClose();
    }
  }

  void scheduleShow({
    required BuildContext context,
    required int postId,
    required Offset globalPosition,
    int? mainPostId,
    String? poUserHash,
  }) {
    if (!SettingsService.isDesktopHoverEnabledSafe) return;
    _closeTimer?.cancel();
    _deferredCloseAfterPopup = false;
    _hoveringTrigger = true;
    if ((_entry != null && _activePostId == postId) ||
        ((_openTimer?.isActive ?? false) && _pendingPostId == postId)) {
      return;
    }
    _openTimer?.cancel();
    _pendingPostId = postId;
    _openTimer = Timer(_openDelay, () {
      _pendingPostId = null;
      if (!_hoveringTrigger || !context.mounted) return;
      _showOverlay(
        context: context,
        postId: postId,
        globalPosition: globalPosition,
        mainPostId: mainPostId,
        poUserHash: poUserHash,
      );
    });
  }

  void scheduleClose() {
    _hoveringTrigger = false;
    _openTimer?.cancel();
    _pendingPostId = null;
    _closeTimer?.cancel();
    _closeTimer = Timer(_closeDelay, () {
      if (DesktopInteractionHub.instance.isContextMenuOpen) {
        _deferredCloseAfterPopup = true;
        return;
      }
      if (!_hoveringTrigger && !_hoveringPopover) {
        dismiss();
      }
    });
  }

  void dismiss() {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _pendingPostId = null;
    _hoveringTrigger = false;
    _hoveringPopover = false;
    _deferredCloseAfterPopup = false;
    _activePostId = null;
    if (_entry != null) {
      _entry!.remove();
      _entry = null;
      DesktopInteractionHub.instance.unregisterHoverDismiss(dismiss);
      DesktopInteractionHub.instance
          .unregisterContextMenuClosed(_onContextMenuClosed);
    }
  }

  void _showOverlay({
    required BuildContext context,
    required int postId,
    required Offset globalPosition,
    int? mainPostId,
    String? poUserHash,
  }) {
    dismiss();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlay == null || overlayBox == null) return;

    final viewport = overlayBox.size;
    final anchorRect = Rect.fromCenter(
      center: globalPosition,
      width: 24.0,
      height: 22.0,
    );
    final double width = min(460.0, viewport.width - 24.0);
    final double maxHeight = min(380.0, viewport.height * 0.56);
    final layout = computeAnchoredPopoverLayout(
      viewport: viewport,
      anchor: anchorRect,
      width: width,
      maxHeight: maxHeight,
      placement: PopoverPlacement.below,
      gap: 10.0,
    );

    _activePostId = postId;
    _entry = OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          Positioned(
            left: layout.left,
            top: layout.top,
            child: MouseRegion(
              onEnter: (_) {
                _hoveringPopover = true;
                _deferredCloseAfterPopup = false;
                _closeTimer?.cancel();
              },
              onExit: (_) {
                _hoveringPopover = false;
                scheduleClose();
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 130),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.scale(
                    scale: 0.96 + 0.04 * t,
                    alignment: layout.scaleAlignment,
                    child: child,
                  ),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: layout.width,
                    maxWidth: layout.width,
                    maxHeight: layout.maxHeight,
                  ),
                  child: TelegramPopoverSurface(
                    child: SingleChildScrollView(
                      child: ReferenceCard(
                        postId: postId,
                        mainPostId: mainPostId,
                        poUserHash: poUserHash,
                        isHoverPreview: true,
                        onClose: dismiss,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    overlay.insert(_entry!);
    DesktopInteractionHub.instance.registerHoverDismiss(dismiss);
    DesktopInteractionHub.instance
        .registerContextMenuClosed(_onContextMenuClosed);
  }
}

/// 桌面端外链悬停完整 URL 提示气泡（防未知外链误点，仅鼠标触发）
class HoverLinkTooltipController {
  HoverLinkTooltipController._();

  static final HoverLinkTooltipController instance =
      HoverLinkTooltipController._();

  OverlayEntry? _entry;
  Timer? _timer;
  String? _activeUrl;
  String? _pendingUrl;

  void scheduleShow({
    required BuildContext context,
    required String url,
    required Offset globalPosition,
  }) {
    if (!SettingsService.isDesktopHoverEnabledSafe) return;
    if ((_entry != null && _activeUrl == url) ||
        ((_timer?.isActive ?? false) && _pendingUrl == url)) {
      return;
    }
    _timer?.cancel();
    _pendingUrl = url;
    _timer = Timer(const Duration(milliseconds: 240), () {
      _pendingUrl = null;
      if (!context.mounted) return;
      _show(context: context, url: url, globalPosition: globalPosition);
    });
  }

  void dismiss() {
    _timer?.cancel();
    _pendingUrl = null;
    _activeUrl = null;
    if (_entry != null) {
      _entry!.remove();
      _entry = null;
      DesktopInteractionHub.instance.unregisterHoverDismiss(dismiss);
    }
  }

  void _show({
    required BuildContext context,
    required String url,
    required Offset globalPosition,
  }) {
    dismiss();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlay == null || overlayBox == null) return;

    _activeUrl = url;

    final viewport = overlayBox.size;
    final double maxWidth = min(460.0, viewport.width - 24.0);
    final double left = globalPosition.dx.clamp(12.0, max(12.0, viewport.width - maxWidth - 12.0));
    final double top = (globalPosition.dy + 18.0 + 36.0 > viewport.height)
        ? max(12.0, globalPosition.dy - 40.0)
        : globalPosition.dy + 18.0;

    _entry = OverlayEntry(
      builder: (overlayContext) {
        final theme = Theme.of(overlayContext);
        final isDark = theme.brightness == Brightness.dark;
        return Positioned(
          left: left,
          top: top,
          child: IgnorePointer(
            child: Material(
              elevation: 6.0,
              borderRadius: BorderRadius.circular(8.0),
              color: isDark ? const Color(0xFF282C34) : const Color(0xFF30343B),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10.0,
                    vertical: 5.0,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.link, size: 14.0, color: Colors.white70),
                      const SizedBox(width: 6.0),
                      Flexible(
                        child: Text(
                          url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    overlay.insert(_entry!);
    DesktopInteractionHub.instance.registerHoverDismiss(dismiss);
  }
}

/// 卡片 / 楼层悬停快捷操作项定义
class HoverQuickAction {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const HoverQuickAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
}

/// 桌面端卡片 / 楼层右上角悬停浮现快捷操作栏（严格隔离触屏与设置开关）
class PostHoverActionOverlay extends StatefulWidget {
  final List<HoverQuickAction> actions;
  final Widget child;

  const PostHoverActionOverlay({
    super.key,
    required this.actions,
    required this.child,
  });

  @override
  State<PostHoverActionOverlay> createState() => _PostHoverActionOverlayState();
}

class _PostHoverActionOverlayState extends State<PostHoverActionOverlay> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return MouseRegion(
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (!SettingsService.isDesktopHoverEnabledSafe) return;
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (_hovered) setState(() => _hovered = false);
      },
      child: Stack(
        children: [
          widget.child,
          if (_hovered)
            Positioned(
              top: 6.0,
              right: 8.0,
              child: Material(
                elevation: 3.0,
                borderRadius: BorderRadius.circular(8.0),
                color: (isDark ? const Color(0xFF2B2F36) : Colors.white)
                    .withValues(alpha: 0.94),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8.0),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.35),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2.0,
                    vertical: 1.0,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final action in widget.actions)
                        Tooltip(
                          message: action.tooltip,
                          waitDuration: const Duration(milliseconds: 350),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6.0),
                            onTap: action.onTap,
                            child: Padding(
                              padding: const EdgeInsets.all(5.0),
                              child: Icon(
                                action.icon,
                                size: 15.0,
                                color: theme.iconTheme.color,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 发串 / 回复编辑器桌面端图片拖拽导入 + 剪贴板粘贴图片包装器
class DesktopImageDropTarget extends StatefulWidget {
  final ValueChanged<DesktopImportedImage> onImageImported;
  final TextEditingController? textController;
  final bool acceptDropAnywhere;
  final bool enabled;
  final Widget child;

  const DesktopImageDropTarget({
    super.key,
    required this.onImageImported,
    this.textController,
    this.acceptDropAnywhere = false,
    this.enabled = true,
    required this.child,
  });

  @override
  State<DesktopImageDropTarget> createState() => _DesktopImageDropTargetState();
}

class _DesktopImageDropTargetState extends State<DesktopImageDropTarget> {
  StreamSubscription<DesktopDragEvent>? _dragSub;
  StreamSubscription<DesktopImportedImage>? _webPasteSub;
  bool _isDraggingOver = false;

  @override
  void initState() {
    super.initState();
    _dragSub = DesktopIO.dragEvents.listen(_handleDragEvent);
    _webPasteSub = DesktopIO.webPasteImages.listen(_handleWebPastedImage);
  }

  @override
  void didUpdateWidget(covariant DesktopImageDropTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _isDraggingOver) {
      _isDraggingOver = false;
    }
  }

  @override
  void dispose() {
    _dragSub?.cancel();
    _webPasteSub?.cancel();
    super.dispose();
  }

  bool _canAcceptInput() {
    if (!widget.enabled || !mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final rootNav = Navigator.maybeOf(context, rootNavigator: true);
    if (route != null &&
        rootNav != null &&
        route.navigator != rootNav &&
        rootNav.canPop()) {
      return false;
    }
    return true;
  }

  bool _isPositionInside(Offset globalPos) {
    if (widget.acceptDropAnywhere) return true;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return false;
    final local = box.globalToLocal(globalPos);
    return (Offset.zero & box.size).contains(local);
  }

  void _handleWebPastedImage(DesktopImportedImage image) {
    if (!_canAcceptInput()) return;
    // 仅当本编辑器或其子树持有焦点（或处于独立弹窗/全页发串）时接收粘贴
    final primaryFocus = FocusManager.instance.primaryFocus;
    final focusCtx = primaryFocus?.context;
    bool belongsToMe = widget.acceptDropAnywhere;
    if (!belongsToMe && focusCtx != null) {
      focusCtx.visitAncestorElements((ancestor) {
        if (ancestor == context) {
          belongsToMe = true;
          return false;
        }
        return true;
      });
    }
    if (!belongsToMe) return;
    widget.onImageImported(image);
    showToast('已从剪贴板粘贴图片');
  }

  Future<void> _handleDragEvent(DesktopDragEvent event) async {
    if (!_canAcceptInput()) {
      if (mounted && _isDraggingOver) {
        setState(() => _isDraggingOver = false);
      }
      return;
    }
    switch (event.type) {
      case DesktopDragEventType.enter:
      case DesktopDragEventType.over:
        final inside = _isPositionInside(event.position);
        if (inside != _isDraggingOver) {
          setState(() => _isDraggingOver = inside);
        }
        break;
      case DesktopDragEventType.leave:
        if (_isDraggingOver) {
          setState(() => _isDraggingOver = false);
        }
        break;
      case DesktopDragEventType.drop:
        final inside = _isPositionInside(event.position);
        if (_isDraggingOver) {
          setState(() => _isDraggingOver = false);
        }
        if (!inside) return;

        if (event.images.isNotEmpty) {
          final first = event.images.first;
          widget.onImageImported(first);
          showToast('已添加图片：${first.name ?? '拖拽图片'}');
          return;
        }

        if (event.paths.isNotEmpty) {
          final imagePath = event.paths.firstWhere(
            isSupportedImagePath,
            orElse: () => '',
          );
          if (imagePath.isEmpty) {
            showToast('仅支持拖入图片文件（PNG / JPG / GIF / WebP / BMP）');
            return;
          }
          try {
            final raw = await readLocalFileBytes(imagePath);
            final name = p.basename(imagePath);
            final normalized = await normalizeUploadImageBytes(
              raw,
              filenameHint: name,
            );
            if (normalized == null) {
              showToast('无法解析拖入的图片文件');
              return;
            }
            if (!mounted) return;
            widget.onImageImported(DesktopImportedImage(
              bytes: normalized,
              path: imagePath,
              name: name,
            ));
            showToast('已添加图片：$name');
          } catch (e) {
            showToast('读取拖入图片失败：$e');
          }
        }
        break;
    }
  }

  Future<void> _handlePasteIntent(PasteTextIntent intent) async {
    if (!_canAcceptInput()) return;
    final pastedImage = await DesktopIO.readClipboardImage();
    if (!_canAcceptInput()) return;
    if (pastedImage != null) {
      widget.onImageImported(pastedImage);
      showToast('已从剪贴板粘贴图片');
      return;
    }

    // 剪贴板无图片时，执行标准纯文本粘贴到当前聚焦的 EditableText
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;

    final focusCtx = FocusManager.instance.primaryFocus?.context;
    EditableTextState? editableState;
    if (focusCtx != null && focusCtx.mounted) {
      if (focusCtx is StatefulElement && focusCtx.state is EditableTextState) {
        editableState = focusCtx.state as EditableTextState;
      } else {
        editableState = focusCtx.findAncestorStateOfType<EditableTextState>();
      }
    }
    if (editableState != null) {
      final value = editableState.textEditingValue;
      final selection = value.selection;
      if (selection.isValid) {
        final newText = value.text.replaceRange(
          selection.start,
          selection.end,
          text,
        );
        editableState.userUpdateTextEditingValue(
          TextEditingValue(
            text: newText,
            selection: TextSelection.collapsed(
              offset: selection.start + text.length,
            ),
          ),
          SelectionChangedCause.keyboard,
        );
        return;
      }
    }
    final fallbackCtrl = widget.textController;
    if (fallbackCtrl != null) {
      final value = fallbackCtrl.value;
      final start = value.selection.isValid
          ? value.selection.start
          : value.text.length;
      final end =
          value.selection.isValid ? value.selection.end : value.text.length;
      final newText = value.text.replaceRange(start, end, text);
      fallbackCtrl.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: start + text.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Actions(
      actions: widget.enabled
          ? <Type, Action<Intent>>{
              PasteTextIntent: CallbackAction<PasteTextIntent>(
                onInvoke: (intent) {
                  unawaited(_handlePasteIntent(intent));
                  return null;
                },
              ),
            }
          : const <Type, Action<Intent>>{},
      child: Stack(
        children: [
          widget.child,
          if (_isDraggingOver)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10.0),
                    border: Border.all(
                      color: theme.colorScheme.primary,
                      width: 2.0,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14.0,
                        vertical: 8.0,
                      ),
                      decoration: BoxDecoration(
                        color: theme.cardColor.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(20.0),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x26000000),
                            blurRadius: 10.0,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 18.0,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 6.0),
                          Text(
                            '松开鼠标以添加图片',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
