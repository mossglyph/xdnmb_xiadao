import 'dart:async';

import 'package:anchor_scroll_controller/anchor_scroll_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/controller.dart';
import '../data/models/tag.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/tag.dart';
import '../data/services/time.dart';
import '../data/services/user.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/post.dart';
import '../utils/reference.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/time.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'anchored_popover.dart';
import 'bilistview.dart';
import 'desktop_interactions.dart';
import 'dialog.dart';
import 'edit_post.dart';
import 'listenable.dart';
import 'page_view.dart';
import 'post.dart';
import 'post_list.dart';
import 'tag.dart';
import 'tagged.dart';
import 'thread.dart';
import 'time.dart';

const int _feedPageCount = 2;

class _FeedKey {
  final int refresh;

  final String? feedId;

  final String? userHash;

  _FeedKey(this.refresh)
      : feedId =
            !SettingsService.to.useHtmlFeed ? SettingsService.to.feedId : null,
        userHash = SettingsService.to.useHtmlFeed
            ? UserService.to.browseCookie?.userHash
            : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _FeedKey &&
          refresh == other.refresh &&
          feedId == other.feedId &&
          userHash == other.userHash);

  @override
  int get hashCode => Object.hash(refresh, feedId, userHash);
}

class FeedController extends PostListController {
  static int __index = 0;

  static int get _index => __index.clamp(0, _feedPageCount - 1);

  static set _index(int index) => __index = index.clamp(0, _feedPageCount - 1);

  final RxInt _pageIndex;

  int? _maxPage;

  @override
  PostListType get postListType => PostListType.feed;

  @override
  int? get id => null;

  int get pageIndex => _pageIndex.value.clamp(0, _feedPageCount - 1);

  set pageIndex(int index) =>
      _pageIndex.value = index.clamp(0, _feedPageCount - 1);

  int? get maxPage => _maxPage;

  bool get isFeedPage => pageIndex == _FeedBody._index;

  FeedController({required int page, int? pageIndex})
      : _pageIndex = (pageIndex ?? _index).clamp(0, _feedPageCount - 1).obs,
        super(page);

  String text([bool showCount = false, int? index]) {
    index ??= pageIndex;

    switch (index) {
      case _FeedBody._index:
        return '订阅';
      case _TagListBody._index:
        if (showCount) {
          final count = TagService.to.tagsCount;

          return '标签・$count';
        }

        return '标签';
      default:
        debugPrint('未知 index：$index');
        return '';
    }
  }
}

FeedController feedController(Map<String, String?> parameters) =>
    FeedController(
        page: parameters['page'].tryParseInt() ?? 1,
        pageIndex: parameters['index'].tryParseInt());

class FeedAppBarTitle extends StatelessWidget {
  final FeedController controller;

  const FeedAppBarTitle(this.controller, {super.key});

  @override
  Widget build(BuildContext context) => ListenBuilder(
      listenable: TagService.to.tagListenable(null),
      builder: (context, child) => Obx(() => Text(controller.text(true))));
}

class _FeedDialog extends StatelessWidget {
  final FeedController controller;

  final PostBase post;

  final VoidCallback onDelete;

