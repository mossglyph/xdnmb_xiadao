import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:screenshot/screenshot.dart';
import 'package:xdnmb_api/xdnmb_api.dart' as xdnmb_api;

import '../data/models/draft.dart';
import '../data/models/emoticon.dart';
import '../data/models/forum.dart';
import '../data/services/draft.dart';
import '../data/services/emoticon.dart';
import '../data/services/forum.dart';
import '../data/services/persistent.dart';
import '../data/services/settings.dart';
import '../data/services/user.dart';
import '../routes/routes.dart';
import '../utils/emoticons.dart';
import '../utils/extensions.dart';
import '../utils/history.dart';
import '../utils/image.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import 'anchored_popover.dart';
import 'dialog.dart';
import 'forum_name.dart';
import 'listenable.dart';
import 'post.dart';
import 'tag.dart';

/// 颜文字插入回调，[offset] 为光标偏移量
typedef ComposerInsertTextCallback = void Function(String text, [int? offset]);

/// Telegram 风格右侧常驻/悬浮发串辅助面板的功能标签
enum ComposerPanelTab {
  emoticons,
  tools,
  drafts,
  cookie,
  forum,
  image,
}

/// 计算多行字符画悬停浮层预览卡片在视口中的安全位置（绝不改变列表布局高度，避免鼠标抖动）
///
/// 优先放在面板左侧与目标卡片垂直对齐；左侧空间不足（如底部抽屉）时放在卡片/面板上方。
Rect computeFloatingPreviewRect({
  required Size viewport,
  required Rect panelRect,
  required Rect itemRect,
  double previewWidth = 280.0,
  double previewHeight = 220.0,
  double margin = 12.0,
  double gap = 10.0,
}) {
  final safeW = min(previewWidth, max(180.0, viewport.width - margin * 2));
  final safeH = min(previewHeight, max(120.0, viewport.height - margin * 2));

  // 1) 优先放在面板左侧（适配右侧常驻面板与双栏发串）
  if (panelRect.left - gap - safeW >= margin) {
    final left = panelRect.left - gap - safeW;
    final top = (itemRect.center.dy - safeH / 2)
        .clamp(margin, max(margin, viewport.height - safeH - margin))
        .toDouble();
    return Rect.fromLTWH(left, top, safeW, safeH);
  }

  // 2) 其次放在面板右侧
  if (panelRect.right + gap + safeW <= viewport.width - margin) {
    final left = panelRect.right + gap;
    final top = (itemRect.center.dy - safeH / 2)
        .clamp(margin, max(margin, viewport.height - safeH - margin))
        .toDouble();
    return Rect.fromLTWH(left, top, safeW, safeH);
  }

  // 3) 再次放在目标卡片上方（适配手机/窄屏底部抽屉）
  final left = (itemRect.center.dx - safeW / 2)
      .clamp(margin, max(margin, viewport.width - safeW - margin))
      .toDouble();
  if (itemRect.top - gap - safeH >= margin) {
    return Rect.fromLTWH(left, itemRect.top - gap - safeH, safeW, safeH);
  }
  if (panelRect.top - gap - safeH >= margin) {
    return Rect.fromLTWH(left, panelRect.top - gap - safeH, safeW, safeH);
  }

  // 4) 兜底放在卡片下方或视口顶端
  final fallbackTop = min(itemRect.bottom + gap, viewport.height - safeH - margin)
      .clamp(margin, max(margin, viewport.height - safeH - margin))
      .toDouble();
  return Rect.fromLTWH(left, fallbackTop, safeW, safeH);
}

/// 颜文字定宽网格中的一个单元格（可跨多列）
class EmoticonGridCell {
  final EmoticonData emoticon;
  final int span;

  const EmoticonGridCell({
    required this.emoticon,
    required this.span,
  });
}

/// 计算每行固定格数（在 348px 侧边栏与 360px 气泡中稳定为每行 3 格，更宽时自动扩到 4~6 格）
int computeEmoticonGridColumns({
  required double availableWidth,
  double minSlotWidth = 96.0,
  double spacing = 6.0,
}) {
  if (availableWidth <= 0) return 2;
  return ((availableWidth + spacing) / (minSlotWidth + spacing))
      .floor()
      .clamp(2, 6);
}

/// 根据文字实际测量宽度计算单个颜文字应占据的列跨度（1 .. columns）
int computeEmoticonGridSpan({
  required double contentWidth,
  required double slotWidth,
  required double spacing,
  required int columns,
}) {
  if (columns <= 1 || slotWidth <= 0) return 1;
  return ((contentWidth + spacing) / (slotWidth + spacing))
      .ceil()
      .clamp(1, columns);
}

/// 将带跨度的颜文字单元格按每行固定 [columns] 格排布成多行；
/// [densePack] 为 true 时遇到当前行剩余格数放不下的宽表情，会向后寻找能填补空位的窄表情，消除行尾零碎留白。
List<List<EmoticonGridCell>> packEmoticonGridRows({
  required List<EmoticonGridCell> cells,
  required int columns,
  bool densePack = true,
}) {
  if (cells.isEmpty) return const <List<EmoticonGridCell>>[];
  final safeCols = max(1, columns);
  final remaining = List<EmoticonGridCell>.from(cells);
  final rows = <List<EmoticonGridCell>>[];

  while (remaining.isNotEmpty) {
    final row = <EmoticonGridCell>[];
    int used = 0;

    while (used < safeCols && remaining.isNotEmpty) {
      final free = safeCols - used;
      final first = remaining.first;
      final firstSpan = first.span.clamp(1, safeCols);

      if (firstSpan <= free) {
        remaining.removeAt(0);
        row.add(EmoticonGridCell(emoticon: first.emoticon, span: firstSpan));
        used += firstSpan;
      } else if (densePack) {
        final fitIndex = remaining.indexWhere(
          (c) => c.span.clamp(1, safeCols) <= free,
        );
        if (fitIndex >= 0) {
          final picked = remaining.removeAt(fitIndex);
          final pickedSpan = picked.span.clamp(1, safeCols);
          row.add(
            EmoticonGridCell(emoticon: picked.emoticon, span: pickedSpan),
          );
          used += pickedSpan;
        } else {
          break;
        }
      } else {
        break;
      }
    }

    if (row.isNotEmpty) {
      rows.add(row);
    } else {
      final forced = remaining.removeAt(0);
      rows.add([EmoticonGridCell(emoticon: forced.emoticon, span: safeCols)]);
    }
  }

  return rows;
}

/// 颜文字与多行字符画分类检索目录（纯数据逻辑，便于单元测试与复用）
abstract class ComposerEmoticonCatalog {
  static bool isAsciiArt(EmoticonData item) => item.text.trim().contains('\n');

  static final List<EmoticonData> _allOfficial = xdnmb_api.Emoticon.list
      .getRange(0, max(0, xdnmb_api.Emoticon.list.length - 3))
      .map((e) => EmoticonData(name: e.name, text: e.text))
      .toList(growable: false);

  /// X 岛官方单行颜文字
  static final List<EmoticonData> classicKaomoji = _allOfficial
      .where((e) => !isAsciiArt(e))
      .toList(growable: false);

  /// 蓝岛扩展单行颜文字
  static final List<EmoticonData> blueIslandKaomoji = blueIslandEmoticons
      .where((e) => !isAsciiArt(e))
      .toList(growable: false);

  /// 官方 + 蓝岛多行字符画（AA）
  static List<EmoticonData> asciiArt({required bool includeBlueIsland}) => [
        ..._allOfficial.where(isAsciiArt),
        if (includeBlueIsland) ...blueIslandEmoticons.where(isAsciiArt),
      ];

  /// 全部内建颜文字与字符画
  static List<EmoticonData> allBuiltIn({required bool includeBlueIsland}) => [
        ...classicKaomoji,
        if (includeBlueIsland) ...blueIslandKaomoji,
        ...asciiArt(includeBlueIsland: includeBlueIsland),
      ];

