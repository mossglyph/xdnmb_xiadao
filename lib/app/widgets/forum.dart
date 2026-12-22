import 'dart:async';
import 'dart:collection';

import 'package:anchor_scroll_controller/anchor_scroll_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/controller.dart';
import '../data/models/forum.dart';
import '../data/services/blacklist.dart';
import '../data/services/forum.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/post.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'anchored_popover.dart';
import 'bilistview.dart';
import 'desktop_interactions.dart';
import 'dialog.dart';
import 'edit_post.dart';
import 'forum_name.dart';
import 'guide.dart';
import 'listenable.dart';
import 'post.dart';
import 'post_list.dart';
import 'reference.dart';
import 'thread.dart';

abstract class ForumTypeController extends PostListController {
  @override
  final int id;

  ForumTypeController({required this.id, required int page}) : super(page);

  factory ForumTypeController.fromForumData(
          {required ForumData forum, int page = 1}) =>
      forum.isTimeline
          ? TimelineController(id: forum.id, page: page)
          : ForumController(id: forum.id, page: page);
}

class ForumController extends ForumTypeController {
  @override
  PostListType get postListType => PostListType.forum;

  ForumController({required super.id, required super.page});
}

class TimelineController extends ForumTypeController {
  @override
  PostListType get postListType => PostListType.timeline;

  TimelineController({required super.id, required super.page});
}

ForumController forumController(Map<String, String?> parameters) =>
    ForumController(
        id: parameters['forumId'].tryParseInt() ?? 0,
        page: parameters['page'].tryParseInt() ?? 1);

TimelineController timelineController(Map<String, String?> parameters) =>
    TimelineController(
        id: parameters['timelineId'].tryParseInt() ?? 0,
        page: parameters['page'].tryParseInt() ?? 1);

class ForumAppBarTitle extends StatelessWidget {
  final ForumTypeController controller;

  const ForumAppBarTitle(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ForumName(
            forumId: controller.id,
            isTimeline: controller.isTimeline,
            isDisplay: false,
            maxLines: 1),
        // autocorrect: false
        Text(
          'X岛 nmbxd.com',
          style: theme.textTheme.bodyMedium
              ?.apply(color: theme.colorScheme.onPrimary),
        )
        // autocorrect: true
      ],
    );
  }
}

class ForumAppBarPopupMenuButton extends StatelessWidget {
  final ForumTypeController controller;

  const ForumAppBarPopupMenuButton(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final forumId = controller.id;

    return PopupMenuButton(
      itemBuilder: (context) => [
        PopupMenuItem(
          onTap: () => showNoticeDialog(isAutoUpdate: true),
          child: const Text('公告'),
        ),
        PopupMenuItem(
            onTap: () => postListDialog(const Center(
                child: ReferenceCard(postId: 50000001, poUserHash: 'Admin'))),
            child: const Text('岛规')),
        if (controller.isForum)
          PopupMenuItem(
            onTap: () => showForumRuleDialog(forumId),
            child: const Text('版规'),
          ),
        PopupMenuItem(
            onTap: () => BottomSheetController.editPostController
                .showForPostList(controller),
            child: const Text('发串')),
        PopupMenuItem(
          onTap: () async {
            final url = Urls.forumUrl(
                forumId: forumId, isTimeline: controller.isTimeline);
            if (url != null) {
              final forumName = ForumListService.to
                  .forumName(forumId, isTimeline: controller.isTimeline);
              if (forumName != null) {
                final name = htmlToPlainText(context, forumName);
                await Clipboard.setData(ClipboardData(text: url));
                showToast('已复制版块 $name 链接');
              } else {
                showToast('未知版块：$forumId');
              }
            } else {
              showToast('未知版块：$forumId');
            }
          },
          child: const Text('分享'),
        ),
      ],
    );
  }
}

class _AddFeed extends StatelessWidget {
  final int postId;

  // ignore: unused_element
  const _AddFeed(this.postId);

