import 'dart:async';

import 'package:easy_refresh/easy_refresh.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/user.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/exception.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import 'desktop_interactions.dart';
import 'listenable.dart';
import 'loading.dart';
import 'post_list_scope.dart';

class _MinHeightIndicator extends StatelessWidget {
  static const double _minHeight = 90.0;

  final Widget? child;

  // ignore: unused_element
  const _MinHeightIndicator({this.child});

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(
            minHeight: _minHeight + MediaQuery.paddingOf(context).bottom),
        child: child,
      );
}

class _BiListViewRefreshHeader extends MaterialHeader {
  final PostListController postListController;

  const _BiListViewRefreshHeader(
      {required this.postListController, super.clamping});

  @override
  Widget build(BuildContext context, IndicatorState state) {
    final settings = SettingsService.to;
    final inSplitPane = PostListScope.isInSplitPane(context);

    if (inSplitPane) {
      return super.build(context, state);
    }

    return Obx(() => settings.isEffectiveAutoHideAppBarRx
        ? Padding(
            padding: EdgeInsets.only(top: postListController.appBarHeight),
            child: super.build(context, state),
          )
        : super.build(context, state));
  }
}

class _BiListViewHeader extends StatelessWidget {
  // ignore: unused_element
  const _BiListViewHeader();

  @override
  Widget build(BuildContext context) {
    if (PostListScope.isInSplitPane(context)) {
      return const SizedBox.shrink();
    }
    final settings = SettingsService.to;

    return Obx(() => settings.isEffectiveAutoHideAppBarRx
        ? const SizedBox(height: PostListAppBar.height)
        : const SizedBox.shrink());
  }
}

