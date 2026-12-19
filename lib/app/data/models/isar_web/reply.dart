import 'package:xdnmb_api/xdnmb_api.dart';

import '../../../utils/extensions.dart';

class ReplyData {
  static const int taggedPostIdPrefix = 2;

  static int getTaggedPostId(int id) => taggedPostIdPrefix * twoPow32 + id;

  int id = 0;

  int mainPostId;

  int? postId;

  int forumId;

  String? image;

  String? imageExtension;

  DateTime postTime;

  String userHash;

  String? name;

  String? title;

  String content;

  bool isAdmin;

  int? page;

  bool hasImage;

  bool get hasPostId => postId != null;

  bool get isComplete => hasPostId && page != null;

  int get taggedPostId => getTaggedPostId(id);

  ReplyData({
    this.id = 0,
    required this.mainPostId,
    this.postId,
    required this.forumId,
    String? image,
    required DateTime postTime,
    required this.userHash,
    String? name,
    String? title,
    required String content,
    this.isAdmin = false,
    this.page,
    bool hasImage = false,
  })  : image = null,
        imageExtension = null,
        postTime = postTime.toUtc(),
        name = ((name?.isNotEmpty ?? false) && name != '无名氏') ? name : null,
        title = ((title?.isNotEmpty ?? false) && title != '无标题') ? title : null,
        content = content.isNotEmpty ? content : '分享图片',
        hasImage = (image?.isNotEmpty ?? false) || hasImage;

  ReplyData.fromPost({required Post post, required int mainPostId, int? page})
      : this(
          mainPostId: mainPostId,
          postId: post.id,
          forumId: post.forumId,
          postTime: post.postTime,
          userHash: post.userHash,
          name: post.name,
          title: post.title,
          content: post.content,
          isAdmin: post.isAdmin,
          page: page,
          hasImage: post.hasImage,
        );

  Post toPost() => Post(
        id: postId ?? taggedPostId,
        forumId: forumId,
        replyCount: 0,
        image: image ?? '',
        imageExtension: imageExtension ?? '',
        postTime: postTime,
        userHash: userHash,
        name: name ?? '',
        title: title ?? '',
        content: content,
        isAdmin: isAdmin,
      );

  void update({required PostBase post, int? mainPostId, int? page}) {
    if (mainPostId != null) {
      this.mainPostId = mainPostId;
    }
    if (post.forumId != null) {
      forumId = post.forumId!;
    }
    if (page != null) {
      this.page = page;
    }

    postId = post.id;
    image = null;
    imageExtension = null;
    postTime = post.postTime.toUtc();
    userHash = post.userHash;
    name = (post.name.isNotEmpty && post.name != '无名氏') ? post.name : null;
    title = (post.title.isNotEmpty && post.title != '无标题') ? post.title : null;
    content = post.content.isNotEmpty ? post.content : '分享图片';
    isAdmin = post.isAdmin;
    hasImage = post.hasImage;
  }

  ReplyData copy() => ReplyData(
        id: id,
        mainPostId: mainPostId,
        postId: postId,
        forumId: forumId,
        postTime: postTime,
        userHash: userHash,
        name: name,
        title: title,
        content: content,
        isAdmin: isAdmin,
        page: page,
        hasImage: hasImage,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'mainPostId': mainPostId,
        'postId': postId,
        'forumId': forumId,
        'postTime': postTime.millisecondsSinceEpoch,
        'userHash': userHash,
        'name': name,
        'title': title,
        'content': content,
        'isAdmin': isAdmin,
        'page': page,
        'hasImage': hasImage,
      };

  factory ReplyData.fromMap(Map<dynamic, dynamic> map) => ReplyData(
        id: map['id'] as int,
        mainPostId: map['mainPostId'] as int,
        postId: map['postId'] as int?,
        forumId: map['forumId'] as int,
        postTime: DateTime.fromMillisecondsSinceEpoch(
          map['postTime'] as int,
          isUtc: true,
        ),
        userHash: map['userHash'] as String,
        name: map['name'] as String?,
        title: map['title'] as String?,
        content: (map['content'] as String?) ?? '',
        isAdmin: (map['isAdmin'] as bool?) ?? false,
        page: map['page'] as int?,
        hasImage: (map['hasImage'] as bool?) ?? false,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReplyData &&
          id == other.id &&
          mainPostId == other.mainPostId &&
          postId == other.postId &&
          forumId == other.forumId &&
          postTime == other.postTime &&
          userHash == other.userHash &&
          name == other.name &&
          title == other.title &&
          content == other.content &&
          isAdmin == other.isAdmin &&
          page == other.page &&
          hasImage == other.hasImage);

  @override
  int get hashCode => Object.hash(id, mainPostId, postId, forumId, postTime,
      userHash, name, title, content, isAdmin, page, hasImage);
}