  @override
  Widget build(BuildContext context) => SimpleDialogOption(
        onPressed: () async {
          postListBack();
          try {
            await XdnmbClientService.to.client.xdnmbAddFeed(postId);
            showToast('订阅 ${postId.toPostNumber()} 成功');
          } catch (e) {
            showToast('订阅 ${postId.toPostNumber()} 失败：${exceptionMessage(e)}');
          }
        },
        child: Text('订阅', style: Theme.of(context).textTheme.titleMedium),
      );
}

class _BlockForum extends StatelessWidget {
  final ForumTypeController controller;

  final int forumId;

  const _BlockForum(
      // ignore: unused_element
      {required this.controller,
      required this.forumId});

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.titleMedium;

    return SimpleDialogOption(
      onPressed: () async {
        final result = await postListDialog<bool>(ConfirmCancelDialog(
          contentWidget: ForumName(
              forumId: forumId,
              leading: '确定屏蔽版块 ',
              trailing: ' ？',
              fallbackText: '确定屏蔽版块？',
              textStyle: textStyle,
              maxLines: 1),
          onConfirm: () => postListBack<bool>(result: true),
          onCancel: () => postListBack<bool>(result: false),
        ));

        if (result ?? false) {
          await BlacklistService.to
              .blockForum(forumId: forumId, timelineId: controller.id);

          final forumText = htmlToPlainText(
              Get.context!, ForumListService.to.forumName(forumId) ?? '');
          showToast('屏蔽版块 $forumText');
          postListBack();
        }
      },
      child: Text('屏蔽版块', style: textStyle),
    );
  }
}

class _ForumDialog extends StatelessWidget {
  final ForumTypeController controller;

  final PostBase post;

  // ignore: unused_element
  const _ForumDialog({required this.controller, required this.post});

  @override
  Widget build(BuildContext context) => SimpleDialog(
        title: Text(post.toPostNumber()),
        children: [
          _AddFeed(post.id),
          Report(post.id),
          SharePost(mainPostId: post.id),
          AddOrReplacePostTag(post: post),
          if (controller.isTimeline && post.forumId != null)
            _BlockForum(controller: controller, forumId: post.forumId!),
          if (!post.isAdmin) BlockPost(postId: post.id),
          if (!post.isAdmin) BlockUser(userHash: post.userHash),
          CopyPostReference(post.id),
          CopyPostContent(post),
          NewTab(mainPostId: post.id, mainPost: post),
          NewTabBackground(mainPostId: post.id, mainPost: post),
        ],
      );
}

class ForumBody extends StatefulWidget {
  final ForumTypeController controller;

  const ForumBody(this.controller, {super.key});

  @override
  State<ForumBody> createState() => _ForumBodyState();
}

class _ForumBodyState extends State<ForumBody> {
  late StreamSubscription<int> _pageSubscription;

  final HashSet<int> _postIds = HashSet();

  void _showGuide() {
    if (mounted && Guide.canShowGuide(context)) {
      final scaffold = Scaffold.of(context);
      final showCase = ShowCaseWidget.of(context);

      WidgetsBinding.instance.addPostFrameCallback((timeStamp) async {
        if (mounted) {
          showHidden();
          scaffold.closeDrawer();
          scaffold.closeEndDrawer();
          await Future.delayed(const Duration(milliseconds: 300));

          Guide.isShowForumGuides = true;
          if (Guide.forumGuides.isNotEmpty) {
            showCase.startShowCase(Guide.forumGuides);
          }
        }
      });
    }
  }

  void _trySave(int page) => widget.controller.trySave();

  @override
  void initState() {
    super.initState();

    _pageSubscription = widget.controller.listenPage(_trySave);
  }