  const _FeedDialog(
      // ignore: unused_element
      {required this.controller,
      required this.post,
      required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final client = XdnmbClientService.to.client;
    final textStyle = Theme.of(context).textTheme.titleMedium;

    return SimpleDialog(
      title: Text(post.toPostNumber()),
      children: [
        Report(post.id),
        SharePost(mainPostId: post.id),
        AddOrReplacePostTag(post: post),
        SimpleDialogOption(
          onPressed: () async {
            postListBack();

            try {
              await client.xdnmbDeleteFeed(post.id);

              showToast('取消订阅 ${post.toPostNumber()} 成功');
              onDelete();
            } catch (e) {
              showToast(
                  '取消订阅 ${post.toPostNumber()} 失败：${exceptionMessage(e)}');
            }
          },
          child: Text('取消订阅', style: textStyle),
        ),
        CopyPostReference(post.id),
        CopyPostContent(post),
        SimpleDialogOption(
          onPressed: () async {
            postListBack();

            try {
              await client.xdnmbDeleteFeed(post.id);
              await client.xdnmbAddFeed(post.id);

              showToast('提升 ${post.toPostNumber()} 至订阅最上方成功');
              controller.refreshPage();
            } catch (e) {
              showToast(
                  '提升至订阅最上方失败，请手动重新订阅 ${post.toPostNumber()} ：${exceptionMessage(e)}');

              try {
                await client.xdnmbAddFeed(post.id);
              } catch (e) {
                debugPrint(
                    '订阅 ${post.toPostNumber()} 失败：${exceptionMessage(e)}');
              }
            }
          },
          child: Text('提升至最上方', style: textStyle),
        ),
        NewTab(mainPostId: post.id, mainPost: post),
        NewTabBackground(mainPostId: post.id, mainPost: post),
      ],
    );
  }
}

class _FeedItem extends StatefulWidget {
  final FeedController controller;

  final Visible<PostWithPage<FeedBase>> feed;

  // ignore: unused_element
  const _FeedItem({super.key, required this.controller, required this.feed});

  @override
  State<_FeedItem> createState() => _FeedItemState();
}

class _FeedItemState extends State<_FeedItem> {
  Future<DateTime?>? _getLatestPostTime;

  FeedBase get _feed => widget.feed.item.post;

  void _setGetLatestPostTime() {
    final settings = SettingsService.to;
    final client = XdnmbClientService.to.client;
    final time = TimeService.to;

    _getLatestPostTime = (_feed is Feed &&
            !settings.isNotShowLatestPostTimeInFeed)
        ? Future(() async {
            for (final postId in (_feed as Feed).recentReplies.reversed) {
              try {
                DateTime? postTime =
                    (await ReferenceDatabase.getReference(postId))?.postTime;

                if (postTime == null) {
                  debugPrint('开始获取订阅 ${_feed.id} 最新回复引用 $postId');

                  final reference =
                      await client.getReference(postId, mainPostId: _feed.id);
                  postTime = reference.postTime;
                }

                if (settings.isShowLatestRelativePostTimeInFeed &&
                    postTime.isAfter(time.now)) {
                  time.updateTime();
                }

                return postTime;
              } catch (e) {
                debugPrint('获取订阅最新回复引用出错：${exceptionMessage(e)}');

                await Future.delayed(const Duration(seconds: 1));
              }
            }

            return null;
          })
        : null;
  }

  @override
  void initState() {
    super.initState();

    _setGetLatestPostTime();
  }

