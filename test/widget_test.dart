import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:nmbxd/app/data/models/post.dart';
import 'package:nmbxd/app/data/models/reply.dart';
import 'package:nmbxd/app/data/models/tagged_post.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/extensions.dart';
import 'package:nmbxd/app/utils/responsive.dart';
import 'package:nmbxd/app/widgets/bilistview.dart';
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
      final pagingController = PagingController<int, String>(firstPageKey: 1)
        ..appendLastPage(['瀑布流卡片 A', '瀑布流卡片 B', '瀑布流卡片 C']);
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
}