  @override
  void didUpdateWidget(covariant ForumBody oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller != oldWidget.controller) {
      _pageSubscription.cancel();
      _pageSubscription = widget.controller.listenPage(_trySave);
    }
  }

  @override
  void dispose() {
    _pageSubscription.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final client = XdnmbClientService.to.client;
    final settings = SettingsService.to;
    final forums = ForumListService.to;
    final blacklist = BlacklistService.to;
    final controller = widget.controller;
    final id = controller.id;

    return PostListScrollView(
      controller: controller,
      onRefresh: _postIds.clear,
      builder: (context, scrollController, refresh) =>
          BiListView<ThreadWithPage>(
        key: ValueKey<int>(refresh),
        scrollController: scrollController,
        postListController: controller,
        initialPage: controller.page,
        // 版块的最大页固定为 100
        lastPage:
            controller.isTimeline ? forums.maxPage(id, isTimeline: true) : 100,
        fetch: (page) async {
          final threads = (controller.isTimeline
                  ? await client.getTimeline(id, page: page)
                  : await client.getForum(id, page: page))
              .map((thread) => ThreadWithPage(
                  thread, page, !_postIds.add(thread.mainPost.id)))
              .toList();

          _showGuide();

          return threads;
        },
        itemBuilder: (context, thread, index) {
          final mainPost = thread.thread.mainPost;

          bool isShown() =>
              !((settings.forbidDuplicatedPosts && thread.isDuplicated) ||
                  (controller.isTimeline &&
                      !mainPost.isAdmin &&
                      blacklist.hasForum(
                          forumId: mainPost.forumId, timelineId: id)) ||
                  mainPost.isBlocked());

          final stacks = ControllerStacksService.to;
          final Widget item = ListenBuilder(
            listenable: Listenable.merge([
              settings.forbidDuplicatedPostsListenable,
              if (controller.isTimeline) blacklist.forumBlacklistNotifier,
              blacklist.postAndUserBlacklistNotifier,
              stacks.notifier,
            ]),
            builder: (context, child) => isShown()
                ? AnchorItemWrapper(
                    key: thread.toValueKey(),
                    controller: scrollController,
                    index: thread.toIndex(),
                    child: Obx(
                      () {
                        final isSplit = stacks.isSplitViewActive.value;
                        final maxLines = settings.listCardMaxLinesRx(context);
                        return PostCard(
                          isSelected: isSplit &&
                              stacks.activeDetailThreadId() == mainPost.id,
                          child: PostInkWell(
                            post: mainPost,
                            poUserHash: mainPost.userHash,
                            contentMaxLines: maxLines,
                            showFullTime: false,
                            showPostId: false,
                            showForumName: controller.isTimeline,
                            onTap: (post) {
                              if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
                                openNewTabBackground(ThreadController(
                                  id: mainPost.id,
                                  page: 1,
                                  mainPost: mainPost,
                                ));
                                showToast(
                                  '已在新标签页后台打开 ${mainPost.toPostNumber()}',
                                );
                                return;
                              }
                              AppRoutes.toThread(
                                mainPostId: mainPost.id,
                                mainPost: mainPost,
                                fromList: true,
                              );
                            },
                            onMiddleTap: (post) {
                              openNewTabBackground(ThreadController(
                                id: mainPost.id,
                                page: 1,
                                mainPost: mainPost,
                              ));
                              showToast(
                                '已在新标签页后台打开 ${mainPost.toPostNumber()}',
                              );
                            },
                            hoverActions: [
                              HoverQuickAction(
                                icon: Icons.rss_feed,
                                tooltip: '订阅此串',
                                onTap: () async {
                                  try {
                                    await XdnmbClientService.to.client
                                        .xdnmbAddFeed(mainPost.id);
                                    showToast(
                                        '订阅 ${mainPost.toPostNumber()} 成功');
                                  } catch (e) {
                                    showToast(
                                        '订阅 ${mainPost.toPostNumber()} 失败：${exceptionMessage(e)}');
                                  }
                                },
                              ),
                              HoverQuickAction(
                                icon: Icons.open_in_new,
                                tooltip: '新标签页后台打开 (中键 / Ctrl+点击)',
                                onTap: () {
                                  openNewTabBackground(ThreadController(
                                    id: mainPost.id,
                                    page: 1,
                                    mainPost: mainPost,
                                  ));
                                  showToast(
                                    '已在新标签页后台打开 ${mainPost.toPostNumber()}',
                                  );
                                },
                              ),
                              HoverQuickAction(
                                icon: Icons.tag,
                                tooltip: '复制串号引用',
                                onTap: () async {
                                  await Clipboard.setData(ClipboardData(
                                      text: mainPost.id.toPostReference()));
                                  showToast(
                                      '已复制 ${mainPost.id.toPostReference()}');
                                },
                              ),
                            ],
                            onLongPress: (post) => postListDialog(
                              _ForumDialog(controller: controller, post: post),
                            ),
                            onSecondaryTapUp: (post, pos) =>
                                _showForumContextMenu(
                              context: context,
                              globalPosition: pos,
                              controller: controller,
                              post: post,
                            ),
                          ),
                        );
                      },
                    ),
                  )
                : const SizedBox.shrink(),
          );

          return (SettingsService.shouldShowGuide &&
                  index == 0 &&
                  !ThreadGuide.exist)
              ? ThreadGuide(item)
              : item;
        },
        noItemsFoundBuilder: (context) => Center(
          child: Text(
            '没有串',
            style: AppTheme.boldRedPostContentTextStyle,
            strutStyle: AppTheme.boldRedPostContentStrutStyle,
          ),
        ),
        onRefresh: _postIds.clear,
      ),
    );
  }
}

