import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

import '../../modules/post_list.dart';
import '../../utils/navigation.dart';
import '../../widgets/forum.dart';
import '../../widgets/listenable.dart';
import '../models/controller.dart';
import '../models/hive.dart';
import 'persistent.dart';
import 'settings.dart';
import 'tag.dart';

const int _int16Max = 65535;

int _hiveKey(int keyId, int index) {
  assert(keyId <= _int16Max && index <= _int16Max);

  return keyId << 16 | index;
}

extension _IntExtension on int {
  int get _keyId => this >>> 16;

  int get _index => this & _int16Max;
}

class ControllerData {
  final int key;

  final PostListController controller;

  ControllerData(this.key, this.controller) {
    controller.save = _save;
  }

  void _save() => ControllerStacksService.to._controllerBox
      ?.put(key, PostListControllerData.fromController(controller));

  void _dispose() => controller.dispose();
}

const int _maxHistoryPerTab = 50;
const int _maxClosedTabs = 20;

class _StackData {
  final int keyId;

  final List<ControllerData> controllers;

  /// 当前标签页的前进历史（轻量快照，不常驻旧 Widget 树）
  final List<PostListControllerData> forwardStack = [];

  /// 主从分栏下从左侧列表切换串（A -> B -> C）时保留的上一串历史
  final List<PostListControllerData> splitBackStack = [];

  /// 用来提醒 [_StackData] 的变化
  final Notifier _notifier = Notifier();

  void _notify() => _notifier.notify();

  void _dispose() => _notifier.dispose();

  _StackData(this.keyId, this.controllers);

  void pushForward(PostListControllerData data) {
    forwardStack.add(data);
    if (forwardStack.length > _maxHistoryPerTab) {
      forwardStack.removeAt(0);
    }
  }

  void pushSplitBack(PostListControllerData data) {
    splitBackStack.add(data);
    if (splitBackStack.length > _maxHistoryPerTab) {
      splitBackStack.removeAt(0);
    }
  }
}

class ControllerStacksService extends GetxService {
  static final ControllerStacksService to = Get.find<ControllerStacksService>();

  final bool _enablePersistence;

  ControllerStacksService({bool enablePersistence = true})
      : _enablePersistence = enablePersistence;

  Box<PostListControllerData>? _controllerBox;

  final List<_StackData> _stacks = [];

  /// 最近关闭的标签页快照（用于 Ctrl+Shift+T 恢复）
  final List<List<PostListControllerData>> _closedTabs = [];

  int _currentStackIndex = 0;

  final RxInt _stackListLength = 0.obs;

  int _latestKeyId = -1;

  /// 用来提醒 [ControllerStacksService] 的变化
  final Notifier notifier = Notifier();

  /// 当前界面是否处于宽屏视口（由 PostListView 同步）
  final RxBool isWideViewport = false.obs;

  /// 当前界面是否处于宽屏「主从分栏」激活状态（由 PostListView / SettingsService 同步）
  final RxBool isSplitViewActive = false.obs;

  final RxBool isReady = false.obs;

  void syncLayoutState({
    required bool isWide,
    required int wideLayoutMode,
  }) {
    if (isWideViewport.value != isWide) {
      isWideViewport.value = isWide;
    }
    final nextSplit = isWide && wideLayoutMode == 0;
    if (isSplitViewActive.value && !nextSplit) {
      for (final stack in _stacks) {
        stack.splitBackStack.clear();
      }
    }
    if (isSplitViewActive.value != nextSplit) {
      isSplitViewActive.value = nextSplit;
    }
  }

  void syncWideLayoutMode(int wideLayoutMode) {
    syncLayoutState(
      isWide: isWideViewport.value,
      wideLayoutMode: wideLayoutMode,
    );
  }

  int get index => _currentStackIndex;

  set index(int index) {
    if (index >= 0 && index < _stacks.length) {
      _currentStackIndex = index;
      if (Get.isRegistered<PersistentDataService>() &&
          PersistentDataService.to.isReady.value) {
        PersistentDataService.to.controllerStackListIndex = index;
      }
      _notify();
    } else {
      debugPrint('index out of bounds');
    }
  }

  int get length => _stackListLength.value;

  void _notify() => notifier.notify();

  PostListController getController([int? index]) =>
      _stacks[index ?? this.index].controllers.last.controller;

  PostListController getFirstController([int? index]) =>
      _stacks[index ?? this.index].controllers.first.controller;

  int getKeyId([int? index]) => _stacks[index ?? this.index].keyId;

  int controllersCount([int? index]) =>
      _stacks[index ?? this.index].controllers.length;

  Notifier getStackNotifier([int? index]) =>
      _stacks[index ?? this.index]._notifier;

  List<ControllerData> getControllers([int? index]) =>
      _stacks[index ?? this.index].controllers;

