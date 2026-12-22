import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

import '../data/models/controller.dart';
import '../data/models/tag.dart';
import '../data/models/tagged_post.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/tag.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/history.dart';
import '../utils/image.dart';
import '../utils/navigation.dart';
import '../utils/post.dart';
import '../utils/reference.dart';
import '../utils/regex.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'anchored_popover.dart';
import 'bilistview.dart';
import 'desktop_interactions.dart';
import 'dialog.dart';
import 'list_tile.dart';
import 'listenable.dart';
import 'post.dart';
import 'post_list.dart';
import 'tag.dart';
import 'thread.dart';

class _Tagged {
  final Visible<TaggedPost> post;

  final bool isPinned;

  const _Tagged(this.post, [this.isPinned = false]);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _Tagged && post == other.post && isPinned == other.isPinned);

  @override
  int get hashCode => Object.hash(post, isPinned);
}

class TaggedPostListController extends PostListController {
  @override
  PostListType get postListType => PostListType.taggedPostList;

  /// 标签 ID
  @override
  final int id;

  final Rxn<Search> _search;

  final Rxn<TagData> _tag = Rxn(null);

  final RxnInt _postsCount = RxnInt(null);

  final RxDouble _headerHeight = 0.0.obs;

  final ValueListenable<Box<TagData>> _listenable;

  Search? get search => _search.value;

  TagData? get tag => _tag.value;

  int? get _count => _postsCount.value.notNegative;

  set _count(int? count) => _postsCount.value = count.notNegative;

  bool get tagExists => TagService.to.tagIdExists(id);

  TaggedPostListController(
      {required this.id, required int page, Search? search})
      : _search = Rxn(search),
        _listenable = TagService.to.tagListenable([id]),
        super(page) {
    _updateTag();
    _listenable.addListener(_updateTag);
  }

  void _updateTag() {
    final tag = TagService.to.getTagData(id);
    if (tag != null) {
      _tag.value = tag;
    }
  }

  void _setSearch(Search? search) {
    _search.value = search;

    refreshPage();
  }

  void _decreasePostCount() {
    final count = _count;

    _count = (count != null ? count - 1 : null);
  }

  Future<void> _clear() async {
    await TagService.deleteTagInPosts(tagId: id, search: search);

    refreshPage();
  }

  @override
  void dispose() {
    _listenable.removeListener(_updateTag);

    super.dispose();
  }
}

TaggedPostListController taggedPostListController(
        Map<String, String?> parameters) =>
    TaggedPostListController(
        id: parameters['tagId'].tryParseInt() ?? 0,
        page: parameters['page'].tryParseInt() ?? 1);

class TaggedPostListAppBarTitle extends StatelessWidget {
  final TaggedPostListController controller;

  const TaggedPostListAppBarTitle(this.controller, {super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
        final count = controller._count;

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: PostTag(controller: controller)),
            if (count != null) Text('・$count')
          ],
        );
      });
}

class TaggedPostListAppBarPopupMenuButton extends StatelessWidget {
  final TaggedPostListController controller;

  const TaggedPostListAppBarPopupMenuButton(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final tagService = TagService.to;

    return PopupMenuButton(
      itemBuilder: (context) {
        final tag = tagService.getTagData(controller.id);
        final count = controller._count;

        return [
          if (tag != null)
            PopupMenuItem(
              onTap: () => postListDialog(SearchDialog(
                search: controller.search,
                onSearch: (search) => controller._setSearch(search),
              )),
              child: const Text('搜索'),
            ),
          if (tag != null && count != null && count > 0)
            PopupMenuItem(
              onTap: () => postListDialog(ClearDialog(
                text: '标签 ${tag.name} ',
                textWidgetPrefix: '标签',
                textWidget: Tag.fromTagData(tag: tag),
                onClear: controller._clear,
              )),
              child: const Text('清空'),
            ),
        ];
      },
    );
  }
}

class _TaggedPostListHeader extends StatelessWidget {
  final TaggedPostListController controller;

  // ignore: unused_element
  const _TaggedPostListHeader(this.controller);

  @override
  Widget build(BuildContext context) => Obx(() {
        final search = controller.search;

        return PostListHeader(
            key: ValueKey<Search?>(search),
            onSize: (value) => controller._headerHeight.value = value.height,
            child: search != null
                ? SearchListTile(
                    search: search, onCancel: () => controller._setSearch(null))
                : const SizedBox.shrink());
      });
}

