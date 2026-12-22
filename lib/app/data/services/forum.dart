import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/backup.dart';
import '../../utils/toast.dart';
import '../../widgets/listenable.dart';
import '../models/forum.dart';
import '../models/hive.dart';
import 'xdnmb_client.dart';

class _ForumKey {
  final int id;

  final bool isTimeline;

  bool get isForum => !isTimeline;

  const _ForumKey(this.id, this.isTimeline);

  _ForumKey.fromTimeline(Timeline timeline) : this(timeline.id, true);

  _ForumKey.fromForum(Forum forum) : this(forum.id, false);

  _ForumKey.fromForumData(ForumData forum) : this(forum.id, forum.isTimeline);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _ForumKey && id == other.id && isTimeline == other.isTimeline);

  @override
  int get hashCode => Object.hash(id, isTimeline);
}

class _ForumValue {
  final String name;

  final String displayName;

  final int maxPage;

  final bool isDeprecated;

  const _ForumValue(
      this.name, this.displayName, this.maxPage, this.isDeprecated);

  _ForumValue.fromForum(ForumData forum)
      : this(forum.forumName, forum.forumDisplayName, forum.maxPage,
            forum.isDeprecated);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _ForumValue &&
          name == other.name &&
          displayName == other.displayName &&
          maxPage == other.maxPage &&
          isDeprecated == other.isDeprecated);

  @override
  int get hashCode => Object.hash(name, displayName, maxPage, isDeprecated);
}

/// 单个分组及其下属版块列表
class ForumGroupSection {
  final ForumGroupData group;

  final List<ForumData> forums;

  const ForumGroupSection({required this.group, required this.forums});

  bool containsForum(int? forumId, bool isTimeline) =>
      forumId != null &&
      forums.any((f) => f.id == forumId && f.isTimeline == isTimeline);
}

/// 侧边栏分组版块列表渲染项（扁平化供 `ListView.builder` 懒加载并保持滚动位置）
sealed class ForumSidebarItem {
  const ForumSidebarItem();
}

class ForumSidebarGroupHeader extends ForumSidebarItem {
  final ForumGroupSection section;

  final bool isGuideTarget;

  const ForumSidebarGroupHeader({
    required this.section,
    this.isGuideTarget = false,
  });
}

class ForumSidebarForumTile extends ForumSidebarItem {
  final ForumData forum;

  final bool isGuideTarget;

  const ForumSidebarForumTile({
    required this.forum,
    this.isGuideTarget = false,
  });
}

class ForumListService extends GetxService {
  static final ForumListService to = Get.find<ForumListService>();

  late final Box<ForumData> _forumBox;

  late final Box<ForumGroupData> _forumGroupBox;

  final RxBool isReady = false.obs;

  final Notifier updateForumNameNotifier = Notifier();

  late final ValueListenable<Box<ForumData>> forumsListenable;

  /// key 为顺序，value 为 [_forumBox] 里的 index
  final HashMap<int, int> _displayedForumIndexMap = HashMap();

  final List<ForumGroupSection> _displayedGroupSections = <ForumGroupSection>[];

  final List<ForumSidebarItem> _sidebarItems = <ForumSidebarItem>[];

  final Notifier displayedForumIndexNotifier = Notifier();

  final HashMap<_ForumKey, _ForumValue> _forumMap = HashMap();

  /// 应用本次运行期间新增加的废弃版块 ID，防止短时间内多次重复请求 [_getHtmlForum]
  final HashSet<int> _deprecatedForumId = HashSet();

  int get displayedForumsCount => _displayedForumIndexMap.length;

  bool get hasPersistedForumGroups => _forumGroupBox.values
      .any((g) => !g.isTimelineGroup && !g.isOtherGroup);

  Iterable<ForumGroupData> get forumGroups => _forumGroupBox.values;

  List<ForumGroupSection> get displayedGroupSections =>
      List.unmodifiable(_displayedGroupSections);

