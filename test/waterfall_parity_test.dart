import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:image/image.dart' as img;
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/models/tag.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/persistent.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/stack.dart';
import 'package:nmbxd/app/data/services/tag.dart';
import 'package:nmbxd/app/data/services/time.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/data/services/xdnmb_client.dart';
import 'package:nmbxd/app/modules/post_list.dart';
import 'package:nmbxd/app/utils/desktop_interaction.dart';
import 'package:nmbxd/app/utils/desktop_io.dart';
import 'package:nmbxd/app/utils/navigation.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/adaptive_shell.dart';
import 'package:nmbxd/app/widgets/anchored_popover.dart';
import 'package:nmbxd/app/widgets/bilistview.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';
import 'package:nmbxd/app/widgets/feed.dart';
import 'package:nmbxd/app/widgets/forum.dart';
import 'package:nmbxd/app/widgets/history.dart';
import 'package:nmbxd/app/widgets/listenable.dart';
import 'package:nmbxd/app/widgets/page.dart';
import 'package:nmbxd/app/widgets/post.dart';
import 'package:nmbxd/app/widgets/post_list_scope.dart';
import 'package:nmbxd/app/widgets/tagged.dart';
import 'package:nmbxd/app/widgets/thread.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

class _FakeBoxListenable extends ChangeNotifier implements ValueListenable<Box> {
  @override
  Box get value => throw UnimplementedError();
}

class _FakeTagBoxListenable extends ChangeNotifier
    implements ValueListenable<Box<TagData>> {
  @override
  Box<TagData> get value => throw UnimplementedError();
}

/// Extends [SettingsService] without opening Hive so real getters such as
/// [isEffectiveAutoHideAppBar], [isEffectiveAutoHideAppBarRx],
/// [listCardMaxLinesRx], and text style builders execute production logic.
class _TestSettingsService extends SettingsService {
  final RxBool _wideSidebarExpandedRx = true.obs;
  final RxBool _showWideTabBarRx = true.obs;
  final RxInt _wideLayoutModeRx = 0.obs;
  final RxBool _autoHideAppBarRx = false.obs;
  final RxDouble _waterfallMaxCardWidthRx =
      SettingsService.defaultWaterfallMaxCardWidth.obs;
  final RxInt _waterfallMaxLinesRx =
      SettingsService.defaultWaterfallMaxLines.obs;
  final RxBool _enableDesktopHoverRx = true.obs;
  final RxDouble _splitPaneRatioRx = 0.42.obs;

  final _FakeBoxListenable _sharedListenable = _FakeBoxListenable();

  double testHeaderFontSize = 14.0;
  double testContentFontSize = 16.0;
  bool testShowImage = false;
  bool testShowRelativeTime = false;
  bool testShowPoCookieTag = true;
  int testMaxPagesEachTab = 0;

  _TestSettingsService() {
    isReady.value = true;
  }

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  bool get isDarkMode => isDarkModeRx.value;

  @override
  set isDarkMode(bool value) => isDarkModeRx.value = value;

  @override
  bool get autoHideAppBar => _autoHideAppBarRx.value;

  @override
  set autoHideAppBar(bool value) => _autoHideAppBarRx.value = value;

  @override
  bool get autoHideAppBarRx => _autoHideAppBarRx.value;

  @override
  int get wideLayoutMode => _wideLayoutModeRx.value;

  @override
  set wideLayoutMode(int mode) {
    final v = mode.clamp(0, 1);
    _wideLayoutModeRx.value = v;
    if (Get.isRegistered<ControllerStacksService>()) {
      ControllerStacksService.to.syncWideLayoutMode(v);
    }
  }

  @override
  int get wideLayoutModeRx => _wideLayoutModeRx.value;

  @override
  double get splitPaneRatio => _splitPaneRatioRx.value;

  @override
  set splitPaneRatio(double ratio) =>
      _splitPaneRatioRx.value = ratio.clamp(0.28, 0.68);

  @override
  double get splitPaneRatioRx => _splitPaneRatioRx.value;

  @override
  bool get wideSidebarExpanded => _wideSidebarExpandedRx.value;

  @override
  set wideSidebarExpanded(bool value) => _wideSidebarExpandedRx.value = value;

  @override
  bool get wideSidebarExpandedRx => _wideSidebarExpandedRx.value;

  @override
  bool get showWideTabBar => _showWideTabBarRx.value;

  @override
  set showWideTabBar(bool value) => _showWideTabBarRx.value = value;

  @override
  bool get showWideTabBarRx => _showWideTabBarRx.value;

  @override
  double get waterfallMaxCardWidth => _waterfallMaxCardWidthRx.value;

  @override
  set waterfallMaxCardWidth(double width) => _waterfallMaxCardWidthRx.value =
      width.clamp(SettingsService.minWaterfallMaxCardWidth,
          SettingsService.maxWaterfallMaxCardWidth);

  @override
  double get waterfallMaxCardWidthRx => _waterfallMaxCardWidthRx.value;

  @override
  int get waterfallMaxLines => _waterfallMaxLinesRx.value;

  @override
  set waterfallMaxLines(int lines) => _waterfallMaxLinesRx.value = lines.clamp(
      SettingsService.minWaterfallMaxLines,
      SettingsService.maxWaterfallMaxLines);

  @override
  int get waterfallMaxLinesRx => _waterfallMaxLinesRx.value;

  @override
  bool get enableDesktopHover => _enableDesktopHoverRx.value;

  @override
  set enableDesktopHover(bool value) => _enableDesktopHoverRx.value = value;

  @override
  bool get enableDesktopHoverRx => _enableDesktopHoverRx.value;

  @override
  bool get showImage => testShowImage;

  @override
  bool get showLargeImageInPost => false;

  @override
  bool get showRelativeTime => testShowRelativeTime;

  @override
  bool get showPoCookieTag => testShowPoCookieTag;

  @override
  Color get poCookieColor => const Color(0xff0097a7);

  @override
  bool get showUserCookieNote => false;

  @override
  bool get showUserCookieColor => false;

  @override
  bool get forbidDuplicatedPosts => true;

  @override
  bool get dismissibleTab => false;

  @override
  bool get longPressButtonToOpenNewTab => false;

  @override
  int get maxPagesEachTab => testMaxPagesEachTab;

  @override
  double get postHeaderFontSize => testHeaderFontSize;

  @override
  int get postHeaderFontWeight => SettingsService.defaultFontWeight;

  @override
  double get postHeaderLineHeight => SettingsService.defaultLineHeight;

  @override
  double get postHeaderDefaultLineHeight => SettingsService.defaultLineHeight;

  @override
  double get postHeaderLetterSpacing => SettingsService.defaultLetterSpacing;

  @override
  double get postContentFontSize => testContentFontSize;

  @override
  int get postContentFontWeight => SettingsService.defaultFontWeight;

  @override
  double get postContentLineHeight => SettingsService.defaultLineHeight;

  @override
  double get postContentLetterSpacing => SettingsService.defaultLetterSpacing;

  @override
  ForumData get initialForum => ForumData(
        id: 4,
        forumGroupId: 1,
        name: '综合版1',
        displayName: '综合版1',
        maxPage: 100,
      );

  @override
  ValueListenable<Box> get dismissibleTabListenable => _sharedListenable;

  @override
  ValueListenable<Box> get longPressButtonToOpenNewTabListenable =>
      _sharedListenable;

  @override
  ValueListenable<Box> get showImageListenable => _sharedListenable;

  @override
  ValueListenable<Box> get maxPagesEachTabListenable => _sharedListenable;

  @override
  ValueListenable<Box> get forbidDuplicatedPostsListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showPoCookieTagListenable => _sharedListenable;

  @override
  ValueListenable<Box> get poCookieColorListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showUserCookieNoteListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showUserCookieColorListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showRelativeTimeListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showLatestPostTimeInFeedListenable =>
      _sharedListenable;
}

class _FakeForumListService extends GetxService implements ForumListService {
  @override
  final Notifier updateForumNameNotifier = Notifier();

  @override
  final Notifier displayedForumIndexNotifier = Notifier();

