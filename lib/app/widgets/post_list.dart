import 'package:anchor_scroll_controller/anchor_scroll_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../modules/post_list.dart';
import '../utils/extensions.dart';
import 'listenable.dart';
import 'size.dart';

class PostHeader extends StatelessWidget {
  final List<Widget> children;

  const PostHeader({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 5.0,
        runSpacing: 5.0,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      );
}

class PostListHeader extends StatelessWidget {
  final ValueChanged<Size>? onSize;

  final Widget child;

  const PostListHeader({super.key, this.onSize, required this.child});

  @override
  Widget build(BuildContext context) => ChildSizeNotifier(
        builder: (context, size, _) {
          WidgetsBinding.instance
              .addPostFrameCallback((timeStamp) => onSize?.call(size));

          return Material(elevation: 2.0, child: child);
        },
      );
}

class PostListScrollController extends AnchorScrollController {
  static const double _pageSwitchHysteresisOffset = 48.0;

  final ValueGetter<double>? getInitialScrollOffset;

  final PostListController? _pageTrackingController;

  final Map<int, AnchorItemWrapperState> _trackedItems = {};

  double? _lastTrackedPageOffset;

  @override
  double get initialScrollOffset =>
      getInitialScrollOffset?.call() ?? super.initialScrollOffset;

  PostListScrollController(
      {this.getInitialScrollOffset,
      super.initialScrollOffset,
      super.getAnchorOffset,
      super.onIndexChanged})
      : _pageTrackingController = null;

  PostListScrollController._withPageTracking(
      {required PostListController controller,
      this.getInitialScrollOffset,
      super.getAnchorOffset})
      : _pageTrackingController = controller;

  factory PostListScrollController.fromPostListController(
          PostListController controller) =>
      PostListScrollController._withPageTracking(
        controller: controller,
        getInitialScrollOffset: () =>
            SettingsService.to.isEffectiveAutoHideAppBar
                ? -controller.appBarHeight
                : 0.0,
        getAnchorOffset: () => SettingsService.to.isEffectiveAutoHideAppBar
            ? controller.appBarHeight
            : 0.0,
      );

  @override
  void addItem(int index, AnchorItemWrapperState state) {
    _trackedItems[index] = state;
    super.addItem(index, state);
  }

  @override
  void removeItem(int index) {
    _trackedItems.remove(index);
    super.removeItem(index);
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    _updateTrackedPage();
  }

  /// 在多列瀑布流与单列列表中确定性地解析当前所在页码：
  /// 遍历所有已挂载项（不依赖 `_itemMap` 的回收插入顺序），按横跨视口顶线的列数投票，
  /// 并在相邻页接缝处施加滞回阈值，避免 2-4 列交错滚动时页码来回抖动。
  void _updateTrackedPage() {
    final target = _pageTrackingController;
    if (target == null || positions.length != 1 || _trackedItems.isEmpty) {
      return;
    }

    final position = this.position;
    final scrollOffset = position.pixels;
    if (scrollOffset < position.minScrollExtent ||
        scrollOffset > position.maxScrollExtent) {
      return;
    }

    final anchor = anchorOffset ?? 0.0;
    final Map<int, int> pageCounts = <int, int>{};
    int? nearestPage;
    double nearestDistance = double.infinity;

    for (final entry in _trackedItems.entries) {
      final state = entry.value;
      if (!state.mounted) continue;
      final renderObject = state.context.findRenderObject();
      if (renderObject is! RenderBox ||
          !renderObject.attached ||
          !renderObject.hasSize) {
        continue;
      }
      final viewport = RenderAbstractViewport.maybeOf(renderObject);
      if (viewport == null) continue;

      final revealed = viewport.getOffsetToReveal(renderObject, 0.0);
      final top = revealed.offset - anchor;
      final bottom = top + revealed.rect.height;
      final page = entry.key.pageFromPostIndex;
      if (page <= 0) continue;

      if (top <= scrollOffset && bottom > scrollOffset) {
        pageCounts[page] = (pageCounts[page] ?? 0) + 1;
      } else {
        final dist = scrollOffset < top
            ? (top - scrollOffset)
            : (scrollOffset - bottom);
        if (dist < nearestDistance ||
            (dist == nearestDistance &&
                nearestPage != null &&
                page < nearestPage)) {
          nearestDistance = dist;
          nearestPage = page;
        }
      }
    }

    int? resolvedPage;
    if (pageCounts.isNotEmpty) {
      final currentPage = target.page;
      final currentCount = pageCounts[currentPage] ?? 0;

      int bestPage = pageCounts.keys.first;
      int bestCount = pageCounts[bestPage]!;
      for (final entry in pageCounts.entries) {
        if (entry.value > bestCount ||
            (entry.value == bestCount && entry.key < bestPage)) {
          bestPage = entry.key;
          bestCount = entry.value;
        }
      }

      if (currentCount == 0) {
        resolvedPage = bestPage;
      } else if (bestPage != currentPage &&
          bestCount > currentCount &&
          (_lastTrackedPageOffset == null ||
              (scrollOffset - _lastTrackedPageOffset!).abs() >=
                  _pageSwitchHysteresisOffset)) {
        resolvedPage = bestPage;
      } else {
        resolvedPage = currentPage;
      }
    } else if (nearestPage != null && nearestDistance <= 24.0) {
      resolvedPage = nearestPage;
    }

    if (resolvedPage != null && resolvedPage != target.page) {
      _lastTrackedPageOffset = scrollOffset;
      target.page = resolvedPage;
    }
  }