  /// 将持久化的最近使用内容列表映射为完整的 [EmoticonData]
  static List<EmoticonData> resolveRecent({
    required List<String> recentTexts,
    required Iterable<EmoticonData> customEmoticons,
    required bool includeBlueIsland,
  }) {
    if (recentTexts.isEmpty) return const <EmoticonData>[];
    final lookup = <String, EmoticonData>{};
    for (final e in customEmoticons) {
      lookup.putIfAbsent(e.text, () => e);
    }
    for (final e in allBuiltIn(includeBlueIsland: includeBlueIsland)) {
      lookup.putIfAbsent(e.text, () => e);
    }

    final result = <EmoticonData>[];
    for (final text in recentTexts) {
      final found = lookup[text];
      if (found != null) {
        result.add(found);
      } else if (text.isNotEmpty) {
        final previewName = text.trim().split('\n').first;
        result.add(EmoticonData(
          name: previewName.isNotEmpty ? previewName : text,
          text: text,
        ));
      }
    }
    return result;
  }

  /// 按名称或内容实时模糊检索全部颜文字/字符画/自定义项
  static List<EmoticonData> search({
    required String query,
    required Iterable<EmoticonData> customEmoticons,
    required bool includeBlueIsland,
  }) {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return const <EmoticonData>[];

    final seen = <String>{};
    final result = <EmoticonData>[];
    final candidates = <EmoticonData>[
      ...customEmoticons,
      ...allBuiltIn(includeBlueIsland: includeBlueIsland),
    ];

    for (final item in candidates) {
      if (item.name.toLowerCase().contains(trimmed) ||
          item.text.toLowerCase().contains(trimmed)) {
        if (seen.add(item.text)) {
          result.add(item);
        }
      }
    }
    return result;
  }
}

/// Telegram 风格颜文字 / 字符画 / 自定义表情选择器
///
/// 支持：
/// - 顶部实时搜索过滤
/// - 分类切换：最近 / 颜文字 / 字符画(AA) / 自定义
/// - 单行颜文字自适应流式芯片排布（绝不截断/错行）
/// - 多行字符画仿 Telegram 贴纸卡片预览 + 悬停大图预览
/// - 自定义颜文字内置添加/编辑/复制/删除（免多层弹窗跳转）
class EmoticonPickerView extends StatefulWidget {
  final ComposerInsertTextCallback onInsert;
  final VoidCallback? onInsertSpoiler;
  final VoidCallback? onInsertFullWidthSpace;
  final VoidCallback? onQuickDice;
  final bool showQuickFormatBar;
  final bool compact;

  /// 测试用：覆盖是否展示蓝岛颜文字
  final bool? includeBlueIslandOverride;

  /// 测试用：覆盖自定义颜文字列表
  final List<EmoticonData>? customEmoticonsOverride;

  /// 测试用：覆盖最近使用列表
  final List<String>? recentTextsOverride;

  const EmoticonPickerView({
    super.key,
    required this.onInsert,
    this.onInsertSpoiler,
    this.onInsertFullWidthSpace,
    this.onQuickDice,
    this.showQuickFormatBar = true,
    this.compact = false,
    this.includeBlueIslandOverride,
    this.customEmoticonsOverride,
    this.recentTextsOverride,
  });

  @override
  State<EmoticonPickerView> createState() => _EmoticonPickerViewState();
}

class _EmoticonPickerViewState extends State<EmoticonPickerView> {
  static const int _catRecent = 0;
  static const int _catKaomoji = 1;
  static const int _catAsciiArt = 2;
  static const int _catCustom = 3;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late int _category;
  String _query = '';
  EmoticonData? _hoveredAsciiArt;
  OverlayEntry? _asciiPreviewEntry;
  Timer? _asciiPreviewExitTimer;

  /// 自定义标签内联添加/编辑状态
  bool _editingCustom = false;
  EmoticonData? _editingTarget;
  final GlobalKey<FormState> _customFormKey = GlobalKey<FormState>();
  final TextEditingController _customNameController = TextEditingController();
  final TextEditingController _customTextController = TextEditingController();

  PersistentDataService? get _persistent =>
      Get.isRegistered<PersistentDataService>()
          ? PersistentDataService.to
          : null;

  EmoticonListService? get _emoticonService =>
      Get.isRegistered<EmoticonListService>() ? EmoticonListService.to : null;

  bool get _includeBlueIsland {
    if (widget.includeBlueIslandOverride != null) {
      return widget.includeBlueIslandOverride!;
    }
    if (Get.isRegistered<SettingsService>() &&
        SettingsService.to.isReady.value) {
      return SettingsService.to.addBlueIslandEmoticons;
    }
    return true;
  }

  List<String> get _recentTexts {
    if (widget.recentTextsOverride != null) {
      return widget.recentTextsOverride!;
    }
    final p = _persistent;
    if (p != null && p.isReady.value) {
      return p.recentEmoticons;
    }
    return const <String>[];
  }

