import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/image.dart';
import '../utils/navigation.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/composer_panel.dart';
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

  static void resetScrollingDown() {
    if (_scrollingDown.value) {
      _scrollingDown.value = false;
    }
  }

  static void showAppBar() => _showAppBar?.call();

  static double? getScrollPosition([BuildContext? context]) {
    final controller = context != null
        ? PostListScope.controllerOf(context)
        : PostListController.get();
    final scrollController = controller.scrollController;
    if (scrollController != null && scrollController.hasClients) {
      final pixels = scrollController.position.pixels;

      return SettingsService.to.isEffectiveAutoHideAppBar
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

  final int? tabIndex;

  final bool isSplitPane;

  final bool useDockedSidebar;

  final bool hasTopTabBar;

  final bool enableGuide;

  final VoidCallback? customOnPop;

  final VoidCallback? onCloseDetail;

  const PostListAppBar({
    super.key,
    this.explicitController,
    this.tabIndex,
    this.isSplitPane = false,
    this.useDockedSidebar = false,
    this.hasTopTabBar = false,
    this.enableGuide = true,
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
    final bool showGuide = !isSplitPane && enableGuide;

    final Widget appBar = GestureDetector(
      onTap: () {
        if (controller.isThreadType) {
          controller.refresh();
        } else {
          controller.refreshPage();
        }
      },
      onDoubleTap: () {
        DesktopInteractionHub.instance.scrollControllerToTop(controller);
      },
      child: AppBar(
        primary: !useAutoHide && !hasTopTabBar,
        automaticallyImplyLeading: false,
        elevation: (useAutoHide || controller.isFeed || controller.isHistory)
            ? 0.0
            : null,
        leading: leading,
        title: showGuide ? AppBarTitleGuide(title) : title,
        actions: [
          if (isWide && (kIsWeb || GetPlatform.isDesktop))
            IconButton(
              tooltip: '刷新 (F5 / Ctrl+R)',
              icon: const Icon(Icons.refresh, size: 20.0),
              onPressed: () {
                if (controller.isThreadType) {
                  controller.refresh();
                } else {
                  controller.refreshPage(controller.page);
                }
              },
            ),
          if ((isSplitPane || isWide) && controller.canPost)
            IconButton(
              tooltip: controller.isThreadType ? '回复本串 (R)' : '在此版块发串 (N)',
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
          if (controller.isThreadType || controller.isForumType)
            showGuide
                ? AppBarPageButtonGuide(PageButton(controller: controller))
                : PageButton(controller: controller),
          if (controller.isFeed)
            Obx(
              () => (controller as FeedController).isFeedPage
                  ? (showGuide
                      ? AppBarPageButtonGuide(
                          PageButton(controller: controller),
                        )
                      : PageButton(controller: controller))
                  : const SizedBox.shrink(),
            ),
          if (controller.isThreadType)
            ListenBuilder(
              listenable: controller,
              builder: (context, child) => showGuide
                  ? AppBarPopupMenuGuide(
                      ThreadAppBarPopupMenuButton(
                        controller as ThreadTypeController,
                      ),
                    )
                  : ThreadAppBarPopupMenuButton(
                      controller as ThreadTypeController,
                    ),
            ),
          if (controller.isForumType)
            showGuide
                ? AppBarPopupMenuGuide(ForumAppBarPopupMenuButton(
                    controller as ForumTypeController,
                  ))
                : ForumAppBarPopupMenuButton(
                    controller as ForumTypeController,
                  ),
          if (controller.isHistory)
            showGuide
                ? AppBarPopupMenuGuide(HistoryAppBarPopupMenuButton(
                    controller as HistoryController,
                  ))
                : HistoryAppBarPopupMenuButton(
                    controller as HistoryController,
                  ),
          if (controller.isTaggedPostList)
            showGuide
                ? AppBarPopupMenuGuide(
                    TaggedPostListAppBarPopupMenuButton(
                      controller as TaggedPostListController,
                    ),
                  )
                : TaggedPostListAppBarPopupMenuButton(
                    controller as TaggedPostListController,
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
    final bool showGuide = !isSplitPane && enableGuide;

    Widget? leading;
    if (customOnPop != null) {
      leading = BackButton(onPressed: customOnPop);
    } else if (!isSplitPane &&
        explicitController == null &&
        stacks.controllersCount(tabIndex) > 1) {
      leading = BackButton(onPressed: () => postListPop(tabIndex));
    } else if (!isSplitPane && !useDockedSidebar) {
      final Widget menuButton = IconButton(
        tooltip: '菜单',
        icon: const Icon(Icons.menu),
        onPressed: () => Scaffold.of(context).openDrawer(),
      );
      leading = showGuide ? AppBarMenuGuide(menuButton) : menuButton;
    }

    final Widget title = _buildTitleForController(controller);

    if (isSplitPane || explicitController != null) {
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
      final bool useAutoHide = settings.isEffectiveAutoHideAppBarRx;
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

  double? _lastScrollOffset;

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
      final double? prevOffset = _lastScrollOffset;
      _lastScrollOffset = offset;

      if (offset >= 0.0 && offset <= PostListAppBar.height) {
        if ((position.userScrollDirection != ScrollDirection.forward ||
                height != PostListAppBar.height) &&
            !_isShowing) {
          _height = PostListAppBar.height - offset;
        }
      } else if (offset < 0.0) {
        _height = PostListAppBar.height;
      } else {
        ScrollDirection direction = position.userScrollDirection;
        if (direction == ScrollDirection.idle && prevOffset != null) {
          final delta = offset - prevOffset;
          if (delta > 1.0) {
            direction = ScrollDirection.reverse;
          } else if (delta < -1.0) {
            direction = ScrollDirection.forward;
          }
        }
        switch (direction) {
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

  double? _currentScrollOffset(ScrollController? controller) =>
      (controller?.hasClients ?? false)
          ? (controller!.position.pixels -
              controller.position.minScrollExtent)
          : null;

  void _updateScrollController(ScrollController? controller) {
    if (_scrollController != controller) {
      _scrollController?.removeListener(_updateHeight);
      _scrollController = controller;
      _lastScrollOffset = _currentScrollOffset(_scrollController);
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
    _lastScrollOffset = _currentScrollOffset(_scrollController);
    _updateController();
    _scrollController?.addListener(_updateHeight);
    _scrollControllerSubscription =
        widget.controller._scrollController.listen(_updateScrollController);
  }

  @override
  void didUpdateWidget(covariant _AnimatedAppBar oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller != oldWidget.controller ||
        widget.controller.scrollController !=
            oldWidget.controller.scrollController) {
      _scrollControllerSubscription.cancel();
      _scrollController?.removeListener(_updateHeight);

      _scrollController = widget.controller.scrollController;
      _lastScrollOffset = _currentScrollOffset(_scrollController);
      _scrollController?.addListener(_updateHeight);
      _scrollControllerSubscription =
          widget.controller._scrollController.listen(_updateScrollController);
    }

    if (widget.controller != oldWidget.controller) {
      _show();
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

/// 宽屏串详情共享工作区：串标题栏 + 串内容 + 底部 Telegram 行内回复条 + 可折叠第 4 栏表情/工具侧边栏
class _WideThreadPane extends StatelessWidget {
  final Widget appBar;
  final Widget body;
  final InlineThreadComposerController composerController;
  final bool canDockRightPanel;
  final bool dropEnabled;

  const _WideThreadPane({
    required this.appBar,
    required this.body,
    required this.composerController,
    required this.canDockRightPanel,
    this.dropEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            children: [
              appBar,
              Expanded(child: body),
              InlineThreadComposerBar(
                controller: composerController,
                canDockRightPanel: canDockRightPanel,
                dropEnabled: dropEnabled,
              ),
            ],
          ),
        ),
        if (canDockRightPanel)
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerLeft,
            child: InlineThreadRightPanel(controller: composerController),
          ),
      ],
    );
  }
}

/// 瀑布流宽屏串详情页面宿主：复用 Telegram 行内回复条、第 4 栏常驻表情/工具栏与按串自动草稿缓存
class _WaterfallWideThreadHost extends StatefulWidget {
  final int tabIndex;
  final int tabKeyId;
  final ThreadTypeController controller;
  final bool canGoBack;
  final bool showInlineAppBar;
  final bool useDockedSidebar;
  final bool hasTopTabBar;

  const _WaterfallWideThreadHost({
    required this.tabIndex,
    required this.tabKeyId,
    required this.controller,
    required this.canGoBack,
    required this.showInlineAppBar,
    required this.useDockedSidebar,
    required this.hasTopTabBar,
  });

  @override
  State<_WaterfallWideThreadHost> createState() =>
      _WaterfallWideThreadHostState();
}

class _WaterfallWideThreadHostState extends State<_WaterfallWideThreadHost> {
  final InlineThreadComposerController _inlineComposer =
      InlineThreadComposerController();

  EditPostBottomSheetController get _sheetController =>
      BottomSheetController.editPostController;

  @override
  void initState() {
    super.initState();
    _inlineComposer.bindThread(widget.controller);
    _sheetController._registerInlineThreadHost(
      widget.tabKeyId,
      widget.controller,
      this,
    );
  }

  @override
  void didUpdateWidget(covariant _WaterfallWideThreadHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabKeyId != widget.tabKeyId ||
        oldWidget.controller != widget.controller) {
      _sheetController._unregisterInlineThreadHost(
        oldWidget.tabKeyId,
        oldWidget.controller,
        this,
      );
      _inlineComposer.bindThread(widget.controller);
      _sheetController._registerInlineThreadHost(
        widget.tabKeyId,
        widget.controller,
        this,
      );
    }
  }

  @override
  void dispose() {
    final draft = captureActiveDraftForCompact();
    if (draft != null) {
      _sheetController.stashDraftBeforeUnmount(widget.tabKeyId, draft);
    }
    _sheetController._unregisterInlineThreadHost(
      widget.tabKeyId,
      widget.controller,
      this,
    );
    _inlineComposer.dispose();
    super.dispose();
  }

  bool focusInlineReply({
    EditPostController? initialController,
    bool replaceExisting = false,
    bool openEmoticonPanel = false,
  }) {
    if (!mounted || !_inlineComposer.hasThread) return false;
    if (initialController != null) {
      if (replaceExisting) {
        _inlineComposer.applyEditPostController(
          initialController,
          openEmoticonPanel: openEmoticonPanel,
        );
      } else {
        if (initialController.content?.isNotEmpty ?? false) {
          _inlineComposer.insertText(initialController.content!);
        }
        if (initialController.imageData != null) {
          _inlineComposer.setImage(
            bytes: initialController.imageData,
            path: initialController.imagePath,
          );
        }
        if (openEmoticonPanel) {
          _inlineComposer.setDockedTab(ComposerPanelTab.emoticons);
        }
      }
    } else if (openEmoticonPanel) {
      _inlineComposer.setDockedTab(ComposerPanelTab.emoticons);
    }
    _inlineComposer.activateCallback();
    _inlineComposer.focusComposer();
    return true;
  }

  EditPostController? captureActiveDraftForCompact() {
    if (_inlineComposer.hasThread && _inlineComposer.hasDraftContent) {
      return _inlineComposer.toEditPostController();
    }
    return null;
  }

  void flushInlineDraftToStore() {
    _inlineComposer.saveDraftToStore(skipSaveOnDispose: true);
  }

  void activateInlineCallback() {
    _inlineComposer.activateCallback();
  }

  bool handleEscape() {
    if (_inlineComposer.dockedPanelTab != null) {
      _inlineComposer.setDockedTab(null);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final windowWidth = MediaQuery.sizeOf(context).width;
    final canDockRightPanel = AppResponsive.canDockRightPanel(windowWidth);

    return _WideThreadPane(
      appBar: widget.showInlineAppBar
          ? PostListAppBar(
              explicitController: widget.controller,
              tabIndex: widget.tabIndex,
              isSplitPane: false,
              useDockedSidebar: widget.useDockedSidebar,
              hasTopTabBar: widget.hasTopTabBar,
              enableGuide: !widget.canGoBack,
              customOnPop:
                  widget.canGoBack ? () => postListPop(widget.tabIndex) : null,
            )
          : const SizedBox.shrink(),
      body: PostListScope(
        controller: widget.controller,
        child: _buildBodyWidgetForController(widget.controller),
      ),
      composerController: _inlineComposer,
      canDockRightPanel: canDockRightPanel,
    );
  }
}

class _PostListPageBody extends StatelessWidget {
  final int tabIndex;
  final int tabKeyId;
  final PostListController controller;
  final bool canGoBack;
  final bool showInlineAppBar;
  final bool useDockedSidebar;
  final bool hasTopTabBar;

  const _PostListPageBody({
    required this.tabIndex,
    required this.tabKeyId,
    required this.controller,
    required this.canGoBack,
    required this.showInlineAppBar,
    required this.useDockedSidebar,
    required this.hasTopTabBar,
  });

  @override
  Widget build(BuildContext context) {
    if (controller is ThreadTypeController && AppResponsive.isWide(context)) {
      return _WaterfallWideThreadHost(
        tabIndex: tabIndex,
        tabKeyId: tabKeyId,
        controller: controller as ThreadTypeController,
        canGoBack: canGoBack,
        showInlineAppBar: showInlineAppBar,
        useDockedSidebar: useDockedSidebar,
        hasTopTabBar: hasTopTabBar,
      );
    }

    final Widget body = PostListScope(
      controller: controller,
      child: _buildBodyWidgetForController(controller),
    );

    if (!showInlineAppBar) {
      return body;
    }

    return Column(
      children: [
        PostListAppBar(
          explicitController: controller,
          tabIndex: tabIndex,
          isSplitPane: false,
          useDockedSidebar: useDockedSidebar,
          hasTopTabBar: hasTopTabBar,
          enableGuide: !canGoBack,
          customOnPop: canGoBack ? () => postListPop(tabIndex) : null,
        ),
        Expanded(child: body),
      ],
    );
  }
}

class _PostListPage<T> extends Page<T> {
  final int tabIndex;
  final int tabKeyId;
  final PostListController controller;
  final bool canGoBack;
  final bool showInlineAppBar;
  final bool useDockedSidebar;
  final bool hasTopTabBar;

  const _PostListPage({
    super.key,
    required this.tabIndex,
    required this.tabKeyId,
    required this.controller,
    required this.canGoBack,
    required this.showInlineAppBar,
    required this.useDockedSidebar,
    required this.hasTopTabBar,
  });

  @override
  Route<T> createRoute(BuildContext context) => AppPageRoute(
        settings: this,
        maintainState: false,
        builder: (context) {
          final page =
              (ModalRoute.of(context)?.settings as _PostListPage<T>?) ?? this;
          return _PostListPageBody(
            tabIndex: page.tabIndex,
            tabKeyId: page.tabKeyId,
            controller: page.controller,
            canGoBack: page.canGoBack,
            showInlineAppBar: page.showInlineAppBar,
            useDockedSidebar: page.useDockedSidebar,
            hasTopTabBar: page.hasTopTabBar,
          );
        },
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _PostListPage<T> &&
          key == other.key &&
          tabIndex == other.tabIndex &&
          tabKeyId == other.tabKeyId &&
          controller == other.controller &&
          canGoBack == other.canGoBack &&
          showInlineAppBar == other.showInlineAppBar &&
          useDockedSidebar == other.useDockedSidebar &&
          hasTopTabBar == other.hasTopTabBar);

  @override
  int get hashCode => Object.hash(
        key,
        tabIndex,
        tabKeyId,
        controller,
        canGoBack,
        showInlineAppBar,
        useDockedSidebar,
        hasTopTabBar,
      );
}

class _SplitWorkspacePage<T> extends Page<T> {
  final int tabIndex;
  final int tabKeyId;
  final bool hasTopTabBar;

  const _SplitWorkspacePage({
    super.key,
    required this.tabIndex,
    required this.tabKeyId,
    required this.hasTopTabBar,
  });

  @override
  Route<T> createRoute(BuildContext context) => AppPageRoute(
        settings: this,
        maintainState: true,
        builder: (context) {
          final page =
              (ModalRoute.of(context)?.settings as _SplitWorkspacePage<T>?) ??
                  this;
          return _SplitWorkspaceBody(
            tabIndex: page.tabIndex,
            tabKeyId: page.tabKeyId,
            hasTopTabBar: page.hasTopTabBar,
          );
        },
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _SplitWorkspacePage<T> &&
          key == other.key &&
          tabIndex == other.tabIndex &&
          tabKeyId == other.tabKeyId &&
          hasTopTabBar == other.hasTopTabBar);

  @override
  int get hashCode => Object.hash(key, tabIndex, tabKeyId, hasTopTabBar);
}

class _SplitWorkspaceBody extends StatefulWidget {
  final int tabIndex;
  final int tabKeyId;
  final bool hasTopTabBar;

  const _SplitWorkspaceBody({
    required this.tabIndex,
    required this.tabKeyId,
    required this.hasTopTabBar,
  });

  @override
  State<_SplitWorkspaceBody> createState() => _SplitWorkspaceBodyState();
}

class _SplitWorkspaceBodyState extends State<_SplitWorkspaceBody> {
  final InlineThreadComposerController _inlineComposer =
      InlineThreadComposerController();

  /// 右侧工作区常驻「发表新串」编辑器数据（null 表示未打开）
  EditPostController? _dockedNewThread;
  int? _lastDetailKey;

  EditPostBottomSheetController get _sheetController =>
      BottomSheetController.editPostController;

  bool get hasActiveInlineThread => _inlineComposer.hasThread;

  @override
  void initState() {
    super.initState();
    _sheetController._registerSplitHost(widget.tabKeyId, this);
  }

  @override
  void didUpdateWidget(covariant _SplitWorkspaceBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabKeyId != widget.tabKeyId) {
      final wasDocked = _dockedNewThread != null;
      _sheetController._setSplitDockedComposer(oldWidget.tabKeyId, false);
      _sheetController._unregisterSplitHost(oldWidget.tabKeyId, this);
      _sheetController._registerSplitHost(widget.tabKeyId, this);
      if (wasDocked) {
        _sheetController._setSplitDockedComposer(widget.tabKeyId, true);
      }
    }
  }

  @override
  void dispose() {
    final draft = captureActiveDraftForCompact();
    if (draft != null) {
      _sheetController.stashDraftBeforeUnmount(widget.tabKeyId, draft);
    }
    _sheetController._setSplitDockedComposer(widget.tabKeyId, false);
    _sheetController._unregisterSplitHost(widget.tabKeyId, this);
    _inlineComposer.dispose();
    super.dispose();
  }

  void openDockedNewThread({
    PostListController? targetListController,
    EditPostController? initialController,
  }) {
    if (!mounted) return;
    final stacks = ControllerStacksService.to;
    final part = stacks.partitionForSplitView(widget.tabIndex);
    final source = targetListController ?? part.master?.controller;

    if (initialController != null) {
      setState(() {
        _dockedNewThread = initialController;
      });
      _sheetController._setSplitDockedComposer(widget.tabKeyId, true);
      return;
    }

    if (source == null || !source.canPost || source.id == null) return;
    setState(() {
      _dockedNewThread = EditPostController(
        postListType: source.postListType,
        id: source.id!,
        forumId: source.forumId,
        poUserHash:
            source is ThreadTypeController ? source.mainPost?.userHash : null,
      );
    });
    _sheetController._setSplitDockedComposer(widget.tabKeyId, true);
  }

  Future<void> closeDockedNewThread({bool checkDraft = true}) async {
    if (_dockedNewThread == null) return;
    if (checkDraft && EditPostCallback.bottomSheet != null) {
      final isPosted = EditPostCallback.bottomSheet!.isPosted();
      if (!isPosted) {
        final draft = EditPostCallback.bottomSheet!.toController();
        if ((draft.hasText || draft.isImagePainted) &&
            !(await Get.dialog<bool>(_SaveDraftDialog(
                    controller: draft, canPost: true)) ??
                false)) {
          return;
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _dockedNewThread = null;
    });
    _sheetController._setSplitDockedComposer(widget.tabKeyId, false);
  }

  bool focusInlineReply({
    EditPostController? initialController,
    bool replaceExisting = false,
    bool openEmoticonPanel = false,
  }) {
    if (!mounted || !_inlineComposer.hasThread) return false;
    if (_dockedNewThread != null) {
      setState(() => _dockedNewThread = null);
      _sheetController._setSplitDockedComposer(widget.tabKeyId, false);
    }
    if (initialController != null) {
      if (replaceExisting) {
        _inlineComposer.applyEditPostController(
          initialController,
          openEmoticonPanel: openEmoticonPanel,
        );
      } else {
        if (initialController.content?.isNotEmpty ?? false) {
          _inlineComposer.insertText(initialController.content!);
        }
        if (initialController.imageData != null) {
          _inlineComposer.setImage(
            bytes: initialController.imageData,
            path: initialController.imagePath,
          );
        }
        if (openEmoticonPanel) {
          _inlineComposer.setDockedTab(ComposerPanelTab.emoticons);
        }
      }
    } else if (openEmoticonPanel) {
      _inlineComposer.setDockedTab(ComposerPanelTab.emoticons);
    }
    _inlineComposer.activateCallback();
    _inlineComposer.focusComposer();
    return true;
  }

  EditPostController? captureDockedNewThreadDraft() {
    if (_dockedNewThread == null) return null;
    final live = EditPostCallback.bottomSheet?.toController();
    return live ?? _dockedNewThread;
  }

  /// 大屏切回小屏前提取当前正在编辑的草稿，便于无缝迁移到移动端底部输入栏
  EditPostController? captureActiveDraftForCompact() {
    final docked = captureDockedNewThreadDraft();
    if (docked != null) {
      return docked;
    }
    if (_inlineComposer.hasThread && _inlineComposer.hasDraftContent) {
      return _inlineComposer.toEditPostController();
    }
    return null;
  }

  void flushInlineDraftToStore() {
    _inlineComposer.saveDraftToStore(skipSaveOnDispose: true);
  }

  void activateInlineCallback() {
    _inlineComposer.activateCallback();
  }

  /// 按 Esc 时优先收起右侧第 4 栏表情/工具面板或常驻发新串面板
  bool handleEscape() {
    if (_dockedNewThread != null) {
      closeDockedNewThread();
      return true;
    }
    if (_inlineComposer.dockedPanelTab != null) {
      _inlineComposer.setDockedTab(null);
      return true;
    }
    return false;
  }

  Widget _buildThreadDetailWithInlineComposer(
    BuildContext context, {
    required ControllerData topDetail,
    required bool canPopDetail,
    required bool canDockRightPanel,
    bool dropEnabled = true,
    VoidCallback? onCloseDetail,
  }) {
    final threadController = topDetail.controller as ThreadTypeController;
    _inlineComposer.bindThread(threadController);

    return _WideThreadPane(
      appBar: PostListAppBar(
        explicitController: topDetail.controller,
        tabIndex: widget.tabIndex,
        isSplitPane: true,
        useDockedSidebar: true,
        hasTopTabBar: widget.hasTopTabBar,
        customOnPop: canPopDetail
            ? () => ControllerStacksService.to.goBack(widget.tabIndex)
            : null,
        onCloseDetail: onCloseDetail,
      ),
      body: PostListScope(
        key: ValueKey<int>(topDetail.key),
        controller: topDetail.controller,
        isDetailPane: true,
        child: _buildBodyWidgetForController(topDetail.controller),
      ),
      composerController: _inlineComposer,
      canDockRightPanel: canDockRightPanel,
      dropEnabled: dropEnabled,
    );
  }

  Widget _buildDockedNewThreadPane(
    BuildContext context, {
    required EditPostController draft,
    required int? activeThreadId,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: isDark ? theme.cardColor : theme.scaffoldBackgroundColor,
      child: Column(
        children: [
          Container(
            height: PostListAppBar.height,
            padding: const EdgeInsets.symmetric(horizontal: 14.0),
            decoration: BoxDecoration(
              color: theme.appBarTheme.backgroundColor ?? theme.primaryColor,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.edit_outlined,
                  size: 19.0,
                  color: theme.appBarTheme.foregroundColor ??
                      theme.colorScheme.onPrimary,
                ),
                const SizedBox(width: 8.0),
                Text(
                  draft.postListType.isForumType ? '发表新串' : '回串',
                  style: (theme.appBarTheme.titleTextStyle ??
                          theme.textTheme.titleMedium)
                      ?.copyWith(
                    color: theme.appBarTheme.foregroundColor ??
                        theme.colorScheme.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: theme.appBarTheme.foregroundColor ??
                        theme.colorScheme.onPrimary,
                  ),
                  onPressed: () => closeDockedNewThread(),
                  icon: const Icon(Icons.close, size: 18.0),
                  label: Text(
                    activeThreadId != null
                        ? '返回 ${activeThreadId.toPostNumber()}'
                        : '关闭',
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Material(
              color: theme.cardColor,
              child: EditPost.fromController(
                key: ValueKey<Object>(draft),
                controller: draft,
                layoutMode: EditPostLayoutMode.dockedPane,
                onSubmitted: () => closeDockedNewThread(checkDraft: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stacks = ControllerStacksService.to;
    final settings = SettingsService.to;
    final windowWidth = MediaQuery.sizeOf(context).width;
    final canDockRightPanel = AppResponsive.canDockRightPanel(windowWidth);

    return ListenBuilder(
      listenable: stacks.getStackNotifier(widget.tabIndex),
      builder: (context, _) {
        final part = stacks.partitionForSplitView(widget.tabIndex);

        // 若该标签页全是串详情（例如“在新标签页打开串”），单面板 + Telegram 行内回复条与右侧栏
        if (part.master == null) {
          final topDetail = part.details.last;
          return _buildThreadDetailWithInlineComposer(
            context,
            topDetail: topDetail,
            canPopDetail: stacks.canPopDetail(widget.tabIndex),
            canDockRightPanel: canDockRightPanel,
          );
        }

        final master = part.master!;
        final topDetail = part.details.isNotEmpty ? part.details.last : null;

        if (topDetail == null) {
          _inlineComposer.unbindThread();
        } else if (topDetail.key != _lastDetailKey) {
          // 用户从左侧列表新点了别的串：若当前正在发新串且未输入内容则自动切回阅读该串
          if (_dockedNewThread != null &&
              !(EditPostCallback.bottomSheet?.toController().hasText ?? false)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() => _dockedNewThread = null);
                _sheetController._setSplitDockedComposer(
                    widget.tabKeyId, false);
              }
            });
          }
        }
        _lastDetailKey = topDetail?.key;

        return LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            return Obx(() {
              final ratio = settings.splitPaneRatioRx;
              // 展开第 4 栏表情面板时适当收紧最小预留，保证大屏舒适比例
              final minRightWidth = canDockRightPanel ? 420.0 : 320.0;
              final masterWidth = (totalWidth * ratio)
                  .clamp(280.0, max(280.0, totalWidth - minRightWidth))
                  .toDouble();

              final Widget rightPane;
              if (_dockedNewThread != null) {
                rightPane = Stack(
                  fit: StackFit.expand,
                  children: [
                    if (topDetail != null)
                      Offstage(
                        offstage: true,
                        child: _buildThreadDetailWithInlineComposer(
                          context,
                          topDetail: topDetail,
                          canPopDetail: stacks.canPopDetail(widget.tabIndex),
                          canDockRightPanel: false,
                          dropEnabled: false,
                          onCloseDetail: () =>
                              stacks.closeDetailThreads(widget.tabIndex),
                        ),
                      ),
                    _buildDockedNewThreadPane(
                      context,
                      draft: _dockedNewThread!,
                      activeThreadId: topDetail?.controller.id,
                    ),
                  ],
                );
              } else if (topDetail != null) {
                rightPane = _buildThreadDetailWithInlineComposer(
                  context,
                  topDetail: topDetail,
                  canPopDetail: stacks.canPopDetail(widget.tabIndex),
                  canDockRightPanel: canDockRightPanel,
                  onCloseDetail: () =>
                      stacks.closeDetailThreads(widget.tabIndex),
                );
              } else {
                rightPane = EmptyDetailPane(
                  onComposeNewThread: master.controller.canPost
                      ? () => openDockedNewThread(
                            targetListController: master.controller,
                          )
                      : null,
                );
              }

              return Row(
                children: [
                  MouseRegion(
                    onEnter: (event) {
                      if (event.kind == PointerDeviceKind.mouse) {
                        DesktopInteractionHub.instance
                            .setHoveredPane(ActivePane.master);
                      }
                    },
                    onExit: (event) {
                      if (event.kind == PointerDeviceKind.mouse) {
                        DesktopInteractionHub.instance
                            .clearHoveredPane(ActivePane.master);
                      }
                    },
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) => DesktopInteractionHub.instance
                          .markPaneInteracted(ActivePane.master),
                      child: SizedBox(
                        width: masterWidth,
                        child: Column(
                          children: [
                            PostListAppBar(
                              explicitController: master.controller,
                              tabIndex: widget.tabIndex,
                              isSplitPane: true,
                              useDockedSidebar: true,
                              hasTopTabBar: widget.hasTopTabBar,
                              customOnPop: part.masterIndex > 0
                                  ? () => stacks
                                      .popMasterController(widget.tabIndex)
                                  : null,
                            ),
                            Expanded(
                              child: PostListScope(
                                key: ValueKey<int>(master.key),
                                controller: master.controller,
                                isMasterPane: true,
                                child: _buildBodyWidgetForController(
                                    master.controller),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SplitPaneDivider(totalWidth: totalWidth),
                  Expanded(
                    child: MouseRegion(
                      onEnter: (event) {
                        if (event.kind == PointerDeviceKind.mouse) {
                          DesktopInteractionHub.instance
                              .setHoveredPane(ActivePane.detail);
                        }
                      },
                      onExit: (event) {
                        if (event.kind == PointerDeviceKind.mouse) {
                          DesktopInteractionHub.instance
                              .clearHoveredPane(ActivePane.detail);
                        }
                      },
                      child: Listener(
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (_) => DesktopInteractionHub.instance
                            .markPaneInteracted(ActivePane.detail),
                        child: rightPane,
                      ),
                    ),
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

class _TabNavigatorHost extends StatefulWidget {
  final int tabIndex;
  final int keyId;
  final bool isSplitView;
  final bool hasTopTabBar;
  final bool useDockedSidebar;
  final bool showInlineAppBar;

  const _TabNavigatorHost({
    super.key,
    required this.tabIndex,
    required this.keyId,
    required this.isSplitView,
    required this.hasTopTabBar,
    required this.useDockedSidebar,
    required this.showInlineAppBar,
  });

  @override
  State<_TabNavigatorHost> createState() => _TabNavigatorHostState();
}

class _TabNavigatorHostState extends State<_TabNavigatorHost> {
  final TabPopupRouteObserver _popupObserver = TabPopupRouteObserver();
  late final List<NavigatorObserver> _observers = <NavigatorObserver>[
    _popupObserver,
  ];

  @override
  void initState() {
    super.initState();
    TabPopupTracker.registerObserver(widget.keyId, _popupObserver);
  }

  @override
  void didUpdateWidget(covariant _TabNavigatorHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.keyId != widget.keyId) {
      TabPopupTracker.unregisterObserver(oldWidget.keyId, _popupObserver);
      TabPopupTracker.registerObserver(widget.keyId, _popupObserver);
    }
  }

  @override
  void dispose() {
    TabPopupTracker.unregisterObserver(widget.keyId, _popupObserver);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final stacks = ControllerStacksService.to;
    final int index = widget.tabIndex;

    // 需要 Navigator 显示公告
    if (!PersistentDataService.isNavigatorReady) {
      WidgetsBinding.instance.addPostFrameCallback(
          (timeStamp) => PersistentDataService.isNavigatorReady = true);
    }

    return ListenBuilder(
      listenable: Listenable.merge(
          [stacks.getStackNotifier(index), settings.maxPagesEachTabListenable]),
      builder: (context, child) {
        final keyId = widget.keyId;

        if (widget.isSplitView) {
          return Navigator(
            key: Get.nestedKey(keyId),
            observers: _observers,
            pages: [
              _SplitWorkspacePage(
                key: ValueKey<String>('split_$keyId'),
                tabIndex: index,
                tabKeyId: keyId,
                hasTopTabBar: widget.hasTopTabBar,
              ),
            ],
            onPopPage: (route, result) => route.didPop(result),
          );
        }

        final controllers = stacks.getControllers(index);
        final int maxPages = settings.maxPagesEachTab;
        final int startIndex = (maxPages > 0 && controllers.length > maxPages)
            ? controllers.length - maxPages
            : 0;

        return Navigator(
          key: Get.nestedKey(keyId),
          observers: _observers,
          pages: [
            for (int i = startIndex; i < controllers.length; i++)
              _PostListPage(
                key: ValueKey(controllers[i].key),
                tabIndex: index,
                tabKeyId: keyId,
                controller: controllers[i].controller,
                canGoBack: i > 0,
                showInlineAppBar: widget.showInlineAppBar,
                useDockedSidebar: widget.useDockedSidebar,
                hasTopTabBar: widget.hasTopTabBar,
              ),
          ],
          onPopPage: (route, result) {
            if (!route.didPop(result)) {
              return false;
            }
            if (route.settings is _PostListPage) {
              stacks.recordPopFromGesture(index);
            }
            return true;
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
  final bool useDockedSidebar;
  final bool showInlineAppBar;

  const PostListPage({
    super.key,
    this.isSplitView = false,
    this.hasTopTabBar = false,
    this.useDockedSidebar = false,
    this.showInlineAppBar = false,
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
    PostListController.resetScrollingDown();
    ControllerStacksService.to.index = page;
  }

  void jumpToLast() => jumpToPage(ControllerStacksService.to.length - 1);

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
        itemBuilder: (context, index) {
          final keyId = stacks.getKeyId(index);
          return _TabNavigatorHost(
            key: ValueKey<int>(keyId),
            tabIndex: index,
            keyId: keyId,
            isSplitView: widget.isSplitView,
            hasTopTabBar: widget.hasTopTabBar,
            useDockedSidebar: widget.useDockedSidebar,
            showInlineAppBar: widget.showInlineAppBar,
          );
        },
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
        content: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: AppResponsive.dialogMaxWidth),
          child: (controller.hasText && controller.isImagePainted)
              ? const Text('保存草稿或图片？')
              : (controller.hasText
                  ? const Text('保存草稿？')
                  : const Text('保存图片？')),
        ),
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

  const _EditPostBottomSheet({
    this.controller,
    this.targetListController,
  });

  @override
  Widget build(BuildContext context) {
    final height = (MediaQuery.sizeOf(context).height * 0.4).clamp(240.0, 420.0);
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
  final ValueSetter<Route<dynamic>?>? onRouteAttached;
  final void Function(EditPostController draft, bool isPosted)?
      onDisposeSnapshot;

  const _WideEditPostDialog({
    this.controller,
    this.targetListController,
    this.onRouteAttached,
    this.onDisposeSnapshot,
  });

  @override
  Widget build(BuildContext context) {
    onRouteAttached?.call(ModalRoute.of(context));
    final media = MediaQuery.of(context);
    final useDualPane = AppResponsive.canUseDualPaneComposer(media.size.width);
    final maxDialogWidth = max(240.0, media.size.width - 48.0);
    final dialogWidth = useDualPane
        ? min(AppResponsive.wideComposerDualPaneMaxWidth, maxDialogWidth)
        : min(AppResponsive.composerDialogMaxWidth, maxDialogWidth);
    final maxDialogHeight = max(240.0, media.size.height - 48.0);
    final minDialogHeight = min(420.0, maxDialogHeight);
    final dialogHeight = (media.size.height * 0.74)
        .clamp(minDialogHeight, min(680.0, maxDialogHeight))
        .toDouble();
    final listController = targetListController ?? PostListController.get();

    final Widget editor = controller != null
        ? EditPost.fromController(
            controller: controller!,
            layoutMode: EditPostLayoutMode.wideDialog,
            onClose: () => Get.back(),
            onDisposeSnapshot: onDisposeSnapshot,
          )
        : EditPost(
            postList: PostList.fromController(listController),
            layoutMode: EditPostLayoutMode.wideDialog,
            forumId: listController.forumId,
            poUserHash: listController is ThreadTypeController
                ? listController.mainPost?.userHash
                : null,
            onClose: () => Get.back(),
            onDisposeSnapshot: onDisposeSnapshot,
          );

    return Dialog(
      insetPadding:
          const EdgeInsets.symmetric(horizontal: 24.0, vertical: 24.0),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.0)),
      child: SizedBox(
        width: dialogWidth,
        height: dialogHeight,
        child: editor,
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
  VoidCallback? _closeBottomSheetSilently;
  VoidCallback? _closeWideDialogSilently;

  /// 按标签页永久 keyId 索引的主从分栏工作区宿主
  final Map<int, _SplitWorkspaceBodyState> _splitHosts = {};

  /// 按标签页永久 keyId -> 控制器索引的瀑布流宽屏串详情行内回复宿主
  final Map<int, Map<PostListController, _WaterfallWideThreadHostState>>
      _inlineThreadHosts = {};

  /// 当前已展开「常驻发新串面板」的标签页 keyId 集合（按标签页隔离，避免跨标签误藏 FAB）
  final RxSet<int> _splitDockedComposerTabs = <int>{}.obs;

  /// 小屏/瀑布流切到大屏或分栏时待接管的草稿（若目标宿主尚未完成首帧挂载，挂载后立刻接管）
  EditPostController? _pendingWideDraft;
  bool _pendingWideOpenEmoticon = false;

  /// 宿主卸载前同步暂存的草稿（消除 post-frame 迁移与 dispose 之间的竞态）
  EditPostController? _stashedUnmountDraft;
  int? _stashedUnmountTabKeyId;

  EditPostBottomSheetController();

  bool get hasSplitDockedComposerRx {
    final stacks = ControllerStacksService.to;
    final int? activeKeyId =
        (stacks.isReady.value && stacks.length > 0) ? stacks.getKeyId() : null;
    return _splitDockedComposerTabs.contains(activeKeyId);
  }

  void _setSplitDockedComposer(int tabKeyId, bool active) {
    if (active) {
      _splitDockedComposerTabs.add(tabKeyId);
    } else {
      _splitDockedComposerTabs.remove(tabKeyId);
    }
  }

  void stashDraftBeforeUnmount(int tabKeyId, EditPostController? draft) {
    if (draft == null) return;
    _stashedUnmountTabKeyId = tabKeyId;
    _stashedUnmountDraft = draft;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(_stashedUnmountDraft, draft)) {
        _stashedUnmountDraft = null;
        _stashedUnmountTabKeyId = null;
      }
    });
  }

  EditPostController? _takeStashedDraft(int tabKeyId) {
    if (_stashedUnmountTabKeyId != tabKeyId) return null;
    final draft = _stashedUnmountDraft;
    _stashedUnmountDraft = null;
    _stashedUnmountTabKeyId = null;
    return draft;
  }

  void _registerSplitHost(int tabKeyId, _SplitWorkspaceBodyState state) {
    _splitHosts[tabKeyId] = state;
    final stacks = ControllerStacksService.to;
    final pending = _pendingWideDraft;
    if (pending != null &&
        stacks.isReady.value &&
        stacks.length > 0 &&
        tabKeyId == stacks.getKeyId()) {
      final openEmoticon = _pendingWideOpenEmoticon;
      _pendingWideDraft = null;
      _pendingWideOpenEmoticon = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!state.mounted) return;
        _applyDraftToSplitHost(state, pending, openEmoticon: openEmoticon);
      });
    }
  }

  void _applyDraftToSplitHost(
    _SplitWorkspaceBodyState host,
    EditPostController draft, {
    required bool openEmoticon,
  }) {
    if (draft.postListType.isThreadType) {
      if (!host.focusInlineReply(
        initialController: draft,
        replaceExisting: true,
        openEmoticonPanel: openEmoticon,
      )) {
        host.openDockedNewThread(initialController: draft);
      }
    } else {
      host.openDockedNewThread(initialController: draft);
    }
  }

  void _unregisterSplitHost(int tabKeyId, _SplitWorkspaceBodyState state) {
    if (_splitHosts[tabKeyId] == state) {
      _splitHosts.remove(tabKeyId);
      _splitDockedComposerTabs.remove(tabKeyId);
    }
  }

  void _registerInlineThreadHost(
    int tabKeyId,
    PostListController controller,
    _WaterfallWideThreadHostState state,
  ) {
    final tabMap = _inlineThreadHosts.putIfAbsent(
      tabKeyId,
      () => <PostListController, _WaterfallWideThreadHostState>{},
    );
    tabMap[controller] = state;

    final stacks = ControllerStacksService.to;
    if (stacks.isReady.value &&
        stacks.length > 0 &&
        tabKeyId == stacks.getKeyId() &&
        identical(controller, stacks.getController())) {
      state.activateInlineCallback();
      final pending = _pendingWideDraft;
      if (pending != null && pending.postListType.isThreadType) {
        final openEmoticon = _pendingWideOpenEmoticon;
        _pendingWideDraft = null;
        _pendingWideOpenEmoticon = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!state.mounted) return;
          state.focusInlineReply(
            initialController: pending,
            replaceExisting: true,
            openEmoticonPanel: openEmoticon,
          );
        });
      }
    }
  }

  void _unregisterInlineThreadHost(
    int tabKeyId,
    PostListController controller,
    _WaterfallWideThreadHostState state,
  ) {
    final tabMap = _inlineThreadHosts[tabKeyId];
    if (tabMap != null && tabMap[controller] == state) {
      tabMap.remove(controller);
      if (tabMap.isEmpty) {
        _inlineThreadHosts.remove(tabKeyId);
      }
    }
    syncActiveInlineCallback();
  }

  _SplitWorkspaceBodyState? get _activeSplitHost {
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return null;
    if (!stacks.isSplitViewActive.value) return null;
    return _splitHosts[stacks.getKeyId()];
  }

  _WaterfallWideThreadHostState? get _activeWaterfallThreadHost {
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return null;
    if (stacks.isSplitViewActive.value) return null;
    return _inlineThreadHosts[stacks.getKeyId()]?[stacks.getController()];
  }

  _WaterfallWideThreadHostState? _waterfallThreadHostFor(
    PostListController controller,
  ) {
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return null;
    final currentTabMap = _inlineThreadHosts[stacks.getKeyId()];
    if (currentTabMap != null && currentTabMap.containsKey(controller)) {
      return currentTabMap[controller];
    }
    for (final tabMap in _inlineThreadHosts.values) {
      final host = tabMap[controller];
      if (host != null) return host;
    }
    return null;
  }

  void syncActiveInlineCallback() {
    if (!Get.isRegistered<ControllerStacksService>()) return;
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return;

    if (stacks.isSplitViewActive.value) {
      final host = _splitHosts[stacks.getKeyId()];
      if (host != null && host.hasActiveInlineThread) {
        host.activateInlineCallback();
      } else {
        EditPostCallback.inlineReply = null;
      }
      return;
    }

    final waterfallHost = _activeWaterfallThreadHost;
    if (waterfallHost != null) {
      waterfallHost.activateInlineCallback();
    } else {
      EditPostCallback.inlineReply = null;
    }
  }

  bool handleSplitEscape() =>
      (_activeSplitHost?.handleEscape() ?? false) ||
      (_activeWaterfallThreadHost?.handleEscape() ?? false);

  /// 小屏 → 大屏：无缝关闭底部移动端输入抽屉，将草稿与表情展开态迁移到大屏布局（分栏或瀑布流）
  void migrateBottomSheetToWide({required bool isSplitMode}) {
    if (!isBottomSheetShownRx) return;
    final draft = EditPostCallback.bottomSheet?.toController();
    final wasEmoticonOpen =
        EditPostCallback.bottomSheet?.isEmoticonOpen() ?? false;

    if (draft != null && (isSplitMode || draft.postListType.isThreadType)) {
      _pendingWideDraft = draft;
      _pendingWideOpenEmoticon = wasEmoticonOpen;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _closeBottomSheetSilently?.call();
      if (draft == null) return;

      final stacks = ControllerStacksService.to;
      if (!stacks.isReady.value || stacks.length == 0) return;
      final activeKeyId = stacks.getKeyId();

      if (isSplitMode) {
        if (identical(_pendingWideDraft, draft)) {
          final host = _splitHosts[activeKeyId];
          if (host != null) {
            _pendingWideDraft = null;
            _pendingWideOpenEmoticon = false;
            _applyDraftToSplitHost(host, draft, openEmoticon: wasEmoticonOpen);
          }
        }
      } else if (draft.postListType.isThreadType) {
        if (identical(_pendingWideDraft, draft)) {
          final host = _inlineThreadHosts[activeKeyId]?[stacks.getController()];
          _pendingWideDraft = null;
          _pendingWideOpenEmoticon = false;
          if (host != null) {
            host.focusInlineReply(
              initialController: draft,
              replaceExisting: true,
              openEmoticonPanel: wasEmoticonOpen,
            );
          } else {
            _showEditPost?.call(draft);
          }
        }
      } else {
        _showEditPost?.call(draft);
      }
    });
  }

  /// 大屏 → 小屏：同步捕获分栏/瀑布流正在编辑的草稿或已打开的大屏发串弹窗，无缝迁移到小屏底部抽屉
  void migrateWideToCompact({required bool wasSplitMode}) {
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return;
    final activeKeyId = stacks.getKeyId();

    final bool wasDialogOpen = _isWideDialogOpen.value;
    EditPostController? draft;
    if (wasDialogOpen) {
      draft = EditPostCallback.bottomSheet?.toController();
    } else if (wasSplitMode) {
      final host = _splitHosts[activeKeyId];
      host?.flushInlineDraftToStore();
      draft = host?.captureActiveDraftForCompact() ??
          _takeStashedDraft(activeKeyId);
    } else {
      final host = _inlineThreadHosts[activeKeyId]?[stacks.getController()];
      host?.flushInlineDraftToStore();
      draft = host?.captureActiveDraftForCompact() ??
          _takeStashedDraft(activeKeyId);
    }

    if (!wasDialogOpen && draft == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (wasDialogOpen && _isWideDialogOpen.value) {
        _closeWideDialogSilently?.call();
      }
      if (draft != null && !isBottomSheetShownRx) {
        _showEditPost?.call(draft);
      }
    });
  }

  /// 宽屏 主从分栏 → 瀑布流：同步冲刷行内回复草稿到按串缓存，并将未发送的新串面板迁移到宽屏发串弹窗
  void migrateSplitToWaterfall() {
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return;
    final activeKeyId = stacks.getKeyId();

    final host = _splitHosts[activeKeyId];
    host?.flushInlineDraftToStore();
    EditPostController? dockedDraft = host?.captureDockedNewThreadDraft();
    if (dockedDraft == null) {
      final stashed = _takeStashedDraft(activeKeyId);
      if (stashed != null && !stashed.postListType.isThreadType) {
        dockedDraft = stashed;
      }
    }
    if (dockedDraft == null ||
        dockedDraft.postListType.isThreadType ||
        !(dockedDraft.hasText ||
            dockedDraft.isImagePainted ||
            dockedDraft.imageData != null ||
            dockedDraft.imagePath != null)) {
      return;
    }

    final EditPostController draftToReopen = dockedDraft;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!stacks.isSplitViewActive.value &&
          !_isWideDialogOpen.value &&
          !isBottomSheetShownRx) {
        _showEditPost?.call(draftToReopen);
      }
    });
  }

  /// 宽屏 瀑布流 → 主从分栏：同步冲刷行内回复草稿到按串缓存，并将已打开的宽屏发串弹窗迁移到分栏右侧面板
  void migrateWaterfallToSplit() {
    final stacks = ControllerStacksService.to;
    if (!stacks.isReady.value || stacks.length == 0) return;
    final activeKeyId = stacks.getKeyId();

    final inlineHost = _inlineThreadHosts[activeKeyId]?[stacks.getController()];
    inlineHost?.flushInlineDraftToStore();

    if (!_isWideDialogOpen.value) return;
    final draft = EditPostCallback.bottomSheet?.toController();
    if (draft != null) {
      _pendingWideDraft = draft;
      _pendingWideOpenEmoticon =
          EditPostCallback.bottomSheet?.isEmoticonOpen() ?? false;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isWideDialogOpen.value) {
        _closeWideDialogSilently?.call();
      }
      if (draft != null && identical(_pendingWideDraft, draft)) {
        final splitHost = _splitHosts[activeKeyId];
        if (splitHost != null) {
          final openEmoticon = _pendingWideOpenEmoticon;
          _pendingWideDraft = null;
          _pendingWideOpenEmoticon = false;
          _applyDraftToSplitHost(splitHost, draft, openEmoticon: openEmoticon);
        }
      }
    });
  }

  void showEditPost([EditPostController? controller]) {
    final splitHost = _activeSplitHost;
    if (splitHost != null) {
      if (controller != null && controller.postListType.isThreadType) {
        if (splitHost.focusInlineReply(initialController: controller)) {
          return;
        }
      } else if (controller != null && controller.postListType.isForumType) {
        splitHost.openDockedNewThread(initialController: controller);
        return;
      } else if (controller == null) {
        if (splitHost.focusInlineReply()) {
          return;
        }
        splitHost.openDockedNewThread();
        return;
      }
    }

    final waterfallHost = _activeWaterfallThreadHost;
    if (waterfallHost != null &&
        (controller == null || controller.postListType.isThreadType)) {
      if (waterfallHost.focusInlineReply(initialController: controller)) {
        return;
      }
    }

    _showEditPost?.call(controller);
  }

  void showForPostList(PostListController targetListController) {
    final splitHost = _activeSplitHost;
    if (splitHost != null) {
      if (targetListController.isThreadType) {
        if (splitHost.focusInlineReply()) {
          return;
        }
      } else if (targetListController.isForumType) {
        splitHost.openDockedNewThread(
            targetListController: targetListController);
        return;
      }
    }

    if (targetListController.isThreadType) {
      final waterfallHost = _waterfallThreadHostFor(targetListController);
      if (waterfallHost != null && waterfallHost.focusInlineReply()) {
        return;
      }
    }

    _showEditPost?.call(null, targetListController);
  }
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

  final Set<PersistentBottomSheetController> _silentlyClosedSheets =
      <PersistentBottomSheetController>{};
  final Set<Route<dynamic>> _silentlyClosedDialogRoutes = <Route<dynamic>>{};

  Route<dynamic>? _wideDialogRoute;
  PostListController? _lastActiveController;

  void _closeBottomSheetSilently() {
    final controller = _editPostController._bottomSheetController.value;
    if (controller == null) return;
    _silentlyClosedSheets.add(controller);
    _editPostController._controller = null;
    controller.close();
  }

  void _closeWideDialogSilently() {
    if (!_editPostController._isWideDialogOpen.value) return;
    final route = _wideDialogRoute;
    final navigator = route?.navigator;
    if (route != null && navigator != null && route.isActive) {
      _silentlyClosedDialogRoutes.add(route);
      navigator.removeRoute(route);
    }
  }

  Future<void> _openWideComposerDialog([
    EditPostController? controller,
    PostListController? targetListController,
  ]) async {
    if (_editPostController._isWideDialogOpen.value) {
      final route = _wideDialogRoute;
      final navigator = route?.navigator;
      if (route != null && navigator != null && route.isActive) {
        navigator.removeRoute(route);
      } else {
        Get.back();
      }
      return;
    }

    EditPostController? disposedDraft;
    bool disposedPosted = false;
    Route<dynamic>? dialogRoute;

    _editPostController._isWideDialogOpen.value = true;
    try {
      await Get.dialog<bool>(
        _WideEditPostDialog(
          controller: controller,
          targetListController: targetListController,
          onRouteAttached: (route) {
            dialogRoute = route;
            _wideDialogRoute = route;
          },
          onDisposeSnapshot: (draft, isPosted) {
            disposedDraft = draft;
            disposedPosted = isPosted;
          },
        ),
        barrierDismissible: true,
      );
    } finally {
      _editPostController._isWideDialogOpen.value = false;
      if (identical(_wideDialogRoute, dialogRoute)) {
        _wideDialogRoute = null;
      }
    }

    if (dialogRoute != null &&
        _silentlyClosedDialogRoutes.remove(dialogRoute)) {
      return;
    }

    final bool isPosted;
    final EditPostController? draftController;
    if (_editPost != null) {
      isPosted = _editPost!.isPosted();
      draftController = isPosted ? null : _editPost!.toController();
    } else {
      isPosted = disposedPosted;
      draftController = isPosted ? null : disposedDraft;
    }

    if (!isPosted && draftController != null) {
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
      final sheetController = showBottomSheet(
        context: context,
        shape: Border(
            top: BorderSide(
                width: 0.5,
                color: DividerTheme.of(context).color ??
                    Theme.of(context).dividerColor)),
        builder: (context) => _EditPostBottomSheet(
          controller: controller,
          targetListController: targetListController,
        ),
      );
      _editPostController._controller = sheetController;

      sheetController.closed.then((value) async {
        if (identical(
            _editPostController._bottomSheetController.value, sheetController)) {
          _editPostController._controller = null;
        }

        if (_silentlyClosedSheets.remove(sheetController)) {
          return;
        }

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

  void _onStacksChanged() {
    final stacks = ControllerStacksService.to;
    if (stacks.isReady.value && stacks.length > 0) {
      final current = PostListController.get();
      if (!identical(current, _lastActiveController)) {
        _lastActiveController = current;
        PostListController.resetScrollingDown();
      }
    }
    _refreshBottomSheet();
    _editPostController.syncActiveInlineCallback();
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
    _editPostController._closeBottomSheetSilently = _closeBottomSheetSilently;
    _editPostController._closeWideDialogSilently = _closeWideDialogSilently;
    if (ControllerStacksService.to.isReady.value &&
        ControllerStacksService.to.length > 0) {
      _lastActiveController = PostListController.get();
    }
    ControllerStacksService.to.notifier.addListener(_onStacksChanged);
  }

  @override
  void dispose() {
    _editPostController._showEditPost = null;
    _editPostController._closeBottomSheetSilently = null;
    _editPostController._closeWideDialogSilently = null;
    ControllerStacksService.to.notifier.removeListener(_onStacksChanged);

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
        final stacks = ControllerStacksService.to;
        final activeController = PostListController.get();
        final isSplitActive = stacks.isSplitViewActive.value;
        final isWideViewport = stacks.isWideViewport.value;
        final hasSplitDocked = _editPostController.hasSplitDockedComposerRx;
        final hasSplitDetailThread =
            isSplitActive && stacks.activeDetailThreadId() != null;
        final hasWideWaterfallInlineThread =
            !isSplitActive && isWideViewport && activeController.isThreadType;

        // 宽屏下串详情已内置底部 Telegram 行内回复条（分栏与瀑布流一致），或分栏右侧已打开常驻发新串面板时隐藏 FAB
        if ((isSplitActive && (hasSplitDetailThread || hasSplitDocked)) ||
            hasWideWaterfallInlineThread) {
          return const SizedBox.shrink();
        }

        final Widget floatingButton = FloatingActionButton(
          heroTag: null,
          tooltip: _hasBottomSheet
              ? '收起'
              : (activeController.isThreadType ? '回复 (R)' : '发串 (N)'),
          onPressed: () {
            if (data.isKeyboardVisible && _hasBottomSheet) {
              FocusManager.instance.primaryFocus?.unfocus();
            } else if (isSplitActive || isWideViewport) {
              _editPostController.showForPostList(activeController);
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

  bool? _lastIsWideViewport;
  bool? _lastCanSplit;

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

  @override
  void didChangeMetrics() => PersistentDataService.to.updateKeyboardHeight();

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    DesktopInteractionHub.instance.onEscapeSplitPanel =
        _editPostBSController.handleSplitEscape;
  }

  @override
  void dispose() {
    if (DesktopInteractionHub.instance.onEscapeSplitPanel ==
        _editPostBSController.handleSplitEscape) {
      DesktopInteractionHub.instance.onEscapeSplitPanel = null;
    }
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

            if (DesktopInteractionHub.instance.hasTabPopupOpen()) {
              postListBack();

              return;
            }

            if (stacks.goBack()) {
              return;
            }

            showToast('再按一次退出');
            canPop.value = true;
            Future.delayed(
                const Duration(seconds: 2), () => canPop.value = false);
          }
        },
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
                  final bool isWideViewport =
                      AppResponsive.canUseSplitView(width);
                  final bool canSplit = isWideViewport && layoutMode == 0;
                  final bool showTopTabBar = useDockedSidebar && showWideTabs;
                  final bool effectiveAutoHideAppBar =
                      autoHideAppBar && !useDockedSidebar;

                  final bool? prevIsWide = _lastIsWideViewport;
                  final bool? prevCanSplit = _lastCanSplit;

                  if (_isInitial || prevIsWide == null) {
                    stacks.syncLayoutState(
                      isWide: isWideViewport,
                      wideLayoutMode: layoutMode,
                    );
                  } else if (prevIsWide != isWideViewport ||
                      prevCanSplit != canSplit) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        stacks.syncLayoutState(
                          isWide: isWideViewport,
                          wideLayoutMode: settings.wideLayoutMode,
                        );
                      }
                    });
                  }

                  if (prevIsWide != null && prevCanSplit != null) {
                    if (prevIsWide != isWideViewport) {
                      if (isWideViewport) {
                        _editPostBSController.migrateBottomSheetToWide(
                          isSplitMode: canSplit,
                        );
                      } else {
                        _editPostBSController.migrateWideToCompact(
                          wasSplitMode: prevCanSplit,
                        );
                      }
                    } else if (isWideViewport && prevCanSplit != canSplit) {
                      if (prevCanSplit && !canSplit) {
                        _editPostBSController.migrateSplitToWaterfall();
                      } else if (!prevCanSplit && canSplit) {
                        _editPostBSController.migrateWaterfallToSplit();
                      }
                    }
                  }
                  _lastIsWideViewport = isWideViewport;
                  _lastCanSplit = canSplit;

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
                      Expanded(
                        child: PostListPage(
                          key: PostListPage.pageKey,
                          isSplitView: canSplit,
                          hasTopTabBar: showTopTabBar,
                          useDockedSidebar: useDockedSidebar,
                          showInlineAppBar:
                              !canSplit && !effectiveAutoHideAppBar,
                        ),
                      ),
                      if (_editPostBSController.isBottomSheetShownRx)
                        SizedBox(height: bottomSheetHeight),
                    ],
                  );

                  if (!canSplit && effectiveAutoHideAppBar) {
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
                                    useDockedSidebar: false,
                                    showInlineAppBar: false,
                                  ),
                                )
                              else
                                PostListPage(
                                  key: PostListPage.pageKey,
                                  isSplitView: false,
                                  hasTopTabBar: showTopTabBar,
                                  useDockedSidebar: false,
                                  showInlineAppBar: false,
                                ),
                              if (effectiveTop > 0.0)
                                Padding(
                                  padding: EdgeInsets.only(top: effectiveTop),
                                  child: PostListAppBar(
                                    useDockedSidebar: false,
                                    hasTopTabBar: showTopTabBar,
                                  ),
                                )
                              else
                                PostListAppBar(
                                  useDockedSidebar: false,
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
      );
    });
  }
}
