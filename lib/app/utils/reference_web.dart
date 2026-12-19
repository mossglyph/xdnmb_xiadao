import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/isar_web/reference.dart';
import 'backup.dart';
import 'isar_web.dart';

String _keyOf(int id) => '$id';

abstract class ReferenceDatabase {
  static Future<void> _addReferences(Iterable<ReferenceData> references) async {
    if (references.isEmpty) return;
    final updates = <String, Map<String, dynamic>>{};
    for (final reference in references) {
      final key = _keyOf(reference.id);
      final raw = webReferencesBox.get(key);
      if (raw != null) {
        final stored = ReferenceData.fromMap(raw);
        if (!stored.isComplete) {
          stored.update(reference);
          updates[key] = stored.toMap();
        }
      } else {
        updates[key] = reference.toMap();
      }
    }
    if (updates.isNotEmpty) {
      await webReferencesBox.putAll(updates);
    }
  }

  static Future<ReferenceData?> getReference(int postId) async {
    final raw = webReferencesBox.get(_keyOf(postId));
    return raw != null ? ReferenceData.fromMap(raw) : null;
  }

  static Future<ReferenceData> addPost({
    required PostBase post,
    int? mainPostId,
    int? accuratePage,
    int? fuzzyPage,
  }) async {
    final reference = ReferenceData.fromPost(
      post: post,
      mainPostId: mainPostId,
      accuratePage: accuratePage,
      fuzzyPage: fuzzyPage,
    );
    final key = _keyOf(post.id);
    final raw = webReferencesBox.get(key);
    if (raw != null) {
      final stored = ReferenceData.fromMap(raw);
      if (!stored.isComplete) {
        stored.update(reference);
        await webReferencesBox.put(key, stored.toMap());
      }
      return stored;
    } else {
      await webReferencesBox.put(key, reference.toMap());
      return reference;
    }
  }

  static Future<void> addForumThreads(Iterable<ForumThread> threads) =>
      _addReferences(ReferenceData.fromForumThreads(threads));

  static Future<void> addThread(Thread thread, int page) =>
      _addReferences(ReferenceData.fromThread(thread, page));

  static Future<void> addFeeds(Iterable<Feed> feeds) =>
      _addReferences(ReferenceData.fromFeeds(feeds));

  static Future<void> addHtmlFeeds(Iterable<HtmlFeed> feeds) =>
      _addReferences(ReferenceData.fromHtmlFeeds(feeds));
}

class ReferencesRestoreData extends RestoreData {
  @override
  String get title => '其他数据';

  @override
  String get subTitle => '引用页码缓存等辅助数据';

  ReferencesRestoreData();

  @override
  Future<bool> canRestore(String dir) async => false;

  @override
  Future<void> restore(String dir) async {
    progress = 1.0;
  }
}
