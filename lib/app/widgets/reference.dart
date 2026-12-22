import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/controller.dart';
import '../data/services/blacklist.dart';
import '../data/services/xdnmb_client.dart';
import '../routes/routes.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/responsive.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'anchored_popover.dart';
import 'dialog.dart';
import 'edit_post.dart';
import 'listenable.dart';
import 'post.dart';
import 'thread.dart';

/// 引用串内存 LRU 缓存（避免悬停或重复点击同一引用时反复请求接口）
class ReferenceCache {
  static const int _maxEntries = 120;
  static const Duration _ttl = Duration(minutes: 5);

  static final LinkedHashMap<int, ({ReferenceWithData data, DateTime fetchedAt})>
      _cache = LinkedHashMap();
  static final Map<int, Future<ReferenceWithData>> _inflight = {};

  static ReferenceWithData? peek(int postId) {
    final entry = _cache.remove(postId);
    if (entry == null) return null;
    if (DateTime.now().difference(entry.fetchedAt) > _ttl) {
      return null;
    }
    _cache[postId] = entry;
    return entry.data;
  }

  static Future<ReferenceWithData> getOrFetch(
    int postId, {
    bool forceRefresh = false,
  }) {
    if (!forceRefresh) {
      final cached = peek(postId);
      if (cached != null) return Future.value(cached);
      final pending = _inflight[postId];
      if (pending != null) return pending;
    }

    final future = XdnmbClientService.to.client
        .xdnmbGetHtmlReference(postId)
        .then((result) {
      _cache.remove(postId);
      _cache[postId] = (data: result, fetchedAt: DateTime.now());
      while (_cache.length > _maxEntries) {
        _cache.remove(_cache.keys.first);
      }
      return result;
    }).whenComplete(() {
      _inflight.remove(postId);
    });

    _inflight[postId] = future;
    return future;
  }

  static void clear() {
    _cache.clear();
    _inflight.clear();
  }
}

class _ReferenceDialog extends StatelessWidget {
  final PostBase post;

  final int? mainPostId;

  bool get _isMainPost => post.id == mainPostId;

  // ignore: unused_element
  const _ReferenceDialog({required this.post, this.mainPostId});

  @override
  Widget build(BuildContext context) {
    final PostBase? mainPost = _isMainPost ? post : null;

    return SimpleDialog(
      title: Text(post.id.toPostNumber()),
      children: [
        Report(post.id),
        CopyPostReference(post.id),
        CopyPostContent(post),
        if (mainPostId != null)
          NewTab(
              mainPostId: mainPostId!, mainPost: mainPost, text: '在新标签页打开原串'),
        if (mainPostId != null && !_isMainPost)
          CopyPostReference(mainPostId!, text: '复制原串主串串号引用'),
        if (mainPostId != null)
          NewTabBackground(
              mainPostId: mainPostId!, mainPost: mainPost, text: '在新标签页后台打开原串'),
      ],
    );
  }
}

class ReferenceCard extends StatefulWidget {
  final int postId;

  /// 引用串的主串 ID（非被引用串）
  final int? mainPostId;

  final String? poUserHash;

  /// 是否作为桌面端鼠标悬停轻量预览浮层展示
  final bool isHoverPreview;

  /// 自定义关闭回调（悬停预览用于关闭 Overlay，默认走 postListBack）
  final VoidCallback? onClose;

  const ReferenceCard({
    super.key,
    required this.postId,
    this.mainPostId,
    this.poUserHash,
    this.isHoverPreview = false,
    this.onClose,
  });

  @override
  State<ReferenceCard> createState() => _ReferenceCardState();
}

class _ReferenceCardState extends State<ReferenceCard> {
  late Future<ReferenceWithData> _getReference;

  String? errorMessage;

  void _setGetReference({bool forceRefresh = false}) {
    debugPrint('获取串 ${widget.postId.toPostNumber()} 的引用');

    _getReference = ReferenceCache.getOrFetch(
      widget.postId,
      forceRefresh: forceRefresh,
    );
  }