  @override
  void didUpdateWidget(covariant _FeedItem oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.feed.runtimeType != oldWidget.feed.runtimeType ||
        widget.feed != oldWidget.feed) {
      _setGetLatestPostTime();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final stacks = ControllerStacksService.to;
    final time = TimeService.to;

    return ListenBuilder(
      listenable: stacks.notifier,
      builder: (context, _) => Obx(
        () {
          final isSplit = stacks.isSplitViewActive.value;
          final maxLines = settings.listCardMaxLinesRx(context);
          return PostCard(
            isSelected:
                isSplit && stacks.activeDetailThreadId() == _feed.id,
            child: FutureBuilder<DateTime?>(
              future: _getLatestPostTime,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.done &&
                    snapshot.hasError) {
                  debugPrint(
                      '获取订阅最新回复引用出错：${exceptionMessage(snapshot.error!)}');
                }

                final replyTime = snapshot.data;

                return PostInkWell(
                  post: _feed,
                  poUserHash: _feed.userHash,
                  contentMaxLines: maxLines,
            showFullTime: false,
            showPostId: false,
            footer: (!settings.isNotShowLatestPostTimeInFeed &&
                    snapshot.connectionState == ConnectionState.done &&
                    replyTime != null)
                ? (textStyle) => Align(
                      alignment: Alignment.centerRight,
                      child: PostTime(
                        isShowRelativeTime:
                            settings.isShowLatestRelativePostTimeInFeed,
                        relativeTime: (context) => Text(
                          '最新回复 ${time.relativeTime(replyTime)}',
                          style: textStyle ?? AppTheme.postHeaderTextStyle,
                          strutStyle: textStyle != null
                              ? StrutStyle.fromTextStyle(textStyle)
                              : AppTheme.postHeaderStrutStyle,
                        ),
                        absoluteTime: Text(
                          '最新回复 ${formatTime(replyTime)}',
                          style: textStyle ?? AppTheme.postHeaderTextStyle,
                          strutStyle: textStyle != null
                              ? StrutStyle.fromTextStyle(textStyle)
                              : AppTheme.postHeaderStrutStyle,
                        ),
                      ),
                    )
                : null,
            onTap: (post) {
              if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
                openNewTabBackground(
                  ThreadController(id: _feed.id, page: 1, mainPost: _feed),
                );
                showToast('已在新标签页后台打开 ${_feed.toPostNumber()}');
                return;
              }
              AppRoutes.toThread(
                mainPostId: _feed.id,
                mainPost: _feed,
                fromList: true,
              );
            },
            onMiddleTap: (post) {
              openNewTabBackground(
                ThreadController(id: _feed.id, page: 1, mainPost: _feed),
              );
              showToast('已在新标签页后台打开 ${_feed.toPostNumber()}');
            },
            hoverActions: [
              HoverQuickAction(
                icon: Icons.open_in_new,
                tooltip: '新标签页后台打开 (中键 / Ctrl+点击)',
                onTap: () {
                  openNewTabBackground(
                    ThreadController(id: _feed.id, page: 1, mainPost: _feed),
                  );
                  showToast('已在新标签页后台打开 ${_feed.toPostNumber()}');
                },
              ),
              HoverQuickAction(
                icon: Icons.tag,
                tooltip: '复制串号引用',
                onTap: () async {
                  await Clipboard.setData(
                      ClipboardData(text: _feed.id.toPostReference()));
                  showToast('已复制 ${_feed.id.toPostReference()}');
                },
              ),
              HoverQuickAction(
                icon: Icons.label_outline,
                tooltip: '添加标签',
                onTap: () =>
                    postListDialog(AddOrReplacePostTagDialog(post: _feed)),
              ),
            ],
            onSecondaryTapUp: (post, pos) => _showFeedContextMenu(
              context: context,
              globalPosition: pos,
              controller: widget.controller,
              post: post,
              onDelete: () => widget.feed.isVisible = false,
            ),
            onLongPress: (post) => postListDialog(
              _FeedDialog(
                controller: widget.controller,
                post: post,
                onDelete: () => widget.feed.isVisible = false,
              ),
            ),
          );
        },
      ),
          );
        },
      ),
    );
  }
}

class _FeedBody extends StatelessWidget {
  static const int _index = 0;

  final FeedController controller;

  final PostListScrollController scrollController;

  const _FeedBody(
      // ignore: unused_element
      {required this.controller,
      required this.scrollController});

