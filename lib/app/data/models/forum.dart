import 'package:hive_ce/hive.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

part 'forum.g.dart';

/// 版块数据
@HiveType(typeId: 1)
class ForumData extends HiveObject implements ForumBase {
  @HiveField(0)
  @override
  final int id;

  @HiveField(1)
  @override
  final String name;

  @HiveField(2, defaultValue: '')
  @override
  final String displayName;

  @HiveField(3, defaultValue: '')
  @override
  final String message;

  @HiveField(4, defaultValue: 100)
  @override
  final int maxPage;

  @HiveField(5, defaultValue: false)
  final bool isTimeline;

  @HiveField(6, defaultValue: null)
  final int? forumGroupId;

  @HiveField(7, defaultValue: false)
  final bool isDeprecated;

  @HiveField(8, defaultValue: null)
  String? userDefinedName;

  @HiveField(9, defaultValue: false)
  bool isHidden;

  bool get isForum => !isTimeline;

  bool get isDisplayed => !isHidden;

  bool get isNonDeprecated => !isDeprecated;

  int get effectiveGroupId => isTimeline
      ? ForumGroupData.timelineGroupId
      : (forumGroupId ?? ForumGroupData.otherGroupId);

  String get forumName =>
      (userDefinedName?.isNotEmpty ?? false) ? userDefinedName! : name;

  String get forumDisplayName =>
      (userDefinedName?.isNotEmpty ?? false) ? userDefinedName! : showName;

  ForumData(
      {required this.id,
      required this.name,
      this.displayName = '',
      this.message = '',
      required this.maxPage,
      this.isTimeline = false,
      this.forumGroupId,
      this.isDeprecated = false,
      this.userDefinedName,
      this.isHidden = false});

  ForumData.fromTimeline(Timeline timeline,
      {this.userDefinedName, this.isHidden = false})
      : id = timeline.id,
        name = timeline.name,
        displayName = timeline.displayName,
        message = timeline.message,
        maxPage = timeline.maxPage,
        isTimeline = true,
        forumGroupId = null,
        isDeprecated = false;

  ForumData.fromForum(Forum forum,
      {this.userDefinedName, this.isHidden = false})
      : id = forum.id,
        name = forum.name,
        displayName = forum.displayName,
        message = forum.message,
        maxPage = forum.maxPage,
        isTimeline = false,
        forumGroupId = forum.forumGroupId,
        isDeprecated = false;

  ForumData.fromHtmlForum(HtmlForum forum)
      : this(
            id: forum.id,
            name: forum.name,
            message: forum.message,
            maxPage: forum.maxPage,
            isDeprecated: true,
            isHidden: true);

  ForumData.unknownTimeline(int timelineId)
      : this(
            id: timelineId,
            name: '时间线',
            maxPage: 20,
            isTimeline: true,
            isDeprecated: true,
            isHidden: true);

  ForumData deprecate() => ForumData(
      id: id,
      name: name,
      displayName: displayName,
      message: message,
      maxPage: maxPage,
      isTimeline: isTimeline,
      forumGroupId: forumGroupId,
      isDeprecated: true,
      userDefinedName: userDefinedName,
      isHidden: isHidden);

  Future<void> setUserDefinedName(String? name) async {
    userDefinedName = name;
    await save();
  }

  Future<void> setIsHidden(bool isHidden) async {
    this.isHidden = isHidden;
    await save();
  }

  ForumData copy() => ForumData(
      id: id,
      name: name,
      displayName: displayName,
      message: message,
      maxPage: maxPage,
      isTimeline: isTimeline,
      forumGroupId: forumGroupId,
      isDeprecated: isDeprecated,
      userDefinedName: userDefinedName,
      isHidden: isHidden);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ForumData &&
          id == other.id &&
          name == other.name &&
          displayName == other.displayName &&
          message == other.message &&
          maxPage == other.maxPage &&
          isTimeline == other.isTimeline &&
          forumGroupId == other.forumGroupId &&
          isDeprecated == other.isDeprecated &&
          userDefinedName == other.userDefinedName &&
          isHidden == other.isHidden);

  @override
  int get hashCode => Object.hash(id, name, displayName, message, maxPage,
      isTimeline, forumGroupId, isDeprecated, userDefinedName, isHidden);
}

@HiveType(typeId: 5)
class BlockForumData extends HiveObject {
  @HiveField(0)
  final int forumId;

  @HiveField(1)
  final int timelineId;

  BlockForumData({required this.forumId, required this.timelineId});

  BlockForumData copy() =>
      BlockForumData(forumId: forumId, timelineId: timelineId);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BlockForumData &&
          forumId == other.forumId &&
          timelineId == other.timelineId);

  @override
  int get hashCode => Object.hash(forumId, timelineId);
}

/// 版块分组数据（对应网页版左侧折叠导航与 `Api/getForumList` 分组）
@HiveType(typeId: 12)
class ForumGroupData extends HiveObject {
  /// 时间线虚拟分组 ID（对应网页版顶部「时间线」分组）
  static const int timelineGroupId = -1;

  /// 未归类 / 废弃手动添加版块兜底分组 ID
  static const int otherGroupId = -2;

  /// 内置分组元数据兜底（用于旧版本升级首帧或离线尚未同步分组列表时）
  static const Map<int, (String name, int sort)> builtinGroupMeta = {
    timelineGroupId: ('时间线', -1),
    4: ('综合', 1),
    1: ('亚文化', 2),
    5: ('创作', 3),
    3: ('游戏', 4),
    8: ('生活', 5),
    6: ('管理', 6),
    otherGroupId: ('其他', 999999),
  };

  @HiveField(0)
  final int id;

  @HiveField(1, defaultValue: 1)
  final int sort;

  @HiveField(2)
  final String name;

  @HiveField(3, defaultValue: 'n')
  final String status;

  @HiveField(4, defaultValue: true)
  bool isExpanded;

  bool get isTimelineGroup => id == timelineGroupId;

  bool get isOtherGroup => id == otherGroupId;

  ForumGroupData({
    required this.id,
    this.sort = 1,
    required this.name,
    this.status = 'n',
    this.isExpanded = true,
  });

  ForumGroupData.timeline({this.isExpanded = true})
      : id = timelineGroupId,
        sort = -1,
        name = '时间线',
        status = 'n';

  ForumGroupData.other({this.isExpanded = true})
      : id = otherGroupId,
        sort = 999999,
        name = '其他',
        status = 'n';

  ForumGroupData.fromForumGroup(ForumGroup group, {this.isExpanded = true})
      : id = group.id,
        sort = group.sort,
        name = group.name,
        status = group.status;

  factory ForumGroupData.fallback(int groupId, {bool isExpanded = true}) {
    final meta = builtinGroupMeta[groupId];
    return ForumGroupData(
      id: groupId,
      sort: meta?.$2 ?? (1000 + groupId),
      name: meta?.$1 ?? '分组 $groupId',
      isExpanded: isExpanded,
    );
  }

  Future<void> setIsExpanded(bool expanded) async {
    isExpanded = expanded;
    if (isInBox) {
      await save();
    }
  }

  ForumGroupData copy({bool? isExpanded, int? sort}) => ForumGroupData(
        id: id,
        sort: sort ?? this.sort,
        name: name,
        status: status,
        isExpanded: isExpanded ?? this.isExpanded,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ForumGroupData &&
          id == other.id &&
          sort == other.sort &&
          name == other.name &&
          status == other.status &&
          isExpanded == other.isExpanded);

  @override
  int get hashCode => Object.hash(id, sort, name, status, isExpanded);
}
