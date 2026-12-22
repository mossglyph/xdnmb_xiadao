import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/services/blacklist.dart';
import '../data/services/xdnmb_client.dart';
import '../routes/routes.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'dialog.dart';
import 'listenable.dart';
import 'post.dart';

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

// TODO: 缓存打开过的引用
class ReferenceCard extends StatefulWidget {
  final int postId;

  /// 引用串的主串 ID（非被引用串）
  final int? mainPostId;

  final String? poUserHash;

  const ReferenceCard(
      {super.key, required this.postId, this.mainPostId, this.poUserHash});

  @override
  State<ReferenceCard> createState() => _ReferenceCardState();
}

class _ReferenceCardState extends State<ReferenceCard> {
  late Future<ReferenceWithData> _getReference;

  String? errorMessage;

  void _setGetReference() {
    debugPrint('获取串 ${widget.postId.toPostNumber()} 的引用');

    _getReference =
        XdnmbClientService.to.client.xdnmbGetHtmlReference(widget.postId);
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

    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: AppResponsive.composerDialogMaxWidth,
        ),
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          elevation: 10.0,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14.0),
            side: BorderSide(
              color: theme.dividerColor.withValues(alpha: isDark ? 0.45 : 0.3),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14.0, 6.0, 6.0, 6.0),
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
                      onPressed: () => postListBack(),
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
                                        contentMaxHeight:
                                            constraints.maxHeight * 0.56,
                                        onTap: (post) {},
                                        onLongPress: (post) => postListDialog(
                                            _ReferenceDialog(
                                                post: post,
                                                mainPostId: mainPostId)),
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
                                              popAllPopup();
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
                      if (error != errorMessage) {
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
                                _setGetReference();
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

                    return const Padding(
                      padding: EdgeInsets.all(24.0),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
