import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/stack.dart';
import '../modules/post_list.dart';
import 'extensions.dart';

/// 追踪单个标签页嵌套 [Navigator] 中当前活跃的 [PopupRoute] 数量
/// （避免在多列瀑布流模式下将多页路由栈误判为弹窗打开）。
class TabPopupRouteObserver extends NavigatorObserver {
  int _popupCount = 0;

  bool get hasPopup => _popupCount > 0;

  int get popupCount => _popupCount;

  void reset() => _popupCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) {
      _popupCount++;
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && _popupCount > 0) {
      _popupCount--;
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && _popupCount > 0) {
      _popupCount--;
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PopupRoute && _popupCount > 0) {
      _popupCount--;
    }
    if (newRoute is PopupRoute) {
      _popupCount++;
    }
  }
}

/// 按标签页 `keyId` 缓存与查询 [TabPopupRouteObserver]。
class TabPopupTracker {
  TabPopupTracker._();

  static final Map<int, TabPopupRouteObserver> _observers =
      <int, TabPopupRouteObserver>{};

  static void registerObserver(int keyId, TabPopupRouteObserver observer) {
    _observers[keyId] = observer;
  }

  static void unregisterObserver(int keyId, TabPopupRouteObserver observer) {
    observer.reset();
    if (identical(_observers[keyId], observer)) {
      _observers.remove(keyId);
    }
  }

  static TabPopupRouteObserver observerFor(int keyId) =>
      _observers.putIfAbsent(keyId, TabPopupRouteObserver.new);

  static bool hasPopup(int keyId) => _observers[keyId]?.hasPopup ?? false;

  static void disposeFor(int keyId) {
    _observers.remove(keyId)?.reset();
  }

  static void reset() {
    for (final observer in _observers.values) {
      observer.reset();
    }
    _observers.clear();
  }
}

GlobalKey<NavigatorState>? postListkey([int? index]) =>
    Get.nestedKey(ControllerStacksService.to.getKeyId(index));

void postListBack<T>({
  T? result,
  bool closeOverlays = false,
  bool canPop = true,
  int? index,
}) =>
    Get.maybePop(
        result: result,
        closeOverlays: closeOverlays,
        canPop: canPop,
        id: ControllerStacksService.to.getKeyId(index));

void postListPop([int? index]) {
  final stacks = ControllerStacksService.to;
  if (stacks.length == 0) return;
  if (TabPopupTracker.hasPopup(stacks.getKeyId(index))) {
    postListBack(index: index);
    return;
  }
  stacks.goBack(index);
}

void popAllPopup([int? index]) {
  Get.until((route) {
    if (route is PopupRoute) {
      return false;
    }
    return true;
  }, id: ControllerStacksService.to.getKeyId(index));
}

void openNewTabBackground(PostListController controller) =>
    ControllerStacksService.to.addNewStack(controller);

void openNewTab(PostListController controller) {
  openNewTabBackground(controller);
  PostListPage.pageKey.currentState?.jumpToLast();
}