  @override
  Widget build(BuildContext context) {
    final client = XdnmbClientService.to.client;
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: Listenable.merge(
          [UserService.to.browseCookieListenable, settings.feedIdListenable]),
      builder: (context, child) => PostListScrollView(
        controller: controller,
        scrollController: scrollController,
        builder: (context, scrollController, refresh) =>
            BiListView<Visible<PostWithPage<FeedBase>>>(
          key: ValueKey<_FeedKey>(_FeedKey(refresh)),
          scrollController: scrollController,
          postListController: controller,
          initialPage: controller.page,
          canLoadMoreAtBottom: false,
          fetch: (page) async {
            if (settings.useHtmlFeed) {
              final (feeds, maxPage) = await client.getHtmlFeed(page: page);
              controller._maxPage = maxPage;

              return feeds
                  .map((feed) => Visible(PostWithPage<FeedBase>(feed, page)))
                  .toList();
            } else {
              controller._maxPage = null;

              return (await client.getFeed(settings.feedId, page: page))
                  .map((feed) => Visible(PostWithPage<FeedBase>(feed, page)))
                  .toList();
            }
          },
          itemBuilder: (context, feed, index) => Obx(
            () => feed.isVisible
                ? AnchorItemWrapper(
                    key: feed.item.toValueKey(),
                    controller: scrollController,
                    index: feed.item.toIndex(),
                    child: _FeedItem(
                      key: ValueKey<int>(settings.showLatestPostTimeInFeedRx),
                      controller: controller,
                      feed: feed,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          noItemsFoundBuilder: (context) => Center(
            child: Text(
              '没有订阅',
              style: AppTheme.boldRedPostContentTextStyle,
              strutStyle: AppTheme.boldRedPostContentStrutStyle,
            ),
          ),
        ),
      ),
    );
  }
}

class _TagListDialog extends StatelessWidget {
  final TagData tag;

  final int? count;

  final VoidCallback onAddedTag;

  const _TagListDialog(
      // ignore: unused_element
      {required this.tag,
      this.count,
      required this.onAddedTag});

  @override
  Widget build(BuildContext context) => SimpleDialog(
        // 为了不让 Tag 占领整行的空间
        title: Align(
          alignment: Alignment.centerLeft,
          child: Tag.fromTagData(tag: tag),
        ),
        children: [
          AddOrEditTag(onAdded: onAddedTag),
          AddOrEditTag(editedTag: tag),
          DeleteTag(tag),
          if (count == null || count! > 0) ToTaggedPostList(tag.id),
          if (count == null || count! > 0) NewTabToTaggedPostList(tag),
          if (count == null || count! > 0)
            NewTabBackgroundToTaggedPostList(tag),
        ],
      );
}

class _TagListItem extends StatefulWidget {
  final FeedController controller;

  final int tagId;

  const _TagListItem(
      // ignore: unused_element
      {required this.controller,
      required this.tagId});

  @override
  State<_TagListItem> createState() => _TagListItemState();
}

class _TagListItemState extends State<_TagListItem> {
  late Future<int> _getCount;

  late ValueListenable<Box<TagData>> _listenable;

  int get _tagId => widget.tagId;

  void _setData() {
    _getCount = Future(() => TagService.getTaggedPostCount(_tagId));
    _listenable = TagService.to.tagListenable([_tagId]);
  }

  @override
  void initState() {
    super.initState();

    _setData();
  }

  @override
  void didUpdateWidget(covariant _TagListItem oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.tagId != oldWidget.tagId) {
      _setData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tagService = TagService.to;

    return FutureBuilder<int>(
      future: _getCount,
      builder: (context, snapshot) {
        int? count;

        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError) {
          count = null;
          showToast('获取标签数量出现错误：${snapshot.error}');
        }

        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          count = snapshot.data;
        }

        return ListenBuilder(
          listenable: _listenable,
          builder: (context, child) {
            final tag = tagService.getTagData(_tagId);
            if (tag == null) {
              return const SizedBox.shrink();
            }

            final bool canOpen = count == null || count > 0;
            Widget tile = ListTile(
              // 为了不让 Tag 占领整行的空间
              title: Align(
                alignment: Alignment.centerLeft,
                child: Tag.fromTagData(
                  tag: tag,
                  textStyle: AppTheme.postContentTextStyle,
                  strutStyle: AppTheme.postContentStrutStyle,
                ),
              ),
              trailing: count != null
                  ? Text('$count',
                      style: AppTheme.postContentTextStyle,
                      strutStyle: AppTheme.postContentStrutStyle)
                  : null,
              onTap: canOpen
                  ? () {
                      if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
                        openNewTabBackground(
                            TaggedPostListController(id: _tagId, page: 1));
                        showToast('已在新标签页后台查询标签 ${tag.name}');
                        return;
                      }
                      AppRoutes.toTaggedPostList(tagId: _tagId);
                    }
                  : null,
              onLongPress: () => postListDialog(_TagListDialog(
                tag: tag,
                count: count,
                onAddedTag: widget.controller.refreshPage,
              )),
            );

            tile = GestureDetector(
              behavior: HitTestBehavior.translucent,
              onSecondaryTapUp: (details) => _showTagListContextMenu(
                context: context,
                globalPosition: details.globalPosition,
                controller: widget.controller,
                tag: tag,
                count: count,
              ),
              child: tile,
            );

            if (canOpen) {
              tile = PostMiddleClickListener(
                onMiddleTap: () {
                  openNewTabBackground(
                      TaggedPostListController(id: _tagId, page: 1));
                  showToast('已在新标签页后台查询标签 ${tag.name}');
                },
                child: tile,
              );
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                tile,
                const Divider(height: 10.0, thickness: 1.0),
              ],
            );
          },
        );
      },
    );
  }
}