void _showForumContextMenu({
  required BuildContext context,
  required Offset globalPosition,
  required ForumTypeController controller,
  required PostBase post,
}) {
  showCursorContextMenu(
    context: context,
    globalPosition: globalPosition,
    header: post.toPostNumber(),
    items: [
      CursorContextMenuItem(
        icon: Icons.rss_feed,
        label: '订阅此串',
        onTap: () async {
          try {
            await XdnmbClientService.to.client.xdnmbAddFeed(post.id);
            showToast('订阅 ${post.toPostNumber()} 成功');
          } catch (e) {
            showToast('订阅 ${post.toPostNumber()} 失败：${exceptionMessage(e)}');
          }
        },
      ),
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
        icon: Icons.label_outline,
        label: '添加标签',
        dividerBefore: true,
        onTap: () => postListDialog(AddOrReplacePostTagDialog(post: post)),
      ),
      CursorContextMenuItem(
        icon: Icons.format_quote,
        label: '复制串号引用',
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
      if (controller.isTimeline && post.forumId != null)
        CursorContextMenuItem(
          icon: Icons.block_outlined,
          label: '屏蔽所属版块',
          isDestructive: true,
          dividerBefore: true,
          onTap: () async {
            final forumId = post.forumId!;
            final result = await postListDialog<bool>(ConfirmCancelDialog(
              contentWidget: ForumName(
                forumId: forumId,
                leading: '确定屏蔽版块 ',
                trailing: ' ？',
                fallbackText: '确定屏蔽版块？',
                maxLines: 1,
              ),
              onConfirm: () => postListBack<bool>(result: true),
              onCancel: () => postListBack<bool>(result: false),
            ));
            if (result ?? false) {
              await BlacklistService.to
                  .blockForum(forumId: forumId, timelineId: controller.id);
              final forumText = htmlToPlainText(
                  Get.context!, ForumListService.to.forumName(forumId) ?? '');
              showToast('屏蔽版块 $forumText');
            }
          },
        ),
      if (!post.isAdmin)
        CursorContextMenuItem(
          icon: Icons.visibility_off_outlined,
          label: '屏蔽串号',
          isDestructive: true,
          dividerBefore: !(controller.isTimeline && post.forumId != null),
          onTap: () async {
            final result = await postListDialog<bool>(ConfirmCancelDialog(
              content: '确定屏蔽串号 ${post.toPostNumber()} ？',
              onConfirm: () => postListBack<bool>(result: true),
              onCancel: () => postListBack<bool>(result: false),
            ));
            if (result ?? false) {
              await BlacklistService.to.blockPost(post.id);
              showToast('屏蔽串号 ${post.toPostNumber()}');
            }
          },
        ),
      if (!post.isAdmin)
        CursorContextMenuItem(
          icon: Icons.person_off_outlined,
          label: '屏蔽饼干',
          isDestructive: true,
          onTap: () async {
            final result = await postListDialog<bool>(ConfirmCancelDialog(
              content: '确定屏蔽饼干 ${post.userHash} ？',
              onConfirm: () => postListBack<bool>(result: true),
              onCancel: () => postListBack<bool>(result: false),
            ));
            if (result ?? false) {
              await BlacklistService.to.blockUser(post.userHash);
              showToast('屏蔽饼干 ${post.userHash}');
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
