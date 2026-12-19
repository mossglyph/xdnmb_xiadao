import 'dart:math';

import 'package:flutter/material.dart';

class PageViewTabBar extends StatefulWidget implements PreferredSizeWidget {
  static const animationDuration = kTabScrollDuration;

  static const double height = _height + indicatorWeight;

  static const double indicatorWeight = 2.0;

  static const double _height = 46.0;

  final PageController pageController;

  final int initialIndex;

  final Color? indicatorColor;

  /// [PageViewTabBar] 的 index 变化时调用，参数是 index
  final ValueChanged<int> onIndex;

  final List<Widget> tabs;

  @override
  Size get preferredSize {
    double maxHeight = _height;
    for (final item in tabs) {
      if (item is PreferredSizeWidget) {
        maxHeight = max(item.preferredSize.height, maxHeight);
      }
    }

    return Size.fromHeight(maxHeight + indicatorWeight);
  }

  const PageViewTabBar(
      {super.key,
      required this.pageController,
      required this.initialIndex,
      this.indicatorColor,
      required this.onIndex,
      required this.tabs});

  @override
  State<PageViewTabBar> createState() => _PageViewTabBarState();
}

class _PageViewTabBarState extends State<PageViewTabBar>
    with SingleTickerProviderStateMixin {
  late final TabController _controller;

  void _onIndex() => widget.onIndex(_controller.index);

  void _setController() {
    if (!_controller.indexIsChanging) {
      final page = widget.pageController.page;
      if (page != null) {
        final index = page.truncateToDouble();
        if (index == page) {
          _controller.index = index.toInt();
          _controller.offset = 0.0;
        } else {
          if ((page - _controller.index).abs() >= 1.0) {
            _controller.index = page.round();
          }
          _controller.offset = (page - _controller.index).clamp(-1.0, 1.0);
        }
      }
    }
  }

  @override
  void initState() {
    super.initState();

    _controller = TabController(
        initialIndex: widget.initialIndex,
        animationDuration: PageViewTabBar.animationDuration,
        length: widget.tabs.length,
        vsync: this);

    widget.pageController.addListener(_setController);
    _controller.addListener(_onIndex);
  }

  @override
  void didUpdateWidget(covariant PageViewTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.pageController != oldWidget.pageController) {
      oldWidget.pageController.removeListener(_setController);
      widget.pageController.addListener(_setController);
    }
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_setController);
    _controller.removeListener(_onIndex);
    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TabBar(
      controller: _controller,
      indicatorColor: widget.indicatorColor,
      indicatorWeight: PageViewTabBar.indicatorWeight,
      tabs: widget.tabs);
}
