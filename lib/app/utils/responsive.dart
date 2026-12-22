import 'package:flutter/material.dart';

/// 响应式断点与多端布局辅助工具（手机 / 安卓平板 / H5 / 桌面端）
abstract class AppResponsive {
  /// 手机竖屏 / 窄屏 H5 最大宽度
  static const double compactMaxWidth = 600.0;

  /// 支持左右「主从分栏」的最小窗口宽度（平板横屏、折叠屏展开、桌面端、宽屏 H5）
  static const double splitViewMinWidth = 760.0;

  /// 常驻左侧导航栏自动展开的推荐最小宽度
  static const double dockedSidebarMinWidth = 840.0;

  /// 单栏模式下串详情舒适阅读最大宽度
  static const double threadMaxReadingWidth = 880.0;

  /// 多列瀑布流模式下列表区域舒适阅读最大总宽度（两侧留白，避免铺满超宽屏导致信息过载）
  static const double waterfallMaxContentWidth = 1080.0;

  /// 设置与二级列表页面的最大居中宽度
  static const double settingsMaxWidth = 760.0;

  /// 弹窗默认最大宽度
  static const double dialogMaxWidth = 520.0;

  /// 宽屏单栏发串悬浮窗最大宽度
  static const double composerDialogMaxWidth = 640.0;

  /// 宽屏双栏发串弹窗最大宽度（左编辑区 + 右侧表情/工具常驻栏，仿 Telegram Desktop）
  static const double wideComposerDualPaneMaxWidth = 980.0;

  /// 允许发串弹窗/独立编辑页自动展开左右双栏的最小窗口宽度
  static const double wideComposerDualPaneMinWidth = 900.0;

  /// 主从分栏右侧允许展开 Telegram 风格独立表情/工具侧边栏（第 4 栏）的最小窗口宽度
  static const double dockedPanelMinWidth = 1120.0;

  /// Telegram 风格右侧常驻表情/工具面板宽度
  static const double rightPanelWidth = 348.0;

  /// 锚定悬浮气泡面板（Popover）默认宽度与最大高度
  static const double popoverWidth = 360.0;
  static const double popoverMaxHeight = 440.0;

  static bool isCompactWidth(double width) => width < compactMaxWidth;

  static bool canUseSplitView(double width) => width >= splitViewMinWidth;

  static bool useDockedSidebar(double width) => width >= splitViewMinWidth;

  static bool canUseDualPaneComposer(double width) =>
      width >= wideComposerDualPaneMinWidth;

  static bool canDockRightPanel(double width) => width >= dockedPanelMinWidth;

  static bool isCompact(BuildContext context) =>
      isCompactWidth(MediaQuery.sizeOf(context).width);

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= splitViewMinWidth;

  static bool canDockRightPanelInContext(BuildContext context) =>
      canDockRightPanel(MediaQuery.sizeOf(context).width);

  /// 计算瀑布流列数（基于居中限宽后的有效宽度，默认控制在 2～3 列，最多不超过 4 列）
  static int waterfallColumns({
    required double availableWidth,
    required double maxCardWidth,
  }) {
    if (availableWidth < compactMaxWidth - 40.0) {
      return 1;
    }
    final effectiveWidth = availableWidth > waterfallMaxContentWidth
        ? waterfallMaxContentWidth
        : availableWidth;
    final safeCardWidth = maxCardWidth.clamp(260.0, 640.0);
    return (effectiveWidth / safeCardWidth).floor().clamp(2, 4);
  }
}

/// 二级页面（设置、草稿箱、黑名单、饼干管理、备份等）在平板/桌面/宽屏 H5 下的居中限宽容器
class ResponsivePageBody extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ResponsivePageBody({
    super.key,
    required this.child,
    this.maxWidth = AppResponsive.settingsMaxWidth,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= maxWidth + 32.0) {
          return child;
        }
        final theme = Theme.of(context);
        return ColoredBox(
          color: theme.scaffoldBackgroundColor,
          child: Center(
            child: Container(
              constraints: BoxConstraints(maxWidth: maxWidth),
              decoration: BoxDecoration(
                color: theme.cardColor,
                border: Border.symmetric(
                  vertical: BorderSide(
                    color: theme.dividerColor.withValues(alpha: 0.25),
                    width: 1.0,
                  ),
                ),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