  List<EmoticonData> get _customEmoticons {
    if (widget.customEmoticonsOverride != null) {
      return widget.customEmoticonsOverride!;
    }
    final s = _emoticonService;
    if (s != null && s.isReady.value) {
      return s.emoticons.toList(growable: false);
    }
    return const <EmoticonData>[];
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_dismissAsciiPreviewImmediate);
    final p = _persistent;
    final saved = (p != null && p.isReady.value)
        ? p.lastEmoticonCategory.clamp(_catRecent, _catCustom)
        : _catKaomoji;
    // 若保存的是「最近」但当前还没有最近记录，自动切到「颜文字」避免空屏
    _category = (saved == _catRecent && _recentTexts.isEmpty)
        ? _catKaomoji
        : saved;
  }

  @override
  void deactivate() {
    _dismissAsciiPreviewImmediate();
    super.deactivate();
  }

  @override
  void dispose() {
    _dismissAsciiPreviewImmediate();
    _scrollController.removeListener(_dismissAsciiPreviewImmediate);
    _searchController.dispose();
    _scrollController.dispose();
    _customNameController.dispose();
    _customTextController.dispose();
    super.dispose();
  }

  void _dismissAsciiPreviewImmediate() {
    _asciiPreviewExitTimer?.cancel();
    _asciiPreviewExitTimer = null;
    if (_asciiPreviewEntry != null) {
      _asciiPreviewEntry!.remove();
      _asciiPreviewEntry = null;
    }
    if (_hoveredAsciiArt != null) {
      _hoveredAsciiArt = null;
      if (mounted) setState(() {});
    }
  }

  void _showAsciiPreview(BuildContext itemContext, EmoticonData item) {
    _asciiPreviewExitTimer?.cancel();
    _asciiPreviewExitTimer = null;

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    final panelBox = context.findRenderObject() as RenderBox?;
    final itemBox = itemContext.findRenderObject() as RenderBox?;

    if (overlay == null ||
        overlayBox == null ||
        panelBox == null ||
        !panelBox.hasSize ||
        itemBox == null ||
        !itemBox.hasSize) {
      return;
    }

    final panelRect =
        panelBox.localToGlobal(Offset.zero, ancestor: overlayBox) &
            panelBox.size;
    final itemRect =
        itemBox.localToGlobal(Offset.zero, ancestor: overlayBox) & itemBox.size;
    final previewRect = computeFloatingPreviewRect(
      viewport: overlayBox.size,
      panelRect: panelRect,
      itemRect: itemRect,
    );

    _asciiPreviewEntry?.remove();
    _asciiPreviewEntry = OverlayEntry(
      builder: (overlayContext) {
        final theme = Theme.of(overlayContext);
        return IgnorePointer(
          ignoring: true,
          child: Stack(
            children: [
              Positioned(
                left: previewRect.left,
                top: previewRect.top,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: min(200.0, previewRect.width),
                    maxWidth: previewRect.width,
                    maxHeight: previewRect.height,
                  ),
                  child: TelegramPopoverSurface(
                    borderRadius: 12.0,
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.visibility_outlined,
                                size: 14.0,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 6.0),
                              Flexible(
                                child: Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8.0),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.topLeft,
                              child: Text(
                                item.text.trimRight(),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 12.0,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    overlay.insert(_asciiPreviewEntry!);
    if (_hoveredAsciiArt != item) {
      setState(() => _hoveredAsciiArt = item);
    }
  }

  void _scheduleHideAsciiPreview(EmoticonData item) {
    _asciiPreviewExitTimer?.cancel();
    _asciiPreviewExitTimer = Timer(const Duration(milliseconds: 50), () {
      if (_hoveredAsciiArt == item) {
        _dismissAsciiPreviewImmediate();
      }
    });
  }

  void _selectCategory(int index) {
    _dismissAsciiPreviewImmediate();
    setState(() {
      _category = index;
      _editingCustom = false;
      _editingTarget = null;
    });
    final p = _persistent;
    if (p != null && p.isReady.value) {
      p.lastEmoticonCategory = index;
    }
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
  }

  void _handleInsert(EmoticonData emoticon) {
    _dismissAsciiPreviewImmediate();
    final p = _persistent;
    if (p != null && p.isReady.value) {
      p.addRecentEmoticon(emoticon.text);
    }
    widget.onInsert(emoticon.text, emoticon.offset);
  }

  void _startAddOrEditCustom([EmoticonData? target]) {
    setState(() {
      _editingCustom = true;
      _editingTarget = target;
      _customNameController.text = target?.name ?? '';
      _customTextController.text = target?.text ?? '';
    });
  }

  Future<void> _saveCustom() async {
    if (!(_customFormKey.currentState?.validate() ?? false)) return;
    final name = _customNameController.text.trim();
    final text = _customTextController.text;
    final service = _emoticonService;

    if (_editingTarget != null) {
      _editingTarget!.set(name: name, text: text);
      await _editingTarget!.save();
      showToast('修改颜文字 $name 成功');
    } else if (service != null) {
      await service.addEmoticon(EmoticonData(name: name, text: text));
      showToast('添加颜文字 $name 成功');
    }

    if (mounted) {
      setState(() {
        _editingCustom = false;
        _editingTarget = null;
      });
    }
  }

  Widget _buildSearchBar(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fillColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.05);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        10.0,
        widget.compact ? 6.0 : 8.0,
        10.0,
        6.0,
      ),
      child: SizedBox(
        height: 34.0,
        child: TextField(
          controller: _searchController,
          style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
          onChanged: (v) {
            _dismissAsciiPreviewImmediate();
            setState(() => _query = v);
          },
          decoration: InputDecoration(
            hintText: '搜索颜文字、字符画…',
            hintStyle: theme.textTheme.bodySmall?.copyWith(
              color: theme.hintColor,
              fontSize: 13.0,
            ),
            prefixIcon: Icon(Icons.search, size: 17.0, color: theme.hintColor),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 34.0,
              minHeight: 34.0,
            ),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 16.0),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  )
                : null,
            suffixIconConstraints: const BoxConstraints(
              minWidth: 30.0,
              minHeight: 30.0,
            ),
            isDense: true,
            filled: true,
            fillColor: fillColor,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10.0,
              vertical: 6.0,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18.0),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18.0),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18.0),
              borderSide: BorderSide(
                color: theme.colorScheme.primary.withValues(alpha: 0.6),
                width: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryBar(BuildContext context) {
    final theme = Theme.of(context);
    final items = <(int, IconData, String)>[
      (_catRecent, Icons.schedule_rounded, '最近'),
      (_catKaomoji, Icons.sentiment_satisfied_alt_rounded, '颜文字'),
      (_catAsciiArt, Icons.auto_awesome_mosaic_outlined, '字符画'),
      (_catCustom, Icons.star_outline_rounded, '自定义'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(8.0, 0.0, 8.0, 6.0),
      child: Row(
        children: [
          for (final (index, icon, label) in items)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.0),
                child: _CategoryPill(
                  icon: icon,
                  label: label,
                  selected: _category == index,
                  onTap: () => _selectCategory(index),
                  theme: theme,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(
    BuildContext context,
    String title, {
    Widget? trailing,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2.0, 6.0, 2.0, 6.0),
      child: Row(
        children: [
          Text(
            title,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.hintColor,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }

  Widget _buildKaomojiCell(
    BuildContext context,
    EmoticonData emoticon, {
    required double width,
    required double height,
    required TextStyle? textStyle,
    bool isCustom = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final chipBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.035);
    final hoverBg = theme.colorScheme.primary.withValues(
      alpha: isDark ? 0.25 : 0.12,
    );

    return SizedBox(
      width: width,
      height: height,
      child: _HoverableChip(
        backgroundColor: chipBg,
        hoverColor: hoverBg,
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 4.0),
        alignment: Alignment.center,
        onTap: () => _handleInsert(emoticon),
        onLongPress: () async {
          await Clipboard.setData(ClipboardData(text: emoticon.text));
          showToast('已复制 ${emoticon.name}');
        },
        onSecondaryTap: () async {
          await Clipboard.setData(ClipboardData(text: emoticon.text));
          showToast('已复制 ${emoticon.name}');
        },
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                emoticon.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: textStyle,
              ),
            ),
            if (isCustom) ...[
              const SizedBox(width: 4.0),
              InkWell(
                borderRadius: BorderRadius.circular(4.0),
                onTap: () => _startAddOrEditCustom(emoticon),
                child: Padding(
                  padding: const EdgeInsets.all(2.0),
                  child: Icon(Icons.edit_outlined,
                      size: 13.0, color: theme.hintColor),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(4.0),
                onTap: () async {
                  final confirmed = await Get.dialog<bool>(
                    ConfirmCancelDialog(
                      content: '确定删除颜文字 ${emoticon.name}？',
                      onConfirm: () => Get.back<bool>(result: true),
                      onCancel: () => Get.back<bool>(result: false),
                    ),
                  );
                  if (confirmed ?? false) {
                    await emoticon.delete();
                    showToast('删除颜文字 ${emoticon.name} 成功');
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.all(2.0),
                  child: Icon(Icons.close, size: 13.0, color: theme.hintColor),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 固定列宽颜文字网格：每行固定 N 个位置，较宽颜文字自动跨 2~N 格对齐
  Widget _buildKaomojiGrid(
    BuildContext context,
    List<EmoticonData> items, {
    bool isCustom = false,
    bool densePack = true,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: widget.compact ? 13.0 : 13.5,
      height: 1.25,
    );
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    const double spacing = 6.0;
    const double cellHorizontalPadding = 16.0;
    final double cellHeight = widget.compact ? 34.0 : 36.0;
    final double customExtraWidth = isCustom ? 40.0 : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final columns = computeEmoticonGridColumns(
          availableWidth: availableWidth,
          spacing: spacing,
        );
        final slotWidth = max(
          0.0,
          (availableWidth - spacing * (columns - 1) - 0.5) / columns,
        );

        final cells = <EmoticonGridCell>[];
        for (final item in items) {
          final painter = TextPainter(
            text: TextSpan(text: item.name, style: textStyle),
            maxLines: 1,
            textDirection: textDirection,
            textScaler: textScaler,
          )..layout();
          final textWidth = painter.width;
          painter.dispose();
          final neededWidth =
              textWidth + cellHorizontalPadding + customExtraWidth;
          final span = computeEmoticonGridSpan(
            contentWidth: neededWidth,
            slotWidth: slotWidth,
            spacing: spacing,
            columns: columns,
          );
          cells.add(EmoticonGridCell(emoticon: item, span: span));
        }

        final rows = packEmoticonGridRows(
          cells: cells,
          columns: columns,
          densePack: densePack,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int r = 0; r < rows.length; r++) ...[
              if (r > 0) const SizedBox(height: spacing),
              Row(
                children: [
                  for (int c = 0; c < rows[r].length; c++) ...[
                    if (c > 0) const SizedBox(width: spacing),
                    _buildKaomojiCell(
                      context,
                      rows[r][c].emoticon,
                      width: rows[r][c].span * slotWidth +
                          (rows[r][c].span - 1) * spacing,
                      height: cellHeight,
                      textStyle: textStyle,
                      isCustom: isCustom,
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildAsciiArtGrid(
    BuildContext context,
    List<EmoticonData> items, {
    bool isCustom = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.035);
    final borderColor = theme.dividerColor.withValues(alpha: 0.3);

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 290.0 ? 2 : 1;
        const spacing = 8.0;
        final itemWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items)
              SizedBox(
                width: itemWidth,
                child: Builder(
                  builder: (itemContext) => MouseRegion(
                    onEnter: (event) {
                      if (event.kind == PointerDeviceKind.mouse) {
                        _showAsciiPreview(itemContext, item);
                      }
                    },
                    onExit: (event) {
                      if (event.kind == PointerDeviceKind.mouse) {
                        _scheduleHideAsciiPreview(item);
                      }
                    },
                    child: Material(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(10.0),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10.0),
                        onTap: () => _handleInsert(item),
                        onLongPress: () async {
                          await Clipboard.setData(
                              ClipboardData(text: item.text));
                          showToast('已复制 ${item.name}');
                        },
                        child: Container(
                          padding: const EdgeInsets.all(8.0),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10.0),
                            border: Border.all(
                              color: _hoveredAsciiArt == item
                                  ? theme.colorScheme.primary
                                      .withValues(alpha: 0.65)
                                  : borderColor,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (isCustom) ...[
                                    InkWell(
                                      onTap: () => _startAddOrEditCustom(item),
                                      child: Icon(
                                        Icons.edit_outlined,
                                        size: 14.0,
                                        color: theme.hintColor,
                                      ),
                                    ),
                                    const SizedBox(width: 4.0),
                                    InkWell(
                                      onTap: () async {
                                        final confirmed =
                                            await Get.dialog<bool>(
                                          ConfirmCancelDialog(
                                            content:
                                                '确定删除颜文字 ${item.name}？',
                                            onConfirm: () =>
                                                Get.back<bool>(result: true),
                                            onCancel: () =>
                                                Get.back<bool>(result: false),
                                          ),
                                        );
                                        if (confirmed ?? false) {
                                          await item.delete();
                                          showToast(
                                              '删除颜文字 ${item.name} 成功');
                                        }
                                      },
                                      child: Icon(
                                        Icons.delete_outline,
                                        size: 14.0,
                                        color: theme.hintColor,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4.0),
                              SizedBox(
                                height: 54.0,
                                width: double.infinity,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.topLeft,
                                  child: Text(
                                    item.text.trimRight(),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 10.5,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCustomEditor(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fillColor = isDark
        ? AppTheme.editPostFilledColorDark
        : AppTheme.editPostFilledColorLight;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(10.0),
      child: Form(
        key: _customFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.arrow_back, size: 18.0),
                  tooltip: '返回列表',
                  onPressed: () => setState(() {
                    _editingCustom = false;
                    _editingTarget = null;
                  }),
                ),
                Text(
                  _editingTarget != null ? '编辑自定义颜文字' : '新增自定义颜文字',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8.0),
            TextFormField(
              controller: _customNameController,
              decoration: const InputDecoration(
                labelText: '名称',
                isDense: true,
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入颜文字名称' : null,
            ),
            const SizedBox(height: 10.0),
            TextFormField(
              controller: _customTextController,
              maxLines: 6,
              minLines: 4,
              decoration: InputDecoration(
                hintText: '颜文字或字符画内容',
                filled: true,
                fillColor: fillColor,
                contentPadding: const EdgeInsets.all(10.0),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8.0),
                  borderSide: BorderSide.none,
                ),
              ),
              validator: (v) => (v == null || v.isEmpty) ? '请输入颜文字内容' : null,
            ),
            const SizedBox(height: 10.0),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () => _customTextController.insertText('　'),
                  child: const Text('全角空格'),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() {
                    _editingCustom = false;
                    _editingTarget = null;
                  }),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 6.0),
                ElevatedButton(
                  onPressed: _saveCustom,
                  child: Text(_editingTarget != null ? '保存修改' : '添加'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    final customList = _customEmoticons;

    if (_editingCustom) {
      return _buildCustomEditor(context);
    }

    if (_query.trim().isNotEmpty) {
      final matches = ComposerEmoticonCatalog.search(
        query: _query,
        customEmoticons: customList,
        includeBlueIsland: _includeBlueIsland,
      );
      if (matches.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.search_off, size: 32.0, color: theme.hintColor),
                const SizedBox(height: 8.0),
                Text(
                  '未找到匹配的颜文字',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.hintColor),
                ),
              ],
            ),
          ),
        );
      }
      final singleLine =
          matches.where((e) => !ComposerEmoticonCatalog.isAsciiArt(e)).toList();
      final multiLine =
          matches.where(ComposerEmoticonCatalog.isAsciiArt).toList();

      return Scrollbar(
        controller: _scrollController,
        thumbVisibility: true,
        child: ListView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(10.0, 2.0, 10.0, 10.0),
          children: [
            if (singleLine.isNotEmpty) ...[
              _buildSectionTitle(context, '颜文字 (${singleLine.length})'),
              _buildKaomojiGrid(context, singleLine),
            ],
            if (multiLine.isNotEmpty) ...[
              const SizedBox(height: 8.0),
              _buildSectionTitle(context, '字符画 (${multiLine.length})'),
              _buildAsciiArtGrid(context, multiLine),
            ],
          ],
        ),
      );
    }

    switch (_category) {
      case _catRecent:
        final recents = ComposerEmoticonCatalog.resolveRecent(
          recentTexts: _recentTexts,
          customEmoticons: customList,
          includeBlueIsland: _includeBlueIsland,
        );
        if (recents.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.schedule_rounded,
                      size: 32.0, color: theme.hintColor),
                  const SizedBox(height: 8.0),
                  Text(
                    '暂无最近使用的颜文字',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.hintColor),
                  ),
                  const SizedBox(height: 4.0),
                  Text(
                    '点击任意颜文字或字符画即可自动记录在这里',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }
        final recentSingle = recents
            .where((e) => !ComposerEmoticonCatalog.isAsciiArt(e))
            .toList();
        final recentMulti =
            recents.where(ComposerEmoticonCatalog.isAsciiArt).toList();
        return Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(10.0, 2.0, 10.0, 10.0),
            children: [
              _buildSectionTitle(
                context,
                '最近使用 (${recents.length})',
                trailing: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6.0),
                    minimumSize: const Size(0, 24),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    _persistent?.clearRecentEmoticons();
                    setState(() {});
                  },
                  child: const Text('清空', style: TextStyle(fontSize: 12.0)),
                ),
              ),
              if (recentSingle.isNotEmpty)
                _buildKaomojiGrid(
                  context,
                  recentSingle,
                  densePack: false,
                ),
              if (recentMulti.isNotEmpty) ...[
                const SizedBox(height: 8.0),
                _buildAsciiArtGrid(context, recentMulti),
              ],
            ],
          ),
        );

      case _catAsciiArt:
        final arts = ComposerEmoticonCatalog.asciiArt(
          includeBlueIsland: _includeBlueIsland,
        );
        return Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(10.0, 2.0, 10.0, 10.0),
            children: [
              _buildSectionTitle(context, '多行字符画 AA (${arts.length})'),
              _buildAsciiArtGrid(context, arts),
            ],
          ),
        );

      case _catCustom:
        final customSingle = customList
            .where((e) => !ComposerEmoticonCatalog.isAsciiArt(e))
            .toList();
        final customMulti =
            customList.where(ComposerEmoticonCatalog.isAsciiArt).toList();
        return Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(10.0, 2.0, 10.0, 10.0),
            children: [
              _buildSectionTitle(
                context,
                '自定义颜文字 (${customList.length})',
                trailing: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8.0),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.add, size: 16.0),
                  label: const Text('新增', style: TextStyle(fontSize: 12.5)),
                  onPressed: () => _startAddOrEditCustom(),
                ),
              ),
              if (customList.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star_outline_rounded,
                          size: 32.0, color: theme.hintColor),
                      const SizedBox(height: 8.0),
                      Text(
                        '还没有自定义颜文字',
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: theme.hintColor),
                      ),
                      const SizedBox(height: 8.0),
                      OutlinedButton.icon(
                        onPressed: () => _startAddOrEditCustom(),
                        icon: const Icon(Icons.add, size: 16.0),
                        label: const Text('添加第一个自定义颜文字'),
                      ),
                    ],
                  ),
                )
              else ...[
                if (customSingle.isNotEmpty)
                  _buildKaomojiGrid(
                    context,
                    customSingle,
                    isCustom: true,
                  ),
                if (customMulti.isNotEmpty) ...[
                  const SizedBox(height: 8.0),
                  _buildAsciiArtGrid(context, customMulti, isCustom: true),
                ],
              ],
            ],
          ),
        );

      case _catKaomoji:
      default:
        return Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(10.0, 2.0, 10.0, 10.0),
            children: [
              _buildSectionTitle(
                context,
                'X 岛经典 (${ComposerEmoticonCatalog.classicKaomoji.length})',
              ),
              _buildKaomojiGrid(
                context,
                ComposerEmoticonCatalog.classicKaomoji,
              ),
              if (_includeBlueIsland) ...[
                const SizedBox(height: 10.0),
                _buildSectionTitle(
                  context,
                  '蓝岛扩展 (${ComposerEmoticonCatalog.blueIslandKaomoji.length})',
                ),
                _buildKaomojiGrid(
                  context,
                  ComposerEmoticonCatalog.blueIslandKaomoji,
                ),
              ],
            ],
          ),
        );
    }
  }

  Widget _buildQuickFormatBar(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.3)),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _QuickMiniPill(
              label: '防剧透 [h]',
              onTap: widget.onInsertSpoiler ??
                  () => widget.onInsert('[h][/h]', 3),
            ),
            const SizedBox(width: 6.0),
            _QuickMiniPill(
              label: '全角空格',
              onTap: widget.onInsertFullWidthSpace ??
                  () => widget.onInsert('　'),
            ),
            if (widget.onQuickDice != null) ...[
              const SizedBox(width: 6.0),
              _QuickMiniPill(
                label: '🎲 [1,100]',
                onTap: widget.onQuickDice!,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[];
    final p = _persistent;
    if (p != null && p.isReady.value && widget.recentTextsOverride == null) {
      listenables.add(p.recentEmoticonsListenable);
    }
    final e = _emoticonService;
    if (e != null &&
        e.isReady.value &&
        widget.customEmoticonsOverride == null) {
      listenables.add(e.emoticonsListenable);
    }

    Widget buildContent(BuildContext context) => Column(
          children: [
            if (!_editingCustom) _buildSearchBar(context),
            if (!_editingCustom) _buildCategoryBar(context),
            const Divider(height: 1.0, thickness: 0.8),
            Expanded(child: _buildBody(context)),
            if (!_editingCustom && widget.showQuickFormatBar)
              _buildQuickFormatBar(context),
          ],
        );

    if (listenables.isEmpty) {
      return buildContent(context);
    }

    return ListenBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) => buildContent(context),
    );
  }
}