  void pushController(
    PostListController controller, [
    int? index,
    bool clearForward = true,
  ]) {
    index = index ?? this.index;
    if (index >= 0 && index < _stacks.length) {
      final stack = _stacks[index];
      if (clearForward) {
        stack.forwardStack.clear();
      }
      if (!controller.isThreadType) {
        stack.splitBackStack.clear();
      }
      final controllers = stack.controllers;
      final controllerData = ControllerData(
          _hiveKey(stack.keyId, controllers.length), controller);
      controllers.add(controllerData);

      _controllerBox?.put(controllerData.key,
          PostListControllerData.fromController(controller));
      stack._notify();
      _notify();
    } else {
      debugPrint('pushController(): index out of bounds');
    }
  }

  void popController([int? index]) {
    index = index ?? this.index;
    if (index >= 0 && index < _stacks.length) {
      final controllers = _stacks[index].controllers;
      if (controllers.isNotEmpty) {
        final controllerData = controllers.removeLast();
        controllerData._dispose();
        _controllerBox?.delete(controllerData.key);

        _stacks[index]._notify();
        _notify();
      } else {
        debugPrint('popController(): controllers list is empty');
      }
    } else {
      debugPrint('popController(): index out of bounds');
    }
  }

  void addNewStack(PostListController controller) {
    _latestKeyId++;
    final controllerData =
        ControllerData(_hiveKey(_latestKeyId, 0), controller);
    _stacks.add(_StackData(_latestKeyId, [controllerData]));
    _stackListLength.value = _stacks.length;

    _controllerBox?.put(
        controllerData.key, PostListControllerData.fromController(controller));
    _notify();
  }

  void removeStackAt(int index, {bool recordClosed = true}) {
    if (_stacks.length <= 1) {
      debugPrint('removeStackAt(): stacks\' length is less than 2');
    } else if (index >= 0 && index < _stacks.length) {
      final stack = _stacks.removeAt(index);

      if (recordClosed && stack.controllers.isNotEmpty) {
        _closedTabs.add([
          for (final c in stack.controllers)
            PostListControllerData.fromController(c.controller),
        ]);
        if (_closedTabs.length > _maxClosedTabs) {
          _closedTabs.removeAt(0);
        }
      }

      _stackListLength.value = _stacks.length;
      if (this.index > index) {
        this.index -= 1;
      } else if (this.index == index) {
        this.index = min(this.index, _stacks.length - 1);
      }

      for (final contorllerData in stack.controllers) {
        contorllerData._dispose();
        _controllerBox?.delete(contorllerData.key);
      }
      TabPopupTracker.disposeFor(stack.keyId);
      stack._dispose();

      _notify();
    } else {
      debugPrint('removeStackAt(): index out of bounds');
    }
  }

  bool get canReopenClosedTab => _closedTabs.isNotEmpty;

  /// 恢复最近关闭的标签页（Ctrl/Cmd + Shift + T），返回新建标签页下标；无可恢复项返回 null
  int? reopenLastClosedTab() {
    if (_closedTabs.isEmpty) return null;
    final snapshot = _closedTabs.removeLast();
    if (snapshot.isEmpty) return null;

    addNewStack(snapshot.first.toController(true));
    final newIndex = _stacks.length - 1;
    for (int i = 1; i < snapshot.length; i++) {
      pushController(snapshot[i].toController(true), newIndex, false);
    }
    return newIndex;
  }

  void replaceLastController(
    PostListController controller, [
    int? index,
    bool clearForward = true,
  ]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) {
      debugPrint('replaceLastController(): index out of bounds');
      return;
    }
    final stack = _stacks[targetIndex];
    final controllers = stack.controllers;
    if (controllers.isEmpty) {
      pushController(controller, targetIndex, clearForward);
      return;
    }
    if (clearForward) {
      stack.forwardStack.clear();
    }
    if (!controller.isThreadType) {
      stack.splitBackStack.clear();
    }
    final lastIdx = controllers.length - 1;
    final oldData = controllers[lastIdx];
    final newData = ControllerData(oldData.key, controller);
    controllers[lastIdx] = newData;
    oldData._dispose();

