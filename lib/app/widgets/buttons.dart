import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../data/services/tag.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/icons.dart';
import '../utils/navigation.dart';
import '../utils/regex.dart';
import '../utils/responsive.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import 'anchored_popover.dart';
import 'dialog.dart';
import 'feed.dart';
import 'history.dart';
import 'listenable.dart';
import 'reference.dart';
import 'size.dart';

class DarkModeButton extends StatelessWidget {
  static const Widget _whiteIcon = Icon(Icons.sunny, color: Colors.white);

  static const Widget _blackIcon =
      Icon(Icons.brightness_3, color: Colors.black);

  const DarkModeButton({super.key});

  void _onTap() {
    final settings = SettingsService.to;

    settings.isDarkMode = !settings.isDarkMode;
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return Obx(() {
      // 确保模式完全改变后再重建
      settings.isDarkModeRx.value;

      return IconButton(
        onPressed: _onTap,
        tooltip: Get.isDarkMode ? '光来！' : '暗来！',
        icon: Get.isDarkMode ? _whiteIcon : _blackIcon,
      );
    });
  }
}

// 修改自官方代码
class _AutocompleteOptions extends StatelessWidget {
  static const double _maxHeight = 200.0;

  const _AutocompleteOptions({
    // ignore: unused_element
    required this.maxWidth,
    required this.options,
    required this.onSelected,
  });

  final double maxWidth;

  final List<String> options;