  List<ForumSidebarItem> get sidebarItems => List.unmodifiable(_sidebarItems);

  bool get hasAnyCollapsedGroup =>
      _displayedGroupSections.any((s) => !s.group.isExpanded);

  Iterable<ForumData> get forums => _forumBox.values;

  Iterable<ForumData> get displayedForums =>
      forums.where((forum) => forum.isDisplayed);

  Iterable<ForumData> get hiddenForums =>
      forums.where((forum) => forum.isHidden);

  /// 将版块按网页版 / API 分组结构归类（纯函数，便于复用与单元测试）
  @visibleForTesting
  static List<ForumGroupSection> buildGroupSections({
    required Iterable<ForumGroupData> persistedGroups,
    required Iterable<ForumData> forums,
    bool onlyForum = false,
    bool includeEmptyGroups = false,
  }) {
    final filteredForums =
        (onlyForum ? forums.where((f) => f.isForum) : forums).toList();
    final groupList = persistedGroups.toList();

    ForumGroupData? timelineGroup;
    ForumGroupData? otherGroup;
    final regularGroups = <ForumGroupData>[];
    for (final g in groupList) {
      if (g.isTimelineGroup) {
        timelineGroup = g;
      } else if (g.isOtherGroup) {
        otherGroup = g;
      } else {
        regularGroups.add(g);
      }
    }

    final orderedGroups = <ForumGroupData>[];
    if (regularGroups.isNotEmpty) {
      bool addedTimeline = false;
      for (final g in groupList) {
        if (g.isOtherGroup) continue;
        if (g.isTimelineGroup) {
          if (!onlyForum) {
            orderedGroups.add(g);
          }
          addedTimeline = true;
        } else {
          orderedGroups.add(g);
        }
      }
      if (!addedTimeline && !onlyForum) {
        orderedGroups.insert(0, timelineGroup ?? ForumGroupData.timeline());
      }
    } else {
      if (!onlyForum) {
        orderedGroups.add(timelineGroup ?? ForumGroupData.timeline());
      }
      final seenGroupIds = <int>{};
      final synthesized = <ForumGroupData>[];
      for (final f in filteredForums) {
        if (!f.isTimeline &&
            f.forumGroupId != null &&
            seenGroupIds.add(f.forumGroupId!)) {
          synthesized.add(ForumGroupData.fallback(f.forumGroupId!));
        }
      }
      synthesized.sort((a, b) {
        final cmp = a.sort.compareTo(b.sort);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
      orderedGroups.addAll(synthesized);
    }

    final knownRegularIds = {
      for (final g in orderedGroups)
        if (!g.isTimelineGroup && !g.isOtherGroup) g.id,
    };
    final buckets = <int, List<ForumData>>{};
    for (final f in filteredForums) {
      final int bucketId;
      if (f.isTimeline) {
        bucketId = ForumGroupData.timelineGroupId;
      } else if (f.forumGroupId != null &&
          knownRegularIds.contains(f.forumGroupId)) {
        bucketId = f.forumGroupId!;
      } else {
        bucketId = ForumGroupData.otherGroupId;
      }
      (buckets[bucketId] ??= <ForumData>[]).add(f);
    }

    final sections = <ForumGroupSection>[];
    for (final group in orderedGroups) {
      if (onlyForum && group.isTimelineGroup) continue;
      final items = buckets[group.id] ?? const <ForumData>[];
      if (items.isNotEmpty || includeEmptyGroups) {
        sections.add(ForumGroupSection(group: group, forums: items));
      }
    }

    final otherItems = buckets[ForumGroupData.otherGroupId];
    if (otherItems != null && otherItems.isNotEmpty) {
      sections.add(ForumGroupSection(
        group: otherGroup ?? ForumGroupData.other(),
        forums: otherItems,
      ));
    }

    return sections;
  }

  /// 构建分组列表（用于发串选版块弹窗、启动默认版块弹窗、版块管理等场景）
  List<ForumGroupSection> groupSectionsFor(
    Iterable<ForumData> sourceForums, {
    bool onlyForum = false,
    bool includeEmptyGroups = false,
  }) =>
      buildGroupSections(
        persistedGroups: _forumGroupBox.values,
        forums: sourceForums,
        onlyForum: onlyForum,
        includeEmptyGroups: includeEmptyGroups,
      );

  @visibleForTesting
  static List<ForumSidebarItem> buildSidebarItems(
      List<ForumGroupSection> sections) {
    final hasExpandedForum =
        sections.any((s) => s.group.isExpanded && s.forums.isNotEmpty);
    bool assignedGuide = false;
    final items = <ForumSidebarItem>[];

    for (final section in sections) {
      final headerGuide = !hasExpandedForum && !assignedGuide;
      if (headerGuide) {
        assignedGuide = true;
      }
      items.add(ForumSidebarGroupHeader(
        section: section,
        isGuideTarget: headerGuide,
      ));

      if (section.group.isExpanded) {
        for (final forum in section.forums) {
          final tileGuide = hasExpandedForum && !assignedGuide;
          if (tileGuide) {
            assignedGuide = true;
          }
          items.add(ForumSidebarForumTile(
            forum: forum,
            isGuideTarget: tileGuide,
          ));
        }
      }
    }

    return items;
  }

  void _updateDisplayedForumIndexNotifier() {
    _displayedForumIndexMap.clear();
    _displayedForumIndexMap.addAll(
        (Map<int, ForumData>.of(forums.toList().asMap())
              ..removeWhere((key, forum) => forum.isHidden))
            .keys
            .toList()
            .asMap());

    _displayedGroupSections
      ..clear()
      ..addAll(buildGroupSections(
        persistedGroups: _forumGroupBox.values,
        forums: displayedForums,
      ));
    _sidebarItems
      ..clear()
      ..addAll(buildSidebarItems(_displayedGroupSections));

    displayedForumIndexNotifier.notify();
  }

  void _updateForumMap() {
    _forumMap.clear();
    _forumMap.addEntries(forums.map((forum) => MapEntry(
        _ForumKey.fromForumData(forum), _ForumValue.fromForum(forum))));
  }

  void _notifyUpdateForumName() => updateForumNameNotifier.notify();

  Future<void> _getHtmlForum(int forumId) async {
    if (_forumMap.isNotEmpty &&
        !_forumMap.containsKey(_ForumKey(forumId, false)) &&
        !_deprecatedForumId.contains(forumId)) {
      _deprecatedForumId.add(forumId);

      try {
        final forum =
            await XdnmbClientService.to.client.getHtmlForumInfo(forumId);
        await addForum(ForumData.fromHtmlForum(forum));
        debugPrint('增加废弃版块：${forum.name}');
      } catch (e) {
        debugPrint('获取 HtmlForum 失败：$e');
      }
    }
  }

  /// 返回 [ForumData]，不会自动请求未知版块的信息
  ForumData? forum(int forumId, {bool isTimeline = false}) {
    try {
      return forums.firstWhere(
          (forum) => forum.id == forumId && forum.isTimeline == isTimeline);
    } catch (e) {
      debugPrint('ForumListService 里没有 ID 为$forumId 的版块/时间线');

      return null;
    }
  }

  Future<void> _syncForumGroups(List<ForumGroup> apiGroups) async {
    final indexed = apiGroups.indexed.toList()
      ..sort((a, b) {
        final cmp = a.$2.sort.compareTo(b.$2.sort);
        return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
      });
    final sortedApiGroups = [for (final entry in indexed) entry.$2];

    if (_forumGroupBox.isEmpty) {
      await _forumGroupBox.addAll([
        ForumGroupData.timeline(),
        for (final g in sortedApiGroups) ForumGroupData.fromForumGroup(g),
      ]);
      return;
    }

    final apiById = {for (final g in sortedApiGroups) g.id: g};
    final updated = <ForumGroupData>[];
    final seenIds = <int>{};
    ForumGroupData? existingOther;

    for (final existing in _forumGroupBox.values) {
      if (existing.isTimelineGroup) {
        updated.add(ForumGroupData.timeline(isExpanded: existing.isExpanded));
        seenIds.add(existing.id);
      } else if (existing.isOtherGroup) {
        existingOther = ForumGroupData.other(isExpanded: existing.isExpanded);
        seenIds.add(existing.id);
      } else {
        final apiGroup = apiById[existing.id];
        if (apiGroup != null) {
          updated.add(ForumGroupData.fromForumGroup(
            apiGroup,
            isExpanded: existing.isExpanded,
          ));
          seenIds.add(existing.id);
        }
      }
    }

    if (!seenIds.contains(ForumGroupData.timelineGroupId)) {
      updated.insert(0, ForumGroupData.timeline());
    }
    for (final apiGroup in sortedApiGroups) {
      if (!seenIds.contains(apiGroup.id)) {
        updated.add(ForumGroupData.fromForumGroup(apiGroup));
      }
    }
    if (existingOther != null) {
      updated.add(existingOther);
    }

    await _forumGroupBox.clear();
    await _forumGroupBox.addAll(updated);
  }

  Future<void> _ensurePersistedGroupsMaterialized() async {
    if (_forumGroupBox.isNotEmpty) return;
    final sections = buildGroupSections(
      persistedGroups: const <ForumGroupData>[],
      forums: forums,
      includeEmptyGroups: true,
    );
    if (sections.isNotEmpty) {
      await _forumGroupBox.addAll([for (final s in sections) s.group.copy()]);
    }
  }

  Future<void> toggleGroupExpanded(int groupId) async {
    await _ensurePersistedGroupsMaterialized();
    ForumGroupData? target;
    for (final g in _forumGroupBox.values) {
      if (g.id == groupId) {
        target = g;
        break;
      }
    }
    if (target != null) {
      await target.setIsExpanded(!target.isExpanded);
    } else if (groupId == ForumGroupData.otherGroupId) {
      await _forumGroupBox.add(ForumGroupData.other(isExpanded: false));
    } else if (groupId == ForumGroupData.timelineGroupId) {
      await _forumGroupBox.add(ForumGroupData.timeline(isExpanded: false));
    } else {
      await _forumGroupBox
          .add(ForumGroupData.fallback(groupId, isExpanded: false));
    }

    _updateDisplayedForumIndexNotifier();
  }

  Future<void> setAllGroupsExpanded(bool expanded) async {
    await _ensurePersistedGroupsMaterialized();
    for (final g in _forumGroupBox.values) {
      if (g.isExpanded != expanded) {
        await g.setIsExpanded(expanded);
      }
    }
    if (_displayedGroupSections.any((s) => s.group.isOtherGroup) &&
        !_forumGroupBox.values.any((g) => g.isOtherGroup)) {
      await _forumGroupBox.add(ForumGroupData.other(isExpanded: expanded));
    }

    _updateDisplayedForumIndexNotifier();
  }

  Future<void> updateForums(
    Map<int, Timeline> timelineMap,
    Map<int, Forum> forumMap, [
    List<ForumGroup>? forumGroupList,
  ]) async {
    if (forumGroupList != null && forumGroupList.isNotEmpty) {
      await _syncForumGroups(forumGroupList);
    }
    if (_forumBox.isEmpty) {
      await _forumBox.addAll(timelineMap.values
          .map((timeline) => ForumData.fromTimeline(timeline))
          .followedBy(
              forumMap.values.map((forum) => ForumData.fromForum(forum))));
    } else {
      for (final entry in forums.toList().asMap().entries) {
        if (entry.value.isTimeline) {
          final timeline = timelineMap[entry.value.id];
          await _forumBox.putAt(
              entry.key,
              timeline != null
                  ? ForumData.fromTimeline(timeline,
                      userDefinedName: entry.value.userDefinedName,
                      isHidden: entry.value.isHidden)
                  : entry.value.deprecate());
        } else {
          final forum = forumMap[entry.value.id];
          await _forumBox.putAt(
              entry.key,
              forum != null
                  ? ForumData.fromForum(forum,
                      userDefinedName: entry.value.userDefinedName,
                      isHidden: entry.value.isHidden)
                  : entry.value.deprecate());
        }
      }

      _updateForumMap();
      final newForums = <ForumData>[];
      for (final timeline in timelineMap.values) {
        if (!_forumMap.containsKey(_ForumKey.fromTimeline(timeline))) {
          newForums.add(ForumData.fromTimeline(timeline));
        }
      }
      for (final forum in forumMap.values) {
        if (!_forumMap.containsKey(_ForumKey.fromForum(forum))) {
          newForums.add(ForumData.fromForum(forum));
        }
      }

      if (newForums.isNotEmpty) {
        final newForumString =
            newForums.map((forum) => forum.forumDisplayName).join(' ');
        showToast('新版块：$newForumString');

        await _forumBox.addAll(newForums);
      }
    }

    _updateDisplayedForumIndexNotifier();
    _updateForumMap();
    _notifyUpdateForumName();
  }

  ForumData? displayedForum(int index) {
    final index_ = _displayedForumIndexMap[index];

    return index_ != null ? _forumBox.getAt(index_) : null;
  }

  Future<void> saveForums(
      {required List<ForumData> displayedForums,
      required List<ForumData> hiddenForums,
      List<ForumGroupData>? orderedGroups}) async {
    if (orderedGroups != null) {
      await _forumGroupBox.clear();
      await _forumGroupBox.addAll(orderedGroups.map((g) => g.copy()));
    }
    await _forumBox.clear();
    await _forumBox.addAll(displayedForums.followedBy(hiddenForums));

    _updateDisplayedForumIndexNotifier();
  }

  Future<void> displayForum(ForumData forum) async {
    await forum.setIsHidden(false);

    _updateDisplayedForumIndexNotifier();
  }

  Future<void> hideForum(ForumData forum) async {
    await forum.setIsHidden(true);

    _updateDisplayedForumIndexNotifier();
  }

  Future<void> setForumName(ForumData forum, String? name) async {
    await forum.setUserDefinedName(name);

    _updateForumMap();
    _notifyUpdateForumName();
  }

  /// 返回版块名字，会自动请求未知版块的信息
  String? forumName(int forumId,
      {bool isTimeline = false, bool isDisplay = true}) {
    final name = isDisplay
        ? _forumMap[_ForumKey(forumId, isTimeline)]?.displayName
        : _forumMap[_ForumKey(forumId, isTimeline)]?.name;
    if (name != null) {
      return name;
    }

    if (isTimeline) {
      return '时间线';
    }
    _getHtmlForum(forumId);

    return null;
  }

  int maxPage(int forumId, {bool isTimeline = false}) =>
      _forumMap[_ForumKey(forumId, isTimeline)]?.maxPage ??
      (isTimeline ? 20 : 100);

  Future<void> addForum(ForumData forum) async {
    await _forumBox.add(forum);

    _updateDisplayedForumIndexNotifier();
    _updateForumMap();
    _notifyUpdateForumName();
  }

  ForumData? findForum(String name) {
    try {
      return forums.firstWhere((forum) => forum.isForum && forum.name == name);
    } catch (e) {
      return null;
    }
  }

  Future<void> updateForum(int index, ForumData forum) =>
      _forumBox.putAt(index, forum);

  @override
  void onInit() async {
    super.onInit();

    _forumBox = await Hive.openBox<ForumData>(HiveBoxName.forums);
    _forumGroupBox =
        await Hive.openBox<ForumGroupData>(HiveBoxName.forumGroups);

    forumsListenable = _forumBox.listenable();

    _updateDisplayedForumIndexNotifier();
    _updateForumMap();

    isReady.value = true;
    debugPrint('读取版块列表成功');
  }

  @override
  void onClose() async {
    updateForumNameNotifier.dispose();
    await _forumBox.close();
    await _forumGroupBox.close();
    isReady.value = false;

    super.onClose();
  }
}

class ForumListBackupData extends BackupData {
  @override
  String get title => '时间线和版块';

  ForumListBackupData();

  @override
  Future<void> backup(String dir) async {
    await ForumListService.to._forumBox.close();
    await ForumListService.to._forumGroupBox.close();

    await copyHiveFileToBackupDir(dir, HiveBoxName.forums);
    if (await hiveFile(HiveBoxName.forumGroups).exists()) {
      await copyHiveFileToBackupDir(dir, HiveBoxName.forumGroups);
    }
    progress = 1.0;
  }
}

class ForumListRestoreData extends RestoreData {
  @override
  String get title => '时间线和版块';

  @override
  String get subTitle => '会覆盖时间线和版块的自定义名字、顺序和是否显示/隐藏';

  ForumListRestoreData();

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.forums).exists();

  @override
  Future<void> restore(String dir) async {
    final forumService = ForumListService.to;

    final file = await copyHiveBackupFile(dir, HiveBoxName.forums);
    final box =
        await Hive.openBox<ForumData>(hiveBackupName(HiveBoxName.forums));
    final backupMap = HashMap.fromEntries(box.values
        .map((forum) => MapEntry(_ForumKey.fromForumData(forum), forum)));
    final Map<_ForumKey, ForumData> map = {
      for (final forum in forumService._forumBox.values)
        _ForumKey.fromForumData(forum): forum,
    };

    // 覆盖版块的自定义名字
    for (final forum in map.values) {
      final backupForum = backupMap[_ForumKey.fromForumData(forum)];
      if (backupForum != null &&
          (backupForum.userDefinedName?.isNotEmpty ?? false) &&
          forum.userDefinedName != backupForum.userDefinedName) {
        forum.userDefinedName = backupForum.userDefinedName;
      }
    }

    // 添加本地没有的版块
    map.addEntries(box.values
        .where((forum) =>
            !forumService._forumMap.containsKey(_ForumKey.fromForumData(forum)))
        .map((forum) => MapEntry(_ForumKey.fromForumData(forum), forum)));

    // 恢复版块排序和显示/隐藏
    await forumService._forumBox.clear();
    for (final backupForum in box.values) {
      final key = _ForumKey.fromForumData(backupForum);
      final forum = map[key];
      if (forum != null) {
        forum.isHidden = backupForum.isHidden;
        await forumService._forumBox.add(forum.copy());
        map.remove(key);
      } else {
        debugPrint('存在未保存的版块数据');
      }
    }
    if (map.isNotEmpty) {
      await forumService._forumBox
          .addAll(map.values.map((forum) => forum.copy()));
    }

    await box.close();
    await file.delete();
    await deleteHiveBackupLockFile(HiveBoxName.forums);

    if (await hiveBackupFileInDir(dir, HiveBoxName.forumGroups).exists()) {
      final groupFile =
          await copyHiveBackupFile(dir, HiveBoxName.forumGroups);
      final groupBox = await Hive.openBox<ForumGroupData>(
          hiveBackupName(HiveBoxName.forumGroups));
      if (groupBox.isNotEmpty) {
        await forumService._forumGroupBox.clear();
        await forumService._forumGroupBox
            .addAll(groupBox.values.map((g) => g.copy()));
      }
      await groupBox.close();
      await groupFile.delete();
      await deleteHiveBackupLockFile(HiveBoxName.forumGroups);
    }

    progress = 1.0;
  }
}
