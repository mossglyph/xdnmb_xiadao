import 'package:xdnmb_api/xdnmb_api.dart';

import '../../../utils/extensions.dart';

class TaggedPost implements PostBase {
  @override
  final int id;

  @override
  int? forumId;

  @override
  String image = '';

  @override
  String imageExtension = '';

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
  bool isAdmin;

  bool hasImage;

  DateTime taggedTime;

  List<int> tags;

  @override
  int? get replyCount => null;

  @override
  bool? get isSage => null;

  @override
  bool? get isHidden => null;

  @override
  PostType get postType => PostType.post;

  bool get hasTag => tags.isNotEmpty;

  TaggedPost({
    required this.id,
    this.forumId,
    required DateTime postTime,
    required this.userHash,
    required String name,
    required String title,
    required String content,
    required this.isAdmin,
    required this.hasImage,
    required DateTime taggedTime,
    required this.tags,
  })  : postTime = postTime.toUtc(),
        name = name != '无名氏' ? name : '',
        title = title != '无标题' ? title : '',
        content = content.isNotEmpty ? content : '分享图片',
        taggedTime = taggedTime.toUtc();

  TaggedPost.fromPost({
    required PostBase post,
    int? forumId,
    DateTime? taggedTime,
    required List<int> tags,
  }) : this(
          id: post.id,
          forumId: forumId ?? post.forumId,
          postTime: post.postTime,
          userHash: post.userHash,
          name: post.name,
          title: post.title,
          content: post.content,
          isAdmin: post.isAdmin,
          hasImage: post.hasImage,
          taggedTime: taggedTime ?? DateTime.now(),
          tags: tags,
        );

  void update(PostBase post, [int? forumId]) {
    this.forumId = forumId ?? (post.forumId ?? this.forumId);
    image = '';
    imageExtension = '';
    postTime = post.postTime.toUtc();
    userHash = post.userHash;
    name = post.name != '无名氏' ? post.name : '';
    title = post.title != '无标题' ? post.title : '';
    content = post.content.isNotEmpty ? post.content : '分享图片';
    isAdmin = post.isAdmin;
    hasImage = post.hasImage;
  }

  TaggedPost copyWithId(int newId) => TaggedPost(
        id: (id ~/ twoPow32) * twoPow32 + (newId % twoPow32),
        forumId: forumId,
        postTime: postTime,
        userHash: userHash,
        name: name,
        title: title,
        content: content,
        isAdmin: isAdmin,
        hasImage: hasImage,
        taggedTime: taggedTime,
        tags: tags,
      );

  void updateTags(TaggedPost post) {
    for (final tagId in post.tags) {
      addTag(tagId, false);
    }
    if (taggedTime.isBefore(post.taggedTime)) {
      taggedTime = post.taggedTime;
    }
  }

  bool addTag(int tagId, [bool modifyTaggedTime = true]) {
    if (!tags.contains(tagId)) {
      tags = [...tags, tagId];
      if (modifyTaggedTime) {
        taggedTime = DateTime.now().toUtc();
      }
      return true;
    }
    return false;
  }

  bool deleteTag(int tagId) {
    tags = [...tags.where((element) => element != tagId)];
    return hasTag;
  }

  bool replaceTag(int oldTagId, int newTagId) {
    if (oldTagId == newTagId) return false;
    final hasOldTag = tags.contains(oldTagId);
    final hasNewTag = tags.contains(newTagId);
    if (hasOldTag || !hasNewTag) {
      final nextTags = [...tags];
      if (hasOldTag) nextTags.remove(oldTagId);
      if (!hasNewTag) nextTags.add(newTagId);
      tags = nextTags;
      taggedTime = DateTime.now().toUtc();
      return true;
    }
    return false;
  }

  TaggedPost removeImage() => this
    ..image = ''
    ..imageExtension = '';

  Map<String, dynamic> toMap() => {
        'id': id,
        'forumId': forumId,
        'postTime': postTime.millisecondsSinceEpoch,
        'userHash': userHash,
        'name': name,
        'title': title,
        'content': content,
        'isAdmin': isAdmin,
        'hasImage': hasImage,
        'taggedTime': taggedTime.millisecondsSinceEpoch,
        'tags': tags,
      };

  factory TaggedPost.fromMap(Map<dynamic, dynamic> map) => TaggedPost(
        id: map['id'] as int,
        forumId: map['forumId'] as int?,
        postTime: DateTime.fromMillisecondsSinceEpoch(
          map['postTime'] as int,
          isUtc: true,
        ),
        userHash: map['userHash'] as String,
        name: (map['name'] as String?) ?? '',
        title: (map['title'] as String?) ?? '',
        content: (map['content'] as String?) ?? '',
        isAdmin: (map['isAdmin'] as bool?) ?? false,
        hasImage: (map['hasImage'] as bool?) ?? false,
        taggedTime: DateTime.fromMillisecondsSinceEpoch(
          map['taggedTime'] as int,
          isUtc: true,
        ),
        tags: (map['tags'] as List<dynamic>).cast<int>(),
      );
}