  final AutocompleteOnSelected<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final highlightIndex = AutocompleteHighlightedOption.of(context);

    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4.0,
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxWidth: maxWidth, maxHeight: _maxHeight),
          child: ListView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            itemCount: options.length,
            itemBuilder: (context, index) {
              final option = options[index];

              return InkWell(
                onTap: () => onSelected(option),
                child: Builder(builder: (context) {
                  final bool highlight = highlightIndex == index;
                  if (highlight) {
                    WidgetsBinding.instance.addPostFrameCallback((timeStamp) =>
                        Scrollable.ensureVisible(context, alignment: 0.5));
                  }

                  return Container(
                    color: highlight ? theme.focusColor : null,
                    padding: const EdgeInsets.all(10.0),
                    child: Text(
                      option,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SearchDialog extends StatelessWidget {
  static const int _searchIndex = 0;

  static const int _postIdIndex = 1;

  static const int _tagIndex = 2;

  final GlobalKey<FormFieldState<String>> _formKey =
      GlobalKey<FormFieldState<String>>();

  final RxInt _index = _postIdIndex.obs;

  final Iterable<String> _allTagsName =
      TagService.to.allTagsData.map((tag) => tag.name.toLowerCase());

  // ignore: unused_element
  _SearchDialog();

  @override
  Widget build(BuildContext context) {
    final tagService = TagService.to;
    String? content;
    double width = 0.0;

    return InputDialog(
      title: const Text('查询'),
      content: Obx(
        () => Row(
          children: [
            DropdownButton<int>(
              value: _index.value,
              underline: const SizedBox.shrink(),
              onChanged: (value) {
                if (value != null) {
                  _index.value = value;
                }
              },
              items: const [
                DropdownMenuItem(
                  value: _searchIndex,
                  enabled: false,
                  child: Tooltip(
                    message: '搜索坏了',
                    child: Text('搜索', style: TextStyle(color: Colors.grey)),
                  ),
                ),
                DropdownMenuItem(
                  value: _postIdIndex,
                  child: Text('串号'),
                ),
                DropdownMenuItem(
                  value: _tagIndex,
                  child: Text('标签'),
                ),
              ],
            ),
            const SizedBox(width: 5.0),
            Flexible(
              child: Autocomplete<String>(
                key: ValueKey<int>(_index.value),
                initialValue: TextEditingValue(text: content ?? ''),
                optionsBuilder: (textEditingValue) {
                  if (_index.value == _tagIndex) {
                    if (textEditingValue.text.isNotEmpty) {
                      final text = textEditingValue.text.toLowerCase();

                      return _allTagsName.where((name) => name.contains(text));
                    } else {
                      return _allTagsName;
                    }
                  }

                  return [];
                },
                fieldViewBuilder: (context, textEditingController, focusNode,
                        onFieldSubmitted) =>
                    ChildSizeNotifier(
                  builder: (context, size, child) {
                    width = size.width;

                    return child!;
                  },
                  child: TextFormField(
                    key: _formKey,
                    controller: textEditingController,
                    focusNode: focusNode,
                    onChanged: (value) => content = value,
                    onFieldSubmitted: (value) => onFieldSubmitted(),
                    onSaved: (newValue) => content = newValue,
                    validator: (value) => (value == null || value.isEmpty)
                        ? '请输入查询内容'
                        : (_index.value == _postIdIndex
                            ? (Regex.getPostId(value) == null
                                ? '请输入串号或串号引用'
                                : null)
                            : (_index.value == _tagIndex
                                ? (!tagService.tagNameExists(value)
                                    ? '标签不存在'
                                    : null)
                                : null)),
                  ),
                ),
                optionsViewBuilder: (context, onSelected, options) =>
                    _AutocompleteOptions(
                  maxWidth: width,
                  options: options.toList(),
                  onSelected: onSelected,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              _formKey.currentState!.save();

              switch (_index.value) {
                case _searchIndex:
                  showToast('暂不支持搜索');

                  return;
                case _postIdIndex:
                  final postId = Regex.getPostId(content!);
                  if (postId != null) {
                    Get.back<bool>(result: true);
                    postListDialog(
                        Center(child: ReferenceCard(postId: postId)));

                    return;
                  } else {
                    showToast('请输入串号');
                  }

                  return;
                case _tagIndex:
                  final tag = tagService.getTagDataFromName(content!);
                  if (tag != null) {
                    Get.back<bool>(result: true);
                    AppRoutes.toTaggedPostList(tagId: tag.id);

                    return;
                  } else {
                    showToast('标签 $content 不存在');
                  }

                  return;
                default:
                  debugPrint('未知的查询选项：${_index.value}');
              }
            }
          },
          child: const Text('查询'),
        ),
      ],
    );
  }
}

class SearchButton extends StatelessWidget {
  final Color? iconColor;

  final EdgeInsetsGeometry? iconPadding;

  final VoidCallback? onTapPrelude;

  final VoidCallback? afterSearch;

  const SearchButton(
      {super.key,
      this.iconColor,
      this.iconPadding,
      this.onTapPrelude,
      this.afterSearch});

  Future<void> _onTap(BuildContext context) async {
    onTapPrelude?.call();

    final hub = DesktopInteractionHub.instance;
    hub.pushQuickEscapeDismiss();
    final bool? result;
    try {
      if (AppResponsive.isWide(context)) {
        result = await showAnchoredPopover<bool>(
          anchorContext: context,
          width: 340.0,
          maxHeight: 280.0,
          placement: PopoverPlacement.below,
          builder: (popoverContext) => _SearchPopoverContent(
            onClose: (v) => Navigator.of(popoverContext).pop(v),
          ),
        );
      } else {
        result = await Get.dialog<bool>(_SearchDialog());
      }
    } finally {
      hub.popQuickEscapeDismiss();
    }
    if (result ?? false) {
      afterSearch?.call();
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
      padding: iconPadding,
      onPressed: () => _onTap(context),
      tooltip: '查询 (Ctrl+K / /)',
      icon: Icon(Icons.search, color: iconColor));
}

/// 供全局快捷键（Ctrl+K / /）直接唤起的快捷查询弹窗
Future<bool?> showQuickSearchDialog() async {
  final hub = DesktopInteractionHub.instance;
  hub.pushQuickEscapeDismiss();
  try {
    return await Get.dialog<bool>(
      Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360.0),
          child: _SearchPopoverContent(
            onClose: (v) => Get.back<bool>(result: v),
          ),
        ),
      ),
    );
  } finally {
    hub.popQuickEscapeDismiss();
  }
}

class _SearchPopoverContent extends StatefulWidget {
  final ValueSetter<bool> onClose;

  const _SearchPopoverContent({required this.onClose});

  @override
  State<_SearchPopoverContent> createState() => _SearchPopoverContentState();
}

class _SearchPopoverContentState extends State<_SearchPopoverContent> {
  static const int _postIdIndex = 1;
  static const int _tagIndex = 2;

  final GlobalKey<FormFieldState<String>> _formKey =
      GlobalKey<FormFieldState<String>>();
  int _index = _postIdIndex;
  String _content = '';
  double _fieldWidth = 220.0;

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _formKey.currentState!.save();

    if (_index == _postIdIndex) {
      final postId = Regex.getPostId(_content);
      if (postId != null) {
        widget.onClose(true);
        postListDialog(Center(child: ReferenceCard(postId: postId)));
      } else {
        showToast('请输入串号');
      }
    } else if (_index == _tagIndex) {
      final tag = TagService.to.getTagDataFromName(_content);
      if (tag != null) {
        widget.onClose(true);
        AppRoutes.toTaggedPostList(tagId: tag.id);
      } else {
        showToast('标签 $_content 不存在');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tagService = TagService.to;
    final allTagNames =
        tagService.allTagsData.map((tag) => tag.name.toLowerCase()).toList();

    return Padding(
      padding: const EdgeInsets.all(14.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '快捷查询',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              SegmentedButton<int>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(value: _postIdIndex, label: Text('串号')),
                  ButtonSegment(value: _tagIndex, label: Text('标签')),
                ],
                selected: {_index},
                onSelectionChanged: (s) => setState(() {
                  _index = s.first;
                  _content = '';
                }),
              ),
            ],
          ),
          const SizedBox(height: 10.0),
          Autocomplete<String>(
            key: ValueKey<int>(_index),
            optionsBuilder: (textEditingValue) {
              if (_index == _tagIndex) {
                if (textEditingValue.text.isNotEmpty) {
                  final q = textEditingValue.text.toLowerCase();
                  return allTagNames.where((name) => name.contains(q));
                }
                return allTagNames;
              }
              return const Iterable<String>.empty();
            },
            fieldViewBuilder: (context, textEditingController, focusNode,
                    onFieldSubmitted) =>
                ChildSizeNotifier(
              builder: (context, size, child) {
                _fieldWidth = size.width;
                return child!;
              },
              child: TextFormField(
                key: _formKey,
                controller: textEditingController,
                focusNode: focusNode,
                autofocus: true,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: _index == _postIdIndex
                      ? '输入串号或 >>No.xxx'
                      : '输入或选择标签名称',
                ),
                onChanged: (v) => _content = v,
                onSaved: (v) => _content = v ?? '',
                onFieldSubmitted: (_) => _submit(),
                validator: (value) => (value == null || value.isEmpty)
                    ? '请输入查询内容'
                    : (_index == _postIdIndex
                        ? (Regex.getPostId(value) == null
                            ? '请输入串号或串号引用'
                            : null)
                        : (!tagService.tagNameExists(value) ? '标签不存在' : null)),
              ),
            ),
            optionsViewBuilder: (context, onSelected, options) =>
                _AutocompleteOptions(
              maxWidth: _fieldWidth,
              options: options.toList(),
              onSelected: (v) {
                _content = v;
                onSelected(v);
              },
            ),
          ),
          const SizedBox(height: 12.0),
          ElevatedButton(
            onPressed: _submit,
            child: const Text('查询'),
          ),
        ],
      ),
    );
  }
}

class SettingsButton extends StatelessWidget {
  final Color? iconColor;

  final EdgeInsetsGeometry? iconPadding;

  final VoidCallback? onTapPrelude;

  const SettingsButton(
      {super.key, this.iconColor, this.iconPadding, this.onTapPrelude});

  void _onTap() {
    onTapPrelude?.call();
    AppRoutes.toSettings();
  }

  @override
  Widget build(BuildContext context) => IconButton(
      padding: iconPadding,
      onPressed: _onTap,
      tooltip: '设置 (Ctrl+,)',
      icon: Icon(Icons.settings, color: iconColor));
}

class HistoryButton extends StatelessWidget {
  final Color? iconColor;

  final EdgeInsetsGeometry? iconPadding;

  final VoidCallback? onTapPrelude;

  final VoidCallback? onTapEnd;

  const HistoryButton(
      {super.key,
      this.iconColor,
      this.iconPadding,
      this.onTapPrelude,
      this.onTapEnd});

  void _openInBackgroundTab() {
    onTapPrelude?.call();
    openNewTabBackground(HistoryController(page: 1));
    showToast('已在新标签页后台打开历史记录页面');
    onTapEnd?.call();
  }

  void _onTap() {
    if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
      _openInBackgroundTab();
      return;
    }
    onTapPrelude?.call();
    AppRoutes.toHistory();
    onTapEnd?.call();
  }

  void _onLongPress() {
    onTapPrelude?.call();

    openNewTab(HistoryController(page: 1));
    showToast('已在新标签页打开历史记录页面');

    onTapEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return Listener(
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.mouse &&
            (event.buttons & kMiddleMouseButton) != 0) {
          _openInBackgroundTab();
        }
      },
      child: ListenBuilder(
        listenable: settings.longPressButtonToOpenNewTabListenable,
        builder: (context, child) => settings.longPressButtonToOpenNewTab
            ? GestureDetector(
                onLongPress: _onLongPress,
                child: IconButton(
                  padding: iconPadding,
                  onPressed: _onTap,
                  icon: Icon(Icons.history, color: iconColor),
                ))
            : IconButton(
                padding: iconPadding,
                onPressed: _onTap,
                tooltip: '历史',
                icon: Icon(Icons.history, color: iconColor)),
      ),
    );
  }
}