/// 什么都不显示的 [Widget]
class DumpItem extends StatelessWidget {
  const DumpItem({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

typedef FetchPage<T> = Future<List<T>> Function(int page);

class _WrappedPagingError implements Exception {
  final Object cause;

  const _WrappedPagingError(this.cause);

  @override
  String toString() => exceptionMessage(cause);
}

class BiListViewController {
  bool _isLoadingMore = false;

  VoidCallback? _loadMore;

  /// 正在加载更多
  bool get isLoadingMore => _isLoadingMore;

  BiListViewController();

  void _reset(VoidCallback loadMore) {
    _isLoadingMore = false;
    if (_loadMore == loadMore) {
      _loadMore = null;
    }
  }

  void loadMore() => _loadMore?.call();
}

class BiListView<T> extends StatefulWidget {
  final BiListViewController? controller;

  final ScrollController? scrollController;

  final PostListController postListController;

  final int initialPage;

  final int firstPage;

  final int? lastPage;

  final bool canLoadMoreAtBottom;

  final bool allowWaterfall;

  final FetchPage<T> fetch;

  final ItemWidgetBuilder<T> itemBuilder;

  final Widget? separator;

  final WidgetBuilder? noItemsFoundBuilder;

  final VoidCallback? onNoMoreItems;

  final VoidCallback? onRefresh;

  final VoidCallback? onLoadMore;

  final FetchPage<T>? fetchFallback;

  final ValueGetter<int>? getMaxPage;

  const BiListView(
      {super.key,
      this.controller,
      this.scrollController,
      required this.postListController,
      required this.initialPage,
      this.firstPage = 1,
      this.lastPage,
      this.canLoadMoreAtBottom = true,
      this.allowWaterfall = true,
      required this.fetch,
      required this.itemBuilder,
      this.separator,
      this.noItemsFoundBuilder,
      this.onNoMoreItems,
      this.onRefresh,
      this.onLoadMore,
      this.fetchFallback,
      this.getMaxPage})
      : assert(
            getMaxPage == null || (lastPage == null && fetchFallback != null));

  @override
  State<BiListView<T>> createState() => _BiListViewState<T>();

  /// 构建分页列表/多列瀑布流 Sliver。
  /// 注意：`key` 必须挂载在最外层直接作为 [Viewport.slivers] 子节点的 [SliverPadding] 上，
  /// 否则当 `horizontalMargin > 0` 时 [Viewport.center] 无法匹配直接子 Sliver，会导致空白不渲染。
  @visibleForTesting
  static Widget buildPagedSliver<T>({
    Key? key,
    required PagingController<int, T> pagingController,
    required PagedChildBuilderDelegate<T> builderDelegate,
    required int columns,
    required double horizontalMargin,
    bool isReverse = false,
  }) {
    final Widget sliver = PagingListener<int, T>(
      controller: pagingController,
      builder: (context, state, fetchNextPage) => columns > 1
          ? (isReverse
              ? _buildReverseMasonrySliver<T>(
                  state: state,
                  fetchNextPage: fetchNextPage,
                  builderDelegate: builderDelegate,
                  columns: columns,
                )
              : PagedSliverMasonryGrid<int, T>.count(
                  state: state,
                  fetchNextPage: fetchNextPage,
                  builderDelegate: builderDelegate,
                  crossAxisCount: columns,
                  crossAxisSpacing: 14.0,
                  mainAxisSpacing: 0.0,
                  showNewPageProgressIndicatorAsGridChild: false,
                  showNewPageErrorIndicatorAsGridChild: false,
                  showNoMoreItemsIndicatorAsGridChild: false,
                ))
          : PagedSliverList<int, T>(
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: builderDelegate,
            ),
    );

    return SliverPadding(
      key: key,
      padding: EdgeInsets.symmetric(horizontal: horizontalMargin),
      sliver: sliver,
    );
  }

  /// 在 [Viewport] 的 `GrowthDirection.reverse`（`center` 之前的向上分页 Sliver）中，
  /// [RenderSliverMainAxisGroup] 会反向迭代子 Sliver（`lastChild` 优先布局在接缝处）。
  /// 因此将加载/错误附录 Sliver 放在 `SliverMasonryGrid` 之前，确保附录始终显示在视觉顶部边缘而非页间缝隙中。
  static Widget _buildReverseMasonrySliver<T>({
    required PagingState<int, T> state,
    required NextPageCallback fetchNextPage,
    required PagedChildBuilderDelegate<T> builderDelegate,
    required int columns,
  }) {
    Widget buildGroup(
      BuildContext context,
      IndexedWidgetBuilder itemBuilder,
      int itemCount,
      WidgetBuilder? appendixBuilder,
    ) {
      final Widget grid = SliverMasonryGrid(
        delegate: AppendedSliverChildBuilderDelegate(
          builder: itemBuilder,
          childCount: itemCount,
          findChildIndexCallback: builderDelegate.findChildIndexCallback,
        ),
        gridDelegate: SliverSimpleGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
        ),
        mainAxisSpacing: 0.0,
        crossAxisSpacing: 14.0,
      );

      return SliverMainAxisGroup(
        slivers: [
          if (appendixBuilder != null)
            _OffscreenMutedSliver(
              sliver: SliverToBoxAdapter(child: appendixBuilder(context)),
            ),
          grid,
        ],
      );
    }

    return PagedLayoutBuilder<int, T>(
      layoutProtocol: PagedLayoutProtocol.sliver,
      state: state,
      fetchNextPage: fetchNextPage,
      builderDelegate: builderDelegate,
      completedListingBuilder: buildGroup,
      loadingListingBuilder: buildGroup,
      errorListingBuilder: buildGroup,
    );
  }
}

class _OffscreenMutedSliver extends StatelessWidget {
  final Widget sliver;

  const _OffscreenMutedSliver({required this.sliver});

  @override
  Widget build(BuildContext context) {
    final enabled = TickerMode(enabled: true, child: sliver);
    final muted = TickerMode(enabled: false, child: sliver);
    return SliverLayoutBuilder(
      builder: (context, constraints) =>
          constraints.remainingPaintExtent > 0 ||
                  constraints.remainingCacheExtent > 0
              ? enabled
              : muted,
    );
  }
}

class _BiListViewState<T> extends State<BiListView<T>>
    with AutomaticKeepAliveClientMixin<BiListView<T>> {
  late final int _initialPage;

  PagingController<int, T>? _pagingUpController;

  PagingController<int, T>? _pagingDownController;

  final Key _upKey = UniqueKey();

  final Key _downKey = UniqueKey();

  EasyRefreshController? _refreshController = EasyRefreshController(
    controlFinishRefresh: true,
    controlFinishLoad: true,
  );

  late ScrollController _scrollController;

  final RxBool _isOutOfBoundary = true.obs;

  /// 正在加载更多
  final RxBool _isLoadingMore = false.obs;

  /// 正在上拉加载更多
  bool _isLoading = false;

  /// 正在下拉刷新
  bool _isRefreshing = false;

  int _lastPage = 0;

  int _currentColumns = 1;

  bool _isFetchingUp = false;

  bool _isFetchingDown = false;

  StreamSubscription<bool>? _isLoadingMoreSubscription;

  String? _pagingUpError;

  String? _pagingDownError;

  /// 鼠标滚轮在列表底部继续下翻的累计量与防误触时间戳
  double _wheelBottomOverscrollAccum = 0.0;
  DateTime? _lastWheelOverscrollAt;
  DateTime? _lastWheelLoadTriggeredAt;
  DateTime? _lastFontZoomAt;

  void _handleViewportPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;

    // 滚动列表时收起悬停预览气泡，防止浮层错位
    DesktopInteractionHub.instance.dismissAllHoverOverlays();

    // Ctrl / Cmd + 滚轮：缩放阅读字号并拦截列表滚动
    if (DesktopInteractionHub.isCtrlOrMetaPressed() &&
        event.scrollDelta.dy != 0) {
      GestureBinding.instance.pointerSignalResolver.register(event, (e) {
        final now = DateTime.now();
        if (_lastFontZoomAt != null &&
            now.difference(_lastFontZoomAt!).inMilliseconds < 110) {
          return;
        }
        _lastFontZoomAt = now;
        if (Get.isRegistered<SettingsService>()) {
          SettingsService.to
              .adjustPostFontSize(event.scrollDelta.dy < 0 ? 1.0 : -1.0);
        }
      });
      return;
    }

    // 串底继续向下滚轮：累计越界阈值后自动拉取最新回复（替代触屏上拉）
    if (event.scrollDelta.dy > 0 &&
        widget.lastPage == null &&
        widget.canLoadMoreAtBottom &&
        !_isLoadingMore.value &&
        !_isFetchingDown &&
        !_isRefreshing) {
      final hasNext = _pagingDownController?.value.hasNextPage ?? true;
      final bool atBottom = !_scrollController.hasClients ||
          _scrollController.position.maxScrollExtent <=
              _scrollController.position.minScrollExtent + 1.0 ||
          _scrollController.position.pixels >=
              _scrollController.position.maxScrollExtent - 2.0;

      if (atBottom && !hasNext) {
        final now = DateTime.now();
        if (_lastWheelOverscrollAt == null ||
            now.difference(_lastWheelOverscrollAt!).inMilliseconds > 650) {
          _wheelBottomOverscrollAccum = 0.0;
        }
        _lastWheelOverscrollAt = now;
        _wheelBottomOverscrollAccum += event.scrollDelta.dy;

        final bool cooldownPassed = _lastWheelLoadTriggeredAt == null ||
            now.difference(_lastWheelLoadTriggeredAt!).inMilliseconds >= 1200;
        if (_wheelBottomOverscrollAccum >= 160.0 && cooldownPassed) {
          _wheelBottomOverscrollAccum = 0.0;
          _lastWheelLoadTriggeredAt = now;
          _loadMore();
        }
      } else {
        _wheelBottomOverscrollAccum = 0.0;
      }
    } else if (event.scrollDelta.dy < 0) {
      _wheelBottomOverscrollAccum = 0.0;
    }
  }

  int? _getNextUpPageKey(PagingState<int, T> state) {
    final prevKey = state.keys?.lastOrNull;
    final nextKey = prevKey == null ? (_initialPage - 1) : (prevKey - 1);
    if (nextKey < widget.firstPage) {
      return null;
    }
    return nextKey;
  }

  int? _getNextDownPageKey(PagingState<int, T> state) {
    final keys = state.keys;
    if (keys == null || keys.isEmpty) {
      final lastPage = widget.lastPage;
      if (lastPage != null && _initialPage > lastPage) {
        return null;
      }
      return _initialPage;
    }
    final prevKey = keys.last;
    final prevPage = state.pages?.lastOrNull;
    if (prevKey >= widget.firstPage && (prevPage == null || prevPage.isEmpty)) {
      return null;
    }
    final nextKey = prevKey + 1;
    final lastPage = widget.lastPage;
    if (lastPage != null && nextKey > lastPage) {
      return null;
    }
    return nextKey;
  }

  Future<List<T>> _fetchUpPage(int page) async {
    _isFetchingUp = true;
    _pagingUpError = null;

    try {
      final lastPage = widget.lastPage;
      if (lastPage != null && page > lastPage) {
        return <T>[];
      }

      if (page >= widget.firstPage) {
        debugPrint('up page fetching $T page: $page');

        List<T> list = await widget.fetch(page);
        if (list.isEmpty && widget.fetchFallback != null) {
          list = await widget.fetchFallback!(page);
        }

        return list.reversed.toList();
      }

      return <T>[];
    } catch (e) {
      debugPrint('up page 获取$T列表失败：$e');
      if (e is Exception) {
        rethrow;
      }
      throw _WrappedPagingError(e);
    } finally {
      _isFetchingUp = false;
    }
  }

  Future<List<T>> _fetchDownPageItems(int page) async {
    final lastPage = widget.lastPage;
    if (lastPage != null && page > lastPage) {
      return <T>[];
    }

    if (page < widget.firstPage) {
      return <T>[];
    }

    debugPrint('down page fetching $T page: $page');

    List<T> list = await widget.fetch(page);
    if (list.isNotEmpty) {
      _lastPage = page;
    } else if (widget.getMaxPage != null &&
        widget.fetchFallback != null &&
        page <= widget.getMaxPage!()) {
      list = await widget.fetchFallback!(page);
      if (list.isNotEmpty) {
        _lastPage = page;
      }
    }

    return list;
  }

  Future<List<T>> _fetchDownPage(int page) async {
    _isFetchingDown = true;
    _pagingDownError = null;

    try {
      return await _fetchDownPageItems(page);
    } catch (e) {
      debugPrint('down page 获取$T列表失败：$e');
      if (e is Exception) {
        rethrow;
      }
      throw _WrappedPagingError(e);
    } finally {
      _isFetchingDown = false;
    }
  }

  Future<void> _refresh() async {
    if (!_isRefreshing && !_isFetchingUp && !_isFetchingDown) {
      _isRefreshing = true;

      try {
        widget.onRefresh?.call();

        if (_initialPage == widget.firstPage) {
          _lastPage = _initialPage;
          _pagingUpController?.refresh();
          _pagingDownController?.refresh();
        } else if (_currentColumns > 1) {
          // 瀑布流模式下若从 >1 页下拉刷新，直接回到第 firstPage 页正向重排，
          // 避免把第 1 页倒序塞入反向 _upKey 造成顶部行参差不齐。
          widget.postListController.refreshPage(widget.firstPage);
          return;
        } else {
          _isFetchingUp = true;
          _isFetchingDown = true;
          _pagingUpError = null;
          _pagingDownError = null;

          try {
            List<T> upList = await widget.fetch(widget.firstPage);
            if (upList.isEmpty && widget.fetchFallback != null) {
              upList = await widget.fetchFallback!(widget.firstPage);
            }

            final downPage = widget.firstPage + 1;
            final downList = await _fetchDownPageItems(downPage);
            if (downList.isEmpty) {
              _lastPage = widget.firstPage;
            }

            final lastPage = widget.lastPage;
            _pagingUpController?.value = PagingState<int, T>(
              pages: [upList.reversed.toList()],
              keys: [widget.firstPage],
              hasNextPage: false,
            );
            _pagingDownController?.value = PagingState<int, T>(
              pages: [downList],
              keys: [downPage],
              hasNextPage: downList.isNotEmpty &&
                  (lastPage == null || downPage < lastPage),
            );
          } finally {
            _isFetchingUp = false;
            _isFetchingDown = false;
          }
        }
      } catch (e) {
        showToast('刷新出现错误：${exceptionMessage(e)}');
      } finally {
        _isRefreshing = false;
      }
    }
  }

  bool get _canManualLoadMore {
    final controller = _pagingDownController;
    if (controller == null) return false;
    return !_isLoadingMore.value &&
        !_isFetchingDown &&
        !_isRefreshing &&
        !controller.value.hasNextPage;
  }

  Future<void> _loadMore() async {
    if (_canManualLoadMore) {
      _isLoadingMore.value = true;
      _isFetchingDown = true;
      _pagingDownError = null;

      try {
        widget.onLoadMore?.call();

        final targetPage =
            _lastPage >= widget.firstPage ? _lastPage : widget.firstPage;
        final list = await _fetchDownPageItems(targetPage);
        final controller = _pagingDownController;
        if (controller != null) {
          final current = controller.value;
          final oldPages = current.pages ?? <List<T>>[];
          final oldKeys = current.keys ?? const <int>[];
          final idx = oldKeys.indexOf(targetPage);
          final List<List<T>> newPages;
          final List<int> newKeys;
          if (idx >= 0) {
            newPages = [...oldPages.sublist(0, idx), list];
            newKeys = [...oldKeys.sublist(0, idx), targetPage];
          } else {
            newPages = [...oldPages, list];
            newKeys = [...oldKeys, targetPage];
          }
          final lastPage = widget.lastPage;
          controller.value = PagingState<int, T>(
            pages: newPages,
            keys: newKeys,
            hasNextPage:
                list.isNotEmpty && (lastPage == null || targetPage < lastPage),
          );
        }
      } catch (e) {
        showToast('加载出现错误：${exceptionMessage(e)}');
      } finally {
        _isFetchingDown = false;
        _isLoadingMore.value = false;
      }
    }
  }

  Widget _errorWidgetBuilder(
      {required bool isPagingUp, bool isAtCenter = false}) {
    final user = UserService.to;
    final controller = isPagingUp ? _pagingUpController : _pagingDownController;
    final message = exceptionMessage(controller?.error ?? '未知错误');
    // 防止重复显示错误信息
    if (message != (isPagingUp ? _pagingUpError : _pagingDownError)) {
      showToast(message);
      if (isPagingUp) {
        _pagingUpError = message;
      } else {
        _pagingDownError = message;
      }
    }

    return InkWell(
      onTap: () {
        if (controller?.error != null) {
          if (!user.hasBrowseCookie && message.contains('饼干')) {
            AppRoutes.toUser();
          } else {
            controller?.fetchNextPage();
          }
        }
      },
      child: _MinHeightIndicator(
        child: ListenBuilder(
          listenable: user.browseCookieListenable,
          builder: (context, child) {
            final Widget text =
                (!user.hasBrowseCookie && message.contains('饼干'))
                    ? Text('没有饼干，点击管理饼干',
                        style: AppTheme.boldRedPostContentTextStyle,
                        strutStyle: AppTheme.boldRedPostContentStrutStyle)
                    : Text('点击重新尝试',
                        style: AppTheme.boldRedPostContentTextStyle,
                        strutStyle: AppTheme.boldRedPostContentStrutStyle);

            return Column(
              mainAxisAlignment: isAtCenter
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Text('错误：$message',
                    style: AppTheme.boldRedPostContentTextStyle,
                    strutStyle: AppTheme.boldRedPostContentStrutStyle),
                text,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _noMoreItems(BuildContext context) {
    final textStyle = AppTheme.postContentTextStyle.merge(TextStyle(
        color: AppTheme.specialTextColor, fontWeight: FontWeight.bold));

    widget.onNoMoreItems?.call();

    return _MinHeightIndicator(
      child: widget.lastPage == null
          ? (widget.canLoadMoreAtBottom
              ? Obx(
                  () => _isLoadingMore.value
                      ? const TopCenterLoadingText()
                      : TextButton(
                          style: TextButton.styleFrom(
                            alignment: Alignment.topCenter,
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: _loadMore,
                          child: Text(
                            '上拉或点击刷新',
                            style: textStyle,
                            strutStyle: StrutStyle.fromTextStyle(textStyle),
                          ),
                        ),
                )
              : null)
          : Align(
              alignment: Alignment.topCenter,
              // autocorrect: false
              child: Text(
                '已经抵达X岛的尽头',
                style: textStyle,
                strutStyle: StrutStyle.fromTextStyle(textStyle),
              )),
      // autocorrect: true
    );
  }

  void _checkBoundary() {
    if (_scrollController.hasClients) {
      final position = _scrollController.position;

      // 留 1 像素的空间
      if (position.pixels >= position.maxScrollExtent - 1.0 ||
          position.pixels <= position.minScrollExtent + 1.0) {
        _isOutOfBoundary.value = true;
      } else {
        _isOutOfBoundary.value = false;
      }
    }
  }

  Widget _itemBuilder(BuildContext context, T item, int index) {
    final itemWidget = widget.itemBuilder(context, item, index);

    return (widget.separator != null && itemWidget is! DumpItem)
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [itemWidget, widget.separator!],
          )
        : itemWidget;
  }

  void _setController() {
    if (widget.controller != null) {
      widget.controller!._loadMore = _loadMore;
      _isLoadingMoreSubscription = _isLoadingMore
          .listen((value) => widget.controller!._isLoadingMore = value);
    }
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();

    _initialPage = widget.initialPage;
    _lastPage = _initialPage;

    _pagingUpController = PagingController<int, T>(
      getNextPageKey: _getNextUpPageKey,
      fetchPage: _fetchUpPage,
    );
    _pagingDownController = PagingController<int, T>(
      getNextPageKey: _getNextDownPageKey,
      fetchPage: _fetchDownPage,
    );

    _scrollController = widget.scrollController ?? ScrollController();
    _scrollController.addListener(_checkBoundary);

    _setController();
  }

  @override
  void didUpdateWidget(covariant BiListView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.scrollController != oldWidget.scrollController) {
      final oldController = _scrollController;
      oldController.removeListener(_checkBoundary);
      if (oldWidget.scrollController == null) {
        oldController.dispose();
      }

      _scrollController = widget.scrollController ?? ScrollController();
      _scrollController.addListener(_checkBoundary);
    }

    if (widget.controller != oldWidget.controller) {
      _isLoadingMoreSubscription?.cancel();
      _isLoadingMoreSubscription = null;
      oldWidget.controller?._reset(_loadMore);

      _setController();
    }
  }

  @override
  void dispose() {
    _isLoadingMoreSubscription?.cancel();
    _isLoadingMoreSubscription = null;
    widget.controller?._reset(_loadMore);
    _pagingUpController?.dispose();
    _pagingUpController = null;
    _pagingDownController?.dispose();
    _pagingDownController = null;
    _refreshController?.dispose();
    _refreshController = null;
    _scrollController.removeListener(_checkBoundary);
    if (widget.scrollController == null) {
      _scrollController.dispose();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final settings = SettingsService.to;
    final stacks = ControllerStacksService.to;
    final showDesktopScrollbar = kIsWeb || GetPlatform.isDesktop;

    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5.0),
        child: EasyRefresh.builder(
          controller: _refreshController,
          header: _BiListViewRefreshHeader(
              postListController: widget.postListController, clamping: false),
          footer: widget.lastPage == null
              ? const MaterialFooter(clamping: false)
              : null,
          onRefresh: () async {
            if (!_isRefreshing) {
              await _refresh();
              _refreshController?.finishRefresh();
            }
          },
          onLoad: (widget.lastPage == null && widget.canLoadMoreAtBottom)
              ? () async {
                  if (!_isLoading) {
                    _isLoading = true;

                    try {
                      await _loadMore();
                      _refreshController?.finishLoad();
                    } finally {
                      _isLoading = false;
                    }
                  }
                }
              : null,
          canRefreshAfterNoMore: true,
          canLoadAfterNoMore: widget.lastPage == null ? true : false,
          childBuilder: (context, physics) => Obx(() {
            final isOutOfBoundary = _isOutOfBoundary.value;
            final isSplitActive = stacks.isSplitViewActive.value;
            final wideLayoutMode = settings.wideLayoutModeRx;
            final maxCardWidth = settings.waterfallMaxCardWidthRx;
            final inSplitPane = PostListScope.isInSplitPane(context);

            final availableWidth = constraints.maxWidth - 10.0;
            final isThread = widget.postListController.isThreadType;
            final useWaterfall = widget.allowWaterfall &&
                !isThread &&
                !inSplitPane &&
                !isSplitActive &&
                wideLayoutMode == 1;
            final int columns = useWaterfall
                ? AppResponsive.waterfallColumns(
                    availableWidth: availableWidth,
                    maxCardWidth: maxCardWidth,
                  )
                : 1;
            _currentColumns = columns;
            double horizontalMargin = 0.0;
            if (columns > 1 &&
                availableWidth > AppResponsive.waterfallMaxContentWidth + 24.0) {
              horizontalMargin =
                  (availableWidth - AppResponsive.waterfallMaxContentWidth) /
                      2.0;
            } else if (columns == 1 &&
                isThread &&
                !inSplitPane &&
                !isSplitActive &&
                availableWidth > AppResponsive.threadMaxReadingWidth + 16.0) {
              horizontalMargin =
                  (availableWidth - AppResponsive.threadMaxReadingWidth) / 2.0;
            }

            final Widget scrollable = NotificationListener<ScrollStartNotification>(
              onNotification: (notification) {
                DesktopInteractionHub.instance.dismissAllHoverOverlays();
                return false;
              },
              child: MiddleClickAutoscrollWrapper(
                scrollController: _scrollController,
                onReachBottomLoadMore: (widget.lastPage == null &&
                        widget.canLoadMoreAtBottom)
                    ? () {
                        if (!_isLoadingMore.value &&
                            !_isFetchingDown &&
                            !_isRefreshing &&
                            !(_pagingDownController?.value.hasNextPage ??
                                true)) {
                          _loadMore();
                        }
                      }
                    : null,
                child: Scrollable(
                  controller: _scrollController,
                  physics: isOutOfBoundary
                      ? physics
                      : const ClampingScrollPhysics(
                          parent: RangeMaintainingScrollPhysics()),
                  viewportBuilder: (context, position) => Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerSignal: _handleViewportPointerSignal,
                    child: Viewport(
                      offset: position,
                      center: _downKey,
                      slivers: [
                        const SliverToBoxAdapter(child: _BiListViewHeader()),
                        if (_initialPage > 1)
                          BiListView.buildPagedSliver<T>(
                            key: _upKey,
                            pagingController: _pagingUpController!,
                            columns: columns,
                            horizontalMargin: horizontalMargin,
                            isReverse: true,
                            builderDelegate: PagedChildBuilderDelegate<T>(
                              itemBuilder: _itemBuilder,
                              firstPageErrorIndicatorBuilder: (context) =>
                                  _errorWidgetBuilder(
                                      isPagingUp: true, isAtCenter: true),
                              newPageErrorIndicatorBuilder: (context) =>
                                  _errorWidgetBuilder(isPagingUp: true),
                              firstPageProgressIndicatorBuilder: (context) =>
                                  const LoadingIndicator(),
                              newPageProgressIndicatorBuilder: (context) =>
                                  const _MinHeightIndicator(
                                      child: TopCenterLoadingText()),
                              noItemsFoundIndicatorBuilder: (context) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        BiListView.buildPagedSliver<T>(
                          key: _downKey,
                          pagingController: _pagingDownController!,
                          columns: columns,
                          horizontalMargin: horizontalMargin,
                          builderDelegate: PagedChildBuilderDelegate<T>(
                            itemBuilder: _itemBuilder,
                            firstPageErrorIndicatorBuilder: (context) =>
                                _errorWidgetBuilder(
                                    isPagingUp: false, isAtCenter: true),
                            newPageErrorIndicatorBuilder: (context) =>
                                _errorWidgetBuilder(isPagingUp: false),
                            firstPageProgressIndicatorBuilder: (context) =>
                                const LoadingIndicator(),
                            newPageProgressIndicatorBuilder: (context) =>
                                const _MinHeightIndicator(
                                    child: TopCenterLoadingText()),
                            noItemsFoundIndicatorBuilder:
                                widget.noItemsFoundBuilder,
                            noMoreItemsIndicatorBuilder: _noMoreItems,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            final Widget child = showDesktopScrollbar
                ? Scrollbar(
                    controller: _scrollController,
                    child: scrollable,
                  )
                : scrollable;

            return WaterfallGridScope(
              isWaterfallGrid: columns > 1,
              child: child,
            );
          }),
        ),
      ),
    );
  }
}
