import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/desktop_interaction.dart';

/// 锚定气泡面板的优先弹出方位
enum PopoverPlacement {
  /// 优先弹出在触发按钮上方（底部输入框工具栏按钮）
  above,

  /// 优先弹出在触发按钮下方（顶部标题栏按钮）
  below,

  /// 优先弹出在触发按钮右侧（左侧常驻导航栏按钮）
  right,
}

/// 气泡面板布局计算结果
class AnchoredPopoverLayout {
  final double left;
  final double top;
  final double width;
  final double maxHeight;
  final Alignment scaleAlignment;

  const AnchoredPopoverLayout({
    required this.left,
    required this.top,
    required this.width,
    required this.maxHeight,
    required this.scaleAlignment,
  });
}

/// 计算锚定气泡面板在视口中的安全位置（自动翻转与防越界裁切）
AnchoredPopoverLayout computeAnchoredPopoverLayout({
  required Size viewport,
  required Rect anchor,
  required double width,
  required double maxHeight,
  PopoverPlacement placement = PopoverPlacement.above,
  double margin = 12.0,
  double gap = 8.0,
}) {
  final safeWidth = min(width, max(200.0, viewport.width - margin * 2));
  final maxViewportHeight = max(160.0, viewport.height - margin * 2);

  if (placement == PopoverPlacement.right) {
    final spaceRight = viewport.width - anchor.right - gap - margin;
    final spaceLeft = anchor.left - gap - margin;
    final placeRight = spaceRight >= safeWidth || spaceRight >= spaceLeft;

    final double left = placeRight
        ? min(anchor.right + gap, viewport.width - safeWidth - margin)
        : max(margin, anchor.left - gap - safeWidth);

    final resolvedHeight = min(maxHeight, maxViewportHeight);
    final double top = anchor.top
        .clamp(margin, max(margin, viewport.height - resolvedHeight - margin))
        .toDouble();

    return AnchoredPopoverLayout(
      left: left
          .clamp(margin, max(margin, viewport.width - safeWidth - margin))
          .toDouble(),
      top: top,
      width: safeWidth,
      maxHeight: resolvedHeight,
      scaleAlignment: placeRight ? Alignment.topLeft : Alignment.topRight,
    );
  }

  final spaceAbove = max(0.0, anchor.top - gap - margin);
  final spaceBelow = max(0.0, viewport.height - anchor.bottom - gap - margin);

  final bool placeAbove;
  if (placement == PopoverPlacement.above) {
    placeAbove = spaceAbove >= min(maxHeight, 240.0) || spaceAbove >= spaceBelow;
  } else {
    placeAbove = !(spaceBelow >= min(maxHeight, 220.0) || spaceBelow >= spaceAbove);
  }

  final availableVertical = placeAbove ? spaceAbove : spaceBelow;
  final resolvedMaxHeight = min(maxHeight, max(160.0, min(availableVertical, maxViewportHeight)));

  // 水平方向优先与触发按钮右对齐（或居中对齐），并严格限制在视口内
  final preferredLeft = (anchor.right > viewport.width * 0.6)
      ? anchor.right - safeWidth
      : anchor.center.dx - safeWidth / 2;
  final left = preferredLeft
      .clamp(
        margin,
        max(margin, viewport.width - safeWidth - margin),
      )
      .toDouble();

  final double top = placeAbove
      ? max(margin, anchor.top - gap - resolvedMaxHeight)
      : min(anchor.bottom + gap, max(margin, viewport.height - resolvedMaxHeight - margin));

  final horizontalFraction = safeWidth > 0
      ? ((anchor.center.dx - left) / safeWidth * 2 - 1)
          .clamp(-1.0, 1.0)
          .toDouble()
      : 0.0;

  return AnchoredPopoverLayout(
    left: left,
    top: top,
    width: safeWidth,
    maxHeight: resolvedMaxHeight,
    scaleAlignment: Alignment(horizontalFraction, placeAbove ? 1.0 : -1.0),
  );
}

/// Telegram 风格统一浮层容器外观（圆角、轻描边、柔和阴影，兼容明暗主题）
class TelegramPopoverSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;

  const TelegramPopoverSurface({
    super.key,
    required this.child,
    this.borderRadius = 12.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = theme.dialogTheme.backgroundColor ?? theme.cardColor;
    final borderColor = theme.dividerColor.withValues(alpha: isDark ? 0.45 : 0.35);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
            blurRadius: 22.0,
            offset: const Offset(0.0, 8.0),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 6.0,
            offset: const Offset(0.0, 2.0),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Material(
          color: bgColor,
          type: MaterialType.canvas,
          child: child,
        ),
      ),
    );
  }
}