class FeedButton extends StatelessWidget {
  final Color? iconColor;

  final EdgeInsetsGeometry? iconPadding;

  final VoidCallback? onTapPrelude;

  final VoidCallback? onTapEnd;

  const FeedButton(
      {super.key,
      this.iconColor,
      this.iconPadding,
      this.onTapPrelude,
      this.onTapEnd});

  void _openInBackgroundTab() {
    onTapPrelude?.call();
    openNewTabBackground(FeedController(page: 1));
    showToast('已在新标签页后台打开订阅/标签页面');
    onTapEnd?.call();
  }

  void _onTap() {
    if (DesktopInteractionHub.isCtrlOrMetaPressed()) {
      _openInBackgroundTab();
      return;
    }
    onTapPrelude?.call();
    AppRoutes.toFeed();
    onTapEnd?.call();
  }

  void _onLongPress() {
    onTapPrelude?.call();

    openNewTab(FeedController(page: 1));
    showToast('已在新标签页打开订阅/标签页面');

    onTapEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return Listener(
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.mouse &&
            (event.buttons & kMiddleMouseButton) != 0) {
          _openInBackgroundTab();
        }
      },
      child: ListenBuilder(
        listenable: settings.longPressButtonToOpenNewTabListenable,
        builder: (context, child) => settings.longPressButtonToOpenNewTab
            ? GestureDetector(
                onLongPress: _onLongPress,
                child: IconButton(
                  padding: iconPadding,
                  onPressed: _onTap,
                  icon: Icon(Icons.rss_feed, color: iconColor),
                ))
            : IconButton(
                padding: iconPadding,
                onPressed: _onTap,
                tooltip: '订阅/标签',
                icon: Icon(Icons.rss_feed, color: iconColor)),
      ),
    );
  }
}