class _TagListBody extends StatelessWidget {
  static const int _index = 1;

  final FeedController controller;

  final PostListScrollController scrollController;

  const _TagListBody(
      // ignore: unused_element
      {required this.controller,
      required this.scrollController});

  @override
  Widget build(BuildContext context) => PostListScrollView(
        controller: controller,
        scrollController: scrollController,
        builder: (context, scrollController, refresh) => BiListView<int>(
          key: ValueKey<int>(refresh),
          scrollController: scrollController,
          postListController: controller,
          initialPage: 1,
          canLoadMoreAtBottom: false,
          allowWaterfall: false,
          fetch: (page) async =>
              page == 1 ? TagService.to.allTagsId.toList() : <int>[],
          itemBuilder: (context, tagId, index) =>
              _TagListItem(controller: controller, tagId: tagId),
          noItemsFoundBuilder: (context) => Center(
            child: Text(
              '没有标签',
              style: AppTheme.boldRedPostContentTextStyle,
              strutStyle: AppTheme.boldRedPostContentStrutStyle,
            ),
          ),
        ),
      );
}

class FeedBody extends StatefulWidget {
  final FeedController controller;

  const FeedBody(this.controller, {super.key});

  @override
  State<FeedBody> createState() => _FeedBodyState();
}

class _FeedBodyState extends State<FeedBody>
    with AutomaticKeepAliveClientMixin<FeedBody> {
  late final PageController _pageController;

  late StreamSubscription<int> _pageIndexSubscription;

  late final int _initialIndex;

  late List<PostListScrollController> _scrollControllerList;

  FeedController get _controller => widget.controller;

  @override
  bool get wantKeepAlive => true;

  void _updateIndex() {
    final page = _pageController.page;
    if (page != null) {
      _controller.pageIndex = page.round();

      if (page - page.truncateToDouble() == 0.0) {
        final scrollController = _scrollControllerList[_controller.pageIndex];
        if (scrollController.hasClients) {
          final position = scrollController.position;
          final offset = position.pixels - position.minScrollExtent;

          if (offset >= 0.0 && offset <= PostListAppBar.height) {
            _controller.appBarHeight = PostListAppBar.height - offset;
            scrollController.notifyListeners();
          }
        }
      }
    }
  }

  void _onPageIndex(int index) {
    index = index.clamp(0, _feedPageCount - 1);
    FeedController._index = index;
    _controller.scrollController = _scrollControllerList[index];

    _controller.trySave();
  }

  @override
  void initState() {
    super.initState();

    _initialIndex = _controller.pageIndex;
    _pageController = PageController(initialPage: _initialIndex);
    _pageController.addListener(_updateIndex);
    _scrollControllerList = List.generate(
        _feedPageCount,
        (index) =>
            PostListScrollController.fromPostListController(_controller));
    _controller.scrollController = _scrollControllerList[_controller.pageIndex];

    _pageIndexSubscription = _controller._pageIndex.listen(_onPageIndex);
  }

  @override
  void didUpdateWidget(covariant FeedBody oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller != oldWidget.controller) {
      _pageIndexSubscription.cancel();
      if (_scrollControllerList.contains(oldWidget.controller.scrollController)) {
        oldWidget.controller.scrollController = null;
      }
      for (final scrollController in _scrollControllerList) {
        scrollController.dispose();
      }
      _scrollControllerList = List.generate(
          _feedPageCount,
          (index) =>
              PostListScrollController.fromPostListController(widget.controller));
      widget.controller.scrollController =
          _scrollControllerList[widget.controller.pageIndex];
      _pageIndexSubscription =
          widget.controller._pageIndex.listen(_onPageIndex);
    }
  }

  @override
  void dispose() {
    _pageIndexSubscription.cancel();
    _pageController.removeListener(_updateIndex);
    _pageController.dispose();
    if (_scrollControllerList.contains(_controller.scrollController)) {
      _controller.scrollController = null;
    }
    for (final scrollController in _scrollControllerList) {
      scrollController.dispose();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return PostListWithTabBarOrHeader(
        controller: _controller,
        tabBarHeight: () => PageViewTabBar.height,
        tabBar: PageViewTabBar(
          pageController: _pageController,
          initialIndex: _initialIndex,
          onIndex: (index) {
            if (_controller.pageIndex != index) {
              popAllPopup();
              _pageController.animateToPage(index,
                  duration: PageViewTabBar.animationDuration,
                  curve: Curves.easeIn);
            }
          },
          tabs: const [Tab(text: '订阅'), Tab(text: '标签')],
        ),
        postList: PageView.builder(
          controller: _pageController,
          itemCount: _feedPageCount,
          itemBuilder: (context, index) {
            late final Widget body;
            switch (index) {
              case _FeedBody._index:
                body = _FeedBody(
                  controller: _controller,
                  scrollController: _scrollControllerList[_FeedBody._index],
                );
                break;
              case _TagListBody._index:
                body = _TagListBody(
                  controller: _controller,
                  scrollController: _scrollControllerList[_TagListBody._index],
                );
                break;
              default:
                body = const Center(
                  child: Text('未知页面', style: AppTheme.boldRed),
                );
            }

            return body;
          },
        ),
      );
  }
}

