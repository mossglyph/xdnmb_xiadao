import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models/forum.dart';
import '../data/services/forum.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/navigation.dart';
import '../utils/text.dart';
import '../utils/toast.dart';
import 'anchored_popover.dart';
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

    final stacks = ControllerStacksService.to;

    return ListenBuilder(
      listenable: Listenable.merge([
        stacks.notifier,
        forums.displayedForumIndexNotifier
      ]),
      builder: (context, child) {
        return Obx(() {
          final isSplitView = stacks.isSplitViewActive.value;
          final topController = PostListController.get();
          final splitPart =
              isSplitView ? stacks.partitionForSplitView() : null;
          final masterController = splitPart?.master?.controller;
          final activeController = masterController ?? topController;

          final int? highlightedForumId;
          final bool highlightedIsTimeline;
          if (activeController.isForumType) {
            highlightedForumId = activeController.id;
            highlightedIsTimeline = activeController.isTimeline;
          } else if (activeController.isThreadType) {
            // 瀑布流或纯串标签页中浏览串时，高亮该串所属版块（若已获取首楼 forumId）
            highlightedForumId = activeController.forumOrTimelineId;
            highlightedIsTimeline = false;
          } else {
            highlightedForumId = null;
            highlightedIsTimeline = false;
          }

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
                case ForumSidebarGroupHeader(
                    :final section,
                    :final isGuideTarget
                  ):
                  final group = section.group;
                  final containsActive = highlightedForumId != null &&
                      section.containsForum(
                        highlightedForumId,
                        highlightedIsTimeline,
                      );
                  final isCollapsedActive = !group.isExpanded && containsActive;

                  void openGroupMenu() {
                    Get.dialog(_GroupDialog(group: group));
                  }

                  void openGroupContextMenu(Offset pos) {
                    final client = XdnmbClientService.to;
                    showCursorContextMenu(
                      context: context,
                      globalPosition: pos,
                      header: htmlToPlainText(context, group.name),
                      items: [
                        CursorContextMenuItem(
                          icon: group.isExpanded
                              ? Icons.unfold_less
                              : Icons.unfold_more,
                          label: group.isExpanded ? '收起此分组' : '展开此分组',
                          onTap: () => forums.toggleGroupExpanded(group.id),
                        ),
                        CursorContextMenuItem(
                          icon: Icons.expand,
                          label: '展开全部分组',
                          onTap: () => forums.setAllGroupsExpanded(true),
                        ),
                        CursorContextMenuItem(
                          icon: Icons.compress,
                          label: '收起全部分组',
                          onTap: () => forums.setAllGroupsExpanded(false),
                        ),
                        if (client.isReady.value)
                          CursorContextMenuItem(
                            icon: Icons.swap_vert,
                            label: '版块管理',
                            dividerBefore: true,
                            onTap: AppRoutes.toReorderForums,
                          ),
                      ],
                    );
                  }

                  final Widget headerWidget = GestureDetector(
                    key: ValueKey<String>('forumGroup_${group.id}'),
                    onSecondaryTapUp: (details) =>
                        openGroupContextMenu(details.globalPosition),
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
                    if (await Get.dialog<bool>(_Dialog(forum: forum)) ??
                        false) {
                      onTapEnd();
                    }
                  }

                  void openForumContextMenu(Offset pos) {
                    final client = XdnmbClientService.to;
                    final forumName =
                        htmlToPlainText(context, forum.forumDisplayName);
                    showCursorContextMenu(
                      context: context,
                      globalPosition: pos,
                      header: forumName,
                      items: [
                        CursorContextMenuItem(
                          icon: Icons.tab_outlined,
                          label: '在新标签页打开',
                          onTap: () {
                            openNewTab(ForumTypeController.fromForumData(
                                forum: forum));
                            showToast('已在新标签页打开 $forumName');
                            onTapEnd();
                          },
                        ),
                        CursorContextMenuItem(
                          icon: Icons.open_in_new,
                          label: '在新标签页后台打开',
                          onTap: () {
                            openNewTabBackground(
                                ForumTypeController.fromForumData(
                                    forum: forum));
                            showToast('已在新标签页后台打开 $forumName');
                          },
                        ),
                        if (client.isReady.value)
                          CursorContextMenuItem(
                            icon: Icons.edit_outlined,
                            label: '修改版块名称',
                            dividerBefore: true,
                            onTap: () => Get.dialog<bool>(
                              EditForumName(forum: forum),
                            ),
                          ),
                        if (client.isReady.value)
                          CursorContextMenuItem(
                            icon: Icons.visibility_off_outlined,
                            label: '隐藏此版块',
                            onTap: () async {
                              await ForumListService.to.hideForum(forum);
                              showToast('隐藏版块 $forumName');
                            },
                          ),
                        if (client.isReady.value)
                          CursorContextMenuItem(
                            icon: Icons.swap_vert,
                            label: '版块管理',
                            dividerBefore: true,
                            onTap: AppRoutes.toReorderForums,
                          ),
                      ],
                    );
                  }

                  final isSelected = highlightedForumId != null &&
                      highlightedForumId == forum.id &&
                      highlightedIsTimeline == forum.isTimeline;

                  final Widget forumWidget = Listener(
                    onPointerDown: (event) {
                      if (event.kind == PointerDeviceKind.mouse &&
                          (event.buttons & kMiddleMouseButton) != 0) {
                        final forumName =
                            htmlToPlainText(context, forum.forumDisplayName);
                        openNewTabBackground(
                          ForumTypeController.fromForumData(forum: forum),
                        );
                        showToast('已在新标签页后台打开 $forumName');
                      }
                    },
                    child: GestureDetector(
                      key: ValueKey<PostList>(PostList.fromForumData(forum)),
                      onSecondaryTapUp: (details) =>
                          openForumContextMenu(details.globalPosition),
                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.only(left: 24.0, right: 16.0),
                        visualDensity: const VisualDensity(vertical: -1.0),
                        onTap: () {
                          if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
                            final forumName = htmlToPlainText(
                                context, forum.forumDisplayName);
                            openNewTabBackground(
                              ForumTypeController.fromForumData(forum: forum),
                            );
                            showToast('已在新标签页后台打开 $forumName');
                            return;
                          }

                          if (isSplitView) {
                            final isSameAsMaster = masterController != null &&
                                masterController.isForumType &&
                                masterController.id == forum.id &&
                                masterController.isTimeline == forum.isTimeline;
                            if (isSameAsMaster) {
                              if (splitPart!.details.isNotEmpty) {
                                stacks.closeDetailThreads();
                              } else {
                                masterController.refreshPage(
                                  masterController.page,
                                );
                              }
                            } else {
                              if (forum.isTimeline) {
                                AppRoutes.toTimeline(timelineId: forum.id);
                              } else {
                                AppRoutes.toForum(forumId: forum.id);
                              }
                            }
                          } else if (!topController.isForumType ||
                              topController.id != forum.id ||
                              topController.isTimeline != forum.isTimeline) {
                            final controllers = stacks.getControllers();
                            if (topController.isThreadType &&
                                controllers.length >= 2) {
                              final prev =
                                  controllers[controllers.length - 2].controller;
                              if (prev.isForumType &&
                                  prev.id == forum.id &&
                                  prev.isTimeline == forum.isTimeline) {
                                stacks.goBack();
                                onTapEnd();
                                return;
                              }
                            }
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
                    ),
                  );

                  return (isGuideTarget && SettingsService.shouldShowGuide)
                      ? ForumListGuide(forumWidget)
                      : forumWidget;
              }
            },
          );
        });
      },
    );
  }
}