    _controllerBox?.put(
      newData.key,
      PostListControllerData.fromController(controller),
    );
    stack._notify();
    _notify();
  }

  /// 在「主从分栏」模式下，将当前标签页的控制器栈拆分为：
  /// - `master`: 最后一个非串详情列表控制器（版块/时间线/订阅/历史/标签列表）及其栈下标
  /// - `details`: 位于 `master` 之后的串详情控制器链（可能为空）
  /// 若整个栈全都是串详情（例如“在新标签页打开串”），则 `master` 为 `null`，`details` 为全部控制器。
  ({
    ControllerData? master,
    int masterIndex,
    List<ControllerData> details,
  }) partitionForSplitView([int? index]) {
    final controllers = getControllers(index);
    if (controllers.isEmpty) {
      return (master: null, masterIndex: -1, details: const <ControllerData>[]);
    }

    int lastNonThreadIdx = -1;
    for (int i = controllers.length - 1; i >= 0; i--) {
      if (!controllers[i].controller.isThreadType) {
        lastNonThreadIdx = i;
        break;
      }
    }

    if (lastNonThreadIdx < 0) {
      return (master: null, masterIndex: -1, details: controllers);
    }

    return (
      master: controllers[lastNonThreadIdx],
      masterIndex: lastNonThreadIdx,
      details: controllers.sublist(lastNonThreadIdx + 1),
    );
  }

  /// 当前分栏右侧正在展示的主串 ID（用于左侧列表高亮当前选中串）
  int? activeDetailThreadId([int? index]) {
    if (!isSplitViewActive.value) return null;
    final part = partitionForSplitView(index);
    if (part.details.isEmpty) return null;
    return part.details.last.controller.id;
  }

  /// 从左侧列表点击打开串：在主从分栏模式下替换右侧已打开的串栈（并记入分栏后退历史，
  /// 使鼠标后退/前进可在连续看过的串 A <-> B <-> C 之间来回切换），保持左侧列表不动；
  /// 在单栏/瀑布流模式下正常压栈。
  void openThreadController(
    PostListController threadController, {
    bool fromList = false,
    int? index,
  }) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return;
    final stack = _stacks[targetIndex];
    if (isSplitViewActive.value && fromList) {
      final part = partitionForSplitView(targetIndex);
      if (part.master != null && part.details.isNotEmpty) {
        final top = part.details.last.controller;
        if (top.postListType == threadController.postListType &&
            top.id == threadController.id) {
          threadController.dispose();
          return;
        }
        for (final item in part.details) {
          stack.pushSplitBack(
            PostListControllerData.fromController(item.controller),
          );
        }
        for (int i = 0; i < part.details.length; i++) {
          popController(targetIndex);
        }
      }
    }
    pushController(threadController, targetIndex);
  }

  bool canPopDetail([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return false;
    final stack = _stacks[targetIndex];
    final part = partitionForSplitView(targetIndex);
    return part.details.length > 1 ||
        (part.details.length == 1 && stack.splitBackStack.isNotEmpty);
  }

  /// 瀑布流 / 单栏模式下手势右滑返回（Navigator.onPopPage）时记录前进历史并弹出顶层控制器
  void recordPopFromGesture([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return;
    final stack = _stacks[targetIndex];
    if (stack.controllers.length > 1) {
      stack.pushForward(
        PostListControllerData.fromController(stack.controllers.last.controller),
      );
      popController(targetIndex);
    }
  }

  bool canGoBack([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return false;
    final stack = _stacks[targetIndex];
    if (isSplitViewActive.value) {
      final part = partitionForSplitView(targetIndex);
      if (part.details.length > 1) return true;
      if (part.details.length == 1) {
        return stack.splitBackStack.isNotEmpty || part.master != null;
      }
      return part.masterIndex > 0;
    }
    return stack.controllers.length > 1;
  }

  bool canGoForward([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return false;
    return _stacks[targetIndex].forwardStack.isNotEmpty;
  }

  /// 浏览器风格后退：弹出当前视图并记录到当前标签页前进栈（支持主从分栏 A <-> B <-> C）。
  bool goBack([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return false;
    final stack = _stacks[targetIndex];

    if (isSplitViewActive.value) {
      final part = partitionForSplitView(targetIndex);
      if (part.details.length > 1) {
        stack.pushForward(
          PostListControllerData.fromController(part.details.last.controller),
        );
        popController(targetIndex);
        return true;
      }
      if (part.details.length == 1) {
        stack.pushForward(
          PostListControllerData.fromController(part.details.last.controller),
        );
        if (stack.splitBackStack.isNotEmpty) {
          final prev = stack.splitBackStack.removeLast();
          replaceLastController(prev.toController(true), targetIndex, false);
          return true;
        }
        if (part.master != null) {
          popController(targetIndex);
          return true;
        }
        stack.forwardStack.removeLast();
        return false;
      }
      if (part.masterIndex > 0 && part.master != null) {
        popMasterController(targetIndex);
        return true;
      }
      return false;
    }

    if (stack.controllers.length > 1) {
      stack.pushForward(
        PostListControllerData.fromController(stack.controllers.last.controller),
      );
      popController(targetIndex);
      return true;
    }
    return false;
  }

  /// 浏览器风格前进：恢复当前标签页最近一次后退离开的视图。
  bool goForward([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return false;
    final stack = _stacks[targetIndex];
    if (stack.forwardStack.isEmpty) return false;

    final nextData = stack.forwardStack.removeLast();
    final nextController = nextData.toController(true);

    if (isSplitViewActive.value && nextController.isThreadType) {
      final part = partitionForSplitView(targetIndex);
      if (part.master != null && part.details.isNotEmpty) {
        stack.pushSplitBack(
          PostListControllerData.fromController(part.details.last.controller),
        );
        replaceLastController(nextController, targetIndex, false);
        return true;
      }
    }

    pushController(nextController, targetIndex, false);
    return true;
  }

  /// 关闭右侧分栏中的所有串详情，回到纯列表状态
  void closeDetailThreads([int? index]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return;
    final stack = _stacks[targetIndex];
    stack.splitBackStack.clear();
    final part = partitionForSplitView(targetIndex);
    if (part.master != null && part.details.isNotEmpty) {
      stack.pushForward(
        PostListControllerData.fromController(part.details.last.controller),
      );
      for (int i = 0; i < part.details.length; i++) {
        popController(targetIndex);
      }
    }
  }

  /// 主从分栏左侧列表存在更早的历史列表页时，回退左侧列表
  void popMasterController([int? index, bool recordForward = true]) {
    final targetIndex = index ?? this.index;
    if (targetIndex < 0 || targetIndex >= _stacks.length) return;
    final stack = _stacks[targetIndex];
    final part = partitionForSplitView(targetIndex);
    if (part.masterIndex > 0) {
      stack.splitBackStack.clear();
      if (recordForward && part.master != null) {
        stack.pushForward(
          PostListControllerData.fromController(part.master!.controller),
        );
      }
      // 先弹出右侧串与当前 master，恢复上一个列表状态
      final countToPop = part.details.length + 1;
      for (int i = 0; i < countToPop; i++) {
        popController(targetIndex);
      }
    }
  }

  /// 根据目标 `PostList` 查找当前标签页内匹配的控制器（适配分栏同时存在版块与串控制器）
  PostListController? findMatchingController(PostList target,
      {int? forumId, int? index}) {
    final controllers = getControllers(index);
    for (int i = controllers.length - 1; i >= 0; i--) {
      final c = controllers[i].controller;
      if (c.postListType == target.postListType) {
        if (c.isTimeline ||
            (c.isForum && c.id == forumId) ||
            (c.isThreadType && c.id == target.id)) {
          return c;
        }
      }
    }
    return null;
  }

  List<int> getControllerKeys() {
    final List<int> list = [];

    for (final stack in _stacks) {
      for (final controller in stack.controllers) {
        list.add(controller.key);
      }
    }

    return list;
  }

  void resetAppBarHeight() {
    for (final stack in _stacks) {
      for (final controller in stack.controllers) {
        controller.controller.appBarHeight = PostListAppBar.height;
      }
    }
  }

  Future<void> _buildStacks() async {
    final settings = SettingsService.to;

    final box = _controllerBox;
    if (settings.isRestoreTabs && box != null && box.isNotEmpty) {
      final map = box.toMap();
      await box.clear();
      final List<int> keys = List.from(map.keys)..sort();
      final Map<int, List<int>> keysMap = {};

      for (final key in keys) {
        final index = key._keyId;
        if (keysMap.containsKey(index)) {
          keysMap[index]!.add(key._index);
        } else {
          keysMap[index] = [key._index];
        }
      }

      for (final entry in keysMap.entries) {
        bool isAdded = false;
        for (final key in entry.value) {
          final controller = map[_hiveKey(entry.key, key)];
          if (controller != null) {
            if (!isAdded) {
              addNewStack(
                  controller.toController(SettingsService.isRestoreForumPage));
              isAdded = true;
            } else {
              pushController(
                  controller.toController(SettingsService.isRestoreForumPage),
                  _stacks.length - 1);
            }
          } else {
            debugPrint('控制器 key 不存在：$entry');
          }
        }
      }

      _currentStackIndex = PersistentDataService.to.controllerStackListIndex;
    } else {
      await box?.clear();
      addNewStack(
          ForumTypeController.fromForumData(forum: settings.initialForum));
    }
  }

  @override
  void onInit() async {
    super.onInit();

    if (!_enablePersistence) {
      isReady.value = true;
      return;
    }

    _controllerBox =
        await Hive.openBox<PostListControllerData>(HiveBoxName.controllers);

    final data = PersistentDataService.to;
    final settings = SettingsService.to;
    final tagService = TagService.to;

    while (!data.isReady.value ||
        !settings.isReady.value ||
        !tagService.isReady.value) {
      debugPrint('等待读取恢复控制器栈相关数据');

      await Future.delayed(const Duration(milliseconds: 100));
    }

    await _buildStacks();

    isReady.value = true;

    debugPrint('读取控制器栈成功');
  }

  @override
  void onClose() async {
    TabPopupTracker.reset();
    notifier.dispose();
    await _controllerBox?.close();
    isReady.value = false;

    super.onClose();
  }
}
