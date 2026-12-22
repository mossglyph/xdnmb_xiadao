import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/services/forum.dart';
import '../modules/post_list.dart';
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/navigation.dart';
import '../utils/responsive.dart';
import 'anchored_popover.dart';
import 'dialog.dart';
import 'feed.dart';
import 'thread.dart';

class _JumpPageContent extends StatefulWidget {
  final int page;
  final int? maxPage;
  final ValueSetter<int> onSubmit;

  const _JumpPageContent({
    required this.page,
    this.maxPage,
    required this.onSubmit,
  });

  @override
  State<_JumpPageContent> createState() => _JumpPageContentState();
}

class _JumpPageContentState extends State<_JumpPageContent> {
  final GlobalKey<FormFieldState<String>> _formKey =
      GlobalKey<FormFieldState<String>>();

  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.page}');
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _trySubmit() {
    if (_formKey.currentState?.validate() ?? false) {
      final parsed = int.tryParse(_controller.text.trim());
      if (parsed != null) {
        widget.onSubmit(parsed);
      }
    }
  }

  void _jumpDelta(int delta) {
    final current = _controller.text.trim().tryParseInt() ?? widget.page;
    final next = widget.maxPage != null
        ? (current + delta).clamp(1, widget.maxPage!)
        : max(1, current + delta);
    widget.onSubmit(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(14.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '跳转页数',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (widget.maxPage != null)
                Text(
                  '共 ${widget.maxPage} 页',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.hintColor,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10.0),
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '首页',
                onPressed: () => widget.onSubmit(1),
                icon: const Icon(Icons.first_page),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '上一页',
                onPressed: () => _jumpDelta(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: TextFormField(
                  key: _formKey,
                  controller: _controller,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  onFieldSubmitted: (_) => _trySubmit(),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 6.0),
                  ),
                  validator: (value) {
                    final num = value?.trim().tryParseInt();
                    if (num == null ||
                        num < 1 ||
                        (widget.maxPage != null && num > widget.maxPage!)) {
                      return '页数无效';
                    }
                    return null;
                  },
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '下一页',
                onPressed: () => _jumpDelta(1),
                icon: const Icon(Icons.chevron_right),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: widget.maxPage != null ? '末页' : '后跳 10 页',
                onPressed: () {
                  if (widget.maxPage != null) {
                    widget.onSubmit(widget.maxPage!);
                  } else {
                    _jumpDelta(10);
                  }
                },
                icon: const Icon(Icons.last_page),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          ElevatedButton(
            onPressed: _trySubmit,
            child: const Text('跳转'),
          ),
        ],
      ),
    );
  }
}

class _JumpPageDialog extends StatelessWidget {
  final int page;
  final int? maxPage;

  const _JumpPageDialog({required this.page, this.maxPage});

  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320.0),
          child: _JumpPageContent(
            page: page,
            maxPage: maxPage,
            onSubmit: (p) => postListBack<int>(result: p),
          ),
        ),
      );
}

/// 解析列表控制器对应的最大页数（供跳页弹窗、页码按钮与 `[`/`]` 翻页快捷键共用）
int? maxPageForController(PostListController controller) {
  if (controller is ThreadTypeController) {
    return controller.mainPost?.maxPage;
  }
  if (controller is FeedController) {
    return controller.maxPage;
  }
  if (controller.isForum) {
    final id = controller.id;
    if (id != null && Get.isRegistered<ForumListService>()) {
      return ForumListService.to.maxPage(id);
    }
    return 100;
  }
  if (controller.isTimeline) {
    final id = controller.id;
    if (id != null && Get.isRegistered<ForumListService>()) {
      return ForumListService.to.maxPage(id, isTimeline: true);
    }
    return 20;
  }
  return null;
}

/// 供全局快捷键（G / Ctrl+G）直接打开指定列表控制器的跳页弹窗
Future<void> showJumpPageForController(PostListController controller) async {
  if (!(controller.isThreadType ||
      controller.isForumType ||
      (controller.isFeed && (controller as FeedController).isFeedPage))) {
    return;
  }
  final int? maxPage = maxPageForController(controller);

  final hub = DesktopInteractionHub.instance;
  hub.pushQuickEscapeDismiss();
  final int? page;
  try {
    page = await Get.dialog<int>(
      Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320.0),
          child: _JumpPageContent(
            page: controller.page,
            maxPage: maxPage,
            onSubmit: (p) => Get.back<int>(result: p),
          ),
        ),
      ),
    );
  } finally {
    hub.popQuickEscapeDismiss();
  }
  if (page != null) {
    controller.refreshPage(page);
  }
}

class PageButton extends StatefulWidget {
  final PostListController controller;

  const PageButton({super.key, required this.controller});

  @override
  State<PageButton> createState() => _PageButtonState();
}

class _PageButtonState extends State<PageButton> {
  bool isShowDialog = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Tooltip(
      message: '跳转页数 (G / Ctrl+G)',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: TextButton(
      onPressed: () async {
        if (!isShowDialog) {
          isShowDialog = true;
          final hub = DesktopInteractionHub.instance;
          hub.pushQuickEscapeDismiss();
          try {
            final int? maxPage = maxPageForController(widget.controller);

            final int? page;
            if (AppResponsive.isWide(context)) {
              page = await showAnchoredPopover<int>(
                anchorContext: context,
                width: 280.0,
                maxHeight: 220.0,
                placement: PopoverPlacement.below,
                builder: (popoverContext) => _JumpPageContent(
                  page: widget.controller.page,
                  maxPage: maxPage,
                  onSubmit: (p) => Navigator.of(popoverContext).pop(p),
                ),
              );
            } else {
              page = await postListDialog<int>(_JumpPageDialog(
                  page: widget.controller.page, maxPage: maxPage));
            }
            if (page != null) {
              widget.controller.refreshPage(page);
            }
          } finally {
            hub.popQuickEscapeDismiss();
            isShowDialog = false;
          }
        }
      },
      child: Obx(
        () => Text(
          '${widget.controller.page}',
          style: theme.textTheme.titleLarge?.apply(
            color: theme.colorScheme.onPrimary,
          ),
        ),
      ),
    ),
    ),
    );
  }
}