/// 在指定锚点组件附近弹出 Telegram 风格悬浮气泡面板（无全屏暗色遮罩，点击外部或按 Esc 立即关闭）
Future<T?> showAnchoredPopover<T>({
  required BuildContext anchorContext,
  required WidgetBuilder builder,
  double width = 360.0,
  double maxHeight = 440.0,
  PopoverPlacement placement = PopoverPlacement.above,
  bool matchAnchorHeight = false,
  double gap = 8.0,
}) {
  final renderBox = anchorContext.findRenderObject() as RenderBox?;
  final overlay =
      Navigator.of(anchorContext, rootNavigator: true).overlay;
  final overlayBox = overlay?.context.findRenderObject() as RenderBox?;

  Rect anchorRect;
  Size viewport;

  if (renderBox != null && renderBox.hasSize && overlayBox != null) {
    final topLeft = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    anchorRect = topLeft & renderBox.size;
    viewport = overlayBox.size;
  } else {
    viewport = MediaQuery.sizeOf(anchorContext);
    anchorRect = Rect.fromCenter(
      center: Offset(viewport.width / 2, viewport.height / 2),
      width: 40.0,
      height: 40.0,
    );
  }

  final layout = computeAnchoredPopoverLayout(
    viewport: viewport,
    anchor: anchorRect,
    width: width,
    maxHeight: maxHeight,
    placement: placement,
    gap: gap,
  );

  return showGeneralDialog<T>(
    context: anchorContext,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(anchorContext).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final Widget content = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: layout.width,
          maxWidth: layout.width,
          maxHeight: layout.maxHeight,
          minHeight: matchAnchorHeight ? layout.maxHeight : 0.0,
        ),
        child: TelegramPopoverSurface(
          child: Builder(builder: builder),
        ),
      );

      // 若是顶部弹出且内容高度自适应，底部紧贴锚点上方而非浮在最顶端
      final bool pinBottom = layout.scaleAlignment.y > 0.0;
      return Stack(
        children: [
          Positioned(
            left: layout.left,
            top: pinBottom ? null : layout.top,
            bottom: pinBottom
                ? max(12.0, viewport.height - anchorRect.top + gap)
                : null,
            child: content,
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          alignment: layout.scaleAlignment,
          child: child,
        ),
      );
    },
  );
}

/// 仿 Telegram Desktop 的「鼠标悬停预览 + 点击展开/常驻」触发器
///
/// - 鼠标悬停 [hoverDelay] 后自动弹出轻量悬浮气泡，鼠标移入气泡保持显示，移出两者后延迟关闭；
/// - 点击按钮时立即收起悬停预览并触发 [onTap]（大屏展开右侧常驻栏，中屏固定弹出气泡）；
/// - 触屏设备不触发悬停预览，保持纯粹点击交互。
class TelegramHoverPopoverTrigger extends StatefulWidget {
  final bool enableHoverPeek;
  final double popoverWidth;
  final double popoverMaxHeight;
  final PopoverPlacement placement;
  final Duration hoverDelay;
  final Duration dismissDelay;
  final Widget Function(BuildContext context, VoidCallback dismiss)
      popoverBuilder;
  final Widget Function(BuildContext context, bool isPeeking) childBuilder;

  const TelegramHoverPopoverTrigger({
    super.key,
    required this.enableHoverPeek,
    required this.popoverBuilder,
    required this.childBuilder,
    this.popoverWidth = 360.0,
    this.popoverMaxHeight = 400.0,
    this.placement = PopoverPlacement.above,
    this.hoverDelay = const Duration(milliseconds: 240),
    this.dismissDelay = const Duration(milliseconds: 240),
  });

  @override
  State<TelegramHoverPopoverTrigger> createState() =>
      TelegramHoverPopoverTriggerState();
}

