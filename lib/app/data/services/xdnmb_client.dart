import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/exception.dart';
import '../../utils/http_client.dart';
import '../../utils/reference.dart';
import '../../utils/toast.dart';
import '../models/reference.dart';
import 'forum.dart';
import 'persistent.dart';
import 'settings.dart';
import 'tag.dart';

class ReferenceWithData {
  final HtmlReference reference;

  final ReferenceData data;

  const ReferenceWithData(this.reference, this.data);
}

class XdnmbClient extends XdnmbApi {
  XdnmbClient(
      {super.client,
      super.connectionTimeout,
      super.idleTimeout,
      super.userAgent});

  @override
  Future<List<ForumThread>> getForum(int forumId,
      {int page = 1, String? cookie}) async {
    final threads = await super.getForum(forumId, page: page, cookie: cookie);
    ReferenceDatabase.addForumThreads(threads);
    TagService.addForumThreads(threads);

    return threads;
  }

  @override
  Future<List<ForumThread>> getTimeline(int timelineId,
      {int page = 1, String? cookie}) async {
    final threads =
        await super.getTimeline(timelineId, page: page, cookie: cookie);
    ReferenceDatabase.addForumThreads(threads);
    TagService.addForumThreads(threads);

    return threads;
  }

  @override
  Future<Thread> getThread(int mainPostId,
      {int page = 1, String? cookie, bool isFirstPage = false}) async {
    final thread =
        await super.getThread(mainPostId, page: page, cookie: cookie);
    ReferenceDatabase.addThread(thread, page);
    TagService.addThread(thread, isFirstPage);

    return thread;
  }

  @override
  Future<Thread> getOnlyPoThread(int mainPostId,
      {int page = 1, String? cookie, bool isFirstPage = false}) async {
    final thread =
        await super.getOnlyPoThread(mainPostId, page: page, cookie: cookie);
    ReferenceDatabase.addThread(thread, page);
    TagService.addThread(thread, isFirstPage);

    return thread;
  }

  @override
  Future<Reference> getReference(int postId,
      {String? cookie, int? mainPostId}) async {
    final reference = await super.getReference(postId, cookie: cookie);
    ReferenceDatabase.addPost(post: reference, mainPostId: mainPostId);
    TagService.updatePosts([reference]);

    return reference;
  }

  Future<ReferenceWithData> xdnmbGetHtmlReference(int postId,
      {String? cookie}) async {
    final reference = await super.getHtmlReference(postId, cookie: cookie);
    TagService.updatePosts([reference]);
    final data = await ReferenceDatabase.addPost(
        post: reference, mainPostId: reference.mainPostId);

    return ReferenceWithData(reference, data);
  }

  @override
  Future<List<Feed>> getFeed(String feedId,
      {int page = 1, String? cookie}) async {
    final feeds = await super.getFeed(feedId, page: page, cookie: cookie);
    ReferenceDatabase.addFeeds(feeds);
    TagService.addFeeds(feeds);

    return feeds;
  }

  @override
  Future<(List<HtmlFeed>, int?)> getHtmlFeed(
      {int page = 1, String? cookie}) async {
    final (feeds, maxPage) =
        await super.getHtmlFeed(page: page, cookie: cookie);
    ReferenceDatabase.addHtmlFeeds(feeds);
    TagService.addFeeds(feeds);

    return (feeds, maxPage);
  }

  Future<void> xdnmbAddFeed(int mainPostId, {String? cookie}) async {
    final settings = SettingsService.to;

    if (settings.useHtmlFeed) {
      await super.addHtmlFeed(mainPostId, cookie: cookie);
    } else {
      await super.addFeed(settings.feedId, mainPostId, cookie: cookie);
    }
  }

  Future<void> xdnmbDeleteFeed(int mainPostId, {String? cookie}) async {
    final settings = SettingsService.to;

    if (settings.useHtmlFeed) {
      await super.deleteHtmlFeed(mainPostId, cookie: cookie);
    } else {
      await super.deleteFeed(settings.feedId, mainPostId, cookie: cookie);
    }
  }

  @override
  Future<LastPost?> getLastPost({String? cookie}) async {
    final post = await super.getLastPost(cookie: cookie);
    if (post != null) {
      ReferenceDatabase.addPost(
          post: post,
          mainPostId: post.mainPostId ?? post.id,
          accuratePage: post.mainPostId == null ? 1 : null);
    }

    return post;
  }
}

class XdnmbClientService extends GetxService {
  static final XdnmbClientService to = Get.find<XdnmbClientService>();

  final XdnmbClient client;

  bool finishGettingNotice = false;

  final RxBool hasSetWhetherUseBackupApi = false.obs;

  bool hasUpdateUrls = false;

  final RxBool isReady = false.obs;

