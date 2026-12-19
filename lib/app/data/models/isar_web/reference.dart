import 'dart:math';

import 'package:xdnmb_api/xdnmb_api.dart';

import '../../../utils/extensions.dart';

class ReferenceData {
  final int id;

  DateTime? postTime;

  int? mainPostId;

  int? accuratePage;

  int? fuzzyPage;

  bool get isMainPost => id == mainPostId;

  int? get page => accuratePage ?? fuzzyPage;

  bool get isComplete =>
      postTime != null && mainPostId != null && accuratePage != null;

  ReferenceData({
    required this.id,
    DateTime? postTime,
    this.mainPostId,
    this.accuratePage,
    this.fuzzyPage,
  }) : postTime = postTime?.toUtc();

  ReferenceData.fromPost({
    required PostBase post,
    this.mainPostId,
    this.accuratePage,
    this.fuzzyPage,
  })  : id = post.id,
        postTime = post.postTime.toUtc();

  ReferenceData.fromMainPost(PostBase post)
      : id = post.id,
        postTime = post.postTime.toUtc(),
        mainPostId = post.id,
        accuratePage = 1;

  static List<ReferenceData> fromForumThreads(Iterable<ForumThread> threads) =>
      threads.fold(<ReferenceData>[], (list, thread) {
        int replyCount =
            max(thread.mainPost.replyCount - thread.recentReplies.length, 0);

        return list
          ..addAll(thread.recentReplies.fold<List<ReferenceData>>(
              [ReferenceData.fromMainPost(thread.mainPost)],
              (list, post) => list
                ..add(ReferenceData.fromPost(
                    post: post,
                    mainPostId: thread.mainPost.id,
                    fuzzyPage: (++replyCount).postMaxPage))));
      });

  static List<ReferenceData> fromThread(Thread thread, int page) =>
      thread.replies.fold(
          <ReferenceData>[ReferenceData.fromMainPost(thread.mainPost)],
          (list, post) => list
            ..add(ReferenceData.fromPost(
                post: post,
                mainPostId: thread.mainPost.id,
                accuratePage: page)));

  static List<ReferenceData> fromFeeds(Iterable<Feed> feeds) =>
      feeds.fold(<ReferenceData>[], (list, feed) {
        int replyCount = max(feed.replyCount - feed.recentReplies.length, 0);

        return list
          ..addAll(feed.recentReplies.fold<List<ReferenceData>>(
              [ReferenceData.fromMainPost(feed)],
              (list, postId) => list
                ..add(ReferenceData(
                    id: postId,
                    mainPostId: feed.id,
                    fuzzyPage: (++replyCount).postMaxPage))));
      });

  static Iterable<ReferenceData> fromHtmlFeeds(Iterable<HtmlFeed> feeds) =>
      feeds.map((feed) => ReferenceData.fromMainPost(feed));

  void update(ReferenceData other) {
    if (other.postTime != null) {
      postTime = other.postTime!.toUtc();
    }
    if (other.mainPostId != null) {
      mainPostId = other.mainPostId;
    }
    if (other.accuratePage != null) {
      accuratePage = other.accuratePage;
    }
    if (accuratePage == null && other.fuzzyPage != null) {
      fuzzyPage = other.fuzzyPage;
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'postTime': postTime?.millisecondsSinceEpoch,
        'mainPostId': mainPostId,
        'accuratePage': accuratePage,
        'fuzzyPage': fuzzyPage,
      };

  factory ReferenceData.fromMap(Map<dynamic, dynamic> map) => ReferenceData(
        id: map['id'] as int,
        postTime: map['postTime'] != null
            ? DateTime.fromMillisecondsSinceEpoch(
                map['postTime'] as int,
                isUtc: true,
              )
            : null,
        mainPostId: map['mainPostId'] as int?,
        accuratePage: map['accuratePage'] as int?,
        fuzzyPage: map['fuzzyPage'] as int?,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReferenceData &&
          id == other.id &&
          postTime == other.postTime &&
          mainPostId == other.mainPostId &&
          accuratePage == other.accuratePage &&
          fuzzyPage == other.fuzzyPage);

  @override
  int get hashCode =>
      Object.hash(id, postTime, mainPostId, accuratePage, fuzzyPage);
}