class TelegramHoverPopoverTriggerState
    extends State<TelegramHoverPopoverTrigger> {
  OverlayEntry? _entry;
  Timer? _openTimer;
  Timer? _closeTimer;
  bool _hoveringTrigger = false;
  bool _hoveringPopover = false;

  bool get isPeeking => _entry != null;

  void dismissPeek({bool notify = true}) {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _hoveringPopover = false;
    if (_entry != null) {
      _entry!.remove();
      _entry = null;
      DesktopInteractionHub.instance.unregisterHoverDismiss(dismissPeek);
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
      if (notify && mounted) setState(() {});
    }
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        _entry != null) {
      dismissPeek();
      return true;
    }
    return false;
  }

  void _scheduleOpen() {
    if (!widget.enableHoverPeek || _entry != null) return;
    _closeTimer?.cancel();
    _openTimer?.cancel();
    _openTimer = Timer(widget.hoverDelay, () {
      if (!mounted || !_hoveringTrigger || !widget.enableHoverPeek) return;
      _showPeekOverlay();
    });
  }

  void _scheduleClose() {
    _openTimer?.cancel();
    _closeTimer?.cancel();
    _closeTimer = Timer(widget.dismissDelay, () {
      if (!_hoveringTrigger && !_hoveringPopover) {
        dismissPeek();
      }
    });
  }

  void _showPeekOverlay() {
    if (!mounted || _entry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final renderBox = context.findRenderObject() as RenderBox?;
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (overlay == null ||
        renderBox == null ||
        !renderBox.hasSize ||
        overlayBox == null) {
      return;
    }

    final topLeft = renderBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final anchorRect = topLeft & renderBox.size;
    final viewport = overlayBox.size;
    final layout = computeAnchoredPopoverLayout(
      viewport: viewport,
      anchor: anchorRect,
      width: widget.popoverWidth,
      maxHeight: widget.popoverMaxHeight,
      placement: widget.placement,
      gap: 8.0,
    );
    final bool pinBottom = layout.scaleAlignment.y > 0.0;

    _entry = OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          Positioned(
            left: layout.left,
            top: pinBottom ? null : layout.top,
            bottom: pinBottom
                ? max(12.0, viewport.height - anchorRect.top + 8.0)
                : null,
            child: MouseRegion(
              onEnter: (_) {
                _hoveringPopover = true;
                _closeTimer?.cancel();
              },
              onExit: (_) {
                _hoveringPopover = false;
                _scheduleClose();
              },
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.scale(
                    scale: 0.95 + 0.05 * t,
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
                    child: widget.popoverBuilder(overlayContext, dismissPeek),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    overlay.insert(_entry!);
    DesktopInteractionHub.instance.registerHoverDismiss(dismissPeek);
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant TelegramHoverPopoverTrigger oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enableHoverPeek && _entry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => dismissPeek());
    }
  }

  @override
  void deactivate() {
    dismissPeek(notify: false);
    super.deactivate();
  }

  @override
  void dispose() {
    dismissPeek(notify: false);
    DesktopInteractionHub.instance.unregisterHoverDismiss(dismissPeek);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        _hoveringTrigger = true;
        _scheduleOpen();
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        _hoveringTrigger = false;
        _scheduleClose();
      },
      child: widget.childBuilder(context, isPeeking),
    );
  }
}

/// Telegram 风格右键上下文菜单项
class CursorContextMenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isDestructive;
  final bool dividerBefore;

  const CursorContextMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isDestructive = false,
    this.dividerBefore = false,
  });
}

/// 在鼠标右键点击位置直接弹出 Telegram 风格快捷上下文菜单（无暗色全屏遮罩）
Future<void> showCursorContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  String? header,
  required List<CursorContextMenuItem> items,
  double width = 228.0,
}) async {
  if (items.isEmpty) return;

  final viewport = MediaQuery.sizeOf(context);
  const double margin = 10.0;
  final safeWidth = min(width, max(180.0, viewport.width - margin * 2));
  // 估算菜单高度用于翻转计算
  final dividerCount = items.where((e) => e.dividerBefore).length;
  final estimatedHeight = min(
    viewport.height - margin * 2,
    (header != null ? 36.0 : 8.0) + items.length * 38.0 + dividerCount * 9.0 + 12.0,
  );

  final placeRight = globalPosition.dx + safeWidth + margin <= viewport.width;
  final placeBelow = globalPosition.dy + estimatedHeight + margin <= viewport.height;

  final left = (placeRight
          ? globalPosition.dx
          : globalPosition.dx - safeWidth)
      .clamp(margin, max(margin, viewport.width - safeWidth - margin))
      .toDouble();
  final top = (placeBelow
          ? globalPosition.dy
          : globalPosition.dy - estimatedHeight)
      .clamp(margin, max(margin, viewport.height - estimatedHeight - margin))
      .toDouble();

  final scaleAlignment = Alignment(
    placeRight ? -1.0 : 1.0,
    placeBelow ? -1.0 : 1.0,
  );

  final hub = DesktopInteractionHub.instance;
  hub.pushContextMenu();
  final CursorContextMenuItem? selected;
  try {
    selected = await showGeneralDialog<CursorContextMenuItem>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        final theme = Theme.of(dialogContext);
        final dangerColor = theme.brightness == Brightness.dark
            ? Colors.red.shade300
            : Colors.red.shade700;

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: safeWidth,
                  maxWidth: safeWidth,
                  maxHeight: max(160.0, viewport.height - margin * 2),
                ),
                child: TelegramPopoverSurface(
                  borderRadius: 10.0,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 6.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (header != null) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                                14.0, 4.0, 14.0, 6.0),
                            child: Text(
                              header,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.hintColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const Divider(height: 1.0, thickness: 0.8),
                          const SizedBox(height: 2.0),
                        ],
                        for (final item in items) ...[
                          if (item.dividerBefore)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 4.0),
                              child: Divider(height: 1.0, thickness: 0.8),
                            ),
                          InkWell(
                            onTap: () => Navigator.of(dialogContext).pop(item),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14.0,
                                vertical: 9.0,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    item.icon,
                                    size: 18.0,
                                    color: item.isDestructive
                                        ? dangerColor
                                        : theme.iconTheme.color,
                                  ),
                                  const SizedBox(width: 12.0),
                                  Expanded(
                                    child: Text(
                                      item.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        color: item.isDestructive
                                            ? dangerColor
                                            : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.93, end: 1.0).animate(curved),
            alignment: scaleAlignment,
            child: child,
          ),
        );
      },
    );
  } finally {
    hub.popContextMenu();
  }

  selected?.onTap();
}