  XdnmbClientService()
      : client = XdnmbClient(
            client: XdnmbHttpClient.httpClient,
            connectionTimeout: SettingsService.connectionTimeoutSecond,
            idleTimeout: XdnmbHttpClient.idleTimeout,
            userAgent: XdnmbHttpClient.userAgent);

  Future<void> _updateForumList() async {
    final timelineList = await client.getTimelineList();
    final timelineMap = {
      for (final timeline in timelineList) timeline.id: timeline
    };

    final forumList = await client.getForumList();
    final forumMap = {for (final forum in forumList.forumList) forum.id: forum};

    final forums = ForumListService.to;

    while (!forums.isReady.value) {
      debugPrint('正在等待读取版块数据');
      await Future.delayed(const Duration(milliseconds: 100));
    }

    await forums.updateForums(
        timelineMap, forumMap, forumList.forumGroupList);

    PersistentDataService.to.updateForumListTime = DateTime.now();
  }

  /// 修改反向代理配置后重新同步链接与版块列表
  Future<void> reloadNetwork() async {
    try {
      await client.updateUrls();
      await _updateForumList();
      showToast('已更新网络配置并刷新版块列表');
    } catch (e) {
      showToast('通过当前网络配置连接失败：${exceptionMessage(e)}');
    }
  }

  @override
  void onReady() async {
    super.onReady();

    final data = PersistentDataService.to;
    final settings = SettingsService.to;

    while (!settings.isReady.value) {
      debugPrint('正在等待读取设置');
      await Future.delayed(const Duration(milliseconds: 100));
    }

    try {
      client.useBackupApi(settings.useBackupApi);
      hasSetWhetherUseBackupApi.value = true;
      await client.updateUrls();
    } catch (e) {
      debugPrint('更新 X 岛链接失败：$e');
    } finally {
      hasUpdateUrls = true;
    }

    try {
      debugPrint('开始获取 X 岛公告');

      Notice? notice;
      const maxNoticeRetries = kIsWeb ? 1 : 3;
      if (PersistentDataService.isFirstLaunched) {
        for (var i = 0; i < maxNoticeRetries; i++) {
          debugPrint('正在获取 X 岛公告');

          try {
            notice = await client.getNotice();
            break;
          } catch (e) {
            if (i == maxNoticeRetries - 1) {
              rethrow;
            }
            debugPrint('获取 X 岛公告失败：${exceptionMessage(e)}');
            await Future.delayed(const Duration(seconds: 2));
          }
        }
      } else {
        notice = await client.getNotice();
      }

      while (!data.isReady.value) {
        debugPrint('正在等待读取数据');
        await Future.delayed(const Duration(milliseconds: 100));
      }

      debugPrint('保存 X 岛公告');
      if (notice != null) {
        data.saveNotice(notice);
      }

      debugPrint('获取 X 岛公告成功');
    } catch (e) {
      // autocorrect: false
      showToast('获取X岛公告失败：${exceptionMessage(e)}');
      // autocorrect: true
    } finally {
      finishGettingNotice = true;
    }

    while (!data.isReady.value || !ForumListService.to.isReady.value) {
      debugPrint('正在等待读取数据');
      await Future.delayed(const Duration(milliseconds: 100));
    }

    try {
      debugPrint('开始更新 X 岛版块列表');

      if (PersistentDataService.isFirstLaunched) {
        const maxForumRetries = kIsWeb ? 2 : 3;
        for (var i = 0; i < maxForumRetries; i++) {
          debugPrint('正在获取 X 岛版块列表 (${i + 1}/$maxForumRetries)');

          try {
            await _updateForumList();
            break;
          } catch (e) {
            debugPrint('获取 X 岛版块列表失败：${exceptionMessage(e)}');
            if (i == maxForumRetries - 1) {
              rethrow;
            }
            await Future.delayed(const Duration(seconds: 2));
          }
        }
      } else if (data.updateForumListTime != null) {
        if (!ForumListService.to.hasPersistedForumGroups ||
            DateTime.now().difference(data.updateForumListTime!) >=
                PersistentDataService.updateForumListInterval) {
          debugPrint('版块列表过期或缺少版块分组数据，更新 X 岛版块列表');
          await _updateForumList();
        } else {
          debugPrint('版块列表未过期，取消更新');
        }
      } else {
        debugPrint('没有更新记录，更新 X 岛版块列表');
        await _updateForumList();
      }

      debugPrint('更新 X 岛版块列表成功');
    } catch (e) {
      // 失败的话确保下次启动会更新版块列表
      data.updateForumListTime = null;
      // autocorrect: false
      showToast(kIsWeb
          ? '更新X岛版块列表失败，请在 设置->高级设置->网络设置 检查反代地址'
          : '更新X岛版块列表失败：${exceptionMessage(e)}');
      // autocorrect: true
    }

    isReady.value = true;
  }

  @override
  void onClose() {
    client.close();
    isReady.value = false;

    super.onClose();
  }
}