  @override
  bool get hasAnyCollapsedGroup => false;

  @override
  List<ForumSidebarItem> get sidebarItems => const [];

  @override
  String? forumName(int forumId,
      {bool isTimeline = false, bool isDisplay = true}) {
    if (isTimeline) {
      return forumId == 2 ? '创作线' : '综合线';
    }
    switch (forumId) {
      case 117:
        return '技术支持';
      case 20:
        return '欢乐恶搞';
      case 999:
        return '超长测试版块名称综合讨论区A';
      default:
        return '综合版1';
    }
  }

  @override
  int maxPage(int forumId, {bool isTimeline = false}) {
    if (isTimeline) {
      return forumId == 2 ? 30 : 20;
    }
    return forumId == 117 ? 88 : 100;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeXdnmbClient implements XdnmbClient {
  @override
  Future<List<ForumThread>> getForum(int id,
          {String? cookie, int page = 1}) async =>
      const <ForumThread>[];

  @override
  Future<List<ForumThread>> getTimeline(int id,
          {String? cookie, int page = 1}) async =>
      const <ForumThread>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeClientService extends GetxService implements XdnmbClientService {
  @override
  final RxBool isReady = true.obs;

  final _FakeXdnmbClient _client = _FakeXdnmbClient();

  @override
  XdnmbClient get client => _client;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBlacklistService extends GetxService implements BlacklistService {
  @override
  final RxBool isReady = true.obs;

  @override
  final Notifier forumBlacklistNotifier = Notifier();

  @override
  final Notifier postAndUserBlacklistNotifier = Notifier();

  @override
  bool hasPost(int postId) => false;

  @override
  bool hasUser(String userHash) => false;

  @override
  bool hasForum({required int forumId, required int timelineId}) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePersistentDataService extends GetxService
    implements PersistentDataService {
  @override
  final RxBool isReady = false.obs;

  @override
  bool get isKeyboardVisible => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserService extends GetxService implements UserService {
  @override
  final RxBool isReady = true.obs;

  @override
  final Notifier cookieNotifier = Notifier();

  @override
  final ValueListenable<Box> browseCookieListenable = _FakeBoxListenable();

  @override
  bool get hasBrowseCookie => false;

  @override
  bool get hasPostCookie => false;

  @override
  Color? getCookieColor(String userHash) => null;

  @override
  String? getCookieNote(String userHash) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTimeService extends GetxService implements TimeService {
  @override
  final RxBool isReady = true.obs;

  @override
  DateTime now = DateTime(2026, 12, 23, 12, 0, 0);

  @override
  void updateTime() {}

  @override
  String relativeTime(DateTime time) => '3分钟前';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTagService extends GetxService implements TagService {
  @override
  final RxBool isReady = true.obs;

  final _FakeTagBoxListenable _listenable = _FakeTagBoxListenable();

  @override
  ValueListenable<Box<TagData>> tagListenable(List<int>? keys) => _listenable;

  @override
  TagData? getTagData(int id) =>
      TagData(id: id, name: '测试标签$id', pinnedPosts: <int>[]);

  @override
  bool tagIdExists(int id) => true;

  @override
  int get tagsCount => 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Post _makePost({
  required int id,
  int forumId = 4,
  int replyCount = 0,
  String userHash = 'Tester1',
  String title = '无标题',
  String name = '无名氏',
  String content = '测试正文',
  bool isAdmin = false,
  DateTime? postTime,
}) =>
    Post(
      id: id,
      forumId: forumId,
      replyCount: replyCount,
      postTime: postTime ?? DateTime(2026, 12, 23, 23, 59, 59),
      userHash: userHash,
      name: name,
      title: title,
      content: content,
      image: '',
      imageExtension: '',
      isAdmin: isAdmin,
    );

class _DeclarativeTestPage extends Page<void> {
  final Widget child;

  const _DeclarativeTestPage({super.key, required this.child});

  @override
  Route<void> createRoute(BuildContext context) => MaterialPageRoute<void>(
        settings: this,
        builder: (_) => child,
      );
}

void main() {
  late _TestSettingsService settings;
  late ControllerStacksService stacks;
  final hub = DesktopInteractionHub.instance;

  void resetStacksWith(List<PostListController> controllers) {
    final previousCount = stacks.length;
    for (final controller in controllers) {
      stacks.addNewStack(controller);
    }
    for (int i = previousCount - 1; i >= 0; i--) {
      stacks.removeStackAt(i, recordClosed: false);
    }
    stacks.index = 0;
  }

  void setDesktopSurface(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
  }) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> sendChord(
    WidgetTester tester,
    List<LogicalKeyboardKey> modifiers,
    LogicalKeyboardKey key,
  ) async {
    for (final mod in modifiers) {
      await tester.sendKeyDownEvent(mod);
    }
    try {
      await tester.sendKeyEvent(key);
    } finally {
      for (final mod in modifiers.reversed) {
        await tester.sendKeyUpEvent(mod);
      }
    }
  }

  setUpAll(() {
    SettingsService.shouldShowGuide = false;
    SettingsService.isShowGuide = false;

    settings = _TestSettingsService();
    stacks = ControllerStacksService(enablePersistence: false);
    stacks.isReady.value = true;

    Get.put<SettingsService>(settings);
    Get.put<ForumListService>(_FakeForumListService());
    Get.put<XdnmbClientService>(_FakeClientService());
    Get.put<BlacklistService>(_FakeBlacklistService());
    Get.put<PersistentDataService>(_FakePersistentDataService());
    Get.put<UserService>(_FakeUserService());
    Get.put<TimeService>(_FakeTimeService());
    Get.put<TagService>(_FakeTagService());
    Get.put<ControllerStacksService>(stacks);

    AppTheme.updatePostTextStyles();
  });

  setUp(() {
    settings.wideSidebarExpanded = true;
    settings.showWideTabBar = true;
    settings.autoHideAppBar = false;
    settings.wideLayoutMode = 0;
    settings.waterfallMaxCardWidth =
        SettingsService.defaultWaterfallMaxCardWidth;
    settings.waterfallMaxLines = SettingsService.defaultWaterfallMaxLines;
    settings.enableDesktopHover = true;
    settings.testShowImage = false;
    settings.testShowRelativeTime = false;
    settings.testShowPoCookieTag = true;
    settings.testMaxPagesEachTab = 0;
    settings.testHeaderFontSize = 14.0;
    settings.testContentFontSize = 16.0;
    AppTheme.updatePostTextStyles();

    stacks.syncLayoutState(isWide: false, wideLayoutMode: 0);
    hub.resetPaneTrackingForTest();
    hub.onEscapeSplitPanel = null;
    hub.activeAutoscrollCancel = null;
    hub.dismissAllHoverOverlays();
    MiddleClickCoordinator.reset();
    TabPopupTracker.reset();
    resetStacksWith([ForumController(id: 4, page: 1)]);
  });

  group(
      '1. TabPopupTracker + TabPopupRouteObserver + DesktopInteractionHub in Waterfall Mode',
      () {
    testWidgets(
      'Waterfall State B (2+ declarative pages) keeps hasTabPopupOpen false, allows all global shortcuts, and blocks them only while a real DialogRoute is open',
      (tester) async {
        setDesktopSurface(tester);

        settings.wideLayoutMode = 1;
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

        final threadMainPost = _makePost(
          id: 62000100,
          forumId: 4,
          replyCount: 40,
          userHash: 'PoAuthor',
          content: '瀑布流串详情测试',
        );
        final threadController = ThreadController(
          id: 62000100,
          page: 1,
          mainPost: threadMainPost,
        );
        resetStacksWith([ForumController(id: 4, page: 1)]);
        stacks.pushController(threadController);

        int refreshCount = 0;
        threadController.addListener(() => refreshCount++);

        final keyId = stacks.getKeyId(0);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: Scaffold(
              body: ListenBuilder(
                listenable: stacks.getStackNotifier(0),
                builder: (context, _) {
                  final controllers = stacks.getControllers(0);
                  return Navigator(
                    key: Get.nestedKey(keyId),
                    observers: [TabPopupTracker.observerFor(keyId)],
                    pages: [
                      for (final data in controllers)
                        _DeclarativeTestPage(
                          key: ValueKey<int>(data.key),
                          child: Center(
                            child: Text(
                              'page_${data.controller.postListType.name}_${data.controller.id}',
                            ),
                          ),
                        ),
                    ],
                    onDidRemovePage: (_) {},
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final nestedNav = Get.nestedKey(keyId)!.currentState!;
        expect(stacks.controllersCount(0), 2);
        expect(nestedNav.canPop(), isTrue);
        // Core parity fix: multi-page Navigator stack is NOT a tab popup!
        expect(TabPopupTracker.hasPopup(keyId), isFalse);
        expect(hub.hasTabPopupOpen(), isFalse);

        // F5 & Ctrl+R refresh the active thread controller
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pump();
        expect(refreshCount, 1);

        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.keyR,
        );
        await tester.pump();
        expect(refreshCount, 2);

        // P toggles Only-Po in-place without growing the stack
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(0), 2);
        expect(stacks.getController(0).isOnlyPoThread, isTrue);
        expect(stacks.getController(0).id, 62000100);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(0), 2);
        expect(stacks.getController(0).isThread, isTrue);
        expect(stacks.getController(0).id, 62000100);

        // Re-attach listener to the freshly replaced ThreadController
        int postToggleRefreshes = 0;
        stacks.getController(0).addListener(() => postToggleRefreshes++);

        // Ctrl+\ toggles layout synchronously on wide viewport
        expect(settings.wideLayoutMode, 1);
        expect(stacks.isSplitViewActive.value, isFalse);
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.backslash,
        );
        expect(settings.wideLayoutMode, 0);
        expect(stacks.isSplitViewActive.value, isTrue);

        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.backslash,
        );
        expect(settings.wideLayoutMode, 1);
        expect(stacks.isSplitViewActive.value, isFalse);

        // Ctrl+\ is a no-op on narrow viewport
        stacks.syncLayoutState(isWide: false, wideLayoutMode: 1);
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.backslash,
        );
        expect(settings.wideLayoutMode, 1);
        expect(stacks.isSplitViewActive.value, isFalse);
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

        // Push a real DialogRoute (PopupRoute) onto the nested Navigator
        nestedNav.push<void>(
          DialogRoute<void>(
            context: nestedNav.context,
            builder: (_) => const AlertDialog(
              content: Text('嵌套弹窗内容'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('嵌套弹窗内容'), findsOneWidget);
        expect(TabPopupTracker.hasPopup(keyId), isTrue);
        expect(TabPopupTracker.observerFor(keyId).popupCount, 1);
        expect(hub.hasTabPopupOpen(), isTrue);

        // Main shortcuts are blocked while popup is open
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.keyR,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.backslash,
        );
        await tester.pump();

        expect(postToggleRefreshes, 0);
        expect(stacks.getController(0).isThread, isTrue);
        expect(settings.wideLayoutMode, 1);
        expect(stacks.controllersCount(0), 2);

        // Esc pops ONLY the popup, preserving the 2-page Waterfall stack
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(find.text('嵌套弹窗内容'), findsNothing);
        expect(TabPopupTracker.hasPopup(keyId), isFalse);
        expect(hub.hasTabPopupOpen(), isFalse);
        expect(stacks.controllersCount(0), 2);
        expect(nestedNav.canPop(), isTrue);

        // Shortcuts work again immediately after popup dismissal
        await tester.sendKeyEvent(LogicalKeyboardKey.f5);
        await tester.pump();
        expect(postToggleRefreshes, 1);

        // Alt+Left goes back and populates forwardStack; Alt+Right restores
        await sendChord(
          tester,
          [LogicalKeyboardKey.altLeft],
          LogicalKeyboardKey.arrowLeft,
        );
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(0), 1);
        expect(stacks.getController(0).isForum, isTrue);
        expect(stacks.canGoForward(0), isTrue);

        await sendChord(
          tester,
          [LogicalKeyboardKey.altLeft],
          LogicalKeyboardKey.arrowRight,
        );
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(0), 2);
        expect(stacks.getController(0).id, 62000100);
        expect(stacks.canGoForward(0), isFalse);

        // Esc with no popup goes back via stacks.goBack() recording forwardStack
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(0), 1);
        expect(stacks.getController(0).isForum, isTrue);
        expect(stacks.canGoForward(0), isTrue);

        await sendChord(
          tester,
          [LogicalKeyboardKey.altLeft],
          LogicalKeyboardKey.arrowRight,
        );
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(0), 2);
        expect(stacks.getController(0).id, 62000100);

        EasyLoading.dismiss(animation: false);
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'Ctrl+Tab / Ctrl+Shift+Tab / Ctrl+PageDown / Ctrl+PageUp switch tabs cleanly in Waterfall State B (2+ pages)',
      (tester) async {
        setDesktopSurface(tester);

        settings.wideLayoutMode = 1;
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

        resetStacksWith([
          ForumController(id: 4, page: 1),
          ForumController(id: 117, page: 1),
          TimelineController(id: 1, page: 1),
        ]);
        // Push a second page on tab 0 so its nested Navigator has canPop() == true
        stacks.pushController(ForumController(id: 20, page: 1), 0);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: Scaffold(
              body: PostListPage(
                key: PostListPage.pageKey,
                isSplitView: false,
                showInlineAppBar: true,
                useDockedSidebar: true,
                hasTopTabBar: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tab0KeyId = stacks.getKeyId(0);
        expect(Get.nestedKey(tab0KeyId)!.currentState!.canPop(), isTrue);
        expect(hub.hasTabPopupOpen(), isFalse);
        expect(stacks.index, 0);

        // Ctrl+Tab cycles forward 0 -> 1 -> 2 -> 0
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.tab,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 1);

        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.tab,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 2);

        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.tab,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 0);

        // Ctrl+Shift+Tab wraps backward 0 -> 2
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft],
          LogicalKeyboardKey.tab,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 2);

        // Ctrl+PageDown wraps forward 2 -> 0 -> 1
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.pageDown,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 0);

        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.pageDown,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 1);

        // Ctrl+PageUp moves backward 1 -> 0 -> 2
        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.pageUp,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 0);

        await sendChord(
          tester,
          [LogicalKeyboardKey.controlLeft],
          LogicalKeyboardKey.pageUp,
        );
        await tester.pumpAndSettle();
        expect(stacks.index, 2);

        EasyLoading.dismiss(animation: false);
        await tester.pump(const Duration(seconds: 3));
      },
    );

    test('TabPopupRouteObserver tracks push/pop/remove/replace and TabPopupTracker disposes with closed tabs',
        () {
      resetStacksWith([
        ForumController(id: 4, page: 1),
        ForumController(id: 20, page: 1),
      ]);
      final tab1KeyId = stacks.getKeyId(1);
      final observer = TabPopupTracker.observerFor(tab1KeyId);

      final pageRoute = MaterialPageRoute<void>(builder: (_) => const SizedBox());
      final popup1 = RawDialogRoute<void>(
        pageBuilder: (_, _, _) => const SizedBox(),
      );
      final popup2 = RawDialogRoute<void>(
        pageBuilder: (_, _, _) => const SizedBox(),
      );

      observer.didPush(pageRoute, null);
      expect(observer.hasPopup, isFalse);

      observer.didPush(popup1, pageRoute);
      expect(observer.hasPopup, isTrue);
      expect(observer.popupCount, 1);

      // Replacing a PopupRoute with another PopupRoute preserves count
      observer.didReplace(newRoute: popup2, oldRoute: popup1);
      expect(observer.popupCount, 1);

      // Removing the PopupRoute brings count back to 0
      observer.didRemove(popup2, pageRoute);
      expect(observer.hasPopup, isFalse);
      expect(observer.popupCount, 0);

      // Closing the tab disposes its tracker entry
      observer.didPush(popup1, pageRoute);
      expect(TabPopupTracker.hasPopup(tab1KeyId), isTrue);
      stacks.removeStackAt(1, recordClosed: false);
      expect(TabPopupTracker.hasPopup(tab1KeyId), isFalse);
    });

    testWidgets(
      'TabPopupTracker.registerObserver / unregisterObserver resets popup count when a tab Navigator unmounts with an open dialog',
      (tester) async {
        setDesktopSurface(tester);

        settings.wideLayoutMode = 1;
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        resetStacksWith([
          ForumController(id: 4, page: 1),
          ForumController(id: 117, page: 1),
        ]);

        final mountPages = ValueNotifier<bool>(true);
        addTearDown(mountPages.dispose);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: mountPages,
                builder: (_, mounted, _) => mounted
                    ? PostListPage(
                        key: PostListPage.pageKey,
                        isSplitView: false,
                        showInlineAppBar: true,
                        useDockedSidebar: true,
                        hasTopTabBar: true,
                      )
                    : const Center(child: Text('已卸载导航宿主')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tab0KeyId = stacks.getKeyId(0);
        final tab0Nav = Get.nestedKey(tab0KeyId)!.currentState!;

        // Open a real DialogRoute inside Tab 0's nested Navigator
        tab0Nav.push<void>(
          DialogRoute<void>(
            context: tab0Nav.context,
            builder: (_) => const AlertDialog(content: Text('切换标签前弹窗')),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('切换标签前弹窗'), findsOneWidget);
        expect(TabPopupTracker.hasPopup(tab0KeyId), isTrue);
        expect(hub.hasTabPopupOpen(), isTrue);

        // Switching to Tab 1 isolates active-tab popup state (Tab 1 has no popup)
        PostListPage.pageKey.currentState!.jumpToPage(1);
        await tester.pumpAndSettle();
        expect(stacks.index, 1);
        expect(hub.hasTabPopupOpen(), isFalse);

        // Unmounting PostListPage disposes Tab 0's _TabNavigatorHost while its DialogRoute is still open
        // (Flutter's Navigator.dispose does NOT invoke didPop; unregisterObserver must reset popupCount)
        mountPages.value = false;
        await tester.pumpAndSettle();

        expect(find.text('已卸载导航宿主'), findsOneWidget);
        expect(TabPopupTracker.hasPopup(tab0KeyId), isFalse);
        expect(hub.hasTabPopupOpen(0), isFalse);

        // Remounting PostListPage and returning to Tab 0 starts with clean hasTabPopupOpen == false
        stacks.index = 0;
        mountPages.value = true;
        await tester.pumpAndSettle();

        expect(TabPopupTracker.hasPopup(tab0KeyId), isFalse);
        expect(hub.hasTabPopupOpen(), isFalse);

        // Also verify registerObserver / unregisterObserver identity guard directly
        final oldObserver = TabPopupRouteObserver();
        final newObserver = TabPopupRouteObserver();
        final popup = RawDialogRoute<void>(
          pageBuilder: (_, _, _) => const SizedBox(),
        );
        oldObserver.didPush(popup, null);
        newObserver.didPush(popup, null);

        TabPopupTracker.registerObserver(9001, oldObserver);
        TabPopupTracker.registerObserver(9001, newObserver);
        TabPopupTracker.unregisterObserver(9001, oldObserver);
        // Old observer reset, but newer registered observer remains intact
        expect(oldObserver.popupCount, 0);
        expect(TabPopupTracker.hasPopup(9001), isTrue);

        TabPopupTracker.unregisterObserver(9001, newObserver);
        expect(newObserver.popupCount, 0);
        expect(TabPopupTracker.hasPopup(9001), isFalse);
      },
    );
  });

  group('2. ControllerStacksService parity & history hygiene', () {
    test(
      'syncLayoutState and syncWideLayoutMode synchronously update isSplitViewActive and clear splitBackStack when exiting Split View',
      () {
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        expect(stacks.isWideViewport.value, isTrue);
        expect(stacks.isSplitViewActive.value, isTrue);

        stacks.openThreadController(
          ThreadController(id: 101, page: 1),
          fromList: true,
        );
        stacks.openThreadController(
          ThreadController(id: 102, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        // Exiting Split View via wideLayoutMode -> Waterfall clears splitBackStack
        stacks.syncWideLayoutMode(1);
        expect(stacks.isSplitViewActive.value, isFalse);
        expect(stacks.isWideViewport.value, isTrue);

        // Re-entering Split View confirms stale splitBackStack was cleared
        stacks.syncWideLayoutMode(0);
        expect(stacks.isSplitViewActive.value, isTrue);
        expect(stacks.canPopDetail(), isFalse);

        // Rebuild splitBackStack, then exit Split View via narrow viewport resize
        stacks.openThreadController(
          ThreadController(id: 103, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        stacks.syncLayoutState(isWide: false, wideLayoutMode: 0);
        expect(stacks.isWideViewport.value, isFalse);
        expect(stacks.isSplitViewActive.value, isFalse);

        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        expect(stacks.isSplitViewActive.value, isTrue);
        expect(stacks.canPopDetail(), isFalse);
      },
    );

    test(
      'splitBackStack clears on non-thread pushController, closeDetailThreads, and popMasterController',
      () {
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);

        // Case A: non-thread pushController clears splitBackStack
        stacks.openThreadController(
          ThreadController(id: 201, page: 1),
          fromList: true,
        );
        stacks.openThreadController(
          ThreadController(id: 202, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        stacks.pushController(ForumController(id: 20, page: 1));
        stacks.openThreadController(
          ThreadController(id: 203, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isFalse);
        expect(stacks.goBack(), isTrue);
        expect(stacks.getController().isForum, isTrue);
        expect(stacks.getController().id, 20);

        // Case B: closeDetailThreads clears splitBackStack
        resetStacksWith([ForumController(id: 4, page: 1)]);
        stacks.openThreadController(
          ThreadController(id: 301, page: 1),
          fromList: true,
        );
        stacks.openThreadController(
          ThreadController(id: 302, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        stacks.closeDetailThreads();
        expect(stacks.activeDetailThreadId(), isNull);
        expect(stacks.canGoForward(), isTrue);

        stacks.openThreadController(
          ThreadController(id: 303, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isFalse);

        // Case C: popMasterController clears splitBackStack and restores previous master
        resetStacksWith([ForumController(id: 4, page: 1)]);
        stacks.pushController(ForumController(id: 20, page: 1));
        stacks.openThreadController(
          ThreadController(id: 401, page: 1),
          fromList: true,
        );
        stacks.openThreadController(
          ThreadController(id: 402, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        stacks.popMasterController();
        expect(stacks.getController().isForum, isTrue);
        expect(stacks.getController().id, 4);

        stacks.openThreadController(
          ThreadController(id: 403, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isFalse);
      },
    );

    test(
      'canPopDetail returns true when splitBackStack is non-empty (Thread A -> B -> C)',
      () {
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);

        stacks.openThreadController(
          ThreadController(id: 501, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isFalse);

        stacks.openThreadController(
          ThreadController(id: 502, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        stacks.openThreadController(
          ThreadController(id: 503, page: 1),
          fromList: true,
        );
        expect(stacks.canPopDetail(), isTrue);

        // Back C -> B: A still in splitBackStack => canPopDetail remains true
        expect(stacks.goBack(), isTrue);
        expect(stacks.activeDetailThreadId(), 502);
        expect(stacks.canPopDetail(), isTrue);

        // Back B -> A: splitBackStack now empty => canPopDetail becomes false
        expect(stacks.goBack(), isTrue);
        expect(stacks.activeDetailThreadId(), 501);
        expect(stacks.canPopDetail(), isFalse);
      },
    );

    test(
      'recordPopFromGesture pushes top controller to forwardStack and pops cleanly',
      () {
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        stacks.pushController(ThreadController(id: 601, page: 3));
        expect(stacks.controllersCount(), 2);
        expect(stacks.canGoForward(), isFalse);

        stacks.recordPopFromGesture();
        expect(stacks.controllersCount(), 1);
        expect(stacks.getController().isForum, isTrue);
        expect(stacks.canGoForward(), isTrue);

        // Forward restores exact thread & page
        expect(stacks.goForward(), isTrue);
        expect(stacks.controllersCount(), 2);
        expect(stacks.getController().id, 601);
        expect(stacks.getController().page, 3);

        // Calling recordPopFromGesture at root (length 1) is a safe no-op
        resetStacksWith([ForumController(id: 4, page: 1)]);
        stacks.recordPopFromGesture();
        expect(stacks.controllersCount(), 1);
        expect(stacks.canGoForward(), isFalse);
      },
    );

    testWidgets(
      'Shift+F5 / resolveTargetController(preferMaster: true) resolves non-postable master controllers in Split View',
      (tester) async {
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        hub.setHoveredPane(ActivePane.detail);

        final nonPostableMasters = <PostListController>[
          FeedController(page: 1),
          HistoryController(page: 1),
          TaggedPostListController(id: 7, page: 1),
        ];

        for (int i = 0; i < nonPostableMasters.length; i++) {
          final master = nonPostableMasters[i];
          final detail = ThreadController(id: 700 + i, page: 1);
          resetStacksWith([master]);
          stacks.openThreadController(detail, fromList: true);

          expect(master.canPost, isFalse);
          expect(hub.resolveTargetController(preferForum: true), isNull);
          expect(hub.resolveTargetController(preferMaster: true), same(master));
          expect(hub.resolveTargetController(), same(detail));
        }

        // Verify real Shift+F5 keyboard shortcut refreshes FeedController master, not detail
        final feedMaster = FeedController(page: 1);
        final detailThread = ThreadController(id: 799, page: 1);
        int masterRefreshes = 0;
        int detailRefreshes = 0;
        feedMaster.addListener(() => masterRefreshes++);
        detailThread.addListener(() => detailRefreshes++);

        resetStacksWith([feedMaster]);
        stacks.openThreadController(detailThread, fromList: true);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump();

        await sendChord(
          tester,
          [LogicalKeyboardKey.shiftLeft],
          LogicalKeyboardKey.f5,
        );
        await tester.pump();

        expect(masterRefreshes, 1);
        expect(detailRefreshes, 0);
      },
    );

    test(
      'maxPageForController returns expected bounds for Thread, OnlyPoThread, Forum, Timeline, Feed, and non-paged lists',
      () {
        final post0 = _makePost(id: 801, replyCount: 0);
        final post38 = _makePost(id: 802, replyCount: 38);
        final post39 = _makePost(id: 803, replyCount: 39);

        final t0 = ThreadController(id: 801, page: 1, mainPost: post0);
        final t38 = ThreadController(id: 802, page: 1, mainPost: post38);
        final t39 = OnlyPoThreadController(id: 803, page: 1, mainPost: post39);
        final tNoMain = ThreadController(id: 804, page: 1, mainPost: null);
        final forum4 = ForumController(id: 4, page: 1);
        final forum117 = ForumController(id: 117, page: 1);
        final timeline1 = TimelineController(id: 1, page: 1);
        final timeline2 = TimelineController(id: 2, page: 1);
        final feed = FeedController(page: 1);
        final history = HistoryController(page: 1);
        final tagged = TaggedPostListController(id: 1, page: 1);

        addTearDown(() {
          for (final c in <PostListController>[
            t0,
            t38,
            t39,
            tNoMain,
            forum4,
            forum117,
            timeline1,
            timeline2,
            feed,
            history,
            tagged,
          ]) {
            c.dispose();
          }
        });

        expect(maxPageForController(t0), 1);
        expect(maxPageForController(t38), 2);
        expect(maxPageForController(t39), 3);
        expect(maxPageForController(tNoMain), isNull);
        expect(maxPageForController(forum4), 100);
        expect(maxPageForController(forum117), 88);
        expect(maxPageForController(timeline1), 20);
        expect(maxPageForController(timeline2), 30);
        expect(maxPageForController(feed), isNull);
        expect(maxPageForController(history), isNull);
        expect(maxPageForController(tagged), isNull);
      },
    );

    test(
      'atomic replaceLastController on a 1-controller single-thread tab never throws StateError in listeners or on P toggle',
      () {
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        final singleThread = ThreadController(
          id: 62000900,
          page: 1,
          mainPost: _makePost(id: 62000900, forumId: 4),
        );
        resetStacksWith([singleThread]);
        expect(stacks.controllersCount(), 1);

        final observedFromGlobal = <PostListController>[];
        final observedFromStack = <PostListController>[];
        void onGlobalChanged() => observedFromGlobal.add(PostListController.get());
        void onStackChanged() => observedFromStack.add(PostListController.get());

        stacks.notifier.addListener(onGlobalChanged);
        stacks.getStackNotifier(0).addListener(onStackChanged);
        addTearDown(() {
          stacks.notifier.removeListener(onGlobalChanged);
          if (stacks.length > 0) {
            stacks.getStackNotifier(0).removeListener(onStackChanged);
          }
        });

        // Direct atomic replaceLastController on 1-controller stack notifies ONCE with new controller
        stacks.replaceLastController(
          OnlyPoThreadController(
            id: 62000900,
            page: 1,
            mainPost: singleThread.mainPost,
          ),
        );

        expect(stacks.controllersCount(), 1);
        expect(stacks.getController().isOnlyPoThread, isTrue);
        expect(observedFromGlobal.length, 1);
        expect(observedFromGlobal.single.isOnlyPoThread, isTrue);
        expect(observedFromStack.length, 1);
        expect(observedFromStack.single.isOnlyPoThread, isTrue);

        // Pressing P through DesktopInteractionHub on 1-controller stack toggles back atomically
        final handled = hub.handleKeyEvent(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyP,
            logicalKey: LogicalKeyboardKey.keyP,
            timeStamp: Duration.zero,
          ),
          onOpenShortcutSheet: () {},
        );
        expect(handled, isTrue);
        expect(stacks.controllersCount(), 1);
        expect(stacks.getController().isThread, isTrue);
        expect(observedFromGlobal.length, 2);
        expect(observedFromGlobal.last.isThread, isTrue);
      },
    );
  });

  group(
      '3. Middle-Click Autoscroll + MiddleClickCoordinator + PostMiddleClickListener',
      () {
    testWidgets(
      'middle-clicking a card/link followed by a single middle-click on empty scroll area STILL enters sticky autoscroll',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        int cardMiddleTaps = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 600,
                height: 400,
                child: MiddleClickAutoscrollWrapper(
                  scrollController: scrollController,
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: 80,
                    itemBuilder: (_, index) {
                      if (index == 0) {
                        return PostMiddleClickListener(
                          onMiddleTap: () => cardMiddleTaps++,
                          child: const SizedBox(
                            height: 60,
                            child: Center(child: Text('可中键卡片')),
                          ),
                        );
                      }
                      return SizedBox(
                        height: 60,
                        child: Center(child: Text('空白滚动行 $index')),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1: Middle-click on card triggers onMiddleTap and does NOT activate autoscroll
        final cardCenter = tester.getCenter(find.text('可中键卡片'));
        final cardMouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await cardMouse.down(cardCenter);
        await tester.pump();
        await cardMouse.up();
        await tester.pump();

        expect(cardMiddleTaps, 1);
        expect(hub.activeAutoscrollCancel, isNull);

        // Step 2: Simulate stale link-handled state (regression for beginLinkTargetPress + completeLinkTargetPress)
        MiddleClickCoordinator.beginLinkTargetPress();
        expect(MiddleClickCoordinator.completeLinkTargetPress(), isTrue);
        expect(MiddleClickCoordinator.wasHandledByLinkTarget, isTrue);

        // Step 3: Single middle-click on empty scroll area MUST STILL enter sticky autoscroll
        final emptyCenter = tester.getCenter(find.text('空白滚动行 3'));
        final emptyMouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await emptyMouse.down(emptyCenter);
        await tester.pump();
        await emptyMouse.up();
        await tester.pump();

        expect(hub.activeAutoscrollCancel, isNotNull);
        expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);

        // Moving pointer in sticky mode (without holding button) scrolls the list
        await emptyMouse.moveTo(emptyCenter + const Offset(0, 120));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 140));

        expect(scrollController.offset, greaterThan(40.0));

        // Cancel sticky autoscroll cleanly
        hub.activeAutoscrollCancel!.call();
        await tester.pumpAndSettle();
        expect(hub.activeAutoscrollCancel, isNull);
        expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
      },
    );

    testWidgets(
      'dragging >= 8px on a card with middle button cancels onMiddleTap and onPointerCancel resets coordinator cleanly',
      (tester) async {
        int middleTaps = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: PostMiddleClickListener(
                  onMiddleTap: () => middleTaps++,
                  child: const SizedBox(
                    width: 240,
                    height: 120,
                    child: ColoredBox(
                      color: Colors.blueGrey,
                      child: Center(child: Text('中键卡片')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final center = tester.getCenter(find.text('中键卡片'));

        // Dragging >= 8px cancels onMiddleTap and resets coordinator
        final dragMouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await dragMouse.down(center);
        await tester.pump();
        expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isTrue);

        await dragMouse.moveTo(center + const Offset(0, 12));
        await tester.pump();
        await dragMouse.up();
        await tester.pump();

        expect(middleTaps, 0);
        expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isFalse);
        expect(MiddleClickCoordinator.wasHandledByLinkTarget, isFalse);

        // Pointer cancel resets coordinator cleanly and leaves card usable for next tap
        final cancelMouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await cancelMouse.down(center);
        await tester.pump();
        expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isTrue);

        await cancelMouse.cancel();
        await tester.pump();

        expect(middleTaps, 0);
        expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isFalse);
        expect(MiddleClickCoordinator.wasConsumedByAutoscroll, isFalse);
        expect(MiddleClickCoordinator.wasHandledByLinkTarget, isFalse);

        // Subsequent normal middle-click succeeds
        final clickMouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await clickMouse.down(center);
        await tester.pump();
        await clickMouse.up();
        await tester.pump();

        expect(middleTaps, 1);
      },
    );
  });

  group('4. Hover Popover Esc Ordering & DesktopImageDropTarget Guards', () {
    testWidgets(
      'TelegramHoverPopoverTrigger registers with DesktopInteractionHub so Esc dismisses peek BEFORE back navigation or route pop',
      (tester) async {
        setDesktopSurface(tester);

        settings.wideLayoutMode = 1;
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        resetStacksWith([ForumController(id: 4, page: 1)]);
        stacks.pushController(ThreadController(id: 62000200, page: 1));

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: Scaffold(
              body: Center(
                child: TelegramHoverPopoverTrigger(
                  enableHoverPeek: true,
                  hoverDelay: const Duration(milliseconds: 20),
                  dismissDelay: const Duration(milliseconds: 300),
                  popoverBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('悬停气泡预览'),
                  ),
                  childBuilder: (_, isPeeking) => SizedBox(
                    width: 120,
                    height: 44,
                    child: Center(
                      child: Text(isPeeking ? '正在预览' : '悬停触发按钮'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(find.text('悬停触发按钮')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();

        expect(find.text('悬停气泡预览'), findsOneWidget);
        expect(stacks.controllersCount(), 2);

        // 1st Esc: dismisses hover peek ONLY, does NOT call stacks.goBack()
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(find.text('悬停气泡预览'), findsNothing);
        expect(stacks.controllersCount(), 2);

        // 2nd Esc: now invokes stacks.goBack()
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(stacks.controllersCount(), 1);

        // Also verify Esc ordering when a pushed root route (e.g. Settings/Drafts)
        // contains TelegramHoverPopoverTrigger:
        // 1st Esc dismisses hover peek, 2nd Esc pops the pushed root route.
        Navigator.of(tester.element(find.byType(Scaffold)), rootNavigator: true)
            .push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Center(
                child: TelegramHoverPopoverTrigger(
                  enableHoverPeek: true,
                  hoverDelay: const Duration(milliseconds: 20),
                  dismissDelay: const Duration(milliseconds: 300),
                  popoverBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('二级页悬停预览'),
                  ),
                  childBuilder: (_, _) => const SizedBox(
                    width: 120,
                    height: 40,
                    child: Center(child: Text('二级页触发器')),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('二级页触发器'), findsOneWidget);

        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();
        await mouse.moveTo(tester.getCenter(find.text('二级页触发器')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();
        expect(find.text('二级页悬停预览'), findsOneWidget);

        // 1st Esc closes ONLY hover peek, keeping pushed route open
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('二级页悬停预览'), findsNothing);
        expect(find.text('二级页触发器'), findsOneWidget);

        // Move mouse off center before popping so home trigger isn't re-hovered at teardown
        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();

        // 2nd Esc pops the pushed root route
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('二级页触发器'), findsNothing);
      },
    );

    testWidgets(
      'DesktopImageDropTarget(enabled: false) ignores drop and paste events while enabled: true accepts them',
      (tester) async {
        const channel = MethodChannel('xiadaoex/desktop_io');
        final pngBytes = Uint8List.fromList(
          img.encodePng(img.Image(width: 4, height: 4)),
        );
        final tempDir = Directory.systemTemp.createTempSync('waterfall_drop_');
        final pngFile = File('${tempDir.path}/sample.png')
          ..writeAsBytesSync(pngBytes);
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        int clipboardReadCalls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'readClipboardImage') {
            clipboardReadCalls++;
            return <String, Object>{
              'bytes': pngBytes,
              'name': 'clipboard.png',
            };
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final imported = <DesktopImportedImage>[];
        final enabledNotifier = ValueNotifier<bool>(false);
        addTearDown(enabledNotifier.dispose);
        final textController = TextEditingController();
        addTearDown(textController.dispose);
        late BuildContext childContext;

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: EasyLoading.init(),
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: enabledNotifier,
                builder: (context, enabled, _) => Center(
                  child: SizedBox(
                    width: 300,
                    height: 160,
                    child: DesktopImageDropTarget(
                      enabled: enabled,
                      acceptDropAnywhere: true,
                      textController: textController,
                      onImageImported: imported.add,
                      child: Builder(
                        builder: (ctx) {
                          childContext = ctx;
                          return TextField(
                            controller: textController,
                            autofocus: true,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> dispatchNativeDragRaw(
          String method,
          Map<String, Object?> args,
        ) async {
          final encoded = const StandardMethodCodec()
              .encodeMethodCall(MethodCall(method, args));
          await TestDefaultBinaryMessengerBinding
              .instance.defaultBinaryMessenger
              .handlePlatformMessage('xiadaoex/desktop_io', encoded, null);
        }

        Future<void> dispatchNativeDrag(
          String method,
          Map<String, Object?> args,
        ) async {
          await dispatchNativeDragRaw(method, args);
          await tester.pump();
        }

        // enabled: false -> PasteTextIntent action is NOT registered on DesktopImageDropTarget's Actions
        final disabledActions = tester.widget<Actions>(
          find
              .descendant(
                of: find.byType(DesktopImageDropTarget),
                matching: find.byType(Actions),
              )
              .first,
        );
        expect(disabledActions.actions.containsKey(PasteTextIntent), isFalse);

        Actions.maybeInvoke(
          childContext,
          const PasteTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(clipboardReadCalls, 0);
        expect(imported, isEmpty);

        // On Windows, also exercise native drag enter/drop & clipboard paste via MethodChannel
        if (Platform.isWindows) {
          await dispatchNativeDrag('onDragEnter', {'x': 150.0, 'y': 80.0});
          expect(find.text('松开鼠标以添加图片'), findsNothing);

          await dispatchNativeDrag('onDrop', {
            'x': 150.0,
            'y': 80.0,
            'paths': [pngFile.path],
          });
          await tester.pump(const Duration(milliseconds: 50));
          expect(imported, isEmpty);

          // Flip to enabled: true -> PasteTextIntent registers & drag overlay + drop + paste work
          enabledNotifier.value = true;
          await tester.pump();

          final enabledActions = tester.widget<Actions>(
            find
                .descendant(
                  of: find.byType(DesktopImageDropTarget),
                  matching: find.byType(Actions),
                )
                .first,
          );
          expect(enabledActions.actions.containsKey(PasteTextIntent), isTrue);

          await dispatchNativeDrag('onDragEnter', {'x': 150.0, 'y': 80.0});
          expect(find.text('松开鼠标以添加图片'), findsOneWidget);

          // Disabling mid-drag clears the drag overlay immediately
          enabledNotifier.value = false;
          await tester.pump();
          expect(find.text('松开鼠标以添加图片'), findsNothing);

          // Re-enable and verify real drop imports the PNG file
          enabledNotifier.value = true;
          await tester.pump();
          await dispatchNativeDrag('onDrop', {
            'x': 150.0,
            'y': 80.0,
            'paths': [pngFile.path],
          });
          for (int i = 0; i < 30 && imported.isEmpty; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump();
          }
          expect(imported.length, 1);
          expect(imported.first.name, 'sample.png');

          // Verify real PasteTextIntent imports clipboard image when enabled: true
          Actions.maybeInvoke(
            childContext,
            const PasteTextIntent(SelectionChangedCause.keyboard),
          );
          for (int i = 0; i < 30 && imported.length < 2; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump();
          }
          expect(clipboardReadCalls, 1);
          expect(imported.length, 2);
          expect(imported.last.name, 'clipboard.png');
        }

        EasyLoading.dismiss(animation: false);
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'DesktopInteractionHub.isContextMenuOpen (pushContextMenu / popContextMenu) is independent of hasRootRouteAboveHome()',
      (tester) async {
        int closedNotifications = 0;
        void onClosed() => closedNotifications++;
        hub.registerContextMenuClosed(onClosed);
        addTearDown(() => hub.unregisterContextMenuClosed(onClosed));

        // Nested pushContextMenu / popContextMenu depth tracking
        expect(hub.isContextMenuOpen, isFalse);
        hub.pushContextMenu();
        expect(hub.isContextMenuOpen, isTrue);
        hub.pushContextMenu();
        expect(hub.isContextMenuOpen, isTrue);

        hub.popContextMenu();
        expect(hub.isContextMenuOpen, isTrue);
        expect(closedNotifications, 0);

        hub.popContextMenu();
        expect(hub.isContextMenuOpen, isFalse);
        expect(closedNotifications, 1);

        // Pushing a non-context-menu root route makes hasRootRouteAboveHome true while isContextMenuOpen stays false
        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: const Scaffold(body: Center(child: Text('首页'))),
          ),
        );
        await tester.pumpAndSettle();

        expect(hub.hasRootRouteAboveHome(), isFalse);
        expect(hub.isContextMenuOpen, isFalse);

        Get.key.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Center(child: Text('独立二级页'))),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('独立二级页'), findsOneWidget);
        expect(hub.hasRootRouteAboveHome(), isTrue);
        expect(hub.isContextMenuOpen, isFalse);

        // Opening a real cursor context menu sets isContextMenuOpen true and notifies on dismiss
        showCursorContextMenu(
          context: tester.element(find.text('独立二级页')),
          globalPosition: const Offset(200, 200),
          header: '测试菜单',
          items: [
            CursorContextMenuItem(
              icon: Icons.copy_outlined,
              label: '复制',
              onTap: () {},
            ),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.text('测试菜单'), findsOneWidget);
        expect(hub.isContextMenuOpen, isTrue);

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(find.text('测试菜单'), findsNothing);
        expect(hub.isContextMenuOpen, isFalse);
        expect(hub.hasRootRouteAboveHome(), isTrue);
        expect(closedNotifications, 2);
      },
    );

    testWidgets(
      'unmounting TelegramHoverPopoverTrigger while hover peek is open does not throw setState() called during build',
      (tester) async {
        setDesktopSurface(tester);

        final showTrigger = ValueNotifier<bool>(true);
        addTearDown(showTrigger.dispose);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Center(
                child: ValueListenableBuilder<bool>(
                  valueListenable: showTrigger,
                  builder: (_, visible, _) => visible
                      ? TelegramHoverPopoverTrigger(
                          enableHoverPeek: true,
                          hoverDelay: const Duration(milliseconds: 20),
                          dismissDelay: const Duration(milliseconds: 300),
                          popoverBuilder: (_, _) => const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('卸载时活跃预览'),
                          ),
                          childBuilder: (_, _) => const SizedBox(
                            width: 120,
                            height: 44,
                            child: Center(child: Text('待卸载触发器')),
                          ),
                        )
                      : const Text('触发器已卸载'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(find.text('待卸载触发器')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();
        expect(find.text('卸载时活跃预览'), findsOneWidget);

        // Unmount while peeking -> deactivate() + dispose() must not throw setState() during build
        showTrigger.value = false;
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('触发器已卸载'), findsOneWidget);
        expect(find.text('卸载时活跃预览'), findsNothing);
        expect(hub.dismissAllHoverOverlays(), isFalse);
      },
    );
  });

  group(
      '5. Waterfall Grid, WaterfallGridScope, Narrow Cards, Sidebar Toggle & AutoHideAppBar',
      () {
    testWidgets(
      'BiListView.buildPagedSliver(columns: 2, isReverse: true) renders cleanly inside Viewport(center) and places appendix BEFORE SliverMasonryGrid in SliverMainAxisGroup',
      (tester) async {
        setDesktopSurface(tester);

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        final upKey = UniqueKey();
        final downKey = UniqueKey();

        final upPagingController = PagingController<int, String>(
          value: PagingState<int, String>(
            pages: const [
              ['上页卡片 1', '上页卡片 2', '上页卡片 3', '上页卡片 4'],
            ],
            keys: const [1],
            hasNextPage: false,
          ),
          getNextPageKey: (_) => null,
          fetchPage: (_) async => const <String>[],
        );
        addTearDown(upPagingController.dispose);

        final downPagingController = PagingController<int, String>(
          value: PagingState<int, String>(
            pages: const [
              ['下页卡片 1', '下页卡片 2', '下页卡片 3', '下页卡片 4'],
            ],
            keys: const [2],
            hasNextPage: false,
          ),
          getNextPageKey: (_) => null,
          fetchPage: (_) async => const <String>[],
        );
        addTearDown(downPagingController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                height: 700,
                child: Scrollable(
                  controller: scrollController,
                  viewportBuilder: (context, position) => Viewport(
                    offset: position,
                    center: downKey,
                    slivers: [
                      BiListView.buildPagedSliver<String>(
                        key: upKey,
                        pagingController: upPagingController,
                        columns: 2,
                        horizontalMargin: 12.0,
                        isReverse: true,
                        builderDelegate: PagedChildBuilderDelegate<String>(
                          itemBuilder: (_, item, _) => SizedBox(
                            height: 110,
                            child: Card(child: Center(child: Text(item))),
                          ),
                          noMoreItemsIndicatorBuilder: (_) => const SizedBox(
                            height: 48,
                            child: Center(child: Text('反向顶部附录')),
                          ),
                        ),
                      ),
                      BiListView.buildPagedSliver<String>(
                        key: downKey,
                        pagingController: downPagingController,
                        columns: 2,
                        horizontalMargin: 12.0,
                        builderDelegate: PagedChildBuilderDelegate<String>(
                          itemBuilder: (_, item, _) => SizedBox(
                            height: 110,
                            child: Card(child: Center(child: Text(item))),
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
        await tester.pumpAndSettle();

        // Scroll up to reveal the entire reverse masonry sliver + appendix
        scrollController.jumpTo(scrollController.position.minScrollExtent);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('反向顶部附录'), findsOneWidget);
        expect(find.text('上页卡片 1'), findsOneWidget);
        expect(find.text('下页卡片 1'), findsOneWidget);

        // Verify structural ordering inside SliverMainAxisGroup:
        // appendix sliver MUST be index 0, SliverMasonryGrid MUST be index 1 (closest to center seam)
        final reverseGroupFinder = find.descendant(
          of: find.byKey(upKey),
          matching: find.byType(SliverMainAxisGroup),
        );
        expect(reverseGroupFinder, findsOneWidget);
        final group = tester.widget<SliverMainAxisGroup>(reverseGroupFinder);
        expect(group.children.length, 2);
        expect(group.children.first, isNot(isA<SliverMasonryGrid>()));
        expect(group.children.last, isA<SliverMasonryGrid>());

        // Verify visual vertical ordering: appendix at top edge -> reverse cards -> forward cards (no seam misplacement!)
        final appendixY = tester.getTopLeft(find.text('反向顶部附录')).dy;
        final upCardY = tester.getTopLeft(find.text('上页卡片 1')).dy;
        final downCardY = tester.getTopLeft(find.text('下页卡片 1')).dy;
        expect(appendixY, lessThan(upCardY));
        expect(upCardY, lessThan(downCardY));
      },
    );

    testWidgets(
      'WaterfallGridScope.isWaterfallOf(context) is true inside WaterfallGridScope(isWaterfallGrid: true) and false outside / in root Overlay',
      (tester) async {
        setDesktopSurface(tester);
        settings.wideLayoutMode = 1;
        settings.waterfallMaxLines = 3;
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

        bool? insideTrue;
        bool? insideFalse;
        bool? outsideScope;
        bool? overlayScope;
        int? maxLinesInWaterfall;
        int? maxLinesOutside;

        OverlayEntry? overlayEntry;
        addTearDown(() {
          overlayEntry?.remove();
          overlayEntry = null;
        });

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Column(
                children: [
                  Builder(
                    builder: (ctx) {
                      outsideScope = WaterfallGridScope.isWaterfallOf(ctx);
                      maxLinesOutside =
                          settings.listCardMaxLinesRx(ctx, normalMaxLines: 8);
                      return const SizedBox(height: 10);
                    },
                  ),
                  WaterfallGridScope(
                    isWaterfallGrid: true,
                    child: Builder(
                      builder: (ctx) {
                        insideTrue = WaterfallGridScope.isWaterfallOf(ctx);
                        maxLinesInWaterfall =
                            settings.listCardMaxLinesRx(ctx, normalMaxLines: 8);
                        return TextButton(
                          onPressed: () {
                            overlayEntry = OverlayEntry(
                              builder: (overlayCtx) {
                                overlayScope =
                                    WaterfallGridScope.isWaterfallOf(overlayCtx);
                                return const SizedBox.shrink();
                              },
                            );
                            Overlay.of(ctx, rootOverlay: true)
                                .insert(overlayEntry!);
                          },
                          child: const Text('插入浮层'),
                        );
                      },
                    ),
                  ),
                  WaterfallGridScope(
                    isWaterfallGrid: false,
                    child: Builder(
                      builder: (ctx) {
                        insideFalse = WaterfallGridScope.isWaterfallOf(ctx);
                        return const SizedBox(height: 10);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('插入浮层'));
        await tester.pumpAndSettle();

        expect(insideTrue, isTrue);
        expect(insideFalse, isFalse);
        expect(outsideScope, isFalse);
        expect(overlayScope, isFalse);
        expect(maxLinesInWaterfall, 3);
        expect(maxLinesOutside, 8);
      },
    );

    testWidgets(
      'Narrow PostCard (width: 260px) with long userHash, full post time, post ID, forum name, and reply count renders with zero RenderFlex overflow',
      (tester) async {
        final extremePost = _makePost(
          id: 999999999,
          forumId: 999,
          replyCount: 99999,
          userHash: 'VeryLongCookieHashIdentifier_1234567890',
          title: '超长标题测试窄瀑布流卡片不溢出',
          name: '超长名称测试',
          content: '测试在 260px 极窄瀑布流卡片中，长饼干、完整时间、串号、超长版块名与高回复数全部展示时无 RenderFlex 溢出。',
        );

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 260.0,
                  child: WaterfallGridScope(
                    isWaterfallGrid: true,
                    child: PostCard(
                      child: PostInkWell(
                        post: extremePost,
                        poUserHash: extremePost.userHash,
                        showFullTime: true,
                        showPostId: true,
                        showForumName: true,
                        showReplyCount: true,
                        showPoTag: true,
                        showPostTags: false,
                        contentMaxLines: 4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(PostCard), findsOneWidget);
        expect(find.text('99999'), findsOneWidget);
      },
    );

    testWidgets(
      'WideSidebar renders WideLayoutModeToggleButton when showWideTabBar == false in both expanded and collapsed rail modes',
      (tester) async {
        setDesktopSurface(tester);
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.darkTheme,
            builder: EasyLoading.init(),
            home: const Scaffold(
              body: Row(
                children: [
                  WideSidebar(),
                  Expanded(child: SizedBox.expand()),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Top tab bar ON -> toggle button lives in WideTabBar, not duplicated in WideSidebar
        expect(find.byType(WideLayoutModeToggleButton), findsNothing);

        settings.wideSidebarExpanded = false;
        await tester.pumpAndSettle();
        expect(find.byType(WideLayoutModeToggleButton), findsNothing);

        // Top tab bar OFF + collapsed rail -> toggle button MUST appear and work
        settings.showWideTabBar = false;
        await tester.pumpAndSettle();
        expect(find.byType(WideLayoutModeToggleButton), findsOneWidget);

        await tester.tap(find.byType(WideLayoutModeToggleButton));
        await tester.pumpAndSettle();
        expect(settings.wideLayoutMode, 1);
        expect(stacks.isSplitViewActive.value, isFalse);

        // Top tab bar OFF + expanded sidebar -> toggle button MUST appear and work
        settings.wideSidebarExpanded = true;
        await tester.pumpAndSettle();
        expect(find.byType(WideLayoutModeToggleButton), findsOneWidget);

        await tester.tap(find.byType(WideLayoutModeToggleButton));
        await tester.pumpAndSettle();
        expect(settings.wideLayoutMode, 0);
        expect(stacks.isSplitViewActive.value, isTrue);

        EasyLoading.dismiss(animation: false);
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'SettingsService.isEffectiveAutoHideAppBar and isEffectiveAutoHideAppBarRx are disabled on wide viewports even in Waterfall Mode (isSplitViewActive == false)',
      (tester) async {
        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Obx(
                () => Text(
                  settings.isEffectiveAutoHideAppBarRx ? 'AUTO_HIDE' : 'PINNED',
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // autoHideAppBar = false, narrow -> disabled
        settings.autoHideAppBar = false;
        stacks.syncLayoutState(isWide: false, wideLayoutMode: 0);
        await tester.pump();
        expect(settings.isEffectiveAutoHideAppBar, isFalse);
        expect(settings.isEffectiveAutoHideAppBarRx, isFalse);
        expect(find.text('PINNED'), findsOneWidget);

        // autoHideAppBar = true, narrow -> enabled
        settings.autoHideAppBar = true;
        await tester.pump();
        expect(settings.isEffectiveAutoHideAppBar, isTrue);
        expect(settings.isEffectiveAutoHideAppBarRx, isTrue);
        expect(find.text('AUTO_HIDE'), findsOneWidget);

        // autoHideAppBar = true, wide Split View -> disabled
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        await tester.pump();
        expect(stacks.isSplitViewActive.value, isTrue);
        expect(settings.isEffectiveAutoHideAppBar, isFalse);
        expect(settings.isEffectiveAutoHideAppBarRx, isFalse);
        expect(find.text('PINNED'), findsOneWidget);

        // autoHideAppBar = true, wide Waterfall Mode (isSplitViewActive == false!) -> STILL disabled!
        stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        await tester.pump();
        expect(stacks.isSplitViewActive.value, isFalse);
        expect(stacks.isWideViewport.value, isTrue);
        expect(settings.isEffectiveAutoHideAppBar, isFalse);
        expect(settings.isEffectiveAutoHideAppBarRx, isFalse);
        expect(find.text('PINNED'), findsOneWidget);

        // Returning to narrow viewport with autoHideAppBar = true re-enables cleanly with zero Obx errors
        stacks.syncLayoutState(isWide: false, wideLayoutMode: 1);
        await tester.pump();
        expect(settings.isEffectiveAutoHideAppBar, isTrue);
        expect(settings.isEffectiveAutoHideAppBarRx, isTrue);
        expect(find.text('AUTO_HIDE'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