/// 骰子与排版快捷工具面板（替代阻塞式 `_DiceDialog`）
class ComposerToolsPanel extends StatefulWidget {
  final ComposerInsertTextCallback onInsertText;
  final VoidCallback onInsertSpoiler;
  final VoidCallback onInsertFullWidthSpace;
  final int? replyThreadId;
  final VoidCallback? onCompleted;

  const ComposerToolsPanel({
    super.key,
    required this.onInsertText,
    required this.onInsertSpoiler,
    required this.onInsertFullWidthSpace,
    this.replyThreadId,
    this.onCompleted,
  });

  @override
  State<ComposerToolsPanel> createState() => _ComposerToolsPanelState();
}

class _ComposerToolsPanelState extends State<ComposerToolsPanel> {
  static const List<(int, int)> _presets = [
    (1, 6),
    (1, 10),
    (1, 20),
    (1, 100),
    (0, 1),
    (0, 9),
    (1, 2),
    (1, 1000),
  ];

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _lowerController;
  late final TextEditingController _upperController;

  PersistentDataService? get _persistent =>
      Get.isRegistered<PersistentDataService>()
          ? PersistentDataService.to
          : null;

  @override
  void initState() {
    super.initState();
    final p = _persistent;
    final lower = (p != null && p.isReady.value) ? p.diceLower : 1;
    final upper = (p != null && p.isReady.value) ? p.diceUpper : 100;
    _lowerController = TextEditingController(text: '$lower');
    _upperController = TextEditingController(text: '$upper');
  }