  @override
  void dispose() {
    _trackedItems.clear();
    super.dispose();
  }
}

typedef PostListScrollViewBuilder = Widget Function(BuildContext context,
    PostListScrollController scrollController, int refresh);

class PostListScrollView extends StatefulWidget {
  final PostListController controller;

  /// 不为`null`时需要自行设置 [controller] 的`scrollController`为这个 [scrollController]
  final PostListScrollController? scrollController;

  final VoidCallback? onRefresh;

  final PostListScrollViewBuilder builder;

  const PostListScrollView(
      {super.key,
      required this.controller,
      this.scrollController,
      this.onRefresh,
      required this.builder});

  @override
  State<PostListScrollView> createState() => _PostListScrollViewState();
}

class _PostListScrollViewState extends State<PostListScrollView> {
  late PostListScrollController _scrollController;

  int _refresh = 0;

  void _addRefresh() {
    widget.onRefresh?.call();

    _refresh++;
  }

  void _setScrollDirection() {
    if (_scrollController.hasClients) {
      PostListController.scrollDirection =
          _scrollController.position.userScrollDirection;
    }
  }

  void _setScrollController() => _scrollController = widget.scrollController ??
      PostListScrollController.fromPostListController(widget.controller);

  @override
  void initState() {
    super.initState();

    _setScrollController();
    _scrollController.addListener(_setScrollDirection);

    if (widget.scrollController == null) {
      widget.controller.scrollController = _scrollController;
    }
    widget.controller.addListener(_addRefresh);
  }

  @override
  void didUpdateWidget(covariant PostListScrollView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final bool controllerChanged = widget.controller != oldWidget.controller;
    final bool scrollControllerChanged =
        widget.scrollController != oldWidget.scrollController;
    final bool needsRecreateInternalScrollController =
        controllerChanged && widget.scrollController == null;

    if (controllerChanged) {
      oldWidget.controller.removeListener(_addRefresh);
    }

    if (scrollControllerChanged || needsRecreateInternalScrollController) {
      _scrollController.removeListener(_setScrollDirection);
      if (oldWidget.scrollController == null) {
        if (oldWidget.controller.scrollController == _scrollController) {
          oldWidget.controller.scrollController = null;
        }
        _scrollController.dispose();
      }

      _setScrollController();
      _scrollController.addListener(_setScrollDirection);
      if (widget.scrollController == null) {
        widget.controller.scrollController = _scrollController;
      }
    }

    if (controllerChanged) {
      widget.controller.addListener(_addRefresh);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_addRefresh);
    _scrollController.removeListener(_setScrollDirection);
    if (widget.scrollController == null) {
      if (widget.controller.scrollController == _scrollController) {
        widget.controller.scrollController = null;
      }
      _scrollController.dispose();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenBuilder(
      listenable: widget.controller,
      builder: (context, child) =>
          widget.builder(context, _scrollController, _refresh));
}

class PostListWithTabBarOrHeader extends StatelessWidget {
  final PostListController controller;

  final ValueGetter<double>? tabBarHeight;

  final Widget? tabBar;

  final ValueGetter<double>? headerHeight;

  final Widget? header;

  final Widget postList;

  const PostListWithTabBarOrHeader(
      {super.key,
      required this.controller,
      this.tabBarHeight,
      this.tabBar,
      this.headerHeight,
      this.header,
      required this.postList})
      : assert((tabBarHeight != null && tabBar != null) ||
            (tabBarHeight == null && tabBar == null)),
        assert((headerHeight != null && header != null) ||
            (headerHeight == null && header == null));

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final theme = Theme.of(context);
    final dumb = false.obs;

    final Widget? tabBarWidget = tabBar != null
        ? Material(
            elevation:
                theme.appBarTheme.elevation ?? PostListAppBar.defaultElevation,
            color: theme.primaryColor,
            child: tabBar,
          )
        : null;

    return Stack(
      children: [
        (tabBarWidget != null || header != null)
            ? Obx(
                () {
                  // 为了 Obx 不崩溃
                  dumb.value;

                  return Padding(
                    padding: EdgeInsets.only(
                        top: (tabBarHeight?.call() ?? 0.0) +
                            (headerHeight?.call() ?? 0.0)),
                    child: postList,
                  );
                },
              )
            : postList,
        if (header != null)
          Obx(
            () => Positioned(
              left: 0.0,
              top: (settings.isEffectiveAutoHideAppBarRx
                      ? controller.appBarHeight
                      : 0.0) +
                  (tabBarHeight?.call() ?? 0.0),
              right: 0.0,
              child: header!,
            ),
          ),
        if (tabBarWidget != null)
          Obx(
            () => settings.isEffectiveAutoHideAppBarRx
                ? Positioned(
                    left: 0.0,
                    top: controller.appBarHeight,
                    right: 0.0,
                    child: tabBarWidget,
                  )
                : tabBarWidget,
          ),
      ],
    );
  }
}