  void _closeCard() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      postListBack();
    }
  }

  void _showReferenceContextMenu(
    BuildContext context,
    Offset globalPosition,
    PostBase post,
    int? mainPostId,
  ) {
    final bool isMainPost = post.id == mainPostId;
    final PostBase? mainPost = isMainPost ? post : null;
    showCursorContextMenu(
      context: context,
      globalPosition: globalPosition,
      header: post.id.toPostNumber(),
      items: [
        CursorContextMenuItem(
          icon: Icons.tag,
          label: '复制串号引用',
          onTap: () async {
            await Clipboard.setData(
              ClipboardData(text: post.id.toPostReference()),
            );
            showToast('已复制 ${post.id.toPostReference()}');
          },
        ),
        CursorContextMenuItem(
          icon: Icons.copy_outlined,
          label: '复制正文',
          onTap: () async {
            await Clipboard.setData(
              ClipboardData(text: htmlToPlainText(context, post.content)),
            );
            showToast('已复制内容');
          },
        ),
        if (mainPostId != null)
          CursorContextMenuItem(
            icon: Icons.tab_outlined,
            label: '在新标签页打开原串',
            dividerBefore: true,
            onTap: () {
              _closeCard();
              openNewTab(
                ThreadController(id: mainPostId, page: 1, mainPost: mainPost),
              );
              showToast('已在新标签页打开 ${mainPostId.toPostNumber()}');
            },
          ),
        if (mainPostId != null)
          CursorContextMenuItem(
            icon: Icons.open_in_new,
            label: '在新标签页后台打开原串',
            onTap: () {
              openNewTabBackground(
                ThreadController(id: mainPostId, page: 1, mainPost: mainPost),
              );
              showToast('已在新标签页后台打开 ${mainPostId.toPostNumber()}');
            },
          ),
        CursorContextMenuItem(
          icon: Icons.flag_outlined,
          label: '举报',
          dividerBefore: true,
          isDestructive: true,
          onTap: () {
            _closeCard();
            AppRoutes.toEditPost(
              postListType: PostListType.forum,
              id: EditPost.dutyRoomId,
              forumId: EditPost.dutyRoomId,
              content: '${post.id.toPostReference()}\n',
            );
          },
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();

    _setGetReference();
  }

  @override
  void didUpdateWidget(covariant ReferenceCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.postId != oldWidget.postId) {
      _setGetReference();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    Widget buildInner(BoxConstraints constraints) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.fromLTRB(
                14.0,
                widget.isHoverPreview ? 4.0 : 6.0,
                6.0,
                widget.isHoverPreview ? 4.0 : 6.0,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.03),
                border: Border(
                  bottom: BorderSide(
                    color: theme.dividerColor.withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.format_quote_rounded,
                    size: 16.0,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6.0),
                  Text(
                    '引用预览 ${widget.postId.toPostNumber()}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '关闭',
                    icon: const Icon(Icons.close, size: 18.0),
                    onPressed: _closeCard,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(6.0),
              child: FutureBuilder<ReferenceWithData>(
                future: _getReference,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.done &&
                      snapshot.hasData) {
                    final referenceData = snapshot.data!;
                    final reference = referenceData.reference;
                    final data = referenceData.data;
                    final mainPostId = data.mainPostId;

                    return ListenBuilder(
                      listenable:
                          BlacklistService.to.postAndUserBlacklistNotifier,
                      builder: (context, child) {
                        final isVisible = (!reference.isBlocked()).obs;

                        return Obx(
                          () => isVisible.value
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    PostInkWell(
                                      post: reference,
                                      poUserHash: widget.poUserHash,
                                      onTapLink: (context, link, text) =>
                                          parseUrl(
                                              url: link,
                                              mainPostId: widget.mainPostId,
                                              poUserHash: widget.poUserHash),
                                      canTapHiddenText: true,
                                      allowShowLargeImageInPlace: false,
                                      showForumName: false,
                                      showReplyCount: false,
                                      showPoTag: true,
                                      contentMaxHeight: widget.isHoverPreview
                                          ? 260.0
                                          : constraints.maxHeight * 0.56,
                                      onTap: (post) {},
                                      onLongPress: (post) => postListDialog(
                                          _ReferenceDialog(
                                              post: post,
                                              mainPostId: mainPostId)),
                                      onSecondaryTapUp: (post, pos) =>
                                          _showReferenceContextMenu(
                                        context,
                                        pos,
                                        post,
                                        mainPostId,
                                      ),
                                      mouseCursor: SystemMouseCursors.basic,
                                      hoverColor: theme.cardColor,
                                    ),
                                    if (mainPostId != null &&
                                        mainPostId != widget.mainPostId)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                            right: 6.0, bottom: 4.0),
                                        child: TextButton.icon(
                                          onPressed: () {
                                            final bool background =
                                                HardwareKeyboard
                                                        .instance
                                                        .isControlPressed ||
                                                    HardwareKeyboard
                                                        .instance
                                                        .isMetaPressed;
                                            if (widget.isHoverPreview) {
                                              _closeCard();
                                            } else {
                                              popAllPopup();
                                            }
                                            if (background) {
                                              openNewTabBackground(
                                                ThreadController(
                                                  id: mainPostId,
                                                  page: data.page ?? 1,
                                                  mainPost:
                                                      reference.id == mainPostId
                                                          ? reference
                                                          : null,
                                                  jumpToId: (!data.isMainPost &&
                                                          data.page != null)
                                                      ? reference.id
                                                      : null,
                                                ),
                                              );
                                              showToast(
                                                '已在新标签页后台打开 ${mainPostId.toPostNumber()}',
                                              );
                                            } else {
                                              AppRoutes.toThread(
                                                mainPostId: mainPostId,
                                                page: data.page ?? 1,
                                                jumpToId: (!data.isMainPost &&
                                                        data.page != null)
                                                    ? reference.id
                                                    : null,
                                                mainPost:
                                                    reference.id == mainPostId
                                                        ? reference
                                                        : null,
                                              );
                                            }
                                          },
                                          icon: const Icon(
                                              Icons.open_in_new,
                                              size: 15.0),
                                          label: const Text('跳转原串'),
                                        ),
                                      ),
                                  ],
                                )
                              : Padding(
                                  padding: const EdgeInsets.all(14.0),
                                  child: GestureDetector(
                                    onTap: () => isVisible.value = true,
                                    child: const Text(
                                      '本串已被屏蔽，点击查看内容',
                                      style: AppTheme.boldRed,
                                    ),
                                  ),
                                ),
                        );
                      },
                    );
                  }

                  if (snapshot.connectionState == ConnectionState.done &&
                      snapshot.hasError) {
                    final error = exceptionMessage(snapshot.error!);
                    if (!widget.isHoverPreview && error != errorMessage) {
                      showToast(error);
                      errorMessage = error;
                    }

                    return Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: GestureDetector(
                        onTap: () {
                          if (mounted) {
                            setState(() {
                              errorMessage = null;
                              _setGetReference(forceRefresh: true);
                            });
                          }
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('错误：$error', style: AppTheme.boldRed),
                            const SizedBox(height: 4.0),
                            const Text('加载失败，点击重试', style: AppTheme.boldRed),
                          ],
                        ),
                      ),
                    );
                  }

                  return Padding(
                    padding: EdgeInsets.all(widget.isHoverPreview ? 18.0 : 24.0),
                    child: const Center(
                      child: SizedBox(
                        width: 22.0,
                        height: 22.0,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (widget.isHoverPreview) {
          return buildInner(constraints);
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppResponsive.composerDialogMaxWidth,
          ),
          child: Card(
            margin:
                const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
            elevation: 10.0,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14.0),
              side: BorderSide(
                color:
                    theme.dividerColor.withValues(alpha: isDark ? 0.45 : 0.3),
              ),
            ),
            child: buildInner(constraints),
          ),
        );
      },
    );
  }
}
