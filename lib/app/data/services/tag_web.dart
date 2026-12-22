import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/backup.dart';
import '../../utils/isar_web.dart';
import '../../utils/post.dart';
import '../models/controller.dart';
import '../models/hive.dart';
import '../models/tag.dart';
import '../models/isar_web/tagged_post.dart';
import 'persistent.dart';

String _keyOf(int id) => '$id';

bool _matchSearch(String content, Search? search) {
  if (search == null) return true;
  if (search.useWildcard) {
    final escaped = RegExp.escape(search.text)
        .replaceAll(r'\*', '.*')
        .replaceAll(r'\?', '.');
    return RegExp(escaped, caseSensitive: search.caseSensitive, dotAll: true)
        .hasMatch(content);
  }
  if (search.caseSensitive) {
    return content.contains(search.text);
  }
  return content.toLowerCase().contains(search.text.toLowerCase());
}

class TagService extends GetxService {
  static final TagService to = Get.find<TagService>();

  static final HashSet<int> _taggedPostIdSet = HashSet<int>();

  late final Box<TagData> _tagsBox;

  late int _nextTagId;

  late final HashMap<String, int> _tagsMap;

  final RxBool isReady = false.obs;

  static List<List<int>> _readTagsForPost(int postId) {
    final raw = webTaggedPostsBox.get(_keyOf(postId));
    if (raw == null) return const <List<int>>[];
    final post = TaggedPost.fromMap(raw);
    return <List<int>>[post.tags];
  }

  static Stream<List<List<int>>> getPostTagsIdStream(int postId) async* {
    final key = _keyOf(postId);
    yield _readTagsForPost(postId);
    yield* webTaggedPostsBox
        .watch(key: key)
        .map((_) => _readTagsForPost(postId));
  }

  static Future<int> getTaggedPostCount(int tagId) async {
    var count = 0;
    for (final raw in webTaggedPostsBox.values) {
      final post = TaggedPost.fromMap(raw);
      if (post.tags.contains(tagId)) count++;
    }
    return count;
  }

  static Future<void> deleteTagInPosts(
      {required int tagId, Search? search}) async {
    final toPut = <String, Map<String, dynamic>>{};
    final toDelete = <String>[];
    final removedIds = <int>[];

    for (final raw in webTaggedPostsBox.values) {
      final post = TaggedPost.fromMap(raw);
      if (!post.tags.contains(tagId)) continue;
      if (!_matchSearch(post.content, search)) continue;

      if (post.deleteTag(tagId)) {
        toPut[_keyOf(post.id)] = post.removeImage().toMap();
      } else {
        toDelete.add(_keyOf(post.id));
        removedIds.add(post.id);
      }
    }

    if (toPut.isNotEmpty) {
      await webTaggedPostsBox.putAll(toPut);
    }
    if (toDelete.isNotEmpty) {
      await webTaggedPostsBox.deleteAll(toDelete);
      _taggedPostIdSet.removeAll(removedIds);
    }
  }

  static Future<List<TaggedPost>> taggedPostList({
    required int tagId,
    Search? search,
  }) async {
    final list = <TaggedPost>[];
    for (final raw in webTaggedPostsBox.values) {
      final post = TaggedPost.fromMap(raw);
      if (post.tags.contains(tagId) && _matchSearch(post.content, search)) {
        list.add(post);
      }
    }
    list.sort((a, b) => b.taggedTime.compareTo(a.taggedTime));
    return list;
  }

  static Future<void> updatePosts(Iterable<PostBase> posts,
      [int? forumId]) async {
    final postMap = HashMap<int, PostBase>.fromEntries(posts
        .where((post) => _taggedPostIdSet.contains(post.id))
        .map((post) => MapEntry(post.id, post)));
    if (postMap.isEmpty) return;

    final updates = <String, Map<String, dynamic>>{};
    for (final entry in postMap.entries) {
      final key = _keyOf(entry.key);
      final raw = webTaggedPostsBox.get(key);
      if (raw != null) {
        final data = TaggedPost.fromMap(raw)..update(entry.value, forumId);
        updates[key] = data.toMap();
      }
    }
    if (updates.isNotEmpty) {
      await webTaggedPostsBox.putAll(updates);
    }
  }

  static Future<void> addForumThreads(Iterable<ForumThread> threads) =>
      updatePosts(threads.fold(
          <PostBase>[],
          (iter, thread) => iter.followedBy(<PostBase>[thread.mainPost]
              .followedBy(thread.recentReplies.map((post) =>
                  PostOverideForumId(post, thread.mainPost.forumId))))));

  static Future<void> addThread(Thread thread, [bool isFirstPage = false]) =>
      updatePosts(
          isFirstPage
              ? [thread.mainPost].followedBy(thread.replies)
              : thread.replies,
          thread.mainPost.forumId);

  static Future<void> addFeeds(Iterable<FeedBase> feeds) => updatePosts(feeds);

  Iterable<int> get allTagsId => _tagsBox.keys.cast<int>();

  Iterable<TagData> get allTagsData => _tagsBox.values;

  int get tagsCount => _tagsBox.length;

  bool tagIdExists(int tagId) => _tagsBox.containsKey(tagId);

  bool tagNameExists(String tagName) => _tagsMap.containsKey(tagName);

  ValueListenable<Box<TagData>> tagListenable(List<int>? tagsId) =>
      _tagsBox.listenable(keys: tagsId);