class _TaggedPostListItem extends StatefulWidget {
  final TaggedPostListController controller;

  final Visible<TaggedPost> post;

  final bool isPinned;

  const _TaggedPostListItem(
      // ignore: unused_element
      {required this.controller,
      required this.post,
      this.isPinned = false});

  @override
  State<_TaggedPostListItem> createState() => _TaggedPostListItemState();
}

class _TaggedPostListItemState extends State<_TaggedPostListItem> {
  late Future<void> _getData;

  int? _mainPostId;

  int? _page;

  TaggedPostListController get _controller => widget.controller;

  TaggedPost get _post => widget.post.item;

  int get _tagId => _controller.id;

  Search? get _search => _controller.search;

  bool get _isMainPost => _post.isNormalPost ? _post.id == _mainPostId : false;

  void _setGetData() => _getData = Future(() async {
        if (_post.isNormalPost) {
          final data = await ReferenceDatabase.getReference(_post.id);
          if (data != null) {
            _mainPostId = data.mainPostId;
            _page = data.page;
          }
        } else if (_post.isReplyHistory) {
          final data = await ReplyHistory.getReplyData(_post.historyId!);
          if (data != null) {
            _mainPostId = data.mainPostId;
            _page = data.page;
          }
        }

        if (_post.isNormalPost && _post.hasImage) {
          final image = await ReferenceImageCache.getImage(_post.id, _post.id);
          if (image != null) {
            _post.image = image.image;
            _post.imageExtension = image.imageExtension;
          }
        }
      });

  @override
  void initState() {
    super.initState();

    _setGetData();
  }

