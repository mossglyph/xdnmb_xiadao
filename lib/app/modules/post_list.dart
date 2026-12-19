import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_swipe_detector/flutter_swipe_detector.dart';
import 'package:get/get.dart';
import 'package:showcaseview/showcaseview.dart';

import '../data/models/controller.dart';
import '../data/models/draft.dart';
import '../data/models/forum.dart';
import '../data/services/blacklist.dart';
import '../data/services/draft.dart';
import '../data/services/emoticon.dart';
import '../data/services/forum.dart';
import '../data/services/persistent.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/tag.dart';
import '../data/services/time.dart';
import '../data/services/user.dart';
import '../data/services/version.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/edit_post.dart';
import '../routes/routes.dart';
import '../utils/extensions.dart';
import '../utils/image.dart';
import '../utils/navigation.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/drawer.dart';
import '../widgets/edit_post.dart';
import '../widgets/feed.dart';
import '../widgets/forum.dart';
import '../widgets/guide.dart';
import '../widgets/history.dart';
import '../widgets/listenable.dart';
import '../widgets/page.dart';
import '../widgets/post_list_scope.dart';
import '../widgets/scroll.dart';
import '../widgets/tagged.dart';
import '../widgets/thread.dart';

const Duration _animationDuration = Duration(milliseconds: 200);

class PostList {
  final PostListType postListType;

  final int? id;

  const PostList({required this.postListType, this.id});

  PostList.fromController(PostListController controller)
      : this(postListType: controller.postListType, id: controller.id);

  PostList.fromForumData(ForumData forum)
      : this(
            postListType:
                forum.isTimeline ? PostListType.timeline : PostListType.forum,
            id: forum.id);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PostList &&
          postListType == other.postListType &&
          id == other.id);

  @override
  int get hashCode => Object.hash(postListType, id);
}

abstract class PostListController extends ChangeNotifier {
  static final Rx<ScrollDirection> _scrollDirection = Rx(ScrollDirection.idle);

  static final RxBool _scrollingDown = false.obs;

  static double _latestAppBarHeight = PostListAppBar.height;

  static VoidCallback? _showAppBar;

  static set scrollDirection(ScrollDirection direction) {
    _scrollDirection.value = direction;

    switch (direction) {
      case ScrollDirection.forward:
        _scrollingDown.value = false;
        break;
      case ScrollDirection.reverse:
        _scrollingDown.value = true;
        break;
      default:
    }
  }

  static bool get isScrollingDown => _scrollingDown.value;

  static void showAppBar() => _showAppBar?.call();

  static double? getScrollPosition([BuildContext? context]) {
    final controller = context != null
        ? PostListScope.controllerOf(context)
        : PostListController.get();
    final scrollController = controller.scrollController;
    if (scrollController != null && scrollController.hasClients) {
      final pixels = scrollController.position.pixels;

      return (SettingsService.to.autoHideAppBar &&
              !ControllerStacksService.to.isSplitViewActive.value)
          ? (pixels + controller.appBarHeight)
          : pixels;
    }

    return null;
  }

  final RxInt _page;

  VoidCallback? save;

  bool _isDisposed = false;

  final Rxn<ScrollController> _scrollController = Rxn(null);

  final RxDouble _appBarHeight = _latestAppBarHeight.obs;

  PostListType get postListType;

  int? get id;

  int get page => _page.value;

  set page(int page) => _page.value = page;

  ScrollController? get scrollController => _scrollController.value;

  set scrollController(ScrollController? controller) =>
      _scrollController.value = controller;

  double get appBarHeight =>
      _appBarHeight.value.clamp(0.0, PostListAppBar.height);

  set appBarHeight(double height) {
    final height_ = height.clamp(0.0, PostListAppBar.height);
    _appBarHeight.value = height_;
    _latestAppBarHeight = height_;
  }

  bool get isThread => postListType.isThread;

  bool get isOnlyPoThread => postListType.isOnlyPoThread;

  bool get isForum => postListType.isForum;

  bool get isTimeline => postListType.isTimeline;

  bool get isFeed => postListType.isFeed;

  bool get isHistory => postListType.isHistory;

  bool get isTaggedPostList => postListType.isTaggedPostList;

  bool get isThreadType => postListType.isThreadType;

  bool get isForumType => postListType.isForumType;

  bool get hasForumId => postListType.hasForumId;

  bool get canPost => postListType.canPost;

  bool get isXdnmbApi => postListType.isXdnmbApi;

  int? get forumOrTimelineId => isThreadType
      ? (this as ThreadTypeController).mainPost?.forumId
      : (isForumType ? id : null);

  int? get forumId => hasForumId ? forumOrTimelineId : null;

  PostListController(int page) : _page = page.obs;

  static PostListController get([int? index]) =>
      ControllerStacksService.to.getController(index);

  void refresh() {
    if (!_isDisposed) {
      notifyListeners();
    } else {
      debugPrint(
          'PostListController\'s refresh() is called after being disposed');
    }
  }

  void refreshPage([int page = 1]) {
    this.page = page;
    refresh();
  }

  void trySave() => save?.call();

  /// [onPage] 参数为页数
  StreamSubscription<int> listenPage(ValueChanged<int> onPage) =>
      _page.listen(onPage);

  @override
  void dispose() {
    save = null;
    _isDisposed = true;

    super.dispose();
  }

  @override
  void addListener(VoidCallback listener) {
    if (!_isDisposed) {
      super.addListener(listener);
    } else {
      debugPrint(
          'PostListController\'s addListener() is called after being disposed');
    }
  }
}