  TagData? getTagData(int tagId) => _tagsBox.get(tagId);

  TagData? getTagDataFromName(String tagName) {
    final tagId = _tagsMap[tagName];
    return tagId != null ? _tagsBox.get(tagId) : null;
  }

  Iterable<TagData> getTagsData(Iterable<int> tagsId) =>
      tagsId.map((tagId) => _tagsBox.get(tagId)).whereType<TagData>();

  Future<int> getTagIdOrAddNewTag({
    required String tagName,
    Color? backgroundColor,
    Color? textColor,
    List<int>? pinnedPosts,
  }) async {
    int? tagId = _tagsMap[tagName];
    if (tagId == null) {
      tagId = _nextTagId;
      await _tagsBox.put(
        tagId,
        TagData(
          id: tagId,
          name: tagName,
          backgroundColorValue: backgroundColor?.value,
          textColorValue: textColor?.value,
          pinnedPosts: pinnedPosts ?? <int>[],
        ),
      );
      _tagsMap[tagName] = tagId;
      _nextTagId++;
      PersistentDataService.to.addRecentTag(tagId);
    }
    return tagId;
  }

  Future<bool> editTag(TagData tag) async {
    final oldTagName = _tagsBox.get(tag.id)?.name;
    if (oldTagName != null) {
      if (tag.name != oldTagName && tagNameExists(tag.name)) {
        return false;
      }
      await _tagsBox.put(tag.id, tag);
      if (tag.name != oldTagName) {
        _tagsMap.remove(oldTagName);
        _tagsMap[tag.name] = tag.id;
      }
      PersistentDataService.to.addRecentTag(tag.id);
      return true;
    }
    return false;
  }

  Future<void> deleteTag(int tagId) async {
    await deleteTagInPosts(tagId: tagId);
    final tag = _tagsBox.get(tagId);
    if (tag != null) {
      await _tagsBox.delete(tagId);
      _tagsMap.remove(tag.name);
      PersistentDataService.to.deleteRecentTag(tagId);
    }
  }

  Future<void> addPostTag(PostBase post, int tagId, [int? forumId]) async {
    if (tagIdExists(tagId)) {
      final key = _keyOf(post.id);
      final raw = webTaggedPostsBox.get(key);
      late final TaggedPost data;
      if (raw != null) {
        data = TaggedPost.fromMap(raw)
          ..update(post, forumId)
          ..addTag(tagId);
      } else {
        data = TaggedPost.fromPost(post: post, forumId: forumId, tags: [tagId]);
      }
      await webTaggedPostsBox.put(key, data.removeImage().toMap());
      _taggedPostIdSet.add(post.id);
      PersistentDataService.to.addRecentTag(tagId);
    }
  }

  Future<void> deletePostTag(
      {required int postId, required int tagId}) async {
    final key = _keyOf(postId);
    final raw = webTaggedPostsBox.get(key);
    if (raw != null) {
      final data = TaggedPost.fromMap(raw);
      if (data.deleteTag(tagId)) {
        await webTaggedPostsBox.put(key, data.removeImage().toMap());
      } else {
        await webTaggedPostsBox.delete(key);
        _taggedPostIdSet.remove(postId);
      }
    }
    await unpinPost(postId: postId, tagId: tagId);
  }

  Future<void> replacePostTag({
    required int postId,
    required int oldTagId,
    required int newTagId,
  }) async {
    if (oldTagId != newTagId && tagIdExists(newTagId)) {
      final key = _keyOf(postId);
      final raw = webTaggedPostsBox.get(key);
      if (raw != null) {
        final data = TaggedPost.fromMap(raw);
        if (data.replaceTag(oldTagId, newTagId)) {
          await webTaggedPostsBox.put(key, data.removeImage().toMap());
          PersistentDataService.to.addRecentTag(newTagId);
        }
      }
      await unpinPost(postId: postId, tagId: oldTagId);
    }
  }

  Future<void> pinPost({required int postId, required int tagId}) async =>
      await getTagData(tagId)?.pinPost(postId);

  Future<void> unpinPost({required int postId, required int tagId}) async =>
      await getTagData(tagId)?.unpinPost(postId);

  @override
  void onInit() async {
    super.onInit();

    _tagsBox = await Hive.openBox<TagData>(HiveBoxName.tags);
    _nextTagId = _tagsBox.isNotEmpty
        ? _tagsBox.keys.reduce((value, element) => max<int>(value, element)) + 1
        : 0;
    _tagsMap = HashMap.fromEntries(
        _tagsBox.values.map((tag) => MapEntry(tag.name, tag.id)));
    _taggedPostIdSet
      ..clear()
      ..addAll(webTaggedPostsBox.values.map((raw) => raw['id'] as int));

    isReady.value = true;
    debugPrint('读取 Web 标签数据成功');
  }

  @override
  void onClose() async {
    await _tagsBox.close();
    isReady.value = false;
    super.onClose();
  }
}

abstract class TagBackupRestore {
  static Future<void> backupHiveTagData(String dir) async {}
}

class TagRestoreData extends RestoreData {
  @override
  String get title => '标签';

  TagRestoreData();

  @override
  Future<bool> canRestore(String dir) async => false;

  @override
  Future<void> restore(String dir) async {
    progress = 1.0;
  }
}
