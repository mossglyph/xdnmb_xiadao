import 'dart:typed_data';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:nmbxd/app/data/models/controller.dart';
import 'package:nmbxd/app/data/models/emoticon.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/models/post.dart';
import 'package:nmbxd/app/data/models/reply.dart';
import 'package:nmbxd/app/data/models/tagged_post.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/stack.dart';
import 'package:nmbxd/app/modules/edit_post.dart';
import 'package:nmbxd/app/modules/image.dart';
import 'package:nmbxd/app/utils/desktop_interaction.dart';
import 'package:nmbxd/app/utils/desktop_io.dart';
import 'package:nmbxd/app/utils/extensions.dart';
import 'package:nmbxd/app/utils/http_client.dart';
import 'package:nmbxd/app/utils/responsive.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/anchored_popover.dart';
import 'package:nmbxd/app/widgets/bilistview.dart';
import 'package:nmbxd/app/widgets/composer_panel.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';
import 'package:nmbxd/app/widgets/edit_post.dart';
import 'package:nmbxd/app/widgets/forum.dart';
import 'package:nmbxd/app/widgets/guide.dart';
import 'package:nmbxd/app/widgets/thread.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

void main() {
  group('64-bit JS-safe post index & tagged post ID packing', () {
    test('encodes and decodes page and postId without 32-bit truncation', () {
      const postId = 52940632;
      const page = 138;
      final packed = postId.postIdToPostIndex(page);

      expect(packed.pageFromPostIndex, page);
      expect(packed.postIdFromPostIndex, postId);
    });

    test('distinguishes normal post, post history, and reply history IDs', () {
      const normalId = 50000001;
      expect(normalId.isNormalPost, isTrue);
      expect(normalId.isPostHistory, isFalse);
      expect(normalId.isReplyHistory, isFalse);
      expect(normalId.postId, normalId);
      expect(normalId.historyId, isNull);

      final postHistId = PostData.getTaggedPostId(42);
      expect(postHistId.isNormalPost, isFalse);
      expect(postHistId.isPostHistory, isTrue);
      expect(postHistId.isReplyHistory, isFalse);
      expect(postHistId.historyId, 42);

      final replyHistId = ReplyData.getTaggedPostId(99);
      expect(replyHistId.isNormalPost, isFalse);
      expect(replyHistId.isPostHistory, isFalse);
      expect(replyHistId.isReplyHistory, isTrue);
      expect(replyHistId.historyId, 99);

      final tagged = TaggedPost(
        id: replyHistId,
        forumId: 4,
        postTime: DateTime.utc(2026, 12, 20),
        userHash: 'AbCdEf1',
        name: '',
        title: '',
        content: '测试',
        isAdmin: false,
        hasImage: false,
        taggedTime: DateTime.utc(2026, 12, 20),
        tags: [1],
      );
      final updated = tagged.copyWithId(256);
      expect(updated.id.isReplyHistory, isTrue);
      expect(updated.id.historyId, 256);
    });
  });

  group('HttpCookie & XdnmbProxy', () {
    test('parses Set-Cookie header and preserves attributes', () {
      const raw =
          'memberUserspapapa=abc123xyz; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/; HttpOnly';
      final cookie = HttpCookie.fromSetCookieValue(raw);
      expect(cookie.name, 'memberUserspapapa');
      expect(cookie.value, 'abc123xyz');
      expect(cookie.toCookie, 'memberUserspapapa=abc123xyz');
      expect(cookie.expires, DateTime.utc(2026, 10, 21, 7, 28, 0));

      final roundTrip = HttpCookie.fromSetCookieValue(cookie.toString());
      expect(roundTrip.name, 'memberUserspapapa');
      expect(roundTrip.value, 'abc123xyz');
      expect(roundTrip.expires, cookie.expires);
    });

    test('wraps and unwraps target URLs cleanly', () {
      XdnmbProxy.proxyUrl = 'http://127.0.0.1:8787/proxy';
      XdnmbProxy.proxyImages = true;

      final target = Uri.parse('https://api.nmb.best/Api/showf?id=4&page=1');
      final wrapped = XdnmbProxy.wrapUri(target);
      expect(wrapped.host, '127.0.0.1');
      expect(wrapped.port, 8787);
      expect(wrapped.path, '/proxy');
      expect(XdnmbProxy.unwrapUri(wrapped), target);

      final imgWrapped =
          XdnmbProxy.wrapImageUrl('https://image.nmb.best/thumb/2026.jpg');
      expect(imgWrapped, contains('127.0.0.1:8787/proxy'));

      XdnmbProxy.proxyUrl = '';
      expect(XdnmbProxy.wrapUri(target), target);
    });

    test(
        'XdnmbHttpClient.setUserAgent succeeds before SettingsService.getSettings',
        () async {
      PackageInfo.setMockInitialValues(
        appName: 'nmbxd',
        packageName: 'dev.mossglyph.nmbxd',
        version: '0.5.2',
        buildNumber: '13',
        buildSignature: '',
      );

      await XdnmbHttpClient.setUserAgent();
      expect(XdnmbHttpClient.userAgent, 'xdnmb-0.5.2');
      expect(
        SettingsService.connectionTimeoutSecond,
        const Duration(seconds: SettingsService.defaultConnectionTimeout),
      );
    });
  });

  group('AppResponsive breakpoints & waterfall columns', () {
    test('computes responsive breakpoints and masonry column counts', () {
      expect(AppResponsive.isCompactWidth(390), isTrue);
      expect(AppResponsive.canUseSplitView(600), isFalse);
      expect(AppResponsive.canUseSplitView(800), isTrue);
      expect(AppResponsive.useDockedSidebar(960), isTrue);

      expect(
        AppResponsive.waterfallColumns(availableWidth: 420, maxCardWidth: 440),
        1,
      );
      expect(
        AppResponsive.waterfallColumns(availableWidth: 800, maxCardWidth: 440),
        2,
      );
      expect(
        AppResponsive.waterfallColumns(availableWidth: 1680, maxCardWidth: 440),
        2,
      );
      expect(
        AppResponsive.waterfallColumns(availableWidth: 1680, maxCardWidth: 350),
        3,
      );
      expect(
        AppResponsive.waterfallColumns(availableWidth: 1680, maxCardWidth: 260),
        4,
      );
    });

    testWidgets(
        'BiListView.buildPagedSliver preserves Viewport center key with horizontalMargin > 0',
        (tester) async {
      final downKey = UniqueKey();
      final pagingController = PagingController<int, String>(
        value: PagingState<int, String>(
          pages: const [
            ['瀑布流卡片 A', '瀑布流卡片 B', '瀑布流卡片 C'],
          ],
          keys: const [1],
          hasNextPage: false,
        ),
        getNextPageKey: (_) => null,
        fetchPage: (_) async => const <String>[],
      );
      addTearDown(pagingController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1680,
              height: 900,
              child: Scrollable(
                viewportBuilder: (context, position) => Viewport(
                  offset: position,
                  center: downKey,
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox.shrink()),
                    BiListView.buildPagedSliver<String>(
                      key: downKey,
                      pagingController: pagingController,
                      columns: 2,
                      horizontalMargin: 290.0,
                      builderDelegate: PagedChildBuilderDelegate<String>(
                        itemBuilder: (context, item, index) =>
                            Card(child: Text(item)),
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

      expect(tester.takeException(), isNull);
      expect(find.text('瀑布流卡片 A'), findsOneWidget);
      expect(find.text('瀑布流卡片 B'), findsOneWidget);
      expect(find.text('瀑布流卡片 C'), findsOneWidget);
    });

    test('adapts initial default font sizes for phone vs tablet/desktop/H5',
        () {
      // 手机竖屏 -> 小屏默认字号 (12 / 14 / 1.2)
      expect(
        SettingsService.resolveIsLargeScreen(
          isWeb: false,
          isDesktopPlatform: false,
          targetPlatform: TargetPlatform.android,
          logicalViewSize: const Size(393, 852),
        ),
        isFalse,
      );
      SettingsService.isLargeScreenDevice = false;
      expect(SettingsService.defaultPostHeaderFontSize, 12.0);
      expect(SettingsService.defaultPostContentFontSize, 14.0);
      expect(SettingsService.defaultPostContentLineHeight, 1.2);

      // 安卓平板 -> 大屏默认字号 (14 / 16 / 1.4)
      expect(
        SettingsService.resolveIsLargeScreen(
          isWeb: false,
          isDesktopPlatform: false,
          targetPlatform: TargetPlatform.android,
          logicalViewSize: const Size(1280, 800),
        ),
        isTrue,
      );
      // 原生桌面端 -> 大屏默认字号
      expect(
        SettingsService.resolveIsLargeScreen(
          isWeb: false,
          isDesktopPlatform: true,
          targetPlatform: TargetPlatform.windows,
          logicalViewSize: const Size(1440, 900),
        ),
        isTrue,
      );
      // 宽屏 H5 -> 大屏默认字号
      expect(
        SettingsService.resolveIsLargeScreen(
          isWeb: true,
          isDesktopPlatform: false,
          targetPlatform: TargetPlatform.windows,
          logicalViewSize: const Size(1280, 720),
        ),
        isTrue,
      );
      // 手机浏览器窄屏 H5 -> 小屏默认字号
      expect(
        SettingsService.resolveIsLargeScreen(
          isWeb: true,
          isDesktopPlatform: false,
          targetPlatform: TargetPlatform.android,
          logicalViewSize: const Size(390, 844),
        ),
        isFalse,
      );

      SettingsService.isLargeScreenDevice = true;
      expect(SettingsService.defaultPostHeaderFontSize, 14.0);
      expect(SettingsService.defaultPostContentFontSize, 16.0);
      expect(SettingsService.defaultPostContentLineHeight, 1.4);
    });
  });

  group('Web-style forum grouping & collapsible sidebar items', () {
    final sampleForums = <ForumData>[
      ForumData.fromTimeline(
        const Timeline(
            id: 1, name: '综合线', displayName: '综合线', message: '', maxPage: 20),
      ),
      ForumData.fromTimeline(
        const Timeline(
            id: 2, name: '创作线', displayName: '创作线', message: '', maxPage: 30),
      ),
      ForumData.fromForum(
        const Forum(
            id: 4,
            forumGroupId: 4,
            sort: 2,
            name: '综合版1',
            message: '',
            threadCount: 2000),
      ),
      ForumData.fromForum(
        const Forum(
            id: 98,
            forumGroupId: 4,
            sort: 2,
            name: 'DANGER_U',
            displayName: 'DANGER/U/',
            message: '',
            threadCount: 2000),
      ),
      ForumData.fromForum(
        const Forum(
            id: 14,
            forumGroupId: 1,
            sort: 0,
            name: '动画综合',
            displayName: '动画综合',
            message: '',
            threadCount: 2000),
      ),
      ForumData.fromForum(
        const Forum(
            id: 111,
            forumGroupId: 5,
            sort: 0,
            name: '跑团',
            displayName: '跑团',
            message: '',
            threadCount: 2000),
      ),
      ForumData(
        id: 999,
        name: '旧版块',
        maxPage: 100,
        isDeprecated: true,
      ),
    ];

    test('groups timelines, API forum groups, and fallback forums in web order',
        () {
      final persistedGroups = <ForumGroupData>[
        ForumGroupData.timeline(),
        ForumGroupData.fromForumGroup(
            const ForumGroup(id: 4, sort: 1, name: '综合')),
        ForumGroupData.fromForumGroup(
            const ForumGroup(id: 1, sort: 2, name: '亚文化')),
        ForumGroupData.fromForumGroup(
            const ForumGroup(id: 5, sort: 3, name: '创作')),
        ForumGroupData.fromForumGroup(
            const ForumGroup(id: 6, sort: 6, name: '管理')),
      ];

      final sections = ForumListService.buildGroupSections(
        persistedGroups: persistedGroups,
        forums: sampleForums,
      );

      // 空分组「管理」自动隐藏，未归类版块归入末尾「其他」
      expect(sections.map((s) => s.group.name).toList(),
          ['时间线', '综合', '亚文化', '创作', '其他']);
      expect(sections[0].forums.map((f) => f.forumDisplayName).toList(),
          ['综合线', '创作线']);
      expect(sections[1].forums.map((f) => f.forumDisplayName).toList(),
          ['综合版1', 'DANGER/U/']);
      expect(sections[4].forums.single.id, 999);

      // 仅版块模式（发串选版）不包含时间线分组
      final onlyForumSections = ForumListService.buildGroupSections(
        persistedGroups: persistedGroups,
        forums: sampleForums,
        onlyForum: true,
      );
      expect(onlyForumSections.map((s) => s.group.name).toList(),
          ['综合', '亚文化', '创作', '其他']);
    });

    test('synthesizes fallback groups before first API group sync', () {
      final sections = ForumListService.buildGroupSections(
        persistedGroups: const <ForumGroupData>[],
        forums: sampleForums,
      );

      expect(sections.map((s) => s.group.name).toList(),
          ['时间线', '综合', '亚文化', '创作', '其他']);
    });

    test('flattens expanded and collapsed groups for sidebar ListView', () {
      final groups = <ForumGroupData>[
        ForumGroupData.timeline(isExpanded: false),
        ForumGroupData.fromForumGroup(
          const ForumGroup(id: 4, sort: 1, name: '综合'),
          isExpanded: true,
        ),
        ForumGroupData.fromForumGroup(
          const ForumGroup(id: 1, sort: 2, name: '亚文化'),
          isExpanded: false,
        ),
      ];

      final sections = ForumListService.buildGroupSections(
        persistedGroups: groups,
        forums: sampleForums.where((f) => !f.isDeprecated),
      );
      final sidebarItems = ForumListService.buildSidebarItems(sections);

      // 时间线(收起) -> 综合(展开: 综合版1, DANGER/U/) -> 亚文化(收起) -> 创作(落入其他)
      expect(sidebarItems.length, 7);
      expect(sidebarItems[0], isA<ForumSidebarGroupHeader>());
      expect((sidebarItems[0] as ForumSidebarGroupHeader).section.group.name,
          '时间线');
      expect(sidebarItems[1], isA<ForumSidebarGroupHeader>());
      expect(
          (sidebarItems[1] as ForumSidebarGroupHeader).section.group.name, '综合');
      expect(sidebarItems[2], isA<ForumSidebarForumTile>());
      final firstVisibleTile = sidebarItems[2] as ForumSidebarForumTile;
      expect(firstVisibleTile.forum.id, 4);
      expect(firstVisibleTile.isGuideTarget, isTrue);
      expect(sections[0].containsForum(1, true), isTrue);
      expect(sections[0].containsForum(4, false), isFalse);
    });
  });

  group('Guide widgets without ShowCaseWidget ancestor (desktop wide mode)', () {
    testWidgets(
        'FloatingButtonGuide and ThreadGuide render child without throwing when ShowCaseWidget is absent',
        (tester) async {
      SettingsService.shouldShowGuide = false;
      SettingsService.isShowGuide = true;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ThreadGuide(Text('主串内容')),
            floatingActionButton: FloatingButtonGuide(
              FloatingActionButton(
                onPressed: null,
                child: Icon(Icons.edit),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('主串内容'), findsOneWidget);
      expect(find.byIcon(Icons.edit), findsOneWidget);
    });
  });

  group('Built-in default CJK font (Source Han Sans SC)', () {
    test('uses Source Han Sans SC with Go Noto CJKCore fallback by default',
        () {
      expect(SettingsService.isFixMissingFont, isTrue);
      expect(AppTheme.fontFamily, 'Source Han Sans SC');
      expect(AppTheme.fontFamilyFallback, contains('Go Noto CJKCore'));
      expect(AppTheme.theme.textTheme.bodyMedium?.fontFamily,
          'Source Han Sans SC');
      expect(AppTheme.darkTheme.textTheme.bodyMedium?.fontFamily,
          'Source Han Sans SC');
      expect(AppTheme.theme.textTheme.bodyMedium?.fontFamilyFallback,
          contains('Go Noto CJKCore'));
    });
  });

  group('Telegram-style large-screen popups, emoticon panel & composer helpers',
      () {
    test('evaluates right docked panel and dual-pane composer breakpoints', () {
      expect(AppResponsive.canUseDualPaneComposer(899), isFalse);
      expect(AppResponsive.canUseDualPaneComposer(900), isTrue);
      expect(AppResponsive.canDockRightPanel(1119), isFalse);
      expect(AppResponsive.canDockRightPanel(1120), isTrue);
    });

    test('insertText preserves existing text when unfocused & wrapSelection wraps text',
        () {
      final controller = TextEditingController(text: '>>No.123456\n');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection.collapsed(offset: -1);

      controller.insertText('|∀ﾟ');
      expect(controller.text, '>>No.123456\n|∀ﾟ');
      expect(controller.selection.baseOffset, controller.text.length);

      controller.selection = const TextSelection(baseOffset: 0, extentOffset: 11);
      controller.wrapSelection('[h]', '[/h]');
      expect(controller.text, '[h]>>No.123456[/h]\n|∀ﾟ');

      controller.selection =
          TextSelection.collapsed(offset: controller.text.length);
      controller.wrapSelection('[h]', '[/h]');
      expect(controller.text, '[h]>>No.123456[/h]\n|∀ﾟ[h][/h]');
      expect(controller.selection.baseOffset, controller.text.length - 4);
    });

    test('computeAnchoredPopoverLayout clamps within viewport and auto-flips',
        () {
      final layoutAbove = computeAnchoredPopoverLayout(
        viewport: const Size(1280, 800),
        anchor: const Rect.fromLTWH(1150, 740, 40, 40),
        width: 360,
        maxHeight: 420,
        placement: PopoverPlacement.above,
      );
      expect(layoutAbove.left + layoutAbove.width, lessThanOrEqualTo(1280 - 12));
      expect(layoutAbove.top, greaterThanOrEqualTo(12));
      expect(layoutAbove.scaleAlignment.y, 1.0);

      // 锚点紧贴顶部时，优先上方应自动翻转为下方
      final flippedBelow = computeAnchoredPopoverLayout(
        viewport: const Size(1280, 800),
        anchor: const Rect.fromLTWH(600, 20, 40, 36),
        width: 300,
        maxHeight: 300,
        placement: PopoverPlacement.above,
      );
      expect(flippedBelow.scaleAlignment.y, -1.0);
      expect(flippedBelow.top, greaterThanOrEqualTo(56));
    });

    test('ComposerEmoticonCatalog categorizes kaomoji vs ASCII art and searches',
        () {
      expect(ComposerEmoticonCatalog.classicKaomoji, isNotEmpty);
      expect(
        ComposerEmoticonCatalog.classicKaomoji
            .every((e) => !ComposerEmoticonCatalog.isAsciiArt(e)),
        isTrue,
      );
      final arts = ComposerEmoticonCatalog.asciiArt(includeBlueIsland: true);
      expect(arts.any((e) => e.name == '举高高'), isTrue);
      expect(arts.any((e) => e.name == '大嘘'), isTrue);
      expect(arts.every(ComposerEmoticonCatalog.isAsciiArt), isTrue);

      final hits = ComposerEmoticonCatalog.search(
        query: '举高高',
        customEmoticons: const <EmoticonData>[],
        includeBlueIsland: true,
      );
      expect(hits.map((e) => e.name), contains('举高高'));

      final recents = ComposerEmoticonCatalog.resolveRecent(
        recentTexts: ['|∀ﾟ', '( ﾟ∀。)'],
        customEmoticons: const <EmoticonData>[],
        includeBlueIsland: true,
      );
      expect(recents.map((e) => e.text).toList(), ['|∀ﾟ', '( ﾟ∀。)']);
    });

    test('fixed-column kaomoji grid computes spans and packs multi-column items',
        () {
      // 348px 侧边栏减去左右 20px 内边距 = 328px -> 固定 3 列
      expect(computeEmoticonGridColumns(availableWidth: 328), 3);
      // 宽区域 420px -> 固定 4 列
      expect(computeEmoticonGridColumns(availableWidth: 420), 4);

      const double slotWidth = 105.0;
      const double spacing = 6.0;
      expect(
        computeEmoticonGridSpan(
          contentWidth: 50,
          slotWidth: slotWidth,
          spacing: spacing,
          columns: 3,
        ),
        1,
      );
      expect(
        computeEmoticonGridSpan(
          contentWidth: 160,
          slotWidth: slotWidth,
          spacing: spacing,
          columns: 3,
        ),
        2,
      );
      expect(
        computeEmoticonGridSpan(
          contentWidth: 260,
          slotWidth: slotWidth,
          spacing: spacing,
          columns: 3,
        ),
        3,
      );

      final a = EmoticonData(name: 'a', text: 'a');
      final b = EmoticonData(name: 'b', text: 'b');
      final wide = EmoticonData(name: 'wide', text: 'wide');
      final c = EmoticonData(name: 'c', text: 'c');

      // densePack=true: 窄项 c 自动补齐第 1 行剩余 1 格，wide 占满第 2 行前 2 格
      final denseRows = packEmoticonGridRows(
        cells: [
          EmoticonGridCell(emoticon: a, span: 1),
          EmoticonGridCell(emoticon: b, span: 1),
          EmoticonGridCell(emoticon: wide, span: 2),
          EmoticonGridCell(emoticon: c, span: 1),
        ],
        columns: 3,
        densePack: true,
      );
      expect(denseRows.length, 2);
      expect(denseRows[0].map((e) => e.emoticon.name).toList(), ['a', 'b', 'c']);
      expect(denseRows[1].map((e) => e.emoticon.name).toList(), ['wide']);
      expect(denseRows[1].first.span, 2);

      // densePack=false（最近使用）严格保序
      final strictRows = packEmoticonGridRows(
        cells: [
          EmoticonGridCell(emoticon: a, span: 1),
          EmoticonGridCell(emoticon: b, span: 1),
          EmoticonGridCell(emoticon: wide, span: 2),
          EmoticonGridCell(emoticon: c, span: 1),
        ],
        columns: 3,
        densePack: false,
      );
      expect(strictRows.length, 2);
      expect(strictRows[0].map((e) => e.emoticon.name).toList(), ['a', 'b']);
      expect(strictRows[1].map((e) => e.emoticon.name).toList(), ['wide', 'c']);
    });

    test('computeFloatingPreviewRect places preview outside panel without overlap',
        () {
      // 右侧常驻栏（left=1092）时预览浮层放在面板左侧，不遮挡面板也不挤压列表高度
      final leftOfPanel = computeFloatingPreviewRect(
        viewport: const Size(1440, 900),
        panelRect: const Rect.fromLTWH(1092, 42, 348, 858),
        itemRect: const Rect.fromLTWH(1110, 620, 150, 86),
      );
      expect(leftOfPanel.right, lessThanOrEqualTo(1092));
      expect(leftOfPanel.top, greaterThanOrEqualTo(12));
      expect(leftOfPanel.bottom, lessThanOrEqualTo(900 - 12));

      // 窄屏全宽底部抽屉（left=0, right=400）时预览浮层浮在卡片上方
      final aboveBottomSheet = computeFloatingPreviewRect(
        viewport: const Size(400, 800),
        panelRect: const Rect.fromLTWH(0, 520, 400, 280),
        itemRect: const Rect.fromLTWH(200, 680, 180, 86),
      );
      expect(aboveBottomSheet.bottom, lessThanOrEqualTo(680));
      expect(aboveBottomSheet.left, greaterThanOrEqualTo(12));
      expect(aboveBottomSheet.right, lessThanOrEqualTo(400 - 12));
    });

    test('InlineThreadDraftStore saves, restores, and clears per-thread drafts',
        () {
      const threadId = 55112233;
      InlineThreadDraftStore.clear(threadId);
      expect(InlineThreadDraftStore.get(threadId), isNull);

      InlineThreadDraftStore.save(
        threadId,
        EditPostController(
          postListType: PostListType.thread,
          id: threadId,
          content: '测试串内草稿',
        ),
      );
      expect(InlineThreadDraftStore.get(threadId)?.content, '测试串内草稿');

      InlineThreadDraftStore.clear(threadId);
      expect(InlineThreadDraftStore.get(threadId), isNull);
    });

    testWidgets(
        'EmoticonPickerView searches, switches categories, and inserts emoticons',
        (tester) async {
      String? insertedText;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 460,
              child: EmoticonPickerView(
                includeBlueIslandOverride: true,
                customEmoticonsOverride: const <EmoticonData>[],
                recentTextsOverride: const <String>[],
                onInsert: (text, [offset]) => insertedText = text,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('颜文字'), findsOneWidget);
      expect(find.text('字符画'), findsOneWidget);
      expect(find.text('自定义'), findsOneWidget);

      await tester.tap(find.text('|∀ﾟ'));
      await tester.pump();
      expect(insertedText, '|∀ﾟ');

      await tester.enterText(find.byType(TextField), '举高高');
      await tester.pumpAndSettle();
      final resultFinder = find.descendant(
        of: find.byType(ListView),
        matching: find.text('举高高'),
      );
      expect(resultFinder, findsOneWidget);
      await tester.tap(resultFinder);
      await tester.pump();
      expect(insertedText, contains('举高高'));
    });

    testWidgets(
        'hovering ASCII art card shows IgnorePointer overlay without shifting ListView height',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 348,
                height: 300,
                child: EmoticonPickerView(
                  includeBlueIslandOverride: true,
                  customEmoticonsOverride: const <EmoticonData>[],
                  recentTextsOverride: const <String>[],
                  onInsert: (_, [_]) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('字符画'));
      await tester.pumpAndSettle();

      final listFinder = find.byType(ListView);
      final heightBefore = tester.getSize(listFinder).height;
      expect(heightBefore, greaterThan(100.0));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      final cardCenter = tester.getCenter(find.text('F5欧拉'));
      await mouse.moveTo(cardCenter);
      await tester.pumpAndSettle();

      // 列表高度必须严格保持不变，绝不产生收缩抖动循环
      expect(tester.getSize(listFinder).height, heightBefore);
      // 浮层预览应当渲染出第二个同名标题（卡片标题 + 浮层预览标题）
      expect(find.text('F5欧拉'), findsNWidgets(2));

      await mouse.moveTo(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('F5欧拉'), findsOneWidget);
    });

    testWidgets('ComposerSidePanel switches to Tools tab and inserts dice preset',
        (tester) async {
      ComposerPanelTab activeTab = ComposerPanelTab.emoticons;
      String? inserted;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: AppResponsive.rightPanelWidth,
                height: 520,
                child: ComposerSidePanel(
                  activeTab: activeTab,
                  onTabChanged: (t) => setState(() => activeTab = t),
                  onInsertText: (text, [offset]) => inserted = text,
                  onInsertSpoiler: () => inserted = '[h][/h]',
                  onInsertFullWidthSpace: () => inserted = '　',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('工具'));
      await tester.pumpAndSettle();
      expect(find.text('快捷骰子'), findsOneWidget);

      await tester.tap(find.text('[1,100]'));
      await tester.pump();
      expect(inserted, '[1,100]');
    });

    testWidgets('showAnchoredPopover & showCursorContextMenu open and invoke action',
        (tester) async {
      bool menuInvoked = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (anchorCtx) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton(
                      onPressed: () => showAnchoredPopover<void>(
                        anchorContext: anchorCtx,
                        width: 240,
                        maxHeight: 160,
                        builder: (_) => const Center(child: Text('气泡内容')),
                      ),
                      child: const Text('打开气泡'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () => showCursorContextMenu(
                        context: anchorCtx,
                        globalPosition: const Offset(300, 300),
                        header: 'No.10001',
                        items: [
                          CursorContextMenuItem(
                            icon: Icons.reply_outlined,
                            label: '引用回复',
                            onTap: () => menuInvoked = true,
                          ),
                        ],
                      ),
                      child: const Text('打开右键菜单'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开气泡'));
      await tester.pumpAndSettle();
      expect(find.text('气泡内容'), findsOneWidget);

      // 点击气泡外区域关闭
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('气泡内容'), findsNothing);

      await tester.tap(find.text('打开右键菜单'));
      await tester.pumpAndSettle();
      expect(find.text('No.10001'), findsOneWidget);
      await tester.tap(find.text('引用回复'));
      await tester.pumpAndSettle();
      expect(menuInvoked, isTrue);
    });
  });

  group('ExtendedImage viewer metrics & large-screen adaptation', () {
    test('defaults to fitScreen on desktop/wide screens even for tall portrait screenshots',
        () {
      // 模拟 1920x1080 桌面窗口打开 1080x2400 手机竖屏截图
      final metrics = ImageViewerMetrics.compute(
        viewportSize: const Size(1920, 1080),
        imageSize: const Size(1080, 2400),
        devicePixelRatio: 1.0,
      );

      expect(metrics.defaultMode, ImageViewerFitMode.fitScreen);
      expect(metrics.baseSize.width, closeTo(486.0, 0.1));
      expect(metrics.baseSize.height, closeTo(1080.0, 0.1));
      expect(metrics.scaleForMode(ImageViewerFitMode.fitScreen), 1.0);
      expect(metrics.actualScale, closeTo(1080 / 486, 0.01));
      expect(metrics.fitWidthScale, closeTo(1920 / 486, 0.01));
      expect(
        metrics.alignmentForMode(
          ImageViewerFitMode.fitScreen,
          const Size(1920, 1080),
        ),
        InitialAlignment.center,
      );
      expect(
        metrics.alignmentForMode(
          ImageViewerFitMode.actualSize,
          const Size(1920, 1080),
        ),
        InitialAlignment.topCenter,
      );
      expect(
        metrics.alignmentForMode(
          ImageViewerFitMode.fitWidth,
          const Size(1920, 1080),
        ),
        InitialAlignment.topCenter,
      );
    });

    test('preserves small images at intrinsic size without blurry upscaling',
        () {
      final metrics = ImageViewerMetrics.compute(
        viewportSize: const Size(1920, 1080),
        imageSize: const Size(240, 240),
        devicePixelRatio: 1.0,
      );

      expect(metrics.defaultMode, ImageViewerFitMode.fitScreen);
      expect(metrics.baseSize, const Size(240, 240));
      expect(metrics.actualScale, 1.0);
    });

    test('auto-enables fitWidth only for ultra-long strips on compact portrait phones',
        () {
      final normalPhonePhoto = ImageViewerMetrics.compute(
        viewportSize: const Size(390, 844),
        imageSize: const Size(1080, 1920),
        devicePixelRatio: 3.0,
      );
      expect(normalPhonePhoto.defaultMode, ImageViewerFitMode.fitScreen);

      final ultraLongStrip = ImageViewerMetrics.compute(
        viewportSize: const Size(390, 844),
        imageSize: const Size(750, 6000),
        devicePixelRatio: 3.0,
      );
      expect(ultraLongStrip.defaultMode, ImageViewerFitMode.fitWidth);
      expect(ultraLongStrip.fitWidthScale, greaterThan(1.0));
      expect(ultraLongStrip.maxScale, greaterThanOrEqualTo(ultraLongStrip.fitWidthScale));
      expect(
        ultraLongStrip.alignmentForMode(
          ImageViewerFitMode.fitWidth,
          const Size(390, 844),
        ),
        InitialAlignment.topCenter,
      );
    });

    testWidgets(
        'ImageView renders tall portrait image fitted at 100% on wide desktop viewport and switches modes',
        (tester) async {
      // 构造一张 400x1200 的竖长 PNG（高宽比 3:1）
      final encoded = img.encodePng(img.Image(width: 400, height: 1200));
      final bytes = Uint8List.fromList(encoded);
      final controller = ImageController(
        heroTag: UniqueKey(),
        imageData: bytes,
      );

      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.theme,
          home: ImageView(controller: controller),
        ),
      );
      // 等待原生图像解码器在 FakeAsync 外完成解码
      await tester.runAsync(() async {
        final ctx = tester.element(find.byType(ImageView));
        await precacheImage(MemoryImage(bytes), ctx);
      });
      await tester.pumpAndSettle();

      // 确认底层已切换为 ExtendedImage + ExtendedImageGesture + ExtendedImageSlidePage
      expect(find.byType(ExtendedImage), findsOneWidget);
      expect(find.byType(ExtendedImageGesture), findsOneWidget);
      expect(find.byType(ExtendedImageSlidePage), findsOneWidget);

      // 桌面大屏 (1280x720) 打开 400x1200 竖长图：baseSize = 240x720，默认 100% 适应窗口
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('1:1'), findsOneWidget);

      // 切换到原图 1:1 (400 / 240 = 167%)
      await tester.tap(find.text('1:1'));
      await tester.pumpAndSettle();
      expect(find.text('167%'), findsOneWidget);

      // 切换到适应宽度 (1280 / 240 = 533%)
      await tester.tap(find.byIcon(Icons.swap_horiz));
      await tester.pumpAndSettle();
      expect(find.text('533%'), findsOneWidget);

      // 点适应窗口按钮一键回到 100%
      await tester.tap(find.byIcon(Icons.fit_screen));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);

      // 旋转与镜像均可正常工作无异常
      await tester.tap(find.byIcon(Icons.rotate_right));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.flip));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Desktop shortcuts, history stack, autoscroll, hover & clipboard IO', () {
    test('ControllerStacksService supports browser-style Back/Forward in single & split view and tab restore', () {
      Get.reset();
      final stacks = ControllerStacksService(enablePersistence: false);
      Get.put<ControllerStacksService>(stacks);
      stacks.isReady.value = true;
      addTearDown(Get.reset);

      // 单栏模式：版块 -> 串100 -> 串200 -> 后退 -> 串100 -> 后退 -> 版块 -> 前进 -> 串100 -> 前进 -> 串200
      stacks.addNewStack(ForumController(id: 4, page: 1));
      stacks.pushController(ThreadController(id: 100, page: 1));
      stacks.pushController(ThreadController(id: 200, page: 2));

      expect(stacks.canGoBack(), isTrue);
      expect(stacks.canGoForward(), isFalse);
      expect(stacks.getController().id, 200);

      expect(stacks.goBack(), isTrue);
      expect(stacks.getController().id, 100);
      expect(stacks.canGoForward(), isTrue);

      expect(stacks.goBack(), isTrue);
      expect(stacks.getController().isForum, isTrue);
      expect(stacks.canGoBack(), isFalse);

      expect(stacks.goForward(), isTrue);
      expect(stacks.getController().id, 100);
      expect(stacks.goForward(), isTrue);
      expect(stacks.getController().id, 200);
      expect(stacks.canGoForward(), isFalse);

      // 主从分栏模式：左侧点串 A -> 点串 B -> 点串 C，后退/前进在 C <-> B <-> A <-> 空面板间流转
      stacks.isSplitViewActive.value = true;
      stacks.openThreadController(
        ThreadController(id: 301, page: 1),
        fromList: true,
      );
      stacks.openThreadController(
        ThreadController(id: 302, page: 1),
        fromList: true,
      );
      stacks.openThreadController(
        ThreadController(id: 303, page: 1),
        fromList: true,
      );
      expect(stacks.activeDetailThreadId(), 303);

      expect(stacks.goBack(), isTrue);
      expect(stacks.activeDetailThreadId(), 302);
      expect(stacks.goBack(), isTrue);
      expect(stacks.activeDetailThreadId(), 301);
      expect(stacks.goForward(), isTrue);
      expect(stacks.activeDetailThreadId(), 302);
      expect(stacks.goForward(), isTrue);
      expect(stacks.activeDetailThreadId(), 303);

      // 标签页关闭与 Ctrl+Shift+T 恢复
      stacks.addNewStack(ForumController(id: 20, page: 3));
      expect(stacks.length, 2);
      stacks.removeStackAt(1);
      expect(stacks.length, 1);
      expect(stacks.canReopenClosedTab, isTrue);

      final restoredIdx = stacks.reopenLastClosedTab();
      expect(restoredIdx, 1);
      expect(stacks.length, 2);
      expect(stacks.getController(1).id, 20);
      expect(stacks.getController(1).page, 3);
    });

    test('DesktopInteractionHub resolves split-pane target intuitively by hover -> last interaction -> thread/forum intent', () {
      Get.reset();
      final stacks = ControllerStacksService(enablePersistence: false);
      Get.put<ControllerStacksService>(stacks);
      stacks.isReady.value = true;
      stacks.isSplitViewActive.value = true;
      stacks.addNewStack(ForumController(id: 4, page: 1));
      stacks.openThreadController(
        ThreadController(id: 555, page: 1),
        fromList: true,
      );
      final hub = DesktopInteractionHub.instance;
      hub.resetPaneTrackingForTest();
      addTearDown(() {
        hub.resetPaneTrackingForTest();
        Get.reset();
      });

      // 默认优先右侧详情串
      expect(hub.resolveTargetController()?.id, 555);

      // 鼠标悬停到左侧列表时，通用操作自动跟随左侧列表
      hub.setHoveredPane(ActivePane.master);
      expect(hub.resolveTargetController()?.id, 4);

      // 串专属操作（如 R 回复 / P 只看 Po）即使悬停左侧仍锁定右侧串
      expect(hub.resolveTargetController(preferThread: true)?.id, 555);
      // 版块专属操作（如 N 发新串）即使悬停右侧仍锁定左侧版块
      hub.setHoveredPane(ActivePane.detail);
      expect(hub.resolveTargetController(preferForum: true)?.id, 4);

      // 鼠标移出后回退到最后一次点击交互的面板
      hub.markPaneInteracted(ActivePane.master);
      hub.clearHoveredPane(ActivePane.detail);
      expect(hub.resolveTargetController()?.id, 4);
    });

    test('MiddleClickAutoscrollWrapper speed curve & MiddleClickCoordinator prevent link/autoscroll conflicts', () {
      expect(MiddleClickAutoscrollWrapper.computePixelsPerSecond(0.0), 0.0);
      expect(MiddleClickAutoscrollWrapper.computePixelsPerSecond(11.9), 0.0);
      expect(MiddleClickAutoscrollWrapper.computePixelsPerSecond(-11.9), 0.0);
      expect(
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(60.0),
        greaterThan(200.0),
      );
      expect(
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(-60.0),
        lessThan(-200.0),
      );
      expect(
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(5000.0),
        4800.0,
      );

      // 中键单击卡片（无拖动）→ 触发卡片后台打开
      MiddleClickCoordinator.reset();
      MiddleClickCoordinator.beginLinkTargetPress();
      expect(MiddleClickCoordinator.completeLinkTargetPress(), isTrue);

      // 中键按住卡片并拖动启动自动滚屏 → 取消卡片后台打开
      MiddleClickCoordinator.reset();
      MiddleClickCoordinator.beginLinkTargetPress();
      MiddleClickCoordinator.markConsumedByAutoscroll();
      expect(MiddleClickCoordinator.completeLinkTargetPress(), isFalse);
      MiddleClickCoordinator.reset();
    });

    test('normalizeUploadImageBytes passes PNG through and transcodes BMP screenshots to PNG', () async {
      expect(isSupportedImagePath('photo.png'), isTrue);
      expect(isSupportedImagePath('shot.BMP'), isTrue);
      expect(isSupportedImagePath('meme.webp'), isTrue);
      expect(isSupportedImagePath('notes.txt'), isFalse);

      final sample = img.Image(width: 8, height: 8);
      final pngBytes = Uint8List.fromList(img.encodePng(sample));
      final keptPng = await normalizeUploadImageBytes(
        pngBytes,
        filenameHint: 'a.png',
      );
      expect(keptPng, equals(pngBytes));

      final bmpBytes = Uint8List.fromList(img.encodeBmp(sample));
      final converted = await normalizeUploadImageBytes(
        bmpBytes,
        filenameHint: 'clipboard.bmp',
      );
      expect(converted, isNotNull);
      // PNG 文件魔数: 0x89 0x50 0x4E 0x47
      expect(converted!.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
    });

    test('ImageController multi-image gallery navigation bounds & updates post', () {
      Post makeImagePost(int id) => Post(
            id: id,
            forumId: 4,
            replyCount: 0,
            postTime: DateTime.utc(2026, 12, 23),
            userHash: 'User1',
            name: '',
            title: '',
            content: '图 $id',
            image: 'img_$id',
            imageExtension: '.png',
            isAdmin: false,
          );

      final p1 = makeImagePost(1);
      final p2 = makeImagePost(2);
      final p3 = makeImagePost(3);

      final ctrl = ImageController(
        heroTag: UniqueKey(),
        post: p2,
        galleryPosts: [p1, p2, p3],
        initialGalleryIndex: 1,
      );
      expect(ctrl.hasGallery, isTrue);
      expect(ctrl.canGoPrev, isTrue);
      expect(ctrl.canGoNext, isTrue);
      expect(ctrl.post.value?.id, 2);

      expect(ctrl.selectGalleryIndex(0), isTrue);
      expect(ctrl.post.value?.id, 1);
      expect(ctrl.canGoPrev, isFalse);
      expect(ctrl.canGoNext, isTrue);

      expect(ctrl.selectGalleryIndex(2), isTrue);
      expect(ctrl.post.value?.id, 3);
      expect(ctrl.canGoNext, isFalse);
      expect(ctrl.selectGalleryIndex(3), isFalse);
    });

    testWidgets('PostHoverActionOverlay shows actions only on mouse hover and ShortcutCheatSheetDialog renders cleanly', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                height: 120,
                child: PostHoverActionOverlay(
                  actions: [
                    HoverQuickAction(
                      icon: Icons.reply_outlined,
                      tooltip: '引用回复',
                      onTap: () => tapped = true,
                    ),
                  ],
                  child: const Card(child: Center(child: Text('测试串卡片'))),
                ),
              ),
            ),
          ),
        ),
      );

      // 初始未悬停不展示快捷图标
      expect(find.byIcon(Icons.reply_outlined), findsNothing);

      // 鼠标移入后显现快捷操作并可点击
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(find.text('测试串卡片')));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.reply_outlined), findsOneWidget);
      await tester.tap(find.byIcon(Icons.reply_outlined));
      await tester.pump();
      expect(tapped, isTrue);

      // 鼠标移出后隐藏
      await mouse.moveTo(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.reply_outlined), findsNothing);
      await mouse.removePointer();

      // 快捷键速查表正常弹出无溢出
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.theme,
          home: const Scaffold(body: ShortcutCheatSheetDialog()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('快捷键与键鼠操作指南'), findsOneWidget);
      expect(find.text('导航与标签页'), findsOneWidget);
      expect(find.text('浏览、滚轮与翻页'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MiddleClickAutoscrollWrapper scrolls list when middle button is held and dragged down', (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MiddleClickAutoscrollWrapper(
              scrollController: scrollController,
              child: ListView.builder(
                controller: scrollController,
                itemCount: 80,
                itemBuilder: (_, i) => SizedBox(
                  height: 60,
                  child: Text('Item $i'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(scrollController.offset, 0.0);

      final center = tester.getCenter(find.byType(ListView));
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await mouse.down(center);
      await tester.pump();
      await mouse.moveTo(center + const Offset(0, 120));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 120));

      expect(scrollController.offset, greaterThan(50.0));

      await mouse.up();
      await tester.pumpAndSettle();
      final stoppedOffset = scrollController.offset;
      await tester.pump(const Duration(milliseconds: 120));
      expect(scrollController.offset, stoppedOffset);
    });
  });
}
