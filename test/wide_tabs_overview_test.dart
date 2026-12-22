import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/stack.dart';
import 'package:nmbxd/app/data/services/xdnmb_client.dart';
import 'package:nmbxd/app/modules/post_list.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/adaptive_shell.dart';
import 'package:nmbxd/app/widgets/forum.dart';
import 'package:nmbxd/app/widgets/listenable.dart';
import 'package:nmbxd/app/widgets/tab_list.dart';
import 'package:nmbxd/app/widgets/thread.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

class _FakeBoxListenable extends ChangeNotifier implements ValueListenable<Box> {
  @override
  Box get value => throw UnimplementedError();
}

class _FakeSettingsService extends GetxService implements SettingsService {
  final RxBool _wideSidebarExpanded = true.obs;
  final RxBool _showWideTabBar = true.obs;
  final RxInt _wideLayoutMode = 0.obs;

  @override
  final RxBool isDarkModeRx = false.obs;

  @override
  bool get isDarkMode => isDarkModeRx.value;

  @override
  set isDarkMode(bool value) => isDarkModeRx.value = value;

  @override
  bool get wideSidebarExpandedRx => _wideSidebarExpanded.value;

  @override
  set wideSidebarExpanded(bool value) => _wideSidebarExpanded.value = value;

  @override
  bool get showWideTabBarRx => _showWideTabBar.value;

  @override
  set showWideTabBar(bool value) => _showWideTabBar.value = value;

  @override
  int get wideLayoutModeRx => _wideLayoutMode.value;

  @override
  set wideLayoutMode(int value) => _wideLayoutMode.value = value;

  @override
  final ValueListenable<Box> dismissibleTabListenable = _FakeBoxListenable();

  @override
  final ValueListenable<Box> longPressButtonToOpenNewTabListenable =
      _FakeBoxListenable();

  @override
  final ValueListenable<Box> showImageListenable = _FakeBoxListenable();

  @override
  bool get dismissibleTab => false;

  @override
  bool get longPressButtonToOpenNewTab => false;

  @override
  bool get showImage => false;

  @override
  bool get enableDesktopHover => true;

