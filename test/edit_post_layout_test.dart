import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/data/models/controller.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/modules/edit_post.dart';
import 'package:nmbxd/app/utils/icons.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/composer_panel.dart';
import 'package:nmbxd/app/widgets/edit_post.dart';
import 'package:nmbxd/app/widgets/listenable.dart';

class _FakeForumListService extends GetxService implements ForumListService {
  @override
  final Notifier updateForumNameNotifier = Notifier();

  @override
  String? forumName(int forumId,
      {bool isTimeline = false, bool isDisplay = true}) {
    return forumId == 117 ? '技术支持' : '综合版1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserService extends GetxService implements UserService {
  @override
  bool get hasPostCookie => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    Get.put<ForumListService>(_FakeForumListService());
    Get.put<UserService>(_FakeUserService());
  });

  void setDesktopSurface(WidgetTester tester,
      {Size size = const Size(1280, 800)}) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Widget buildHarness({
    required double width,
    required double height,
    required EditPostLayoutMode layoutMode,
    PostListType postListType = PostListType.forum,
    int id = 117,
    int? forumId = 117,
  }) {
    final draft = EditPostController(
      postListType: postListType,
      id: id,
      forumId: forumId,
    );

    return GetMaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: height,
            child: EditPost.fromController(
              controller: draft,
              layoutMode: layoutMode,
            ),
          ),
        ),
      ),
    );
  }

  group('EditPost non-fullscreen / narrow-pane layout', () {
    testWidgets(
      'dockedPane renders editor without GetX ObxError when pane width < 660 (non-fullscreen)',
      (tester) async {
        setDesktopSurface(tester);

        // 模拟桌面端非全屏窗口（如 1280x720）分栏后右侧面板宽度约 580px (< 660px)
        await tester.pumpWidget(buildHarness(
          width: 580,
          height: 640,
          layoutMode: EditPostLayoutMode.dockedPane,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('技术支持', findRichText: true), findsOneWidget);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);
        expect(find.byType(TextField), findsWidgets);
        // 窄于 660 时不展开内嵌双栏侧边面板
        expect(find.byType(ComposerSidePanel), findsNothing);
      },
    );

    testWidgets(
      'dockedPane renders cleanly at minimum split-pane width (320x400) and opens popovers',
      (tester) async {
        setDesktopSurface(tester, size: const Size(800, 600));

        await tester.pumpWidget(buildHarness(
          width: 320,
          height: 400,
          layoutMode: EditPostLayoutMode.dockedPane,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);

        // 点击表情与骰子工具按钮时应弹出锚定气泡面板而非崩溃
        await tester.tap(find.byIcon(Icons.insert_emoticon));
        await tester.pumpAndSettle();
        expect(find.byType(ComposerSidePanel), findsOneWidget);

        // 关闭气泡
        await tester.tapAt(const Offset(750, 50));
        await tester.pumpAndSettle();
        expect(find.byType(ComposerSidePanel), findsNothing);

        await tester.tap(find.byIcon(AppIcons.dice));
        await tester.pumpAndSettle();
        expect(find.text('快捷骰子'), findsOneWidget);
      },
    );

    testWidgets(
      'dockedPane renders dual-pane editor when pane width >= 660 (fullscreen)',
      (tester) async {
        setDesktopSurface(tester);

        await tester.pumpWidget(buildHarness(
          width: 900,
          height: 760,
          layoutMode: EditPostLayoutMode.dockedPane,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('技术支持', findRichText: true), findsOneWidget);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);
        expect(find.byType(ComposerSidePanel), findsOneWidget);
      },
    );

    testWidgets(
      'wideDialog and fullPage render without error when width < 660',
      (tester) async {
        setDesktopSurface(tester);

        await tester.pumpWidget(buildHarness(
          width: 600,
          height: 540,
          layoutMode: EditPostLayoutMode.wideDialog,
        ));
        await tester.pumpAndSettle();
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);

        await tester.pumpWidget(buildHarness(
          width: 480,
          height: 640,
          layoutMode: EditPostLayoutMode.fullPage,
        ));
        await tester.pumpAndSettle();
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      },
    );

    testWidgets(
      'resizing dockedPane from non-fullscreen (< 660) to fullscreen (>= 660) preserves text and toggles side panel',
      (tester) async {
        setDesktopSurface(tester);

        final widthNotifier = ValueNotifier<double>(560);
        addTearDown(widthNotifier.dispose);

        final draft = EditPostController(
          postListType: PostListType.forum,
          id: 117,
          forumId: 117,
        );

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: ValueListenableBuilder<double>(
                valueListenable: widthNotifier,
                builder: (context, w, _) => Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: w,
                    height: 680,
                    child: EditPost.fromController(
                      controller: draft,
                      layoutMode: EditPostLayoutMode.dockedPane,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byType(ComposerSidePanel), findsNothing);

        // 在非全屏状态下输入正文
        await tester.enterText(find.byType(TextField).last, '非全屏测试正文');
        await tester.pump();
        expect(find.text('非全屏测试正文'), findsOneWidget);

        // 非全屏 -> 全屏：应展开右侧面板且保留已输入内容
        widthNotifier.value = 900;
        await tester.pumpAndSettle();
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byType(ComposerSidePanel), findsOneWidget);
        expect(find.text('非全屏测试正文'), findsOneWidget);

        // 在全屏状态下点击收起/展开右侧表情栏按钮，验证 Obx 订阅正常响应
        await tester.tap(find.byIcon(Icons.view_sidebar));
        await tester.pumpAndSettle();
        expect(find.byType(ComposerSidePanel), findsNothing);
        expect(find.byIcon(Icons.view_sidebar_outlined), findsOneWidget);

        await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
        await tester.pumpAndSettle();
        expect(find.byType(ComposerSidePanel), findsOneWidget);

        // 全屏 -> 非全屏
        widthNotifier.value = 560;
        await tester.pumpAndSettle();
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byType(ComposerSidePanel), findsNothing);
        expect(find.text('非全屏测试正文'), findsOneWidget);
      },
    );
  });
}
