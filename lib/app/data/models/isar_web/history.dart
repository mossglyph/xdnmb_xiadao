import 'package:xdnmb_api/xdnmb_api.dart';

import '../../../utils/extensions.dart';

class BrowseHistory implements PostBase {
  @override
  final int id;

  @override
  int forumId;

  @override
  int replyCount;

  @override
  String image;

  @override
  String imageExtension;

  @override
  DateTime postTime;

  @override
  String userHash;

  @override
  String name;

  @override
  String title;

  @override
  String content;

  @override
  bool isSage;

  @override
  bool isAdmin;

  @override
  bool isHidden;

  DateTime browseTime;

  int? browsePage;

  int? browsePostId;

  int? onlyPoBrowsePage;

  int? onlyPoBrowsePostId;

  bool hasImage;

  @override
  PostType get postType => PostType.post;

  BrowseHistory({
    required this.id,
    required this.forumId,
    required this.replyCount,
    String image = '',
    required DateTime postTime,
    required this.userHash,
    String name = '',
    String title = '',
    required String content,
    this.isSage = false,
    this.isAdmin = false,
    this.isHidden = false,
    required DateTime browseTime,
    this.browsePage,
    this.browsePostId,
    this.onlyPoBrowsePage,
    this.onlyPoBrowsePostId,
    bool hasImage = false,
  })  : image = '',
        imageExtension = '',
        postTime = postTime.toUtc(),
        name = name != '无名氏' ? name : '',
        title = title != '无标题' ? title : '',
        content = content.isNotEmpty ? content : '分享图片',
        browseTime = browseTime.toUtc(),
        hasImage = image.isNotEmpty || hasImage;

  BrowseHistory.fromPost({
    required Post mainPost,
    DateTime? browseTime,
    required int browsePage,
    required int browsePostId,
    bool isOnlyPo = false,
  }) : this(
          id: mainPost.id,
          forumId: mainPost.forumId,
          replyCount: mainPost.replyCount,
          postTime: mainPost.postTime,
          userHash: mainPost.userHash,
          name: mainPost.name,
          title: mainPost.title,
          content: mainPost.content,
          isSage: mainPost.isSage,
          isAdmin: mainPost.isAdmin,
          isHidden: mainPost.isHidden,
          browseTime: browseTime ?? DateTime.now(),
          browsePage: !isOnlyPo ? browsePage : null,
          browsePostId: !isOnlyPo ? browsePostId : null,
          onlyPoBrowsePage: isOnlyPo ? browsePage : null,
          onlyPoBrowsePostId: isOnlyPo ? browsePostId : null,
          hasImage: mainPost.hasImage,
        );

  void update({
    required Post mainPost,
    DateTime? browseTime,
    required int browsePage,
    required int browsePostId,
    bool isOnlyPo = false,
  }) {
    if (isOnlyPo) {
      onlyPoBrowsePage = browsePage;
      onlyPoBrowsePostId = browsePostId;
    } else {
      this.browsePage = browsePage;
      this.browsePostId = browsePostId;
    }

    forumId = mainPost.forumId;
    replyCount = mainPost.replyCount;
    image = '';
    imageExtension = '';
    postTime = mainPost.postTime.toUtc();
    userHash = mainPost.userHash;
    name = mainPost.name != '无名氏' ? mainPost.name : '';
    title = mainPost.title != '无标题' ? mainPost.title : '';
    content = mainPost.content.isNotEmpty ? mainPost.content : '分享图片';
    isSage = mainPost.isSage;
    isAdmin = mainPost.isAdmin;
    isHidden = mainPost.isHidden;
    this.browseTime = (browseTime ?? DateTime.now()).toUtc();
    hasImage = mainPost.hasImage;
  }

  int? toIndex({bool isOnlyPo = false}) {
    if (isOnlyPo && onlyPoBrowsePage != null && onlyPoBrowsePostId != null) {
      return onlyPoBrowsePostId!.postIdToPostIndex(onlyPoBrowsePage!);
    }

    if (!isOnlyPo && browsePage != null && browsePostId != null) {
      return browsePostId!.postIdToPostIndex(browsePage!);
    }

    return null;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'forumId': forumId,
        'replyCount': replyCount,
        'postTime': postTime.millisecondsSinceEpoch,
        'userHash': userHash,
        'name': name,
        'title': title,
        'content': content,
        'isSage': isSage,
        'isAdmin': isAdmin,
        'isHidden': isHidden,
        'browseTime': browseTime.millisecondsSinceEpoch,
        'browsePage': browsePage,
        'browsePostId': browsePostId,
        'onlyPoBrowsePage': onlyPoBrowsePage,
        'onlyPoBrowsePostId': onlyPoBrowsePostId,
        'hasImage': hasImage,
      };

  factory BrowseHistory.fromMap(Map<dynamic, dynamic> map) => BrowseHistory(
        id: map['id'] as int,
        forumId: map['forumId'] as int,
        replyCount: map['replyCount'] as int,
        postTime: DateTime.fromMillisecondsSinceEpoch(
          map['postTime'] as int,
          isUtc: true,
        ),
        userHash: map['userHash'] as String,
        name: (map['name'] as String?) ?? '',
        title: (map['title'] as String?) ?? '',
        content: (map['content'] as String?) ?? '',
        isSage: (map['isSage'] as bool?) ?? false,
        isAdmin: (map['isAdmin'] as bool?) ?? false,
        isHidden: (map['isHidden'] as bool?) ?? false,
        browseTime: DateTime.fromMillisecondsSinceEpoch(
          map['browseTime'] as int,
          isUtc: true,
        ),
        browsePage: map['browsePage'] as int?,
        browsePostId: map['browsePostId'] as int?,
        onlyPoBrowsePage: map['onlyPoBrowsePage'] as int?,
        onlyPoBrowsePostId: map['onlyPoBrowsePostId'] as int?,
        hasImage: (map['hasImage'] as bool?) ?? false,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BrowseHistory &&
          id == other.id &&
          forumId == other.forumId &&
          replyCount == other.replyCount &&
          postTime == other.postTime &&
          userHash == other.userHash &&
          name == other.name &&
          title == other.title &&
          content == other.content &&
          isSage == other.isSage &&
          isAdmin == other.isAdmin &&
          isHidden == other.isHidden &&
          browseTime == other.browseTime &&
          browsePage == other.browsePage &&
          browsePostId == other.browsePostId &&
          onlyPoBrowsePage == other.onlyPoBrowsePage &&
          onlyPoBrowsePostId == other.onlyPoBrowsePostId &&
          hasImage == other.hasImage);

  @override
  int get hashCode => Object.hash(
      id,
      forumId,
      replyCount,
      postTime,
      userHash,
      name,
      title,
      content,
      isSage,
      isAdmin,
      isHidden,
      browseTime,
      browsePage,
      browsePostId,
      onlyPoBrowsePage,
      onlyPoBrowsePostId,
      hasImage);
}
