import 'package:flutter/widgets.dart';

import '../modules/post_list.dart';

/// 为「主从分栏」模式下的左右面板分别绑定各自的 [PostListController]，
/// 避免左右面板同时挂载时共用全局 `PostListController.get()` 造成冲突。
class PostListScope extends InheritedWidget {
  final PostListController controller;
  final bool isMasterPane;
  final bool isDetailPane;

  const PostListScope({
    super.key,
    required this.controller,
    this.isMasterPane = false,
    this.isDetailPane = false,
    required super.child,
  });

  static PostListScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PostListScope>();

  static PostListController controllerOf(BuildContext context) =>
      maybeOf(context)?.controller ?? PostListController.get();

  @override
  bool updateShouldNotify(covariant PostListScope oldWidget) =>
      controller != oldWidget.controller ||
      isMasterPane != oldWidget.isMasterPane ||
      isDetailPane != oldWidget.isDetailPane;
}