class PostListBinding implements Bindings {
  @override
  void dependencies() {
    final uri = Uri.parse(Get.currentRoute);

    late final PostListController controller;
    switch (uri.path) {
      case AppRoutes.thread:
        controller = threadController(Get.parameters, Get.arguments);
        break;
      case AppRoutes.onlyPoThread:
        controller = onlyPoThreadController(Get.parameters, Get.arguments);
        break;
      case AppRoutes.forum:
        controller = forumController(Get.parameters);
        break;
      case AppRoutes.timeline:
        controller = timelineController(Get.parameters);
        break;
      case AppRoutes.feed:
        controller = feedController(Get.parameters);
        break;
      case AppRoutes.history:
        controller = historyController(Get.parameters);
        break;
      case AppRoutes.taggedPostList:
        controller = taggedPostListController(Get.parameters);
        break;
      default:
        throw '未知 URI: $uri';
    }

    final stacks = ControllerStacksService.to;
    if (stacks.isReady.value && stacks.length >= 1) {
      stacks.pushController(controller);
    }
  }
}

Widget _buildTitleForController(PostListController controller) {
  switch (controller.postListType) {
    case PostListType.thread:
    case PostListType.onlyPoThread:
      final mainPost = (controller as ThreadTypeController).mainPost;
      if (mainPost?.isBlocked() ?? false) {
        WidgetsBinding.instance
            .addPostFrameCallback((timeStamp) => controller.refresh());
      }
      return ThreadAppBarTitle(controller);
    case PostListType.forum:
    case PostListType.timeline:
      return ForumAppBarTitle(controller as ForumTypeController);
    case PostListType.feed:
      return FeedAppBarTitle(controller as FeedController);
    case PostListType.history:
      return HistoryAppBarTitle(controller as HistoryController);
    case PostListType.taggedPostList:
      return TaggedPostListAppBarTitle(controller as TaggedPostListController);
  }
}

Widget _buildBodyWidgetForController(PostListController controller) {
  final settings = SettingsService.to;
  final hasBeenDarkMode = settings.isDarkModeRx;
  final postListType = controller.postListType;

  late final Widget body;
  switch (postListType) {
    case PostListType.thread:
    case PostListType.onlyPoThread:
      body = ThreadBody(controller as ThreadTypeController);
      break;
    case PostListType.forum:
    case PostListType.timeline:
      body = ForumBody(controller as ForumTypeController);
      break;
    case PostListType.feed:
      body = FeedBody(controller as FeedController);
      break;
    case PostListType.history:
      body = HistoryBody(controller as HistoryController);
      break;
    case PostListType.taggedPostList:
      body = TaggedPostListBody(controller as TaggedPostListController);
      break;
  }

  return Obx(
    () {
      final theme = Get.theme;

      return Material(
        color: hasBeenDarkMode.value
            ? (postListType.isThreadType
                ? theme.cardColor
                : theme.scaffoldBackgroundColor)
            : theme.scaffoldBackgroundColor,
        child: body,
      );
    },
  );
}

class PostListAppBar extends StatelessWidget implements PreferredSizeWidget {
  static const double height = kToolbarHeight;

  static const double defaultElevation = 4.0;

  final PostListController? explicitController;

  final bool isSplitPane;

  final bool useDockedSidebar;

  final bool hasTopTabBar;

  final VoidCallback? customOnPop;

  final VoidCallback? onCloseDetail;

  const PostListAppBar({
    super.key,
    this.explicitController,
    this.isSplitPane = false,
    this.useDockedSidebar = false,
    this.hasTopTabBar = false,
    this.customOnPop,
    this.onCloseDetail,
  });

  @override
  Size get preferredSize => const Size.fromHeight(height);

  Widget _buildAppBarContent(
    BuildContext context,
    PostListController controller, {
    required bool useAutoHide,
    required Widget? leading,
    required Widget title,
    required Color onPrimary,
  }) {
    final bool isWide =
        MediaQuery.sizeOf(context).width >= AppResponsive.splitViewMinWidth;

    final Widget appBar = GestureDetector(
      onTap: () {
        if (controller.isThreadType) {
          controller.refresh();
        } else {
          controller.refreshPage();
        }
      },
      child: AppBar(
        primary: !useAutoHide && !hasTopTabBar,
        automaticallyImplyLeading: false,
        elevation: (useAutoHide || controller.isFeed || controller.isHistory)
            ? 0.0
            : null,
        leading: leading,
        title: isSplitPane ? title : AppBarTitleGuide(title),
        actions: [
          if (isWide && (kIsWeb || GetPlatform.isDesktop))
            IconButton(
              tooltip: '刷新',
              icon: const Icon(Icons.refresh, size: 20.0),
              onPressed: () {
                if (controller.isThreadType) {
                  controller.refresh();
                } else {
                  controller.refreshPage(controller.page);
                }
              },
            ),
          if (isSplitPane && controller.canPost)
            IconButton(
              tooltip: controller.isThreadType ? '回复本串' : '在此版块发串',
              icon: Icon(
                controller.isThreadType
                    ? Icons.reply_outlined
                    : Icons.edit_outlined,
                size: 20.0,
              ),
              onPressed: () => BottomSheetController.editPostController
                  .showForPostList(controller),
            ),
          if (isWide && !hasTopTabBar && !isSplitPane)
            WideLayoutModeToggleButton(iconColor: onPrimary),
          if (controller.isThreadType ||
              controller.isForumType ||
              (controller.isFeed && (controller as FeedController).isFeedPage))
            isSplitPane
                ? PageButton(controller: controller)
                : AppBarPageButtonGuide(PageButton(controller: controller)),
          if (controller.isThreadType)
            ListenBuilder(
              listenable: controller,
              builder: (context, child) => isSplitPane
                  ? ThreadAppBarPopupMenuButton(
                      controller as ThreadTypeController,
                    )
                  : AppBarPopupMenuGuide(
                      ThreadAppBarPopupMenuButton(
                        controller as ThreadTypeController,
                      ),
                    ),
            ),
          if (controller.isForumType)
            isSplitPane
                ? ForumAppBarPopupMenuButton(
                    controller as ForumTypeController,
                  )
                : AppBarPopupMenuGuide(ForumAppBarPopupMenuButton(
                    controller as ForumTypeController,
                  )),
          if (controller.isHistory)
            isSplitPane
                ? HistoryAppBarPopupMenuButton(
                    controller as HistoryController,
                  )
                : AppBarPopupMenuGuide(HistoryAppBarPopupMenuButton(
                    controller as HistoryController,
                  )),
          if (controller.isTaggedPostList)
            isSplitPane
                ? TaggedPostListAppBarPopupMenuButton(
                    controller as TaggedPostListController,
                  )
                : AppBarPopupMenuGuide(
                    TaggedPostListAppBarPopupMenuButton(
                      controller as TaggedPostListController,
                    ),
                  ),
          if (onCloseDetail != null)
            IconButton(
              tooltip: '关闭串详情',
              icon: const Icon(Icons.close),
              onPressed: onCloseDetail,
            ),
        ],
      ),
    );

    return useAutoHide
        ? SizedBox(
            height: height,
            child: _AnimatedAppBar(controller: controller, child: appBar))
        : appBar;
  }