void _showFeedContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required FeedController controller,
  required PostBase post,
  required VoidCallback onDelete,
}) {
  final client = XdnmbClientService.to.client;

  showCursorContextMenu(
    context: context,
    globalPosition: globalPosition,
    header: post.toPostNumber(),
    items: [
      CursorContextMenuItem(
        icon: Icons.tab_outlined,
        label: '在新标签页打开',
        onTap: () {
          openNewTab(ThreadController(id: post.id, page: 1, mainPost: post));
          showToast('已在新标签页打开 ${post.toPostNumber()}');
        },
      ),
      CursorContextMenuItem(
        icon: Icons.open_in_new,
        label: '在新标签页后台打开',
        onTap: () {
          openNewTabBackground(
              ThreadController(id: post.id, page: 1, mainPost: post));
          showToast('已在新标签页后台打开 ${post.toPostNumber()}');
        },
      ),
      CursorContextMenuItem(
        icon: Icons.vertical_align_top,
        label: '提升至最上方',
        dividerBefore: true,
        onTap: () async {
          try {
            await client.xdnmbDeleteFeed(post.id);
            await client.xdnmbAddFeed(post.id);
            showToast('提升 ${post.toPostNumber()} 至订阅最上方成功');
            controller.refreshPage();
          } catch (e) {
            showToast(
                '提升至订阅最上方失败，请手动重新订阅 ${post.toPostNumber()} ：${exceptionMessage(e)}');
            try {
              await client.xdnmbAddFeed(post.id);
            } catch (e) {
              debugPrint(
                  '订阅 ${post.toPostNumber()} 失败：${exceptionMessage(e)}');
            }
          }
        },
      ),
      CursorContextMenuItem(
        icon: Icons.label_outline,
        label: '添加标签',
        onTap: () => postListDialog(AddOrReplacePostTagDialog(post: post)),
      ),
      CursorContextMenuItem(
        icon: Icons.format_quote,
        label: '复制串号引用',
        dividerBefore: true,
        onTap: () async {
          await Clipboard.setData(
              ClipboardData(text: post.id.toPostReference()));
          showToast('已复制 ${post.id.toPostReference()}');
        },
      ),
      CursorContextMenuItem(
        icon: Icons.copy_outlined,
        label: '复制串的内容',
        onTap: () async {
          await Clipboard.setData(
              ClipboardData(text: htmlToPlainText(context, post.content)));
          showToast('已复制串 ${post.toPostNumber()} 的内容');
        },
      ),
      CursorContextMenuItem(
        icon: Icons.share_outlined,
        label: '复制分享链接',
        onTap: () async {
          await Clipboard.setData(
              ClipboardData(text: Urls.threadUrl(mainPostId: post.id)));
          showToast('已复制串 ${post.toPostNumber()} 链接');
        },
      ),
      CursorContextMenuItem(
        icon: Icons.bookmark_remove_outlined,
        label: '取消订阅',
        isDestructive: true,
        dividerBefore: true,
        onTap: () async {
          try {
            await client.xdnmbDeleteFeed(post.id);
            showToast('取消订阅 ${post.toPostNumber()} 成功');
            onDelete();
          } catch (e) {
            showToast(
                '取消订阅 ${post.toPostNumber()} 失败：${exceptionMessage(e)}');
          }
        },
      ),
      CursorContextMenuItem(
        icon: Icons.flag_outlined,
        label: '举报',
        isDestructive: true,
        onTap: () => AppRoutes.toEditPost(
          postListType: PostListType.forum,
          id: EditPost.dutyRoomId,
          forumId: EditPost.dutyRoomId,
          content: '${post.id.toPostReference()}\n',
        ),
      ),
    ],
  );
}

