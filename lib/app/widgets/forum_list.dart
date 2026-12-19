import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models/forum.dart';
import '../data/services/forum.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/navigation.dart';
import '../utils/text.dart';
import '../utils/toast.dart';
import 'forum.dart';
import 'forum_name.dart';
import 'guide.dart';
import 'listenable.dart';

class _Dialog extends StatelessWidget {
  final ForumData forum;

  // ignore: unused_element
  const _Dialog({required this.forum});

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.titleMedium;
    final client = XdnmbClientService.to;
    final forumName = htmlToPlainText(context, forum.forumDisplayName);

    return SimpleDialog(
      children: [
        if (client.isReady.value)
          SimpleDialogOption(
            onPressed: () async {
              Get.back(result: false);

              AppRoutes.toReorderForums();
            },
            child: Text('版块管理', style: textStyle),
          ),
        if (client.isReady.value)
          SimpleDialogOption(
            onPressed: () async {
              await ForumListService.to.hideForum(forum);

              showToast('隐藏版块 $forumName');
              Get.back(result: false);
            },
            child: ForumName(
              forumId: forum.id,
              isTimeline: forum.isTimeline,
              leading: '隐藏 ',
              textStyle: textStyle,
              maxLines: 1,
            ),
          ),
        if (client.isReady.value)
          SimpleDialogOption(
            onPressed: () async {
              if (await Get.dialog<bool>(EditForumName(forum: forum)) ??
                  false) {
                Get.back(result: false);
              }
            },
            child: ForumName(
              forumId: forum.id,
              isTimeline: forum.isTimeline,
              leading: '修改 ',
              trailing: ' 的名字',
              textStyle: textStyle,
              maxLines: 1,
            ),
          ),
        SimpleDialogOption(
          onPressed: () {
            final controller = ForumTypeController.fromForumData(forum: forum);
            openNewTab(controller);

            showToast('已在新标签页打开 $forumName');
            Get.back(result: true);
          },
          child: ForumName(
            forumId: forum.id,
            isTimeline: forum.isTimeline,
            leading: '在新标签页打开 ',
            textStyle: textStyle,
            maxLines: 1,
          ),
        ),
        SimpleDialogOption(
          onPressed: () {
            final controller = ForumTypeController.fromForumData(forum: forum);
            openNewTabBackground(controller);

            showToast('已在新标签页后台打开 $forumName');
            Get.back(result: false);
          },
          child: ForumName(
            forumId: forum.id,
            isTimeline: forum.isTimeline,
            leading: '在新标签页后台打开 ',
            textStyle: textStyle,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}

class _GroupDialog extends StatelessWidget {
  final ForumGroupData group;

  const _GroupDialog({required this.group});

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.titleMedium;
    final forums = ForumListService.to;
    final client = XdnmbClientService.to;

    return SimpleDialog(
      title: ForumNameText(
        forumName: group.name,
        textStyle: Theme.of(context).textTheme.titleLarge,
        maxLines: 1,
      ),
      children: [
        SimpleDialogOption(
          onPressed: () async {
            await forums.toggleGroupExpanded(group.id);
            Get.back();
          },
          child: Text(group.isExpanded ? '收起此分组' : '展开此分组', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () async {
            await forums.setAllGroupsExpanded(true);
            Get.back();
          },
          child: Text('展开全部分组', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () async {
            await forums.setAllGroupsExpanded(false);
            Get.back();
          },
          child: Text('收起全部分组', style: textStyle),
        ),
        if (client.isReady.value)
          SimpleDialogOption(
            onPressed: () {
              Get.back();
              AppRoutes.toReorderForums();
            },
            child: Text('版块管理', style: textStyle),
          ),
      ],
    );
  }
}

Color forumGroupHeaderColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.red.shade300
        : Colors.red.shade700;

class ForumGroupToggleAllButton extends StatelessWidget {
  final Color? iconColor;

  final VisualDensity? visualDensity;

  const ForumGroupToggleAllButton({
    super.key,
    this.iconColor,
    this.visualDensity,
  });

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;

    return ListenBuilder(
      listenable: forums.displayedForumIndexNotifier,
      builder: (context, _) {
        final anyCollapsed = forums.hasAnyCollapsedGroup;
        return IconButton(
          visualDensity: visualDensity,
          tooltip: anyCollapsed ? '展开全部分组' : '收起全部分组',
          icon: Icon(
            anyCollapsed ? Icons.unfold_more : Icons.unfold_less,
            color: iconColor,
            size: visualDensity == VisualDensity.compact ? 20.0 : null,
          ),
          onPressed: () => forums.setAllGroupsExpanded(anyCollapsed),
        );
      },
    );
  }
}

class ForumList extends StatelessWidget {
  final double? bottomPadding;

  final VoidCallback onTapEnd;

  const ForumList({super.key, this.bottomPadding, required this.onTapEnd})
      : assert(bottomPadding == null || bottomPadding >= 0.0);

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;
    final theme = Theme.of(context);

    return ListenBuilder(
      listenable: Listenable.merge([
        ControllerStacksService.to.notifier,
        forums.displayedForumIndexNotifier
      ]),
      builder: (context, child) {
        final controller = PostListController.get();
        final forumId = controller.forumOrTimelineId;
        final isTimeline = controller.isTimeline;
        final items = forums.sidebarItems;
        final count = items.length;
        final groupColor = forumGroupHeaderColor(context);

        return ListView.builder(
          key: const PageStorageKey<String>('forumList'),
          padding: EdgeInsets.zero,
          itemCount: bottomPadding != null ? count + 1 : count,
          itemBuilder: (context, index) {
            if (bottomPadding != null &&
                bottomPadding! > 0.0 &&
                index == count) {
              return SizedBox(height: bottomPadding);
            }

            final item = items[index];
            switch (item) {
              case ForumSidebarGroupHeader(:final section, :final isGuideTarget):
                final group = section.group;
                final containsActive = controller.isForumType &&
                    section.containsForum(forumId, isTimeline);
                final isCollapsedActive = !group.isExpanded && containsActive;

                void openGroupMenu() {
                  Get.dialog(_GroupDialog(group: group));
                }

                final Widget headerWidget = GestureDetector(
                  key: ValueKey<String>('forumGroup_${group.id}'),
                  onSecondaryTap: openGroupMenu,
                  child: Material(
                    color: isCollapsedActive
                        ? theme.focusColor
                        : theme.dividerColor.withValues(alpha: 0.05),
                    child: InkWell(
                      onTap: () => forums.toggleGroupExpanded(group.id),
                      onLongPress: openGroupMenu,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16.0,
                          vertical: 10.0,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: ForumNameText(
                                forumName: group.name,
                                textStyle: (theme.textTheme.titleSmall ??
                                        const TextStyle(fontSize: 14.0))
                                    .copyWith(
                                  color: groupColor,
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                              ),
                            ),
                            AnimatedRotation(
                              turns: group.isExpanded ? 0.0 : -0.25,
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              child: Icon(
                                Icons.expand_more,
                                size: 20.0,
                                color: groupColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );

                return (isGuideTarget && SettingsService.shouldShowGuide)
                    ? ForumListGuide(headerWidget)
                    : headerWidget;

              case ForumSidebarForumTile(:final forum, :final isGuideTarget):
                Future<void> openForumMenu() async {
                  if (await Get.dialog<bool>(_Dialog(forum: forum)) ?? false) {
                    onTapEnd();
                  }
                }

                final isSelected = controller.isForumType &&
                    forumId == forum.id &&
                    isTimeline == forum.isTimeline;

                final Widget forumWidget = GestureDetector(
                  key: ValueKey<PostList>(PostList.fromForumData(forum)),
                  onSecondaryTap: openForumMenu,
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.only(left: 24.0, right: 16.0),
                    visualDensity: const VisualDensity(vertical: -1.0),
                    onTap: () {
                      if (!controller.isForumType ||
                          forumId != forum.id ||
                          isTimeline != forum.isTimeline) {
                        if (forum.isTimeline) {
                          AppRoutes.toTimeline(timelineId: forum.id);
                        } else {
                          AppRoutes.toForum(forumId: forum.id);
                        }
                      }

                      onTapEnd();
                    },
                    onLongPress: openForumMenu,
                    tileColor: isSelected ? theme.focusColor : null,
                    title: ForumName(
                      forumId: forum.id,
                      isTimeline: forum.isTimeline,
                      isDeprecated: forum.isDeprecated,
                      maxLines: 1,
                      forumNameCache: ForumNameStyle.bodyLarge,
                    ),
                  ),
                );

                return (isGuideTarget && SettingsService.shouldShowGuide)
                    ? ForumListGuide(forumWidget)
                    : forumWidget;
            }
          },
        );
      },
    );
  }
}