  @override
  void didUpdateWidget(covariant _TaggedPostListItem oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.post != oldWidget.post) {
      _setGetData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tagService = TagService.to;
    final textStyle = Theme.of(context).textTheme.titleMedium;

    return FutureBuilder<void>(
      future: _getData,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError) {
          debugPrint('获取串 ${_post.toPostNumber()} 的数据出错：${snapshot.error}');
        }

        final stacks = ControllerStacksService.to;

        return ListenBuilder(
          listenable: stacks.notifier,
          builder: (context, _) => Obx(() {
            final visible = widget.post.isVisible;
            final isSplit = stacks.isSplitViewActive.value;
            final maxLines = SettingsService.to.listCardMaxLinesRx(context);
            final int? jumpId = (_post.isNormalPost && !_isMainPost && _page != null)
                ? _post.id
                : null;
            return visible
                ? PostCard(
                    key: ValueKey<int>(_post.id),
                    isSelected: _mainPostId != null &&
                        isSplit &&
                        stacks.activeDetailThreadId() == _mainPostId,
                    child: PostInkWell(
                      post: _post,
                      contentMaxLines: maxLines,
                    onText: !(_search?.useWildcard ?? true)
                        ? (context, text) =>
                            Regex.onSearchText(text: text, search: _search!)
                        : null,
                    showFullTime: false,
                    showPostId: _post.isNormalPost,
                    showReplyCount: false,
                    isPinned: widget.isPinned,
                    onDeleteTag: (value) {
                      if (value == _tagId) {
                        _controller._decreasePostCount();
                        widget.post.isVisible = false;
                      }
                    },
                    onTap: !_post.isPostHistory
                        ? (post) async {
                            if (_mainPostId != null) {
                              if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
                                openNewTabBackground(ThreadController(
                                  id: _mainPostId!,
                                  page: _page ?? 1,
                                  jumpToId: jumpId,
                                ));
                                showToast(
                                  '已在新标签页后台打开 ${_mainPostId!.toPostNumber()}',
                                );
                                return;
                              }
                              AppRoutes.toThread(
                                  mainPostId: _mainPostId!,
                                  page: _page ?? 1,
                                  jumpToId: jumpId,
                                  fromList: true);
                            }
                          }
                        : null,
                    onMiddleTap: !_post.isPostHistory
                        ? (post) {
                            if (_mainPostId != null) {
                              openNewTabBackground(ThreadController(
                                id: _mainPostId!,
                                page: _page ?? 1,
                                jumpToId: jumpId,
                              ));
                              showToast(
                                '已在新标签页后台打开 ${_mainPostId!.toPostNumber()}',
                              );
                            }
                          }
                        : null,
                    hoverActions: [
                      if (!_post.isPostHistory && _mainPostId != null)
                        HoverQuickAction(
                          icon: Icons.open_in_new,
                          tooltip: '新标签页后台打开 (中键 / Ctrl+点击)',
                          onTap: () {
                            openNewTabBackground(ThreadController(
                              id: _mainPostId!,
                              page: _page ?? 1,
                              jumpToId: jumpId,
                            ));
                            showToast(
                              '已在新标签页后台打开 ${_mainPostId!.toPostNumber()}',
                            );
                          },
                        ),
                      if (_post.isNormalPost)
                        HoverQuickAction(
                          icon: Icons.tag,
                          tooltip: '复制串号引用',
                          onTap: () async {
                            await Clipboard.setData(ClipboardData(
                                text: _post.id.toPostReference()));
                            showToast('已复制 ${_post.id.toPostReference()}');
                          },
                        ),
                      HoverQuickAction(
                        icon: Icons.label_outline,
                        tooltip: '添加标签',
                        onTap: () => postListDialog(
                            AddOrReplacePostTagDialog(post: _post)),
                      ),
                    ],
                    onSecondaryTapUp: (post, pos) => _showTaggedContextMenu(
                      context: context,
                      globalPosition: pos,
                      controller: _controller,
                      post: _post,
                      mainPostId: _mainPostId,
                      page: _page,
                      isMainPost: _isMainPost,
                      isPinned: widget.isPinned,
                      onDelete: () async {
                        await TagService.to
                            .deletePostTag(postId: post.id, tagId: _tagId);
                        _controller._decreasePostCount();
                        showToast(post.isNormalPost
                            ? '删除串 ${post.toPostNumber()}'
                            : '删除串');
                        widget.post.isVisible = false;
                      },
                    ),
                    onLongPress: (post) => postListDialog(SavedPostDialog(
                      post: post,
                      mainPostId: _mainPostId,
                      page: _page,
                      onDelete: () async {
                        await TagService.to
                            .deletePostTag(postId: post.id, tagId: _tagId);
                        _controller._decreasePostCount();
                        showToast(post.isNormalPost
                            ? '删除串 ${post.toPostNumber()}'
                            : '删除串');
                        widget.post.isVisible = false;
                      },
                      children: [
                        SimpleDialogOption(
                          onPressed: () async {
                            await tagService.pinPost(
                                postId: _post.id, tagId: _tagId);
                            _controller.refreshPage();
                            postListBack();
                          },
                          child: Text('置顶', style: textStyle),
                        ),
                        if (widget.isPinned)
                          SimpleDialogOption(
                            onPressed: () async {
                              await tagService.unpinPost(
                                  postId: _post.id, tagId: _tagId);
                              _controller.refreshPage();
                              postListBack();
                            },
                            child: Text('取消置顶', style: textStyle),
                          ),
                      ],
                    )),
                  ),
                )
              : const SizedBox.shrink();
          }),
        );
      },
    );
  }
}

class TaggedPostListBody extends StatelessWidget {
  final TaggedPostListController controller;

  const TaggedPostListBody(this.controller, {super.key});

  @override
  Widget build(BuildContext context) => PostListWithTabBarOrHeader(
        headerHeight: () => controller._headerHeight.value,
        header: _TaggedPostListHeader(controller),
        controller: controller,
        postList: PostListScrollView(
          controller: controller,
          builder: (context, scrollController, refresh) => BiListView<_Tagged>(
            key: ValueKey<int>(refresh),
            scrollController: scrollController,
            postListController: controller,
            initialPage: 1,
            canLoadMoreAtBottom: false,
            fetch: (page) async {
              if (page == 1) {
                final postMap = <int, _Tagged?>{
                  for (final postId in controller.tag?.pinnedPosts ?? <int>[])
                    postId: null
                };

                final posts = await TagService.taggedPostList(
                    tagId: controller.id, search: controller.search);
                controller._count = posts.length;
                posts.removeWhere((post) {
                  if (postMap.containsKey(post.id)) {
                    postMap[post.id] = _Tagged(Visible(post), true);

                    return true;
                  } else {
                    return false;
                  }
                });

                return (postMap.values.whereType<_Tagged>().followedBy(
                    posts.map((post) => _Tagged(Visible(post))))).toList();
              }

              return <_Tagged>[];
            },
            itemBuilder: (context, post, index) => _TaggedPostListItem(
              controller: controller,
              post: post.post,
              isPinned: post.isPinned,
            ),
            noItemsFoundBuilder: (context) => Center(
              child: Text(
                '没有串',
                style: AppTheme.boldRedPostContentTextStyle,
                strutStyle: AppTheme.boldRedPostContentStrutStyle,
              ),
            ),
          ),
        ),
      );
}