  Widget _buildForController(
    BuildContext context,
    PostListController controller,
  ) {
    final stacks = ControllerStacksService.to;
    final settings = SettingsService.to;
    final theme = Theme.of(context);
    final onPrimary =
        theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;

    Widget? leading;
    if (isSplitPane) {
      if (customOnPop != null) {
        leading = BackButton(onPressed: customOnPop);
      }
    } else if (stacks.controllersCount() > 1) {
      leading = const BackButton(onPressed: postListPop);
    } else if (!useDockedSidebar) {
      final Widget menuButton = IconButton(
        tooltip: '菜单',
        icon: const Icon(Icons.menu),
        onPressed: () => Scaffold.of(context).openDrawer(),
      );
      leading = AppBarMenuGuide(menuButton);
    }

    final Widget title = _buildTitleForController(controller);

    if (isSplitPane) {
      final double topInset =
          hasTopTabBar ? 0.0 : MediaQuery.paddingOf(context).top;
      return SizedBox(
        height: height + topInset,
        child: _buildAppBarContent(
          context,
          controller,
          useAutoHide: false,
          leading: leading,
          title: title,
          onPrimary: onPrimary,
        ),
      );
    }

    return Obx(() {
      final bool useAutoHide = settings.autoHideAppBarRx;
      return _buildAppBarContent(
        context,
        controller,
        useAutoHide: useAutoHide,
        leading: leading,
        title: title,
        onPrimary: onPrimary,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (explicitController != null) {
      return _buildForController(context, explicitController!);
    }

    final stacks = ControllerStacksService.to;
    return ListenBuilder(
      listenable: stacks.notifier,
      builder: (context, child) =>
          _buildForController(context, PostListController.get()),
    );
  }
}

class _AnimatedAppBar extends StatefulWidget {
  final PostListController controller;

  final Widget child;

  const _AnimatedAppBar({required this.controller, required this.child});

  @override
  State<_AnimatedAppBar> createState() => _AnimatedAppBarState();
}

class _AnimatedAppBarState extends State<_AnimatedAppBar>
    with SingleTickerProviderStateMixin<_AnimatedAppBar> {
  late final AnimationController _animationController;

  late final Animation<Offset> _slideAnimation;

  ScrollController? _scrollController;

  late StreamSubscription<ScrollController?> _scrollControllerSubscription;

  bool _isShowing = false;

  bool _isHiding = false;

  double get _height =>
      (_animationController.upperBound - _animationController.value) *
      PostListAppBar.height;

  set _height(double height) => _animationController.value =
      (PostListAppBar.height - height) / PostListAppBar.height;

  void _show() {
    if (!_isShowing) {
      _isShowing = true;

      _animationController
          .animateBack(_animationController.lowerBound,
              duration: _animationDuration *
                  (_animationController.value -
                      _animationController.lowerBound),
              curve: AppTheme.slideCurve)
          .whenCompleteOrCancel(() => _isShowing = false);
    }
  }

  void _hide() {
    if (!_isHiding) {
      _isHiding = true;

      _animationController
          .animateTo(_animationController.upperBound,
              duration: _animationDuration *
                  (_animationController.upperBound -
                      _animationController.value),
              curve: AppTheme.slideCurve)
          .whenCompleteOrCancel(() => _isHiding = false);
    }
  }

  void _updateController([double? preHeight]) {
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      if ((_scrollController?.hasClients ?? false) && preHeight != null) {
        final position = _scrollController!.position;
        final offset = position.pixels - position.minScrollExtent;

        if (offset >= 0.0 && offset <= PostListAppBar.height) {
          _height = max(preHeight, PostListAppBar.height - offset);
        }
      }

      _setHeight();
    });
  }

  void _updateHeight() {
    if (_scrollController?.hasClients ?? false) {
      final height = _height;
      final position = _scrollController!.position;
      final offset = position.pixels - position.minScrollExtent;

      if (offset >= 0.0 && offset <= PostListAppBar.height) {
        if ((position.userScrollDirection != ScrollDirection.forward ||
                height != PostListAppBar.height) &&
            !_isShowing) {
          _height = PostListAppBar.height - offset;
        }
      } else if (offset < 0.0) {
        _height = PostListAppBar.height;
      } else {
        switch (position.userScrollDirection) {
          case ScrollDirection.forward:
            if (offset > 2 * PostListAppBar.height) {
              if (height < PostListAppBar.height) {
                _show();
              }
            }

            break;
          case ScrollDirection.reverse:
            if (height > 0.0) {
              _hide();
            }

            break;
          default:
        }
      }
    }
  }

  void _updateScrollController(ScrollController? controller) {
    if (_scrollController != controller) {
      _scrollController?.removeListener(_updateHeight);
      _scrollController = controller;
      _updateController();
      _scrollController?.addListener(_updateHeight);
    }
  }

  void _setHeight() => widget.controller.appBarHeight = _height;

  double _elevation(double? elevation) =>
      !(widget.controller.isFeed || widget.controller.isHistory)
          ? ((_animationController.upperBound - _animationController.value) *
              (elevation ?? PostListAppBar.defaultElevation))
          : 0.0;

  @override
  void initState() {
    super.initState();

    _animationController =
        AnimationController(vsync: this, duration: _animationDuration);
    _animationController.addListener(_setHeight);

    _slideAnimation = Tween(begin: Offset.zero, end: const Offset(0.0, -1.0))
        .animate(_animationController);

    PostListController._showAppBar = _show;
    _scrollController = widget.controller.scrollController;
    _updateController();
    _scrollController?.addListener(_updateHeight);
    _scrollControllerSubscription =
        widget.controller._scrollController.listen(_updateScrollController);
  }

  @override
  void didUpdateWidget(covariant _AnimatedAppBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller.scrollController !=
        oldWidget.controller.scrollController) {
      _scrollControllerSubscription.cancel();
      _scrollController?.removeListener(_updateHeight);

      _scrollController = widget.controller.scrollController;
      _scrollController?.addListener(_updateHeight);
      _scrollControllerSubscription =
          widget.controller._scrollController.listen(_updateScrollController);
    }

    if (widget.controller != oldWidget.controller) {
      _updateController(oldWidget.controller.appBarHeight);
    }
  }