  @override
  void dispose() {
    _lowerController.dispose();
    _upperController.dispose();
    super.dispose();
  }

  void _insertPreset(int lower, int upper) {
    final p = _persistent;
    if (p != null && p.isReady.value) {
      p.diceLower = lower;
      p.diceUpper = upper;
    }
    _lowerController.text = '$lower';
    _upperController.text = '$upper';
    setState(() {});
    widget.onInsertText('[$lower,$upper]');
    widget.onCompleted?.call();
  }

  void _insertCustom() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final lower = int.parse(_lowerController.text.trim());
    final upper = int.parse(_upperController.text.trim());
    _insertPreset(lower, upper);
  }

  Widget _stepperRow(String label, TextEditingController controller) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 44.0,
          child: Text(label, style: theme.textTheme.bodySmall),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove_circle_outline, size: 19.0),
          onPressed: () {
            final n = controller.text.trim().tryParseInt();
            if (n != null) {
              controller.text = '${n - 1}';
              setState(() {});
            }
          },
        ),
        Expanded(
          child: TextFormField(
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: 6.0),
            ),
            onChanged: (_) => setState(() {}),
            validator: (v) => v?.trim().tryParseInt() == null ? '数字' : null,
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_circle_outline, size: 19.0),
          onPressed: () {
            final n = controller.text.trim().tryParseInt();
            if (n != null) {
              controller.text = '${n + 1}';
              setState(() {});
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.035);

    return ListView(
      padding: const EdgeInsets.all(12.0),
      children: [
        Text(
          '快捷骰子',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.hintColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8.0),
        Wrap(
          spacing: 6.0,
          runSpacing: 6.0,
          children: [
            for (final (low, high) in _presets)
              _HoverableChip(
                backgroundColor: cardBg,
                hoverColor: theme.colorScheme.primary.withValues(
                  alpha: isDark ? 0.25 : 0.12,
                ),
                onTap: () => _insertPreset(low, high),
                child: Text(
                  '[$low,$high]',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14.0),
        Text(
          '自定义骰子范围',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.hintColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8.0),
        Container(
          padding: const EdgeInsets.all(10.0),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(10.0),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.3),
            ),
          ),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                _stepperRow('下限', _lowerController),
                const SizedBox(height: 4.0),
                _stepperRow('上限', _upperController),
                const SizedBox(height: 10.0),
                Row(
                  children: [
                    Text(
                      '预览：[${_lowerController.text.trim()},${_upperController.text.trim()}]',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.hintColor,
                      ),
                    ),
                    const Spacer(),
                    ElevatedButton(
                      onPressed: _insertCustom,
                      child: const Text('插入骰子'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16.0),
        Text(
          '快捷排版与引用',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.hintColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8.0),
        Wrap(
          spacing: 8.0,
          runSpacing: 8.0,
          children: [
            OutlinedButton.icon(
              onPressed: () {
                widget.onInsertSpoiler();
                widget.onCompleted?.call();
              },
              icon: const Icon(Icons.visibility_off_outlined, size: 16.0),
              label: const Text('防剧透 [h][/h]'),
            ),
            OutlinedButton.icon(
              onPressed: () {
                widget.onInsertFullWidthSpace();
                widget.onCompleted?.call();
              },
              icon: const Icon(Icons.space_bar, size: 16.0),
              label: const Text('全角空格'),
            ),
            if (widget.replyThreadId != null)
              OutlinedButton.icon(
                onPressed: () {
                  widget.onInsertText(
                      '${widget.replyThreadId!.toPostReference()}\n');
                  widget.onCompleted?.call();
                },
                icon: const Icon(Icons.format_quote, size: 16.0),
                label: Text('引用 ${widget.replyThreadId!.toPostNumber()}'),
              ),
          ],
        ),
      ],
    );
  }
}

/// 侧边/悬浮草稿箱面板（免跳转全屏路由即可浏览、载入、追加或转图）
class ComposerDraftsPanel extends StatelessWidget {
  final ValueSetter<PostDraftData> onLoadDraft;
  final ValueSetter<PostDraftData> onAppendDraft;
  final ValueSetter<Uint8List> onDraftImage;
  final VoidCallback onSaveCurrent;

  const ComposerDraftsPanel({
    super.key,
    required this.onLoadDraft,
    required this.onAppendDraft,
    required this.onDraftImage,
    required this.onSaveCurrent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.03);

    if (!Get.isRegistered<PostDraftListService>() ||
        !PostDraftListService.to.isReady.value) {
      return const Center(child: Text('草稿服务未就绪'));
    }

    final drafts = PostDraftListService.to;

    return ListenBuilder(
      listenable: drafts.draftListListenable,
      builder: (context, _) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10.0, 8.0, 10.0, 6.0),
              child: Row(
                children: [
                  Text(
                    '共 ${drafts.length} 条草稿',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.hintColor),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onSaveCurrent,
                    icon: const Icon(Icons.save_outlined, size: 16.0),
                    label: const Text('保存当前', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ),
            const Divider(height: 1.0, thickness: 0.8),
            Expanded(
              child: drafts.length == 0
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_note,
                              size: 36.0, color: theme.hintColor),
                          const SizedBox(height: 8.0),
                          Text(
                            '暂无保存的草稿',
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(color: theme.hintColor),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(10.0),
                      itemCount: drafts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8.0),
                      itemBuilder: (context, index) {
                        final revIndex = drafts.length - index - 1;
                        final draft = drafts.draft(revIndex);
                        if (draft == null) return const SizedBox.shrink();

                        return Container(
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(10.0),
                            border: Border.all(
                              color: theme.dividerColor.withValues(alpha: 0.3),
                            ),
                          ),
                          padding: const EdgeInsets.fromLTRB(
                              10.0, 8.0, 10.0, 6.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (draft.title?.isNotEmpty ?? false)
                                Text(
                                  '标题：${draft.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (draft.name?.isNotEmpty ?? false)
                                Text(
                                  '名称：${draft.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.hintColor,
                                  ),
                                ),
                              if (draft.content?.isNotEmpty ?? false)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2.0),
                                  child: Text(
                                    draft.content!,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium
                                        ?.copyWith(fontSize: 13.0),
                                  ),
                                ),
                              const SizedBox(height: 6.0),
                              Row(
                                children: [
                                  _QuickMiniPill(
                                    label: '载入',
                                    onTap: () => onLoadDraft(draft),
                                  ),
                                  const SizedBox(width: 6.0),
                                  _QuickMiniPill(
                                    label: '追加',
                                    onTap: () => onAppendDraft(draft),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '转为文字长图',
                                    icon: const Icon(Icons.screenshot_outlined,
                                        size: 17.0),
                                    onPressed: () async {
                                      final data = await ScreenshotController()
                                          .captureFromWidget(
                                        Container(
                                          width: 300.0,
                                          color: Colors.white,
                                          child: PostDraft(
                                            title: draft.title,
                                            name: draft.name,
                                            content: draft.content,
                                          ),
                                        ),
                                        context: context,
                                      );
                                      showToast('草稿生成图片成功');
                                      onDraftImage(data);
                                    },
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '删除草稿',
                                    icon: const Icon(Icons.delete_outline,
                                        size: 17.0),
                                    onPressed: () async {
                                      await draft.delete();
                                      showToast('已删除该草稿');
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// 饼干切换面板（替代居中阻塞的 `SimpleDialog`）
class ComposerCookiePanel extends StatefulWidget {
  final int? mainPostId;
  final String? poUserHash;
  final VoidCallback? onSelected;

  const ComposerCookiePanel({
    super.key,
    this.mainPostId,
    this.poUserHash,
    this.onSelected,
  });

  @override
  State<ComposerCookiePanel> createState() => _ComposerCookiePanelState();
}

class _ComposerCookiePanelState extends State<ComposerCookiePanel> {
  static const Duration _recent = Duration(days: 3);
  Future<HashMap<String, int>>? _getReplyCount;

  void _initFuture() {
    _getReplyCount = widget.mainPostId != null
        ? ReplyHistory.getReplyCount(widget.mainPostId!)
        : null;
  }

  @override
  void initState() {
    super.initState();
    _initFuture();
  }

  @override
  void didUpdateWidget(covariant ComposerCookiePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mainPostId != oldWidget.mainPostId) {
      _initFuture();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!Get.isRegistered<UserService>() || !UserService.to.isReady.value) {
      return const Center(child: Text('饼干服务未就绪'));
    }

    final user = UserService.to;
    return FutureBuilder<HashMap<String, int>>(
      future: _getReplyCount,
      builder: (context, snapshot) {
        final now = DateTime.now();
        final map = snapshot.data;

        return ListenBuilder(
          listenable: Listenable.merge([
            user.cookiesListenable,
            user.postCookieListenable,
          ]),
          builder: (context, _) {
            final cookies = user.xdnmbCookies.toList();
            if (cookies.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cookie_outlined,
                        size: 36.0, color: theme.hintColor),
                    const SizedBox(height: 8.0),
                    const Text('尚未领取发串饼干', style: AppTheme.boldRed),
                    const SizedBox(height: 10.0),
                    ElevatedButton(
                      onPressed: () {
                        widget.onSelected?.call();
                        AppRoutes.toUser();
                      },
                      child: const Text('前往饼干管理'),
                    ),
                  ],
                ),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(8.0),
              itemCount: cookies.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4.0),
              itemBuilder: (context, index) {
                final cookie = cookies[index];
                final selected =
                    cookie.userHash == user.postCookie?.userHash;

                return Material(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10.0),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10.0),
                    onTap: () {
                      user.postCookie = cookie.copy();
                      widget.onSelected?.call();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10.0,
                        vertical: 8.0,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 10.0,
                            height: 10.0,
                            decoration: BoxDecoration(
                              color: cookie.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10.0),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Wrap(
                                  spacing: 6.0,
                                  runSpacing: 4.0,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      cookie.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        color: cookie.color,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    if (cookie.name == widget.poUserHash)
                                      Tag(
                                        text: (map != null &&
                                                map.containsKey(
                                                    widget.poUserHash))
                                            ? 'Po・${map[widget.poUserHash]}'
                                            : 'Po',
                                        textStyle: theme.textTheme.bodySmall,
                                      ),
                                    if (cookie.name != widget.poUserHash &&
                                        map != null &&
                                        map.containsKey(cookie.name))
                                      Tag(
                                        text: '回串・${map[cookie.name]}',
                                        textStyle: theme.textTheme.bodySmall,
                                      ),
                                    if (cookie.lastPostTime != null &&
                                        now.difference(cookie.lastPostTime!) <
                                            _recent)
                                      Tag(
                                        text: '最近',
                                        textStyle: theme.textTheme.bodySmall,
                                      ),
                                    if (user.isUserCookieValid &&
                                        cookie.isDeprecated)
                                      Tag(
                                        text: '非登录账号',
                                        textStyle: theme.textTheme.bodySmall,
                                      ),
                                  ],
                                ),
                                if (cookie.note?.isNotEmpty ?? false)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2.0),
                                    child: Text(
                                      cookie.note!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: theme.hintColor),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (selected)
                            Icon(
                              Icons.check_rounded,
                              size: 18.0,
                              color: theme.colorScheme.primary,
                            ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '编辑备注与颜色',
                            icon: Icon(
                              Icons.tune,
                              size: 16.0,
                              color: theme.hintColor,
                            ),
                            onPressed: () => Get.dialog(
                              EditCookieDialog(cookie: cookie, setColor: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

/// 可搜索版块选择面板（时间线发串选版块，替代居中 `SimpleDialog`）
class ComposerForumPanel extends StatefulWidget {
  final int? selectedForumId;
  final ValueSetter<ForumData> onSelect;

  const ComposerForumPanel({
    super.key,
    this.selectedForumId,
    required this.onSelect,
  });

  @override
  State<ComposerForumPanel> createState() => _ComposerForumPanelState();
}

class _ComposerForumPanelState extends State<ComposerForumPanel> {
  final TextEditingController _searchController = TextEditingController();
  final Set<int> _collapsedGroupIds = <int>{};
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final groupColor = isDark ? Colors.red.shade300 : Colors.red.shade700;

    if (!Get.isRegistered<ForumListService>() ||
        !ForumListService.to.isReady.value) {
      return const Center(child: Text('版块列表未就绪'));
    }

    final forumService = ForumListService.to;
    final sections = forumService.groupSectionsFor(
      forumService.forums,
      onlyForum: true,
    );
    final trimmed = _query.trim().toLowerCase();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10.0, 8.0, 10.0, 6.0),
          child: SizedBox(
            height: 34.0,
            child: TextField(
              controller: _searchController,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: '搜索版块名称…',
                isDense: true,
                filled: true,
                fillColor: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.05),
                prefixIcon:
                    Icon(Icons.search, size: 17.0, color: theme.hintColor),
                prefixIconConstraints:
                    const BoxConstraints(minWidth: 34.0, minHeight: 34.0),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 16.0),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10.0,
                  vertical: 6.0,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18.0),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
        const Divider(height: 1.0, thickness: 0.8),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 6.0, horizontal: 8.0),
            children: [
              for (final section in sections) ...[
                () {
                  final filteredForums = trimmed.isEmpty
                      ? section.forums
                      : section.forums.where((f) {
                          final plain =
                              htmlToPlainText(context, f.forumDisplayName)
                                  .toLowerCase();
                          return plain.contains(trimmed) ||
                              f.name.toLowerCase().contains(trimmed);
                        }).toList();
                  if (filteredForums.isEmpty) return const SizedBox.shrink();

                  final collapsed = trimmed.isEmpty &&
                      _collapsedGroupIds.contains(section.group.id);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8.0),
                        onTap: () => setState(() {
                          if (!_collapsedGroupIds.remove(section.group.id)) {
                            _collapsedGroupIds.add(section.group.id);
                          }
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8.0,
                            vertical: 6.0,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: ForumNameText(
                                  forumName: section.group.name,
                                  textStyle: theme.textTheme.bodySmall?.copyWith(
                                    color: groupColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                ),
                              ),
                              Icon(
                                collapsed
                                    ? Icons.chevron_right
                                    : Icons.expand_more,
                                size: 18.0,
                                color: groupColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (!collapsed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6.0),
                          child: Wrap(
                            spacing: 6.0,
                            runSpacing: 6.0,
                            children: [
                              for (final forum in filteredForums)
                                _HoverableChip(
                                  backgroundColor:
                                      forum.id == widget.selectedForumId
                                          ? theme.colorScheme.primary
                                              .withValues(alpha: 0.16)
                                          : (isDark
                                              ? Colors.white
                                                  .withValues(alpha: 0.05)
                                              : Colors.black
                                                  .withValues(alpha: 0.035)),
                                  hoverColor: theme.colorScheme.primary
                                      .withValues(alpha: 0.14),
                                  onTap: () => widget.onSelect(forum),
                                  child: ForumName(
                                    forumId: forum.id,
                                    isTimeline: forum.isTimeline,
                                    textStyle:
                                        theme.textTheme.bodyMedium?.copyWith(
                                      fontSize: 13.0,
                                      fontWeight:
                                          forum.id == widget.selectedForumId
                                              ? FontWeight.w700
                                              : null,
                                    ),
                                    maxLines: 1,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  );
                }(),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 附带图片编辑与水印设置面板（替代隐藏长按触发的多层 `_ImageDialog`）
class ComposerImagePanel extends StatefulWidget {
  final Uint8List? imageData;
  final bool isWatermark;
  final ImageConfig? imageConfig;
  final int? imageWidth;
  final int? imageHeight;
  final ValueSetter<bool> onWatermarkChanged;
  final ValueSetter<ImageConfig?> onImageConfigChanged;
  final VoidCallback onPaint;
  final VoidCallback onRemove;

  const ComposerImagePanel({
    super.key,
    required this.imageData,
    required this.isWatermark,
    required this.imageConfig,
    this.imageWidth,
    this.imageHeight,
    required this.onWatermarkChanged,
    required this.onImageConfigChanged,
    required this.onPaint,
    required this.onRemove,
  });

  @override
  State<ComposerImagePanel> createState() => _ComposerImagePanelState();
}

class _ComposerImagePanelState extends State<ComposerImagePanel> {
  ImageConfig _ensureConfig() {
    if (widget.imageConfig != null) return widget.imageConfig!.copy();
    return ImageConfig(
      width: widget.imageWidth ?? 1920,
      height: widget.imageHeight ?? 1080,
    );
  }

  void _applyConfig(ImageConfig cfg) {
    widget.onImageConfigChanged(cfg.needModified ? cfg : null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cfg = _ensureConfig();

    if (widget.imageData == null) {
      return Center(
        child: Text(
          '当前未附加图片',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(12.0),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10.0),
          child: Container(
            height: 150.0,
            color: Colors.black.withValues(alpha: 0.08),
            alignment: Alignment.center,
            child: Transform(
              alignment: Alignment.center,
              transform: mirrorTransform(cfg.mirror),
              child: Transform.rotate(
                angle: cfg.rotate * pi / 180.0,
                child: Image.memory(widget.imageData!, fit: BoxFit.contain),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10.0),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: widget.onPaint,
                icon: const Icon(Icons.brush_outlined, size: 16.0),
                label: const Text('涂鸦编辑'),
              ),
            ),
            const SizedBox(width: 8.0),
            OutlinedButton.icon(
              onPressed: widget.onRemove,
              icon: const Icon(Icons.delete_outline, size: 16.0),
              label: const Text('移除'),
            ),
          ],
        ),
        const SizedBox(height: 10.0),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('添加水印'),
          value: widget.isWatermark,
          onChanged: widget.onWatermarkChanged,
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('水平镜像'),
          value: cfg.mirror,
          onChanged: (v) {
            cfg.mirror = v;
            _applyConfig(cfg);
          },
        ),
        const SizedBox(height: 6.0),
        Row(
          children: [
            Text('旋转：${cfg.rotate}°', style: theme.textTheme.bodyMedium),
            const Spacer(),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '逆时针 90°',
              icon: const Icon(Icons.rotate_left, size: 20.0),
              onPressed: () {
                cfg.rotate = (cfg.rotate - 90) % 360;
                _applyConfig(cfg);
              },
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '顺时针 90°',
              icon: const Icon(Icons.rotate_right, size: 20.0),
              onPressed: () {
                cfg.rotate = (cfg.rotate + 90) % 360;
                _applyConfig(cfg);
              },
            ),
            if (cfg.rotate != 0)
              TextButton(
                onPressed: () {
                  cfg.rotate = 0;
                  _applyConfig(cfg);
                },
                child: const Text('归零'),
              ),
          ],
        ),
        const SizedBox(height: 6.0),
        Row(
          children: [
            Text('压缩质量', style: theme.textTheme.bodyMedium),
            const Spacer(),
            Text('${cfg.quality}%', style: theme.textTheme.bodySmall),
          ],
        ),
        Slider(
          value: cfg.quality.toDouble().clamp(
                ImageConfig.minQuality.toDouble(),
                ImageConfig.maxQuality.toDouble(),
              ),
          min: ImageConfig.minQuality.toDouble(),
          max: ImageConfig.maxQuality.toDouble(),
          divisions: 20,
          onChanged: (v) {
            cfg.quality = v.round();
            _applyConfig(cfg);
          },
        ),
      ],
    );
  }
}

/// Telegram 风格统一侧边/悬浮发串辅助面板容器
class ComposerSidePanel extends StatelessWidget {
  final ComposerPanelTab activeTab;
  final ValueChanged<ComposerPanelTab> onTabChanged;
  final VoidCallback? onClose;

  final ComposerInsertTextCallback onInsertText;
  final VoidCallback onInsertSpoiler;
  final VoidCallback onInsertFullWidthSpace;

  final int? mainPostId;
  final String? poUserHash;
  final bool showForumTab;
  final int? selectedForumId;
  final ValueSetter<ForumData>? onSelectForum;

  final ValueSetter<PostDraftData>? onLoadDraft;
  final ValueSetter<PostDraftData>? onAppendDraft;
  final ValueSetter<Uint8List>? onDraftImage;
  final VoidCallback? onSaveCurrentDraft;

  final Uint8List? imageData;
  final bool isWatermark;
  final ImageConfig? imageConfig;
  final int? imageWidth;
  final int? imageHeight;
  final ValueSetter<bool>? onWatermarkChanged;
  final ValueSetter<ImageConfig?>? onImageConfigChanged;
  final VoidCallback? onPaintImage;
  final VoidCallback? onRemoveImage;

  /// Popover 模式下选择单次动作（饼干/版块）后自动关闭
  final VoidCallback? onAutoDismiss;
  final bool compact;

  const ComposerSidePanel({
    super.key,
    required this.activeTab,
    required this.onTabChanged,
    this.onClose,
    required this.onInsertText,
    required this.onInsertSpoiler,
    required this.onInsertFullWidthSpace,
    this.mainPostId,
    this.poUserHash,
    this.showForumTab = false,
    this.selectedForumId,
    this.onSelectForum,
    this.onLoadDraft,
    this.onAppendDraft,
    this.onDraftImage,
    this.onSaveCurrentDraft,
    this.imageData,
    this.isWatermark = false,
    this.imageConfig,
    this.imageWidth,
    this.imageHeight,
    this.onWatermarkChanged,
    this.onImageConfigChanged,
    this.onPaintImage,
    this.onRemoveImage,
    this.onAutoDismiss,
    this.compact = false,
  });

  List<(ComposerPanelTab, IconData, String)> _visibleTabs() => [
        (ComposerPanelTab.emoticons, Icons.insert_emoticon_outlined, '表情'),
        (ComposerPanelTab.tools, Icons.casino_outlined, '工具'),
        if (onLoadDraft != null)
          (ComposerPanelTab.drafts, Icons.edit_note_outlined, '草稿'),
        (ComposerPanelTab.cookie, Icons.cookie_outlined, '饼干'),
        if (showForumTab && onSelectForum != null)
          (ComposerPanelTab.forum, Icons.forum_outlined, '版块'),
        if (imageData != null && onWatermarkChanged != null)
          (ComposerPanelTab.image, Icons.tune_outlined, '图片'),
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tabs = _visibleTabs();
    final effectiveTab = tabs.any((t) => t.$1 == activeTab)
        ? activeTab
        : ComposerPanelTab.emoticons;

    return Column(
      children: [
        Container(
          height: 42.0,
          padding: const EdgeInsets.symmetric(horizontal: 6.0),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: theme.dividerColor.withValues(alpha: 0.35),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (tab, icon, label) in tabs)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2.0,
                          vertical: 5.0,
                        ),
                        child: _CategoryPill(
                          icon: icon,
                          label: label,
                          selected: effectiveTab == tab,
                          onTap: () => onTabChanged(tab),
                          theme: theme,
                          horizontalPadding: 9.0,
                        ),
                      ),
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '收起右侧面板',
                  icon: const Icon(Icons.close, size: 18.0),
                  onPressed: onClose,
                ),
            ],
          ),
        ),
        Expanded(
          child: _buildActiveBody(effectiveTab),
        ),
      ],
    );
  }

  Widget _buildActiveBody(ComposerPanelTab tab) {
    switch (tab) {
      case ComposerPanelTab.emoticons:
        return EmoticonPickerView(
          onInsert: onInsertText,
          onInsertSpoiler: onInsertSpoiler,
          onInsertFullWidthSpace: onInsertFullWidthSpace,
          onQuickDice: () => onInsertText('[1,100]'),
          compact: compact,
        );
      case ComposerPanelTab.tools:
        return ComposerToolsPanel(
          onInsertText: onInsertText,
          onInsertSpoiler: onInsertSpoiler,
          onInsertFullWidthSpace: onInsertFullWidthSpace,
          replyThreadId: mainPostId,
          onCompleted: onAutoDismiss,
        );
      case ComposerPanelTab.drafts:
        return ComposerDraftsPanel(
          onLoadDraft: (draft) {
            onLoadDraft?.call(draft);
            onAutoDismiss?.call();
          },
          onAppendDraft: (draft) {
            onAppendDraft?.call(draft);
            onAutoDismiss?.call();
          },
          onDraftImage: (bytes) {
            onDraftImage?.call(bytes);
            onAutoDismiss?.call();
          },
          onSaveCurrent: () => onSaveCurrentDraft?.call(),
        );
      case ComposerPanelTab.cookie:
        return ComposerCookiePanel(
          mainPostId: mainPostId,
          poUserHash: poUserHash,
          onSelected: onAutoDismiss,
        );
      case ComposerPanelTab.forum:
        return ComposerForumPanel(
          selectedForumId: selectedForumId,
          onSelect: (forum) {
            onSelectForum?.call(forum);
            onAutoDismiss?.call();
          },
        );
      case ComposerPanelTab.image:
        return ComposerImagePanel(
          imageData: imageData,
          isWatermark: isWatermark,
          imageConfig: imageConfig,
          imageWidth: imageWidth,
          imageHeight: imageHeight,
          onWatermarkChanged: (v) => onWatermarkChanged?.call(v),
          onImageConfigChanged: (cfg) => onImageConfigChanged?.call(cfg),
          onPaint: () => onPaintImage?.call(),
          onRemove: () {
            onRemoveImage?.call();
            onTabChanged(ComposerPanelTab.emoticons);
          },
        );
    }
  }
}

class _CategoryPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final ThemeData theme;
  final double horizontalPadding;

  const _CategoryPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.theme,
    this.horizontalPadding = 6.0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = theme.brightness == Brightness.dark;
    final primary =
        isDark ? AppTheme.colorDark : theme.colorScheme.primary;
    final bgColor = selected
        ? primary.withValues(alpha: isDark ? 0.22 : 0.14)
        : Colors.transparent;
    final fgColor = selected ? primary : theme.textTheme.bodyMedium?.color;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(8.0),
      child: InkWell(
        borderRadius: BorderRadius.circular(8.0),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 5.0,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15.0, color: fgColor),
              const SizedBox(width: 4.0),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: fgColor,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HoverableChip extends StatefulWidget {
  final Color backgroundColor;
  final Color hoverColor;
  final EdgeInsetsGeometry padding;
  final AlignmentGeometry? alignment;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;
  final Widget child;

  const _HoverableChip({
    required this.backgroundColor,
    required this.hoverColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 9.0, vertical: 6.0),
    this.alignment,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    required this.child,
  });

  @override
  State<_HoverableChip> createState() => _HoverableChipState();
}

class _HoverableChipState extends State<_HoverableChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    Widget content = Padding(
      padding: widget.padding,
      child: widget.child,
    );
    if (widget.alignment != null) {
      content = Align(alignment: widget.alignment!, child: content);
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: _hovered ? widget.hoverColor : widget.backgroundColor,
        borderRadius: BorderRadius.circular(8.0),
        child: InkWell(
          borderRadius: BorderRadius.circular(8.0),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onSecondaryTap,
          child: content,
        ),
      ),
    );
  }
}

class _QuickMiniPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _QuickMiniPill({
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Material(
      color: isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(6.0),
      child: InkWell(
        borderRadius: BorderRadius.circular(6.0),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.0),
          ),
        ),
      ),
    );
  }
}
