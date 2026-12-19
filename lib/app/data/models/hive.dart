export 'hive_web.dart' if (dart.library.io) 'hive_io.dart';

abstract class HiveBoxName {
  static const String forums = 'forums';

  static const String forumGroups = 'forumGroups';

  static const String settings = 'settings';

  static const String user = 'user';

  static const String cookies = 'cookies';

  static const String deletedCookies = 'deletedCookies';

  static const String data = 'data';

  static const String draft = 'draft';

  static const String emoticon = 'emoticon';

  static const String forumBlacklist = 'forumBlacklist';

  static const String postBlacklist = 'postBlacklist';

  static const String userBlacklist = 'userBlacklist';

  static const String controllers = 'controllers';

  static const String tags = 'tags';

  static const String webBrowseHistory = 'webBrowseHistory';

  static const String webPostHistory = 'webPostHistory';

  static const String webReplyHistory = 'webReplyHistory';

  static const String webReferences = 'webReferences';

  static const String webTaggedPosts = 'webTaggedPosts';

  static const String webLocalSecret = 'webLocalSecret';
}