  @override
  void dispose() {
    PostListController._showAppBar = null;
    _scrollControllerSubscription.cancel();
    _scrollController?.removeListener(_updateHeight);
    _scrollController = null;
    _animationController.removeListener(_setHeight);
    _animationController.dispose();
    PostListController._latestAppBarHeight = PostListAppBar.height;
    WidgetsBinding.instance.addPostFrameCallback(
        (timeStamp) => ControllerStacksService.to.resetAppBarHeight());

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SlideTransition(
      position: _slideAnimation,
      child: AnimatedBuilder(
        animation: _animationController,
        builder: (context, child) => PhysicalModel(
          elevation: _elevation(theme.appBarTheme.elevation),
          color: theme.primaryColor,
          shadowColor: theme.appBarTheme.shadowColor ?? Colors.black,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _PostListPage<T> extends Page<T> {
  final PostListController controller;

  const _PostListPage({super.key, required this.controller});

  @override
  Route<T> createRoute(BuildContext context) => AppPageRoute(
        settings: this,
        maintainState: false,
        builder: (context) => PostListScope(
          controller: controller,
          child: _buildBodyWidgetForController(controller),
        ),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _PostListPage<T> &&
          key == other.key &&
          controller == other.controller);

  @override
  int get hashCode => Object.hash(key, controller);
}

class _SplitWorkspacePage<T> extends Page<T> {
  final int tabIndex;
  final bool hasTopTabBar;

  const _SplitWorkspacePage({
    super.key,
    required this.tabIndex,
    required this.hasTopTabBar,
  });

  @override
  Route<T> createRoute(BuildContext context) => AppPageRoute(
        settings: this,
        maintainState: true,
        builder: (context) => _SplitWorkspaceBody(
          tabIndex: tabIndex,
          hasTopTabBar: hasTopTabBar,
        ),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _SplitWorkspacePage<T> &&
          key == other.key &&
          tabIndex == other.tabIndex &&
          hasTopTabBar == other.hasTopTabBar);

  @override
  int get hashCode => Object.hash(key, tabIndex, hasTopTabBar);
}

class _SplitWorkspaceBody extends StatelessWidget {
  final int tabIndex;
  final bool hasTopTabBar;

  const _SplitWorkspaceBody({
    required this.tabIndex,
    required this.hasTopTabBar,
  });

  @override
  Widget build(BuildContext context) {
    final stacks = ControllerStacksService.to;
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: stacks.getStackNotifier(tabIndex),
      builder: (context, _) {
        final part = stacks.partitionForSplitView(tabIndex);

        // 若该标签页全是串详情（例如“在新标签页打开串”），单面板居中展示
        if (part.master == null) {
          final topDetail = part.details.last;
          return Column(
            children: [
              PostListAppBar(
                explicitController: topDetail.controller,
                isSplitPane: true,
                useDockedSidebar: true,
                hasTopTabBar: hasTopTabBar,
                customOnPop: part.details.length > 1
                    ? () => postListPop(tabIndex)
                    : null,
              ),
              Expanded(
                child: PostListScope(
                  key: ValueKey<int>(topDetail.key),
                  controller: topDetail.controller,
                  isDetailPane: true,
                  child: _buildBodyWidgetForController(topDetail.controller),
                ),
              ),
            ],
          );
        }

        final master = part.master!;
        final topDetail = part.details.isNotEmpty ? part.details.last : null;

        return LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            return Obx(() {
              final ratio = settings.splitPaneRatioRx;
              final masterWidth = (totalWidth * ratio)
                  .clamp(280.0, max(280.0, totalWidth - 320.0))
                  .toDouble();

              return Row(
                children: [
                  SizedBox(
                    width: masterWidth,
                    child: Column(
                      children: [
                        PostListAppBar(
                          explicitController: master.controller,
                          isSplitPane: true,
                          useDockedSidebar: true,
                          hasTopTabBar: hasTopTabBar,
                          customOnPop: part.masterIndex > 0
                              ? () => stacks.popMasterController(tabIndex)
                              : null,
                        ),
                        Expanded(
                          child: PostListScope(
                            key: ValueKey<int>(master.key),
                            controller: master.controller,
                            isMasterPane: true,
                            child:
                                _buildBodyWidgetForController(master.controller),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SplitPaneDivider(totalWidth: totalWidth),
                  Expanded(
                    child: topDetail != null
                        ? Column(
                            children: [
                              PostListAppBar(
                                explicitController: topDetail.controller,
                                isSplitPane: true,
                                useDockedSidebar: true,
                                hasTopTabBar: hasTopTabBar,
                                customOnPop: part.details.length > 1
                                    ? () => postListPop(tabIndex)
                                    : null,
                                onCloseDetail: () =>
                                    stacks.closeDetailThreads(tabIndex),
                              ),
                              Expanded(
                                child: PostListScope(
                                  key: ValueKey<int>(topDetail.key),
                                  controller: topDetail.controller,
                                  isDetailPane: true,
                                  child: _buildBodyWidgetForController(
                                      topDetail.controller),
                                ),
                              ),
                            ],
                          )
                        : const EmptyDetailPane(),
                  ),
                ],
              );
            });
          },
        );
      },
    );
  }
}

class PostListPage extends StatefulWidget {
  static final GlobalKey<PostListPageState> pageKey =
      GlobalKey<PostListPageState>();

  final bool isSplitView;
  final bool hasTopTabBar;

  const PostListPage({
    super.key,
    this.isSplitView = false,
    this.hasTopTabBar = false,
  });

  @override
  State<PostListPage> createState() => PostListPageState();
}

class PostListPageState extends State<PostListPage> {
  late final PageController _pageController;

  void jumpToPage(int page) {
    if (_pageController.hasClients) {
      _pageController.jumpToPage(page);
    }
    ControllerStacksService.to.index = page;
  }

  void jumpToLast() => jumpToPage(ControllerStacksService.to.length - 1);

  Widget _buildNavigator(int index) {
    debugPrint('build navigator: $index');

    final settings = SettingsService.to;
    final stacks = ControllerStacksService.to;

    // 需要 Navigator 显示公告
    if (!PersistentDataService.isNavigatorReady) {
      WidgetsBinding.instance.addPostFrameCallback(
          (timeStamp) => PersistentDataService.isNavigatorReady = true);
    }

    return ListenBuilder(
      listenable: Listenable.merge(
          [stacks.getStackNotifier(index), settings.maxPagesEachTabListenable]),
      builder: (context, child) {
        if (widget.isSplitView) {
          return Navigator(
            key: Get.nestedKey(stacks.getKeyId(index)),
            pages: [
              _SplitWorkspacePage(
                key: ValueKey<String>('split_${stacks.getKeyId(index)}'),
                tabIndex: index,
                hasTopTabBar: widget.hasTopTabBar,
              ),
            ],
            onPopPage: (route, result) => route.didPop(result),
          );
        }

        final controllers = stacks.getControllers(index);
        final Iterable<ControllerData> pageControllers =
            (settings.maxPagesEachTab > 0 &&
                    controllers.length > settings.maxPagesEachTab)
                ? controllers.getRange(
                    controllers.length - settings.maxPagesEachTab,
                    controllers.length)
                : controllers;

        return Navigator(
          key: Get.nestedKey(stacks.getKeyId(index)),
          pages: [
            for (final controller in pageControllers)
              _PostListPage(
                key: ValueKey(controller.key),
                controller: controller.controller,
              ),
          ],
          onPopPage: (route, result) {
            stacks.popController(index);

            return route.didPop(result);
          },
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();

    _pageController =
        PageController(initialPage: ControllerStacksService.to.index);
  }

  @override
  void dispose() {
    _pageController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stacks = ControllerStacksService.to;
    final scaffold = Scaffold.maybeOf(context);

    debugPrint('build page');

    final Widget page = Obx(
      () => PageView.builder(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: stacks.length,
        itemBuilder: (context, index) => _buildNavigator(index),
      ),
    );

    return (!widget.isSplitView &&
            GetPlatform.isDesktop &&
            scaffold != null &&
            scaffold.hasDrawer)
        ? SwipeDetector(
            onSwipeLeft: (offset) => scaffold.openEndDrawer(),
            onSwipeRight: (offset) => scaffold.openDrawer(),
            child: page,
          )
        : page;
  }
}

class _SaveDraftDialog extends StatelessWidget {
  final EditPostController controller;

  final bool canPost;

  const _SaveDraftDialog({required this.controller, required this.canPost});

  @override
  Widget build(BuildContext context) => AlertDialog(
        actionsPadding:
            const EdgeInsets.only(left: 10.0, right: 10.0, bottom: 10.0),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        content: (controller.hasText && controller.isImagePainted)
            ? const Text('保存草稿或图片？')
            : (controller.hasText ? const Text('保存草稿？') : const Text('保存图片？')),
        actions: [
          if (canPost)
            TextButton(
                onPressed: () => Get.back<bool>(result: false),
                child: const Text('返回')),
          TextButton(
              onPressed: () => Get.back<bool>(result: true),
              child: const Text('不保存')),
          if (controller.isImagePainted)
            TextButton(
              onPressed: () async {
                await saveImageData(controller.imageData!);

                if (!controller.hasText) {
                  Get.back<bool>(result: true);
                }
              },
              child: controller.hasText ? const Text('保存图片') : const Text('保存'),
            ),
          if (controller.hasText)
            TextButton(
              onPressed: () async {
                await PostDraftListService.to
                    .addDraft(PostDraftData.fromController(controller));
                showToast('已保存为草稿');

                if (!controller.isImagePainted) {
                  Get.back<bool>(result: true);
                }
              },
              child: controller.isImagePainted
                  ? const Text('保存草稿')
                  : const Text('保存'),
            ),
        ],
      );
}

class _EditPostBottomSheet extends StatelessWidget {
  final EditPostController? controller;

  final PostListController? targetListController;

  final double height;

  const _EditPostBottomSheet({
    this.controller,
    this.targetListController,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    if (controller != null) {
      return SingleChildScrollViewWithScrollbar(
        child: EditPost.fromController(
          controller: controller!,
          height: height,
        ),
      );
    } else {
      final listController = targetListController ?? PostListController.get();

      return SingleChildScrollViewWithScrollbar(
        child: EditPost(
          postList: PostList.fromController(listController),
          height: height,
          forumId: listController.forumId,
          poUserHash: listController is ThreadTypeController
              ? listController.mainPost?.userHash
              : null,
        ),
      );
    }
  }
}

class _WideEditPostDialog extends StatelessWidget {
  final EditPostController? controller;
  final PostListController? targetListController;

  const _WideEditPostDialog({
    this.controller,
    this.targetListController,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dialogHeight = (media.size.height * 0.68).clamp(360.0, 620.0);
    final listController = targetListController ?? PostListController.get();

    final Widget editor = controller != null
        ? EditPost.fromController(
            controller: controller!,
            height: dialogHeight,
          )
        : EditPost(
            postList: PostList.fromController(listController),
            height: dialogHeight,
            forumId: listController.forumId,
            poUserHash: listController is ThreadTypeController
                ? listController.mainPost?.userHash
                : null,
          );

    return Dialog(
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: AppResponsive.composerDialogMaxWidth,
          maxHeight: dialogHeight + 16.0,
        ),
        child: SingleChildScrollViewWithScrollbar(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4.0),
            child: editor,
          ),
        ),
      ),
    );
  }
}

class BottomSheetController {
  static final EditPostBottomSheetController editPostController =
      EditPostBottomSheetController();

  final Rxn<PersistentBottomSheetController> _bottomSheetController = Rxn(null);

  final RxBool _isWideDialogOpen = false.obs;

  set _controller(PersistentBottomSheetController? controller) =>
      _bottomSheetController.value = controller;

  bool get isShownRx =>
      _bottomSheetController.value != null || _isWideDialogOpen.value;

  bool get isBottomSheetShownRx => _bottomSheetController.value != null;

  Future<void>? get closed => _bottomSheetController.value?.closed;

  BottomSheetController();

  void close() {
    if (_bottomSheetController.value != null) {
      _bottomSheetController.value!.close();
    } else if (_isWideDialogOpen.value) {
      Get.back();
    }
  }
}

typedef _ShowEditPostBottomSheetCallback = void Function(
    [EditPostController? controller, PostListController? targetListController]);

class EditPostBottomSheetController extends BottomSheetController {
  _ShowEditPostBottomSheetCallback? _showEditPost;

  EditPostBottomSheetController();

  void showEditPost([EditPostController? controller]) =>
      _showEditPost?.call(controller);

  void showForPostList(PostListController targetListController) =>
      _showEditPost?.call(null, targetListController);
}

class _PostListFloatingButton extends StatefulWidget {
  final double bottomSheetHeight;

  const _PostListFloatingButton({required this.bottomSheetHeight});

  @override
  State<_PostListFloatingButton> createState() =>
      _PostListFloatingButtonState();
}

class _PostListFloatingButtonState extends State<_PostListFloatingButton> {
  static const double _diameter = 56.0;

  static EditPostBottomSheetController get _editPostController =>
      BottomSheetController.editPostController;

  static bool get _hasBottomSheet => _editPostController.isBottomSheetShownRx;

  static EditPostCallback? get _editPost => EditPostCallback.bottomSheet;

  Future<void> _openWideComposerDialog([
    EditPostController? controller,
    PostListController? targetListController,
  ]) async {
    if (_editPostController._isWideDialogOpen.value) {
      Get.back();
      return;
    }

    _editPostController._isWideDialogOpen.value = true;
    await Get.dialog<bool>(
      _WideEditPostDialog(
        controller: controller,
        targetListController: targetListController,
      ),
      barrierDismissible: true,
    );
    _editPostController._isWideDialogOpen.value = false;

    if (_editPost != null) {
      final isPosted = _editPost!.isPosted();
      if (!isPosted) {
        final draftController = _editPost!.toController();
        final postListController =
            targetListController ?? PostListController.get();
        if ((draftController.hasText || draftController.isImagePainted) &&
            !(await Get.dialog<bool>(_SaveDraftDialog(
                    controller: draftController,
                    canPost: postListController.canPost)) ??
                false)) {
          if (postListController.canPost && mounted) {
            await _openWideComposerDialog(draftController, targetListController);
          }
        }
      }
    }
  }

  void _toggleEditPostBottomSheet([
    EditPostController? controller,
    PostListController? targetListController,
  ]) {
    if (!mounted) return;

    if (AppResponsive.isWide(context)) {
      _openWideComposerDialog(controller, targetListController);
      return;
    }

    if (!_hasBottomSheet) {
      _editPostController._controller = showBottomSheet(
        context: context,
        shape: Border(
            top: BorderSide(
                width: 0.5,
                color: DividerTheme.of(context).color ??
                    Theme.of(context).dividerColor)),
        builder: (context) => _EditPostBottomSheet(
          controller: controller,
          targetListController: targetListController,
          height: widget.bottomSheetHeight,
        ),
      );

      _editPostController.closed?.then((value) async {
        _editPostController._controller = null;

        if (_editPost != null) {
          final isPosted = _editPost!.isPosted();
          if (!isPosted) {
            final controller = _editPost!.toController();
            final postListController = PostListController.get();
            if ((controller.hasText || controller.isImagePainted) &&
                !(await Get.dialog<bool>(_SaveDraftDialog(
                        controller: controller,
                        canPost: postListController.canPost)) ??
                    false)) {
              if (postListController.canPost) {
                _toggleEditPostBottomSheet(controller);
              }
            }
          }
        }
      });
    } else {
      _editPostController.close();
    }
  }

  void _refreshBottomSheet() {
    if (_hasBottomSheet) {
      final controller = PostListController.get();
      if (controller.canPost && _editPost != null) {
        _editPost!.setPostList(
            PostList.fromController(controller),
            controller.forumId,
            controller is ThreadTypeController
                ? controller.mainPost?.userHash
                : null);
      } else {
        _editPostController.close();
      }
    }
  }

  @override
  void initState() {
    super.initState();

    _editPostController._showEditPost = _toggleEditPostBottomSheet;
    ControllerStacksService.to.notifier.addListener(_refreshBottomSheet);
  }

  @override
  void dispose() {
    _editPostController._showEditPost = null;
    ControllerStacksService.to.notifier.removeListener(_refreshBottomSheet);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final data = PersistentDataService.to;

    return ListenBuilder(
      listenable: Listenable.merge([
        ControllerStacksService.to.notifier,
        settings.floatingButtonSettingListenable,
      ]),
      builder: (context, child) => Obx(() {
        final activeController = PostListController.get();
        final Widget floatingButton = FloatingActionButton(
          heroTag: null,
          tooltip: _hasBottomSheet
              ? '收起'
              : (activeController.isThreadType ? '回串' : '发串'),
          onPressed: () {
            if (data.isKeyboardVisible && _hasBottomSheet) {
              FocusManager.instance.primaryFocus?.unfocus();
            } else {
              _toggleEditPostBottomSheet();
            }
          },
          child: Icon(
            _hasBottomSheet ? Icons.arrow_downward : Icons.edit,
          ),
        );

        return AnimatedSwitcher(
          duration: _animationDuration,
          child: ((_hasBottomSheet ||
                      !(settings.hideFloatingButton ||
                          (settings.autoHideFloatingButton &&
                              PostListController.isScrollingDown))) &&
                  activeController.canPost)
              ? Padding(
                  padding:
                      EdgeInsets.only(bottom: _hasBottomSheet ? _diameter : 0.0),
                  child: FloatingButtonGuide(floatingButton),
                )
              : const SizedBox.shrink(),
        );
      }),
    );
  }
}

/// 显示隐藏的组件
void showHidden() {
  PostListController.showAppBar();
  PostListController.scrollDirection = ScrollDirection.forward;
}

class PostListView extends StatefulWidget {
  static final GlobalKey<ScaffoldState> _scaffoldKey =
      GlobalKey<ScaffoldState>();

  static late Rx<EdgeInsets> padding;

  static late Rx<EdgeInsets> viewPadding;

  const PostListView({super.key});

  @override
  State<PostListView> createState() => _PostListViewState();
}

class _PostListViewState extends State<PostListView>
    with WidgetsBindingObserver {
  static const Duration _delayDuration = Duration(milliseconds: 300);

  static bool _isInitial = true;

  static EditPostBottomSheetController get _editPostBSController =>
      BottomSheetController.editPostController;

  ShowCaseWidgetState? _showCaseState;

  void _startShowCase(List<GlobalKey> guides) {
    if (mounted && guides.isNotEmpty) {
      _showCaseState?.startShowCase(guides);
    }
  }

  void _startDrawerGuides() => WidgetsBinding.instance.addPostFrameCallback(
      (timeStamp) => Future.delayed(
          _delayDuration, () => _startShowCase(Guide.drawerGuides)));

  void _startEndDrawerGuides() => WidgetsBinding.instance.addPostFrameCallback(
      (timeStamp) => Future.delayed(
          _delayDuration, () => _startShowCase(Guide.endDrawerGuides)));

  void _endShowCase() {
    final settings = SettingsService.to;

    if (settings.showDrawerAndEndDrawerGuide) {
      settings.showDrawerAndEndDrawerGuide = false;
    }

    settings.showGuide = false;
    SettingsService.shouldShowGuide = false;
    CheckAppVersionService.to.checkAppVersion();
    PersistentDataService.to.showNotice();
  }

  void _showCase() {
    if (Guide.isShowForumGuides) {
      Guide.isShowForumGuides = false;

      final state = PostListView._scaffoldKey.currentState;
      if (state != null && state.mounted) {
        Guide.isShowDrawerGuides = true;
        state.openDrawer();
        _startDrawerGuides();
      }

      return;
    }

    if (Guide.isShowDrawerGuides) {
      Guide.isShowDrawerGuides = false;

      final state = PostListView._scaffoldKey.currentState;
      if (state != null && state.mounted) {
        state.closeDrawer();
        Guide.isShowEndDrawerGuides = true;
        state.openEndDrawer();
        _startEndDrawerGuides();
      }

      return;
    }

    if (Guide.isShowEndDrawerGuides) {
      Guide.isShowEndDrawerGuides = false;
      PostListView._scaffoldKey.currentState?.closeEndDrawer();
      _endShowCase();
    }
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus?.context == null) return false;
    return focus!.context!.widget is EditableText ||
        focus.context!.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _refreshCurrent() {
    final c = PostListController.get();
    if (c.isThreadType) {
      c.refresh();
    } else {
      c.refreshPage(c.page);
    }
  }

  @override
  void didChangeMetrics() => PersistentDataService.to.updateKeyboardHeight();

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blacklist = BlacklistService.to;
    final client = XdnmbClientService.to;
    final data = PersistentDataService.to;
    final drafts = PostDraftListService.to;
    final emoticons = EmoticonListService.to;
    final forums = ForumListService.to;
    final settings = SettingsService.to;
    final stacks = ControllerStacksService.to;
    final tagService = TagService.to;
    final time = TimeService.to;
    final user = UserService.to;
    final canPop = false.obs;

    return Obx(() {
      return PopScope(
        canPop: canPop.value,
        onPopInvoked: (didPop) {
          if (!didPop) {
            if (Navigator.canPop(context)) {
              Get.back();

              return;
            }

            if (stacks.isSplitViewActive.value &&
                stacks.controllersCount() > 1) {
              postListPop();
              return;
            }

            if (postListkey()?.currentState?.canPop() ?? false) {
              postListPop();

              return;
            }

            showToast('再按一次退出');
            canPop.value = true;
            Future.delayed(
                const Duration(seconds: 2), () => canPop.value = false);
          }
        },
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.f5): _refreshCurrent,
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (_isTextInputFocused()) {
                FocusManager.instance.primaryFocus?.unfocus();
                return;
              }
              if (postListkey()?.currentState?.canPop() ?? false) {
                postListBack();
              } else if (stacks.controllersCount() > 1) {
                postListPop();
              }
            },
          },
          child: Focus(
            autofocus: true,
            child: LayoutBuilder(builder: (context, constraints) {
              final theme = Theme.of(context);
              final media = MediaQuery.of(context);
              PostListView.padding = Rx(media.padding);
              PostListView.viewPadding = Rx(media.viewPadding);
              final topPadding = media.padding.top;
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final bottomSheetHeight = height * 0.4;

              return Obx(() {
                if (blacklist.isReady.value &&
                    data.isReady.value &&
                    drafts.isReady.value &&
                    emoticons.isReady.value &&
                    forums.isReady.value &&
                    settings.isReady.value &&
                    stacks.isReady.value &&
                    tagService.isReady.value &&
                    time.isReady.value &&
                    user.isReady.value &&
                    client.hasSetWhetherUseBackupApi.value &&
                    (!PersistentDataService.isFirstLaunched ||
                        client.isReady.value)) {
                  final int layoutMode = settings.wideLayoutModeRx;
                  final bool showWideTabs = settings.showWideTabBarRx;
                  final bool autoHideAppBar = settings.autoHideAppBarRx;
                  final bool useDockedSidebar =
                      AppResponsive.useDockedSidebar(width);
                  final bool canSplit =
                      AppResponsive.canUseSplitView(width) && layoutMode == 0;
                  final bool showTopTabBar = useDockedSidebar && showWideTabs;

                  if (stacks.isSplitViewActive.value != canSplit) {
                    if (_isInitial) {
                      stacks.isSplitViewActive.value = canSplit;
                    } else {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (stacks.isSplitViewActive.value != canSplit) {
                          stacks.isSplitViewActive.value = canSplit;
                        }
                      });
                    }
                  }

                  if (_isInitial) {
                    if (useDockedSidebar && SettingsService.shouldShowGuide) {
                      SettingsService.shouldShowGuide = false;
                    }
                    // 出现用户指导时更新和公告延后显示
                    if (!SettingsService.shouldShowGuide) {
                      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                        if (mounted) {
                          CheckAppVersionService.to.checkAppVersion();
                        }
                      });

                      // 公告的显示需要 postList 的 navigator
                      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                        if (mounted) {
                          data.showNotice();
                        }
                      });
                    }

                    data.firstLaunched = false;
                    _isInitial = false;
                  }

                  Widget workspaceBody = Column(
                    children: [
                      if (showTopTabBar) const WideTabBar(),
                      if (!canSplit && !autoHideAppBar)
                        PostListAppBar(
                          useDockedSidebar: useDockedSidebar,
                          hasTopTabBar: showTopTabBar,
                        ),
                      Expanded(
                        child: PostListPage(
                          key: PostListPage.pageKey,
                          isSplitView: canSplit,
                          hasTopTabBar: showTopTabBar,
                        ),
                      ),
                      if (_editPostBSController.isBottomSheetShownRx)
                        SizedBox(height: bottomSheetHeight),
                    ],
                  );

                  if (!canSplit && autoHideAppBar) {
                    final effectiveTop = showTopTabBar ? 0.0 : topPadding;
                    workspaceBody = Column(
                      children: [
                        if (showTopTabBar) const WideTabBar(),
                        Expanded(
                          child: Stack(
                            children: [
                              if (effectiveTop > 0.0)
                                Padding(
                                  padding: EdgeInsets.only(top: effectiveTop),
                                  child: PostListPage(
                                    key: PostListPage.pageKey,
                                    isSplitView: false,
                                    hasTopTabBar: showTopTabBar,
                                  ),
                                )
                              else
                                PostListPage(
                                  key: PostListPage.pageKey,
                                  isSplitView: false,
                                  hasTopTabBar: showTopTabBar,
                                ),
                              if (effectiveTop > 0.0)
                                Padding(
                                  padding: EdgeInsets.only(top: effectiveTop),
                                  child: PostListAppBar(
                                    useDockedSidebar: useDockedSidebar,
                                    hasTopTabBar: showTopTabBar,
                                  ),
                                )
                              else
                                PostListAppBar(
                                  useDockedSidebar: useDockedSidebar,
                                  hasTopTabBar: showTopTabBar,
                                ),
                              if (effectiveTop > 0.0)
                                Container(
                                  width: double.infinity,
                                  height: effectiveTop,
                                  color: theme.primaryColor,
                                ),
                            ],
                          ),
                        ),
                        if (_editPostBSController.isBottomSheetShownRx)
                          SizedBox(height: bottomSheetHeight),
                      ],
                    );
                  }

                  final Widget fullBody = useDockedSidebar
                      ? Row(
                          children: [
                            const WideSidebar(),
                            Expanded(child: workspaceBody),
                          ],
                        )
                      : workspaceBody;

                  final Widget scaffold = Scaffold(
                    key: PostListView._scaffoldKey,
                    primary: false,
                    body: fullBody,
                    drawerEnableOpenDragGesture:
                        !useDockedSidebar && !data.isKeyboardVisible,
                    endDrawerEnableOpenDragGesture:
                        !useDockedSidebar && !data.isKeyboardVisible,
                    drawerEdgeDragWidth:
                        width * settings.drawerEdgeDragWidthRatioRx,
                    drawer: useDockedSidebar ? null : AppDrawer(width: width),
                    endDrawer:
                        useDockedSidebar ? null : AppEndDrawer(width: width),
                    floatingActionButton: _PostListFloatingButton(
                        bottomSheetHeight: bottomSheetHeight),
                  );

                  return (!useDockedSidebar && SettingsService.isShowGuide)
                      ? ShowCaseWidget(
                          onFinish: _showCase,
                          builder: (context) {
                            _showCaseState = ShowCaseWidget.of(context);

                            return scaffold;
                          })
                      : scaffold;
                } else {
                  return Material(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            PersistentDataService.isFirstLaunched
                                ? (kIsWeb ? '正在初始化并连接 X 岛…' : '启动中，请授予本应用相应权限')
                                : '启动中',
                            style: AppTheme.boldRed,
                          ),
                          const SizedBox(height: 16.0),
                          const SizedBox(
                            width: 24.0,
                            height: 24.0,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                        ],
                      ),
                    ),
                  );
                }
              });
            }),
          ),
        ),
      );
    });
  }
}