void _showTagListContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required FeedController controller,
  required TagData tag,
  required int? count,
}) {
  final bool canOpen = count == null || count > 0;

  showCursorContextMenu(
    context: context,
    globalPosition: globalPosition,
    header: tag.name,
    items: [
      if (canOpen)
        CursorContextMenuItem(
          icon: Icons.label_outline,
          label: '查询标签',
          onTap: () => AppRoutes.toTaggedPostList(tagId: tag.id),
        ),
      if (canOpen)
        CursorContextMenuItem(
          icon: Icons.tab_outlined,
          label: '在新标签页查询标签',
          onTap: () {
            openNewTab(TaggedPostListController(id: tag.id, page: 1));
            showToast('已在新标签页查询标签 ${tag.name}');
          },
        ),
      if (canOpen)
        CursorContextMenuItem(
          icon: Icons.open_in_new,
          label: '在新标签页后台查询标签',
          onTap: () {
            openNewTabBackground(
                TaggedPostListController(id: tag.id, page: 1));
            showToast('已在新标签页后台查询标签 ${tag.name}');
          },
        ),
      CursorContextMenuItem(
        icon: Icons.edit_outlined,
        label: '添加 / 修改标签',
        dividerBefore: canOpen,
        onTap: () => postListDialog(_TagListDialog(
          tag: tag,
          count: count,
          onAddedTag: controller.refreshPage,
        )),
      ),
      CursorContextMenuItem(
        icon: Icons.delete_outline,
        label: '删除标签',
        isDestructive: true,
        onTap: () async {
          await postListDialog<bool>(ConfirmCancelDialog(
            contentWidget: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('确定删除标签'),
                Flexible(child: Tag.fromTagData(tag: tag)),
                const Text('？'),
              ].withSpaceBetween(width: 5.0),
            ),
            onConfirm: () async {
              await TagService.to.deleteTag(tag.id);
              showToast('删除标签 ${tag.name} 成功');
              postListBack<bool>(result: true);
            },
            onCancel: () => postListBack<bool>(result: false),
          ));
        },
      ),
    ],
  );
}