  @override
  ForumData get initialForum => ForumData(
        id: 4,
        forumGroupId: 1,
        name: '综合版1',
        displayName: '综合版1',
        maxPage: 100,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
    if (forumId == 117) return '技术支持';
    return '综合版1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeClientService extends GetxService implements XdnmbClientService {
  @override
  final RxBool isReady = true.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Post _makePost({
  required int id,
  int forumId = 4,
  String title = '无标题',
  String content = '',
  String image = '',
  String imageExtension = '',
}) =>
    Post(
      id: id,
      forumId: forumId,
      replyCount: 0,
      postTime: DateTime.utc(2026, 12, 23),
      userHash: 'Tester1',
      name: '',
      title: title,
      content: content,
      image: image,
      imageExtension: imageExtension,
      isAdmin: false,
    );

void main() {
  group('formatThreadTabPreview', () {
    test('prefers non-default title, redacts spoilers, and falls back cleanly', () {
      expect(
        formatThreadTabPreview(
          title: '求推荐耳机',
          plainContent: '预算 500 左右',
        ),
        '求推荐耳机',
      );

      expect(
        formatThreadTabPreview(
          title: '无标题',
          plainContent: '第一行\n\n  第二行   [h]剧透内容[/h] 结尾',
        ),
        '第一行 第二行 [反白] 结尾',
      );

      expect(
        formatThreadTabPreview(
          title: '无标题',
          plainContent: '   ',
          hasImage: true,
        ),
        '分享图片',
      );

      expect(
        formatThreadTabPreview(
          title: '无标题',
          plainContent: '',
          hasImage: false,
        ),
        isNull,
      );

      expect(
        formatThreadTabPreview(
          plainContent: '1234567890',
          maxLength: 5,
        ),
        '12345…',
      );
    });
  });

  group('WideSidebar & WideTabBar overview dropdown', () {
    late _FakeSettingsService settings;
    late ControllerStacksService stacks;

    void setDesktopSurface(WidgetTester tester) {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    setUpAll(() {
      SettingsService.shouldShowGuide = false;
      settings = _FakeSettingsService();
      stacks = ControllerStacksService(enablePersistence: false);
      stacks.isReady.value = true;

      Get.put<SettingsService>(settings);
      Get.put<ForumListService>(_FakeForumListService());
      Get.put<XdnmbClientService>(_FakeClientService());
      Get.put<ControllerStacksService>(stacks);
    });

    setUp(() {
      settings.wideSidebarExpanded = true;
      settings.showWideTabBar = true;
      settings.wideLayoutMode = 0;
    });

    void resetStacksWith(List<PostListController> controllers) {
      final previousCount = stacks.length;
      for (final controller in controllers) {
        stacks.addNewStack(controller);
      }
      for (int i = previousCount - 1; i >= 0; i--) {
        stacks.removeStackAt(i);
      }
      stacks.index = 0;
    }

    testWidgets(
      'WideSidebar focuses on forums without capsule when top tab bar is enabled, and falls back cleanly when disabled',
      (tester) async {
        setDesktopSurface(tester);
        resetStacksWith([ForumController(id: 117, page: 1)]);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.darkTheme,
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

        // 顶部多标签栏开启时：无胶囊切换器、无「标签页」字样，只有清爽的「版块」头
        expect(find.byType(SegmentedButton<int>), findsNothing);
        expect(find.text('版块'), findsOneWidget);
        expect(find.text('标签页'), findsNothing);
        expect(find.byType(WideTabsOverviewButton), findsNothing);

        // 收起态同样不展示重复的「标签页列表」或标签下拉兜底按钮
        settings.wideSidebarExpanded = false;
        await tester.pumpAndSettle();
        expect(find.byTooltip('标签页列表'), findsNothing);
        expect(find.byType(WideTabsOverviewButton), findsNothing);

        // 当用户在设置中关闭顶部多标签栏时，侧边栏提供轻量标签下拉兜底入口
        settings.showWideTabBar = false;
        await tester.pumpAndSettle();
        expect(find.byType(WideTabsOverviewButton), findsOneWidget);

        settings.wideSidebarExpanded = true;
        await tester.pumpAndSettle();
        expect(find.byType(SegmentedButton<int>), findsNothing);
        expect(find.byType(WideTabsOverviewButton), findsOneWidget);
      },
    );

    testWidgets(
      'WideTabBar shows thread previews and opens all-tabs dropdown popover with TabList actions',
      (tester) async {
        setDesktopSurface(tester);

        resetStacksWith([
          ForumController(id: 117, page: 1),
          ThreadController(
            id: 62312345,
            page: 1,
            mainPost: _makePost(
              id: 62312345,
              forumId: 4,
              content: '今天遇到一个特别离谱的事<br/>请问肥哥们怎么看',
            ),
          ),
          ThreadController(
            id: 62398765,
            page: 1,
            mainPost: null,
          ),
        ]);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: Column(
                children: [
                  WideTabBar(),
                  Expanded(child: SizedBox.expand()),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 顶部标签栏：已加载首楼的串显示正文摘要，未加载首楼的串回退显示串号
        expect(find.text('今天遇到一个特别离谱的事 请问肥哥们怎么看'), findsOneWidget);
        expect(find.text('No.62398765'), findsOneWidget);
        expect(find.byType(WideTabsOverviewButton), findsOneWidget);
        expect(find.byTooltip('全部标签页（3）'), findsOneWidget);

        // 点击「全部标签页下拉」按钮，弹出锚定气泡展示垂直 TabList
        await tester.tap(find.byType(WideTabsOverviewButton));
        await tester.pumpAndSettle();

        expect(find.text('全部标签页 (3)'), findsOneWidget);
        expect(find.byType(TabList), findsOneWidget);
        expect(find.text('No.62312345'), findsOneWidget);

        // 在下拉浮层中点击第二个串标签：切换激活标签并自动收起浮层
        await tester.tap(find.text('No.62312345'));
        await tester.pumpAndSettle();

        expect(stacks.index, 1);
        expect(find.text('全部标签页 (3)'), findsNothing);

        // 再次打开下拉浮层并点击「关闭其他标签页」，仅保留当前标签且可恢复
        await tester.tap(find.byType(WideTabsOverviewButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('关闭其他标签页'));
        await tester.pumpAndSettle();

        expect(stacks.length, 1);
        expect(stacks.canReopenClosedTab, isTrue);
        expect(find.byTooltip('全部标签页（1）'), findsOneWidget);
      },
    );
  });
}
