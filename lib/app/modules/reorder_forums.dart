import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loader_overlay/loader_overlay.dart';

import '../data/models/forum.dart';
import '../data/services/forum.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/post_list.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/responsive.dart';
import '../utils/text.dart';
import '../utils/toast.dart';
import '../widgets/dialog.dart';
import '../widgets/forum_list.dart';
import '../widgets/forum_name.dart';
import '../widgets/tag.dart';

class _AddForum extends StatelessWidget {
  final GlobalKey<_ForumsState> forumListKey;

  final GlobalKey<FormFieldState<String>> _formKey =
      GlobalKey<FormFieldState<String>>();

  _AddForum({required this.forumListKey});

  @override
  Widget build(BuildContext context) {
    final client = XdnmbClientService.to.client;
    final forums = ForumListService.to;
    String? id;

    return LoaderOverlay(
      child: InputDialog(
        // autocorrect: false
        content: TextFormField(
          key: _formKey,
          decoration: const InputDecoration(labelText: '版块ID'),
          autofocus: true,
          keyboardType: TextInputType.number,
          onSaved: (newValue) => id = newValue,
          validator: (value) => value.tryParseInt() == null
              ? '请输入版块ID数字'
              : (forums.forum(int.parse(value!)) != null ? '已有该版块ID' : null),
        ),
        // autocorrect: true
        actions: [
          ElevatedButton(
            onPressed: () async {
              if (_formKey.currentState!.validate()) {
                _formKey.currentState!.save();

                final overlay = context.loaderOverlay;
                try {
                  overlay.show();

                  final forumId = int.parse(id!);
                  final forum = ForumData.fromHtmlForum(
                      await client.getHtmlForumInfo(forumId));
                  await forums.addForum(forum);
                  final state = forumListKey.currentState!;
                  state._refresh(() => state._hiddenForums.add(forum));

                  showToast(
                      '添加版块 ${htmlToPlainText(Get.context!, forum.name)} 成功');
                  Get.back();
                } catch (e) {
                  showToast('添加版块（id：$id）失败：${exceptionMessage(e)}');
                } finally {
                  if (overlay.visible) {
                    overlay.hide();
                  }
                }
              }
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }
}

class _EditableGroupSection {
  final ForumGroupData group;

  final List<ForumData> forums;

  bool isExpanded = true;

  _EditableGroupSection({
    required this.group,
    required this.forums,
  });
}

class _Forums extends StatefulWidget {
  const _Forums({super.key});

  @override
  State<_Forums> createState() => _ForumsState();
}

class _ForumsState extends State<_Forums> {
  late final List<_EditableGroupSection> _sections;

  late final List<ForumData> _hiddenForums;

  void _refresh(VoidCallback fn) {
    if (mounted) {
      setState(() => fn());
    }
  }

  String _resolveGroupName(ForumData forum) {
    if (forum.isTimeline) {
      return '时间线';
    }
    final gid = forum.forumGroupId;
    if (gid != null) {
      for (final s in _sections) {
        if (s.group.id == gid) {
          return s.group.name;
        }
      }
      final meta = ForumGroupData.builtinGroupMeta[gid];
      if (meta != null) {
        return meta.$1;
      }
    }
    return '其他';
  }

  void _insertIntoSection(ForumData forum) {
    final int targetId;
    if (forum.isTimeline) {
      targetId = ForumGroupData.timelineGroupId;
    } else if (forum.forumGroupId != null &&
        _sections.any((s) => s.group.id == forum.forumGroupId)) {
      targetId = forum.forumGroupId!;
    } else {
      targetId = ForumGroupData.otherGroupId;
    }

    for (final section in _sections) {
      if (section.group.id == targetId) {
        section.forums.add(forum);
        return;
      }
    }

    final group = targetId == ForumGroupData.timelineGroupId
        ? ForumGroupData.timeline()
        : (targetId == ForumGroupData.otherGroupId
            ? ForumGroupData.other()
            : ForumGroupData.fallback(targetId));
    _sections.add(_EditableGroupSection(group: group, forums: [forum]));
  }

  void _resetGroupOrder() {
    if (!mounted) return;
    setState(() {
      _sections.sort((a, b) {
        if (a.group.isTimelineGroup != b.group.isTimelineGroup) {
          return a.group.isTimelineGroup ? -1 : 1;
        }
        if (a.group.isOtherGroup != b.group.isOtherGroup) {
          return a.group.isOtherGroup ? 1 : -1;
        }
        final cmp = a.group.sort.compareTo(b.group.sort);
        return cmp != 0 ? cmp : a.group.id.compareTo(b.group.id);
      });
    });
    showToast('已恢复网页默认分组顺序');
  }

  List<ForumData> _collectDisplayedForums() => [
        for (final s in _sections) ...s.forums,
      ];

  List<ForumGroupData> _collectOrderedGroups() => [
        for (final s in _sections)
          if (!s.group.isOtherGroup || s.forums.isNotEmpty) s.group.copy(),
      ];

  @override
  void initState() {
    super.initState();

    final forums = ForumListService.to;
    _sections = [
      for (final s in forums.groupSectionsFor(
        forums.displayedForums,
        includeEmptyGroups: true,
      ))
        if (!s.group.isOtherGroup || s.forums.isNotEmpty)
          _EditableGroupSection(
            group: s.group.copy(),
            forums: s.forums.toList(),
          ),
    ];
    _hiddenForums = forums.hiddenForums.toList();
  }

  @override
  void dispose() {
    ForumListService.to.saveForums(
      displayedForums: _collectDisplayedForums(),
      hiddenForums: _hiddenForums,
      orderedGroups: _collectOrderedGroups(),
    );

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;
    final theme = Theme.of(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final groupColor = forumGroupHeaderColor(context);

    return ListView(
      children: [
        ListTile(
          title: Text('显示版块', style: theme.textTheme.titleLarge),
          subtitle: const Text('按分组管理顺序与显隐，长按或拖拽右侧手柄调整组内顺序'),
        ),
        for (int sectionIndex = 0;
            sectionIndex < _sections.length;
            sectionIndex++) ...[
          Builder(builder: (context) {
            final section = _sections[sectionIndex];
            if (section.group.isOtherGroup && section.forums.isEmpty) {
              return const SizedBox.shrink();
            }

            return Column(
              key: ValueKey<int>(section.group.id),
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: theme.dividerColor.withValues(alpha: 0.06),
                  child: InkWell(
                    onTap: () => setState(
                        () => section.isExpanded = !section.isExpanded),
                    child: Padding(
                      padding: const EdgeInsets.only(
                          left: 16.0, right: 8.0, top: 4.0, bottom: 4.0),
                      child: Row(
                        children: [
                          AnimatedRotation(
                            turns: section.isExpanded ? 0.0 : -0.25,
                            duration: const Duration(milliseconds: 160),
                            child: Icon(
                              Icons.expand_more,
                              size: 20.0,
                              color: groupColor,
                            ),
                          ),
                          const SizedBox(width: 6.0),
                          Expanded(
                            child: ForumNameText(
                              forumName: section.group.name,
                              trailing: ' (${section.forums.length})',
                              textStyle: (theme.textTheme.titleMedium ??
                                      const TextStyle(fontSize: 16.0))
                                  .copyWith(
                                color: groupColor,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '上移分组',
                            onPressed: sectionIndex > 0
                                ? () {
                                    setState(() {
                                      final moved =
                                          _sections.removeAt(sectionIndex);
                                      _sections.insert(sectionIndex - 1, moved);
                                    });
                                  }
                                : null,
                            icon: const Icon(Icons.arrow_upward, size: 18.0),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '下移分组',
                            onPressed: sectionIndex < _sections.length - 1
                                ? () {
                                    setState(() {
                                      final moved =
                                          _sections.removeAt(sectionIndex);
                                      _sections.insert(sectionIndex + 1, moved);
                                    });
                                  }
                                : null,
                            icon: const Icon(Icons.arrow_downward, size: 18.0),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (section.isExpanded && section.forums.isNotEmpty)
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: section.forums.length,
                    itemBuilder: (context, index) {
                      final forum = section.forums[index];

                      return ListTile(
                        key: ValueKey<PostList>(PostList.fromForumData(forum)),
                        contentPadding:
                            const EdgeInsets.only(left: 20.0, right: 16.0),
                        leading: IconButton(
                          onPressed: () {
                              if (mounted) {
                                setState(() {
                                  final removed =
                                      section.forums.removeAt(index);
                                  if (section.group.isOtherGroup &&
                                      section.forums.isEmpty) {
                                    _sections.removeAt(sectionIndex);
                                  }
                                  _hiddenForums.add(removed);
                                  forums.hideForum(removed);
                                });
                                showToast(
                                    '隐藏版块 ${htmlToPlainText(context, forum.forumDisplayName)}');
                              }
                          },
                          icon: const Icon(Icons.visibility),
                        ),
                        title: ForumName(
                          forumId: forum.id,
                          isTimeline: forum.isTimeline,
                          isDeprecated: forum.isDeprecated,
                          textStyle: theme.textTheme.titleMedium,
                          maxLines: 1,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              onPressed: () =>
                                  Get.dialog(EditForumName(forum: forum)),
                              icon: const Icon(Icons.edit),
                            ),
                            const SizedBox(width: 10.0),
                            ReorderableDragStartListener(
                              index: index,
                              child: const Icon(Icons.drag_handle),
                            ),
                          ],
                        ),
                      );
                    },
                    onReorder: (oldIndex, newIndex) {
                      if (mounted) {
                        setState(() {
                          if (oldIndex < newIndex) {
                            newIndex -= 1;
                          }
                          final forum = section.forums.removeAt(oldIndex);
                          section.forums.insert(newIndex, forum);
                        });
                      }
                    },
                  ),
              ],
            );
          }),
        ],
        const Divider(height: 16.0, thickness: 1.0),
        ListTile(
          title: Text('隐藏版块', style: theme.textTheme.titleLarge),
        ),
        for (int index = 0; index < _hiddenForums.length; index++)
          Builder(builder: (context) {
            final forum = _hiddenForums[index];

            return ListTile(
              key: ValueKey<PostList>(PostList.fromForumData(forum)),
              leading: IconButton(
                onPressed: () {
                  if (mounted) {
                    setState(() {
                      final unhidden = _hiddenForums.removeAt(index);
                      _insertIntoSection(unhidden);
                      forums.displayForum(unhidden);
                    });
                    showToast(
                        '取消隐藏版块 ${htmlToPlainText(context, forum.forumDisplayName)}');
                  }
                },
                icon: const Icon(Icons.visibility_off),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: ForumName(
                      forumId: forum.id,
                      isTimeline: forum.isTimeline,
                      isDeprecated: forum.isDeprecated,
                      textStyle: theme.textTheme.titleMedium,
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(width: 6.0),
                  Tag(
                    text: _resolveGroupName(forum),
                    textStyle: theme.textTheme.bodySmall,
                  ),
                ],
              ),
              trailing: IconButton(
                onPressed: () => Get.dialog(EditForumName(forum: forum)),
                icon: const Icon(Icons.edit),
              ),
            );
          }),
        if (bottomPadding > 0.0) SizedBox(height: bottomPadding),
      ],
    );
  }
}

class ReorderForumsView extends StatelessWidget {
  static final GlobalKey<_ForumsState> _forumListKey =
      GlobalKey<_ForumsState>();

  const ReorderForumsView({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('版块管理'),
          actions: [
            IconButton(
              tooltip: '恢复网页默认分组顺序',
              onPressed: () => _forumListKey.currentState?._resetGroupOrder(),
              icon: const Icon(Icons.restore),
            ),
            IconButton(
              tooltip: '按ID添加隐藏版块',
              onPressed: () =>
                  Get.dialog(_AddForum(forumListKey: _forumListKey)),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        body: ResponsivePageBody(child: _Forums(key: _forumListKey)),
      );
}