void _showTaggedContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required TaggedPostListController controller,
  required TaggedPost post,
  required int? mainPostId,
  required int? page,
  required bool isMainPost,
  required bool isPinned,
  required Future<void> Function() onDelete,
}) {
  final tagService = TagService.to;
  final bool hasPostId = post.isNormalPost;
  final bool hasMainPostId = mainPostId != null;
  final bool hasNonMainPostId = !isMainPost && hasPostId;
  final int? jumpId = (hasNonMainPostId && page != null) ? post.id : null;

  showCursorContextMenu(
    context: context,
    globalPosition: globalPosition,
    header: hasPostId
        ? post.toPostNumber()
        : (hasMainPostId ? mainPostId.toPostNumber() : null),
    items: [
      if (hasMainPostId)
        CursorContextMenuItem(
          icon: Icons.tab_outlined,
          label: isMainPost ? '在新标签页打开' : '在新标签页打开主串',
          onTap: () {
            openNewTab(ThreadController(
              id: mainPostId,
              page: page ?? 1,
              mainPost: isMainPost ? post : null,
              jumpToId: jumpId,
            ));
            showToast('已在新标签页打开 ${mainPostId.toPostNumber()}');
          },
        ),
      if (hasMainPostId)
        CursorContextMenuItem(
          icon: Icons.open_in_new,
          label: isMainPost ? '在新标签页后台打开' : '在新标签页后台打开主串',
          onTap: () {
            openNewTabBackground(ThreadController(
              id: mainPostId,
              page: page ?? 1,
              mainPost: isMainPost ? post : null,
              jumpToId: jumpId,
            ));
            showToast('已在新标签页后台打开 ${mainPostId.toPostNumber()}');
          },
        ),
      CursorContextMenuItem(
        icon: Icons.push_pin_outlined,
        label: '置顶',
        dividerBefore: hasMainPostId,
        onTap: () async {
          await tagService.pinPost(postId: post.id, tagId: controller.id);
          controller.refreshPage();
        },
      ),
      if (isPinned)
        CursorContextMenuItem(
          icon: Icons.push_pin,
          label: '取消置顶',
          onTap: () async {
            await tagService.unpinPost(postId: post.id, tagId: controller.id);
            controller.refreshPage();
          },
        ),
      CursorContextMenuItem(
        icon: Icons.label_outline,
        label: '添加标签',
        onTap: () => postListDialog(AddOrReplacePostTagDialog(post: post)),
      ),
      if (hasPostId)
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
      if (!isMainPost && hasMainPostId)
        CursorContextMenuItem(
          icon: Icons.format_quote,
          label: '复制主串串号引用',
          dividerBefore: !hasPostId,
          onTap: () async {
            await Clipboard.setData(
                ClipboardData(text: mainPostId.toPostReference()));
            showToast('已复制 ${mainPostId.toPostReference()}');
          },
        ),
      CursorContextMenuItem(
        icon: Icons.copy_outlined,
        label: '复制串的内容',
        onTap: () async {
          await Clipboard.setData(
              ClipboardData(text: htmlToPlainText(context, post.content)));
          showToast(hasPostId
              ? '已复制串 ${post.toPostNumber()} 的内容'
              : '已复制串的内容');
        },
      ),
      if (hasMainPostId)
        CursorContextMenuItem(
          icon: Icons.share_outlined,
          label: '复制分享链接',
          onTap: () async {
            await Clipboard.setData(ClipboardData(
              text: Urls.threadUrl(
                mainPostId: mainPostId,
                page: page != 1 ? page : null,
                postId: hasNonMainPostId ? post.id : null,
              ),
            ));
            showToast('已复制串 ${mainPostId.toPostNumber()} 链接');
          },
        ),
      CursorContextMenuItem(
        icon: Icons.delete_outline,
        label: '删除',
        isDestructive: true,
        dividerBefore: true,
        onTap: () async {
          final result = await postListDialog<bool>(ConfirmCancelDialog(
            content: '确定删除？',
            onConfirm: () => postListBack<bool>(result: true),
            onCancel: () => postListBack<bool>(result: false),
          ));
          if (result ?? false) {
            await onDelete();
          }
        },
      ),
    ],
  );
}
