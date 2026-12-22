import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

import '../../modules/post_list.dart';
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
      .put(key, PostListControllerData.fromController(controller));

  void _dispose() => controller.dispose();
}

class _StackData {
  final int keyId;

  final List<ControllerData> controllers;

  /// 用来提醒 [_StackData] 的变化
  final Notifier _notifier = Notifier();

  void _notify() => _notifier.notify();

  void _dispose() => _notifier.dispose();

  _StackData(this.keyId, this.controllers);
}

class ControllerStacksService extends GetxService {
  static final ControllerStacksService to = Get.find<ControllerStacksService>();

  late final Box<PostListControllerData> _controllerBox;

  final List<_StackData> _stacks = [];

  int _currentStackIndex = 0;

  final RxInt _stackListLength = 0.obs;

  int _latestKeyId = -1;

  /// 用来提醒 [ControllerStacksService] 的变化
  final Notifier notifier = Notifier();

  /// 当前界面是否处于宽屏「主从分栏」激活状态（由 PostListView 根据视口与设置同步）
  final RxBool isSplitViewActive = false.obs;

  final RxBool isReady = false.obs;

  int get index => _currentStackIndex;

  set index(int index) {
    if (index >= 0 && index < _stacks.length) {
      _currentStackIndex = index;
      PersistentDataService.to.controllerStackListIndex = index;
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

  void pushController(PostListController controller, [int? index]) {
    index = index ?? this.index;
    if (index >= 0 && index < _stacks.length) {
      final controllers = _stacks[index].controllers;
      final controllerData = ControllerData(
          _hiveKey(_stacks[index].keyId, controllers.length), controller);
      controllers.add(controllerData);

      _controllerBox.put(controllerData.key,
          PostListControllerData.fromController(controller));
      _stacks[index]._notify();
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
        _controllerBox.delete(controllerData.key);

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

    _controllerBox.put(
        controllerData.key, PostListControllerData.fromController(controller));
    _notify();
  }

  void removeStackAt(int index) {
    if (_stacks.length <= 1) {
      debugPrint('removeStackAt(): stacks\' length is less than 2');
    } else if (index >= 0 && index < _stacks.length) {
      final stack = _stacks.removeAt(index);

      _stackListLength.value = _stacks.length;
      if (this.index > index) {
        this.index -= 1;
      } else if (this.index == index) {
        this.index = min(this.index, _stacks.length - 1);
      }

      for (final contorllerData in stack.controllers) {
        contorllerData._dispose();
        _controllerBox.delete(contorllerData.key);
      }
      stack._dispose();

      _notify();
    } else {
      debugPrint('removeStackAt(): index out of bounds');
    }
  }

  void replaceLastController(PostListController controller, [int? index]) {
    popController(index);
    pushController(controller, index);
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

  /// 从左侧列表点击打开串：在主从分栏模式下替换右侧已打开的串栈，保持左侧列表不动；
  /// 在单栏/瀑布流模式下正常压栈。
  void openThreadController(
    PostListController threadController, {
    bool fromList = false,
    int? index,
  }) {
    final targetIndex = index ?? this.index;
    if (isSplitViewActive.value && fromList) {
      final part = partitionForSplitView(targetIndex);
      if (part.master != null && part.details.isNotEmpty) {
        for (int i = 0; i < part.details.length; i++) {
          popController(targetIndex);
        }
      }
    }
    pushController(threadController, targetIndex);
  }

  /// 关闭右侧分栏中的所有串详情，回到纯列表状态
  void closeDetailThreads([int? index]) {
    final targetIndex = index ?? this.index;
    final part = partitionForSplitView(targetIndex);
    if (part.master != null && part.details.isNotEmpty) {
      for (int i = 0; i < part.details.length; i++) {
        popController(targetIndex);
      }
    }
  }

  /// 主从分栏左侧列表存在更早的历史列表页时，回退左侧列表
  void popMasterController([int? index]) {
    final targetIndex = index ?? this.index;
    final part = partitionForSplitView(targetIndex);
    if (part.masterIndex > 0) {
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

    if (settings.isRestoreTabs && _controllerBox.isNotEmpty) {
      final map = _controllerBox.toMap();
      await _controllerBox.clear();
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
      await _controllerBox.clear();
      addNewStack(
          ForumTypeController.fromForumData(forum: settings.initialForum));
    }
  }

  @override
  void onInit() async {
    super.onInit();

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
    notifier.dispose();
    await _controllerBox.close();
    isReady.value = false;

    super.onClose();
  }
}