class _SponsorDialog extends StatelessWidget {
  // ignore: unused_element
  const _SponsorDialog();

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.titleMedium;

    return SimpleDialog(
      children: [
        SimpleDialogOption(
          onPressed: () => Get.dialog(const RewardQRCode()),
          child: Text('赞助客户端作者（微信赞赏码）', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () => launchURL(Urls.authorSponsor),
          child: Text('赞助客户端作者（爱发电）', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () => launchURL(Urls.xdnmbSponsor),
          // autocorrect: false
          child: Text('赞助X岛揭示版官方', style: textStyle),
          // autocorrect: true
        ),
      ],
    );
  }
}

class SponsorButton extends StatelessWidget {
  final Color? iconColor;

  final EdgeInsetsGeometry? iconPadding;

  final VoidCallback? onTapPrelude;

  const SponsorButton(
      {super.key, this.iconColor, this.iconPadding, this.onTapPrelude});

  void _onTap(BuildContext context) {
    onTapPrelude?.call();

    if (AppResponsive.isWide(context)) {
      showAnchoredPopover<void>(
        anchorContext: context,
        width: 268.0,
        maxHeight: 220.0,
        placement: PopoverPlacement.above,
        builder: (popoverContext) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.qr_code_2, size: 20.0),
              title: const Text('赞助客户端作者（微信赞赏码）'),
              onTap: () {
                Navigator.of(popoverContext).pop();
                Get.dialog(const RewardQRCode());
              },
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.favorite_outline, size: 20.0),
              title: const Text('赞助客户端作者（爱发电）'),
              onTap: () {
                Navigator.of(popoverContext).pop();
                launchURL(Urls.authorSponsor);
              },
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.public, size: 20.0),
              // autocorrect: false
              title: const Text('赞助X岛揭示版官方'),
              // autocorrect: true
              onTap: () {
                Navigator.of(popoverContext).pop();
                launchURL(Urls.xdnmbSponsor);
              },
            ),
          ],
        ),
      );
      return;
    }

    Get.dialog(const _SponsorDialog());
  }

  @override
  Widget build(BuildContext context) => IconButton(
      padding: iconPadding,
      onPressed: () => _onTap(context),
      tooltip: '赞助',
      icon: Icon(AppIcons.heart, color: iconColor, size: 18.0));
}
