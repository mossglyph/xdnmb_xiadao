import 'dart:collection';
import 'dart:math';

import 'package:align_positioned/align_positioned.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/widgets/list_tile.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xdnmb_api/xdnmb_api.dart' as xdnmb_api;

import '../data/models/controller.dart';
import '../data/models/draft.dart';
import '../data/models/forum.dart';
import '../data/models/post.dart';
import '../data/models/reply.dart';
import '../data/services/draft.dart';
import '../data/services/forum.dart';
import '../data/services/image.dart';
import '../data/services/persistent.dart';
import '../data/services/settings.dart';
import '../data/services/stack.dart';
import '../data/services/user.dart';
import '../data/services/xdnmb_client.dart';
import '../modules/edit_post.dart';
import '../modules/image.dart';
import '../modules/paint.dart';
import '../modules/post_list.dart';
import '../routes/routes.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/history.dart';
import '../utils/icons.dart';
import '../utils/image.dart';
import '../utils/padding.dart';
import '../utils/platform_file.dart';
import '../utils/responsive.dart';
import '../utils/text.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import 'anchored_popover.dart';
import 'checkbox.dart';
import 'composer_panel.dart';
import 'desktop_interactions.dart';
import 'dialog.dart';
import 'forum_name.dart';
import 'image.dart';
import 'listenable.dart';
import 'scroll.dart';
import 'size.dart';
import 'tag.dart';
import 'thread.dart';
import 'tooltip.dart';

typedef InsertTextCallback = void Function(String text, [int? offset]);

typedef SetPostListCallback = void Function(
    PostList postList, int? forumId, String? poUserHash);

/// 发串/回串编辑器的承载布局模式
enum EditPostLayoutMode {
  /// 移动端底部抽屉（保留键盘高度自适应）
  bottomSheet,

  /// 宽屏悬浮弹窗（支持 Telegram 风格左右双栏展开）
  wideDialog,

  /// 独立全页编辑（宽屏下左右双栏铺开）
  fullPage,

  /// 主从分栏右侧工作区常驻发新串面板
  dockedPane,
}

class _ForumName extends StatelessWidget {
  final PostListType postListType;

  final int? forumId;

  /// 选取版块时调用，参数是版块数据
  final ValueSetter<ForumData> onSelect;

  /// 若提供，则在点击时间线选版按钮时直接打开侧边/气泡版块选择器
  final ValueSetter<BuildContext>? onOpenForumPicker;

  const _ForumName({
    required this.postListType,
    required this.forumId,
    required this.onSelect,
    this.onOpenForumPicker,
  });

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;

    return ListenBuilder(
      listenable: forums.updateForumNameNotifier,
      builder: (context, child) {
        String? forumName;
        if (forumId != null) {
          forumName = forums.forumName(forumId!);
        }
        forumName ??= '选择版块';

        return postListType.isTimeline
            ? TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  if (onOpenForumPicker != null) {
                    onOpenForumPicker!(context);
                  } else {
                    Get.dialog(
                      SelectForum(
                        isOnlyForum: true,
                        onSelect: (forum) {
                          onSelect(forum);
                          Get.back();
                        },
                      ),
                    );
                  }
                },
                icon: Icon(
                  Icons.forum_outlined,
                  size: 15.0,
                  color: AppTheme.highlightColor,
                ),
                label: ForumNameText(
                  forumName: forumName,
                  textStyle: TextStyle(color: AppTheme.highlightColor),
                  maxLines: 1,
                ),
              )
            : ForumNameText(forumName: forumName, maxLines: 1);
      },
    );
  }
}

class _ReportReasonDialog extends StatelessWidget {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final String? text;

  _ReportReasonDialog({this.text});

  @override
  Widget build(BuildContext context) {
    String? reason;

    return InputDialog(
      content: Form(
        key: _formKey,
        child: TextFormField(
          decoration: const InputDecoration(labelText: '举报理由'),
          initialValue: text,
          autofocus: true,
          onSaved: (newValue) => reason = newValue,
          validator: (value) => (value == null || value.isEmpty)
              ? '请输入举报理由'
              : (xdnmb_api.ReportReason.list
                      .any((reason) => reason.reason == value)
                  ? '举报理由不能与已有的重复'
                  : null),
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              _formKey.currentState!.save();

              Get.back<String>(result: reason);
            }
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _ReportReason extends StatefulWidget {
  final String? reportReason;

  /// 选取举报理由后调用，参数是举报理由
  final ValueSetter<String?> onReportReason;

  const _ReportReason({this.reportReason, required this.onReportReason});

  @override
  State<_ReportReason> createState() => _ReportReasonState();
}

class _ReportReasonState extends State<_ReportReason> {
  String? _userDefined;

  final RxDouble width = 0.0.obs;

  void _setUserDefined() => _userDefined = !xdnmb_api.ReportReason.list
          .any((reason) => reason.reason == widget.reportReason)
      ? widget.reportReason
      : null;

  @override
  void initState() {
    super.initState();
    _setUserDefined();
  }

  @override
  void didUpdateWidget(covariant _ReportReason oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reportReason != oldWidget.reportReason) {
      _setUserDefined();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ChildSizeNotifier(builder: (context, size, child) {
            WidgetsBinding.instance
                .addPostFrameCallback((timeStamp) => width.value = size.width);

            return const Text('举报理由：');
          }),
          DropdownButton<String>(
            value: widget.reportReason,
            style: Theme.of(context).textTheme.bodyMedium,
            onChanged: (value) {
              if (value?.isNotEmpty ?? false) {
                widget.onReportReason(value);
              }
            },
            items: [
              for (final reason in xdnmb_api.ReportReason.list)
                DropdownMenuItem<String>(
                  value: reason.text,
                  child: Text(reason.reason),
                ),
              DropdownMenuItem<String>(
                value: _userDefined ?? '',
                onTap: () {
                  WidgetsBinding.instance
                      .addPostFrameCallback((timeStamp) async {
                    final reason = await Get.dialog<String>(
                        _ReportReasonDialog(text: _userDefined));
                    if (reason?.isNotEmpty ?? false) {
                      widget.onReportReason(reason);
                    }
                  });
                },
                child: Obx(
                  () => ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: max(
                        width.value > 0
                            ? constraints.maxWidth - width.value - 50
                            : constraints.maxWidth - 120,
                        0.0,
                      ),
                    ),
                    child: Text(
                      _userDefined ?? '自定义',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImageDialog extends StatelessWidget {
  final RxBool isWatermark;

  final Rx<ImageConfig> imageConfig;

  final ValueSetter<bool> onWatermark;

  final ValueSetter<ImageConfig?> onImageConfig;

  _ImageDialog({
    required bool isWatermark,
    required ImageConfig imageConfig,
    required this.onWatermark,
    required this.onImageConfig,
  })  : isWatermark = isWatermark.obs,
        imageConfig = imageConfig.obs;

  @override
  Widget build(BuildContext context) => Obx(() => ConfirmCancelDialog(
        contentWidget: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TightCheckboxListTile(
              title: const Text('水印'),
              value: isWatermark.value,
              onChanged: (isWatermark) {
                if (isWatermark != null) {
                  this.isWatermark.value = isWatermark;
                }
              },
            ),
            TightListTile(
              title: const Text('压缩图片的最小宽度'),
              trailing: Text('${imageConfig.value.minWidth}'),
              onTap: () async {
                final width = await Get.dialog<int>(NumRangeDialog<int>(
                  text: '宽度',
                  initialValue: imageConfig.value.minWidth,
                  min: 1,
                  max: imageConfig.value.width,
                ));

                if (width != null) {
                  imageConfig.value.minWidth = width;
                  imageConfig.refresh();
                }
              },
            ),
            TightListTile(
              title: const Text('压缩图片的最小高度'),
              trailing: Text('${imageConfig.value.minHeight}'),
              onTap: () async {
                final height = await Get.dialog<int>(NumRangeDialog<int>(
                  text: '高度',
                  initialValue: imageConfig.value.minHeight,
                  min: 1,
                  max: imageConfig.value.height,
                ));

                if (height != null) {
                  imageConfig.value.minHeight = height;
                  imageConfig.refresh();
                }
              },
            ),
            TightListTile(
              title: const Text('压缩图片的质量'),
              trailing: Text('${imageConfig.value.quality}'),
              onTap: () async {
                final quality = await Get.dialog<int>(NumRangeDialog<int>(
                  text: '质量',
                  initialValue: imageConfig.value.quality,
                  min: ImageConfig.minQuality,
                  max: ImageConfig.maxQuality,
                ));

                if (quality != null) {
                  imageConfig.value.quality = quality;
                  imageConfig.refresh();
                }
              },
            ),
            TightListTile(
              title: const Text('图片顺时针旋转的角度'),
              trailing: Text('${imageConfig.value.rotate}'),
              onTap: () async {
                final rotate = await Get.dialog<int>(NumRangeDialog<int>(
                  text: '旋转角度',
                  initialValue: imageConfig.value.rotate,
                  min: -ImageConfig.rotateCycle,
                  max: ImageConfig.rotateCycle,
                ));

                if (rotate != null) {
                  imageConfig.value.rotate = rotate;
                  imageConfig.refresh();
                }
              },
            ),
            TightCheckboxListTile(
              title: const Text('镜像图片'),
              value: imageConfig.value.mirror,
              onChanged: (toMirror) {
                if (toMirror != null) {
                  imageConfig.value.mirror = toMirror;
                  imageConfig.refresh();
                }
              },
            ),
          ],
        ),
        onConfirm: () {
          onWatermark(isWatermark.value);
          if (imageConfig.value.needModified) {
            onImageConfig(imageConfig.value);
          } else {
            onImageConfig(null);
          }

          Get.back();
        },
        onCancel: Get.back,
      ));
}

class _Image extends StatefulWidget {
  final double maxWidth;

  final double maxHeight;

  final String? imagePath;

  final Uint8List? imageData;

  final bool isWatermark;

  final ImageConfig? imageConfig;

  final VoidCallback onCancel;

  final ValueSetter<bool> onWatermark;

  final ValueSetter<ImageConfig?> onImageConfig;

  final ValueSetter<Uint8List> onLoadImageFile;

  final ValueSetter<Uint8List> onPaintImage;

  final void Function(int width, int height)? onImageDimensions;

  final ValueSetter<BuildContext>? onOpenImageSettings;

  const _Image({
    required this.maxWidth,
    required this.maxHeight,
    this.imagePath,
    this.imageData,
    required this.isWatermark,
    this.imageConfig,
    required this.onCancel,
    required this.onWatermark,
    required this.onImageConfig,
    required this.onLoadImageFile,
    required this.onPaintImage,
    this.onImageDimensions,
    this.onOpenImageSettings,
  }) : assert(imagePath != null || imageData != null);

  @override
  State<_Image> createState() => _ImageState();
}

class _ImageState extends State<_Image> {
  static final UniqueKey _imageHeroTag = UniqueKey();

  Future<Uint8List>? _readImageFile;

  MemoryImage? _imageProvider;

  ImageStream? _imageStream;

  ImageStreamListener? _imageStreamListener;

  int? _imageWidth;

  int? _imageHeight;

  void _getImageSize(ImageInfo image, bool synchronousCall) {
    final w = image.image.width;
    final h = image.image.height;
    if (_imageWidth != w || _imageHeight != h) {
      _imageWidth = w;
      _imageHeight = h;
      widget.onImageDimensions?.call(w, h);
    }
  }

  void _setReadImageFile() => _readImageFile = widget.imageData == null
      ? readLocalFileBytes(widget.imagePath!)
      : null;

  Widget _memoryImage(Uint8List imageData) {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    _imageProvider = MemoryImage(imageData);
    _imageStream = _imageProvider!.resolve(const ImageConfiguration());
    _imageStreamListener = ImageStreamListener(_getImageSize);
    _imageStream!.addListener(_imageStreamListener!);

    return Image(
      image: _imageProvider!,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) =>
          loadingImageErrorBuilder(context, widget.imagePath, error),
    );
  }

  Widget _fileImage() => FutureBuilder<Uint8List>(
        future: _readImageFile!,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasError) {
            showToast('读取图片出错：${snapshot.error!}');
          }

          if (snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData) {
            WidgetsBinding.instance.addPostFrameCallback(
                (timeStamp) => widget.onLoadImageFile(snapshot.data!));

            return _memoryImage(snapshot.data!);
          }

          return const SizedBox.shrink();
        },
      );

  @override
  void initState() {
    super.initState();
    _setReadImageFile();
  }

  @override
  void didUpdateWidget(covariant _Image oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.imageData != oldWidget.imageData ||
        widget.imagePath != oldWidget.imagePath) {
      _setReadImageFile();

      if (_imageStream != null && _imageStreamListener != null) {
        _imageStream!.removeListener(_imageStreamListener!);
      }
      _imageProvider = null;
      _imageStream = null;
      _imageStreamListener = null;
      _imageWidth = null;
      _imageHeight = null;
    }
  }

  @override
  void dispose() {
    if (_imageStream != null && _imageStreamListener != null) {
      _imageStream!.removeListener(_imageStreamListener!);
    }
    super.dispose();
  }

  void _openSettings(BuildContext context) {
    if (widget.onOpenImageSettings != null) {
      widget.onOpenImageSettings!(context);
      return;
    }
    if (_imageWidth != null && _imageHeight != null) {
      Get.dialog(_ImageDialog(
        isWatermark: widget.isWatermark,
        imageConfig: widget.imageConfig?.copy() ??
            ImageConfig(width: _imageWidth!, height: _imageHeight!),
        onWatermark: widget.onWatermark,
        onImageConfig: widget.onImageConfig,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final minWidth = min(ThumbImage.minWidth, widget.maxWidth);
    final minHeight = min(ThumbImage.minHeight, widget.maxHeight);

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: minWidth,
        maxWidth: widget.maxWidth.clamp(minWidth, ThumbImage.maxWidth),
        minHeight: minHeight,
        maxHeight: widget.maxHeight.clamp(minHeight, ThumbImage.maxHeight),
      ),
      child: AlignPositioned.relative(
        alignment: Alignment.topRight,
        container: GestureDetector(
          onTap: widget.imageData != null
              ? () async {
                  final result = await AppRoutes.toImage(ImageController(
                    heroTag: _imageHeroTag,
                    imageData: widget.imageData,
                    canReturnImageData: true,
                  ));
                  if (result is Uint8List) {
                    widget.onPaintImage(result);
                  }
                }
              : null,
          onLongPress: () => _openSettings(context),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8.0),
            child: Hero(
              tag: _imageHeroTag,
              transitionOnUserGestures: true,
              child: widget.imageData != null
                  ? _memoryImage(widget.imageData!)
                  : _fileImage(),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Builder(
                builder: (btnContext) => _CircleOverlayButton(
                  tooltip: '图片水印与压缩设置',
                  icon: Icons.tune,
                  onTap: () => _openSettings(btnContext),
                ),
              ),
              const SizedBox(width: 4.0),
              _CircleOverlayButton(
                tooltip: '移除图片',
                icon: Icons.close,
                onTap: widget.onCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleOverlayButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  const _CircleOverlayButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.62),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(4.0),
            child: Icon(icon, size: 15.0, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _AttachDeviceInfo extends StatelessWidget {
  final bool isChecked;

  final ValueChanged<bool> onCheck;

  const _AttachDeviceInfo({required this.isChecked, required this.onCheck});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          AppCheckbox(
            value: isChecked,
            onChanged: (value) {
              if (value != null) {
                onCheck(value);
              }
            },
          ),
          const Flexible(child: Text('附加应用和设备信息')),
          const SizedBox(width: 5),
          const QuestionTooltip(message: '提供这些信息以便开发者更好地解决问题'),
        ],
      );
}

class _DiceDialog extends StatefulWidget {
  final InsertTextCallback onDice;

  const _DiceDialog({required this.onDice});

  @override
  State<_DiceDialog> createState() => _DiceDialogState();
}

class _DiceDialogState extends State<_DiceDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _lowerController;

  late final TextEditingController _upperController;

  @override
  void initState() {
    super.initState();
    final data = PersistentDataService.to;
    _lowerController = TextEditingController(text: '${data.diceLower}');
    _upperController = TextEditingController(text: '${data.diceUpper}');
  }

  @override
  void dispose() {
    _lowerController.dispose();
    _upperController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InputDialog(
        title: const Text('骰子范围'),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Flexible(
                    child: IconButton(
                      onPressed: () {
                        final number = _lowerController.text.tryParseInt();
                        if (number != null) {
                          _lowerController.text = '${number - 1}';
                        }
                      },
                      icon: const Icon(Icons.chevron_left),
                    ),
                  ),
                  Flexible(
                    child: SizedBox(
                      width: 80,
                      child: TextFormField(
                        controller: _lowerController,
                        decoration: const InputDecoration(hintText: '下限'),
                        textAlign: TextAlign.center,
                        keyboardType:
                            const TextInputType.numberWithOptions(signed: true),
                        validator: (value) =>
                            value.tryParseInt() == null ? '请输入数字' : null,
                      ),
                    ),
                  ),
                  Flexible(
                    child: IconButton(
                      onPressed: () {
                        final number = _lowerController.text.tryParseInt();
                        if (number != null) {
                          _lowerController.text = '${number + 1}';
                        }
                      },
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10.0),
              const Text('|'),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Flexible(
                    child: IconButton(
                      onPressed: () {
                        final number = _upperController.text.tryParseInt();
                        if (number != null) {
                          _upperController.text = '${number - 1}';
                        }
                      },
                      icon: const Icon(Icons.chevron_left),
                    ),
                  ),
                  Flexible(
                    child: SizedBox(
                      width: 80,
                      child: TextFormField(
                        controller: _upperController,
                        decoration: const InputDecoration(hintText: '上限'),
                        textAlign: TextAlign.center,
                        keyboardType:
                            const TextInputType.numberWithOptions(signed: true),
                        validator: (value) =>
                            value.tryParseInt() == null ? '请输入数字' : null,
                      ),
                    ),
                  ),
                  Flexible(
                    child: IconButton(
                      onPressed: () {
                        final number = _upperController.text.tryParseInt();
                        if (number != null) {
                          _upperController.text = '${number + 1}';
                        }
                      },
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              if (_formKey.currentState!.validate()) {
                final data = PersistentDataService.to;
                data.diceLower = int.parse(_lowerController.text);
                data.diceUpper = int.parse(_upperController.text);

                widget.onDice(
                    '[${_lowerController.text},${_upperController.text}]');
                Get.back();
              }
            },
            child: const Text('确定'),
          ),
        ],
      );
}

class _CookieList extends StatefulWidget {
  final int? mainPostId;

  final String? poUserHash;

  const _CookieList({this.mainPostId, this.poUserHash});

  @override
  State<_CookieList> createState() => _CookieListState();
}

class _CookieListState extends State<_CookieList> {
  static const Duration _recent = Duration(days: 3);

  late Future<HashMap<String, int>>? _getReplyCount;

  void _setGetReplyCount() => _getReplyCount = widget.mainPostId != null
      ? ReplyHistory.getReplyCount(widget.mainPostId!)
      : null;

  @override
  void initState() {
    super.initState();
    _setGetReplyCount();
  }

  @override
  void didUpdateWidget(covariant _CookieList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mainPostId != oldWidget.mainPostId) {
      _setGetReplyCount();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = UserService.to;
    final theme = Theme.of(context);

    return FutureBuilder<HashMap<String, int>>(
      future: _getReplyCount,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasError) {
          showToast('获取历史回串记录出现错误：${snapshot.error}');
        }

        final now = DateTime.now();
        final map = snapshot.data;

        return ListenBuilder(
          listenable: user.cookiesListenable,
          builder: (context, child) => SimpleDialog(
            title: const Text('选择饼干'),
            children: [
              for (final cookie in user.xdnmbCookies)
                ListTile(
                  tileColor: cookie.userHash == user.postCookie?.userHash
                      ? theme.focusColor
                      : null,
                  title: Wrap(
                    spacing: 10.0,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(cookie.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: cookie.color)),
                      if (cookie.name == widget.poUserHash)
                        Tag(
                            text: (snapshot.connectionState ==
                                        ConnectionState.done &&
                                    map != null &&
                                    map.containsKey(widget.poUserHash))
                                ? 'Po・${map[widget.poUserHash]}'
                                : 'Po',
                            textStyle: theme.textTheme.bodySmall),
                      if (cookie.name != widget.poUserHash &&
                          snapshot.connectionState == ConnectionState.done &&
                          map != null &&
                          map.containsKey(cookie.name))
                        Tag(
                            text: '回串・${map[cookie.name]}',
                            textStyle: theme.textTheme.bodySmall),
                      if (cookie.lastPostTime != null &&
                          now.difference(cookie.lastPostTime!) < _recent)
                        Tag(text: '最近使用', textStyle: theme.textTheme.bodySmall),
                      if (user.isUserCookieValid && cookie.isDeprecated)
                        Tag(
                          text: '非登陆帐号饼干',
                          textStyle: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                  subtitle: (cookie.note?.isNotEmpty ?? false)
                      ? Text(cookie.note!,
                          maxLines: 1, overflow: TextOverflow.ellipsis)
                      : null,
                  onTap: () {
                    user.postCookie = cookie.copy();
                    Get.back<bool>(result: true);
                  },
                  onLongPress: () => Get.dialog(SimpleDialog(
                    children: [EditCookieNote(cookie), SetCookieColor(cookie)],
                  )),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CookieButton extends StatelessWidget {
  final int? mainPostId;
  final String? poUserHash;
  final bool isHighlighted;
  final ValueSetter<BuildContext>? onOpenCookiePicker;

  const _CookieButton({
    this.mainPostId,
    this.poUserHash,
    this.isHighlighted = false,
    this.onOpenCookiePicker,
  });

  @override
  Widget build(BuildContext context) {
    final user = UserService.to;
    final theme = Theme.of(context);
    final size = getTextSize(context, '啊啊啊啊啊啊啊', theme.textTheme.bodyMedium);

    return user.hasPostCookie
        ? ListenBuilder(
            listenable: user.postCookieListenable,
            builder: (context, child) {
              final cookie = user.postCookie!;
              return TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: isHighlighted
                      ? theme.colorScheme.primary.withValues(alpha: 0.14)
                      : null,
                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () {
                  if (onOpenCookiePicker != null) {
                    onOpenCookiePicker!(context);
                  } else {
                    Get.dialog(_CookieList(
                      mainPostId: mainPostId,
                      poUserHash: poUserHash,
                    ));
                  }
                },
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: size.width),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7.0,
                        height: 7.0,
                        decoration: BoxDecoration(
                          color: cookie.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5.0),
                      Flexible(
                        child: Text(
                          cookie.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          )
        : TextButton(
            onPressed: () => AppRoutes.toUser(),
            child: const Text(
              '没有饼干',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.boldRed,
            ),
          );
  }
}

/// 统一的发串/回串提交逻辑（同时服务于弹窗、全页、右侧常驻发新串与行内回复条）
class _PostSubmitter {
  static const Duration _difference = Duration(seconds: 120);

  static Future<xdnmb_api.LastPost?> _getLastPost(String cookie) async {
    try {
      return await XdnmbClientService.to.client.getLastPost(cookie: cookie);
    } catch (e) {
      debugPrint('获取发布的新串数据出错：$e');
      return null;
    }
  }

  static Future<void> _savePost(PostData post, String cookie) async {
    debugPrint('开始获取发布的新串数据');
    try {
      final id = await PostHistory.savePostData(post);
      final lastPost = await _getLastPost(cookie);

      if (lastPost != null &&
          lastPost.mainPostId == null &&
          lastPost.userHash == post.userHash) {
        await PostHistory.updatePostData(id, lastPost);
      } else {
        final forumThreads = await XdnmbClientService.to.client
            .getForum(post.forumId, cookie: cookie);
        final threads = forumThreads.where((thread) =>
            thread.mainPost.userHash == post.userHash &&
            thread.mainPost.postTime.difference(post.postTime).abs() <
                _difference);
        if (threads.isNotEmpty) {
          await PostHistory.updatePostData(id, threads.first.mainPost);
        } else {
          showToast('获取发布的新串数据失败');
        }
      }
      debugPrint('获取发布的新串数据成功');
    } catch (e) {
      showToast('获取发布的新串数据出错：${exceptionMessage(e)}');
    }
  }

  static Future<bool> _getPost({
    required int id,
    required ReplyData reply,
    required int page,
    required String cookie,
  }) async {
    final thread = await XdnmbClientService.to.client
        .getThread(reply.mainPostId, page: page, cookie: cookie);
    final posts = thread.replies.where((post) =>
        post.userHash == reply.userHash &&
        (post.postTime.difference(reply.postTime).abs() < _difference));
    if (posts.isNotEmpty) {
      return await ReplyHistory.updateReplyData(
          id: id, post: posts.last, page: page);
    }
    return false;
  }

  static Future<bool> _getPostPage({
    required int id,
    required xdnmb_api.LastPost lastPost,
    required int page,
    required String cookie,
  }) async {
    final thread = await XdnmbClientService.to.client
        .getThread(lastPost.mainPostId!, page: page, cookie: cookie);
    final posts = thread.replies.where((post) => post.id == lastPost.id);
    if (posts.isNotEmpty) {
      if (posts.length > 1) {
        debugPrint('postId 出现重复');
      }
      return await ReplyHistory.updateReplyData(
          id: id, post: posts.last, page: page);
    }
    return false;
  }

  static Future<void> _saveReply(ReplyData reply, String cookie) async {
    debugPrint('开始获取回串数据');
    final client = XdnmbClientService.to.client;

    try {
      final id = await ReplyHistory.saveReplyData(reply);
      final lastPost = await _getLastPost(cookie);
      if (lastPost != null &&
          lastPost.mainPostId == reply.mainPostId &&
          lastPost.userHash == reply.userHash) {
        await ReplyHistory.updateReplyData(id: id, post: lastPost);
        final thread = await client.getThread(reply.mainPostId, cookie: cookie);
        final maxPage = thread.maxPage;

        if (!await _getPostPage(
            id: id, lastPost: lastPost, page: maxPage, cookie: cookie)) {
          if (maxPage > 1) {
            if (!await _getPostPage(
                id: id,
                lastPost: lastPost,
                page: maxPage - 1,
                cookie: cookie)) {
              showToast('获取回串数据失败');
            }
          } else {
            showToast('获取回串数据失败');
          }
        }
      } else {
        final thread = await client.getThread(reply.mainPostId, cookie: cookie);
        final maxPage = thread.maxPage;

        if (!await _getPost(
            id: id, reply: reply, page: maxPage, cookie: cookie)) {
          if (maxPage > 1) {
            if (!await _getPost(
                id: id, reply: reply, page: maxPage - 1, cookie: cookie)) {
              showToast('获取回串数据失败');
            }
          } else {
            showToast('获取回串数据失败');
          }
        }
      }
      debugPrint('获取回串数据成功');
    } catch (e) {
      showToast('获取回串数据出错：${exceptionMessage(e)}');
    }
  }

  static Future<bool> submit({
    required PostList postList,
    required int? forumId,
    required String? poUserHash,
    required bool isWatermark,
    required ImageConfig? imageConfig,
    required Uint8List? imageData,
    required String? reportReason,
    required bool isPainted,
    required bool isAttachDeviceInfo,
    required String title,
    required String name,
    required String content,
    required VoidCallback onDispatched,
  }) async {
    final user = UserService.to;
    final controller = ControllerStacksService.to
            .findMatchingController(postList, forumId: forumId) ??
        PostListController.get();

    if (!user.hasPostCookie) {
      showToast('发串需要饼干，请在设置里领取饼干');
      return false;
    }

    if (forumId == null) {
      showToast('请选择版块');
      return false;
    }

    final postListType = postList.postListType;
    if (postListType.isForum &&
        forumId == EditPost.dutyRoomId &&
        (reportReason == null || reportReason.isEmpty)) {
      showToast('请选择举报理由');
      return false;
    }

    if (content.isEmpty && imageData == null) {
      showToast('不发图时串的内容不能为空');
      return false;
    }

    final settings = SettingsService.to;
    final client = XdnmbClientService.to.client;

    if (settings.selectCookieBeforePost) {
      final result = await Get.dialog<bool>(_CookieList(
        mainPostId: postListType.isThreadType ? postList.id : null,
        poUserHash: poUserHash,
      ));
      if (!(result ?? false)) {
        debugPrint('用户没有选择发串用的饼干');
        return false;
      }
    }

    final cookie = user.postCookie!;
    String postContent = content;

    Future(() async {
      xdnmb_api.Image? image;
      if (imageData != null) {
        image = await getImage(imageData, imageConfig);
      }

      if (!(postListType.isForumType || postListType.isThreadType)) {
        throw '该页面无法发串';
      }

      await user.updateLastPostTime();

      if (postListType.isForumType) {
        if (postListType.isForum && forumId == EditPost.dutyRoomId) {
          postContent = '举报理由：$reportReason\n$postContent';
        }

        await client.postNewThread(
          forumId: forumId,
          content: postContent,
          name: name.isNotEmpty ? name : null,
          title: title.isNotEmpty ? title : null,
          watermark: isWatermark,
          image: image,
          cookie: cookie.cookie(),
        );
      } else if (postListType.isThreadType) {
        if (postList.id == AppRoutes.feedbackId && isAttachDeviceInfo) {
          final buffer = StringBuffer('霞岛EX版本：');
          final packageInfo = await PackageInfo.fromPlatform();
          buffer.writeln(packageInfo.version);

          final deviceInfo = await _getDeviceInfo();
          if (deviceInfo != null) {
            buffer.writeln('设备信息：$deviceInfo');
          }

          postContent = '$postContent\n\n${buffer.toString()}';
        }

        await client.replyThread(
          mainPostId: postList.id!,
          content: postContent,
          name: name.isNotEmpty ? name : null,
          title: title.isNotEmpty ? title : null,
          watermark: isWatermark,
          image: image,
          cookie: cookie.cookie(),
        );
      }
    }).then(
      (_) {
        if (postListType.isForumType) {
          showToast('发表新串成功');
          final post = PostData(
            forumId: forumId,
            postTime: DateTime.now(),
            userHash: cookie.name,
            name: name,
            title: title,
            content: postContent,
          );
          _savePost(post, cookie.cookie());
        } else if (postListType.isThreadType) {
          showToast('回串成功');
          final reply = ReplyData(
            mainPostId: postList.id!,
            forumId: forumId,
            postTime: DateTime.now(),
            userHash: cookie.name,
            name: name,
            title: title,
            content: postContent,
          );
          _saveReply(reply, cookie.cookie());
        }

        if (controller.postListType == postListType &&
            (controller.isTimeline ||
                (controller.isForum && controller.id == forumId) ||
                (controller.isThreadType && controller.id == postList.id))) {
          try {
            if (controller.isForumType && settings.isAfterPostRefresh) {
              controller.refreshPage();
            } else if (controller.isThread) {
              (controller as ThreadController).loadMore();
            }
          } catch (e) {
            debugPrint('发串后刷新数据出现错误：$e');
          }
        } else {
          debugPrint('PostListController 跟发串的数据对不上');
        }
      },
      onError: (e) async {
        final message = GetPlatform.isIOS
            ? '图片保存在相册'
            : '图片保存在 ${ImageService.savePath} ';
        if (title.isNotEmpty || name.isNotEmpty || content.isNotEmpty) {
          await PostDraftListService.to.addDraft(PostDraftData(
            title: title.isNotEmpty ? title : null,
            name: name.isNotEmpty ? name : null,
            content: content.isNotEmpty ? content : null,
          ));

          if (isPainted &&
              imageData != null &&
              await saveImageData(imageData)) {
            showToast('发串失败，内容已保存为草稿，$message：${exceptionMessage(e)}');
          } else {
            showToast('发串失败，内容已保存为草稿：${exceptionMessage(e)}');
          }
        } else {
          if (isPainted &&
              imageData != null &&
              await saveImageData(imageData)) {
            showToast('发串失败，$message：${exceptionMessage(e)}');
          } else {
            showToast('发串失败：${exceptionMessage(e)}');
          }
        }
      },
    );

    onDispatched();
    return true;
  }
}

class _MobileEmoticonSheet extends StatelessWidget {
  final bool isAtBottom;
  final InsertTextCallback onTap;
  final VoidCallback onInsertSpoiler;
  final VoidCallback onInsertFullWidthSpace;

  const _MobileEmoticonSheet({
    this.isAtBottom = false,
    required this.onTap,
    required this.onInsertSpoiler,
    required this.onInsertFullWidthSpace,
  });

  static const double defaultHeight = 260.0;

  @override
  Widget build(BuildContext context) {
    final data = PersistentDataService.to;
    return ValueListenableBuilder<double>(
      valueListenable: data.bottomHeight,
      builder: (context, value, child) => Obx(() {
        final double? bottomViewPadding =
            isAtBottom ? getViewPadding(context).bottom : null;
        final height = max(
          (data.keyboardHeight ?? defaultHeight) - value,
          0.0,
        );

        final Widget box = !data.isKeyboardVisible
            ? SizedBox(
                height: height,
                child: EmoticonPickerView(
                  onInsert: onTap,
                  onInsertSpoiler: onInsertSpoiler,
                  onInsertFullWidthSpace: onInsertFullWidthSpace,
                  compact: true,
                ),
              )
            : SizedBox(height: height);

        if (bottomViewPadding != null && bottomViewPadding > 0.0) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(bottom: bottomViewPadding),
              viewPadding:
                  media.viewPadding.copyWith(bottom: bottomViewPadding),
            ),
            child: box,
          );
        }
        return box;
      }),
    );
  }
}

class EditPostCallback {
  static EditPostCallback? bottomSheet;

  static EditPostCallback? page;

  /// 主从分栏串详情底部的 Telegram 风格行内回复条回调
  static EditPostCallback? inlineReply;

  final int? targetId;

  final ValueGetter<bool> _isPosted;

  final ValueGetter<EditPostController> _toController;

  final InsertTextCallback _insertText;

  final ValueSetter<Uint8List> _insertImage;

  final SetPostListCallback _setPostList;

  final VoidCallback? _focusInput;

  final ValueGetter<bool>? _isEmoticonOpen;

  EditPostCallback._internal({
    this.targetId,
    required ValueGetter<bool> isPosted,
    required ValueGetter<EditPostController> toController,
    required InsertTextCallback insertText,
    required ValueSetter<Uint8List> insertImage,
    required SetPostListCallback setPostList,
    VoidCallback? focusInput,
    ValueGetter<bool>? isEmoticonOpen,
  })  : _isPosted = isPosted,
        _toController = toController,
        _insertText = insertText,
        _insertImage = insertImage,
        _setPostList = setPostList,
        _focusInput = focusInput,
        _isEmoticonOpen = isEmoticonOpen;

  bool isPosted() => _isPosted();

  bool isEmoticonOpen() => _isEmoticonOpen?.call() ?? false;

  EditPostController toController() => _toController();

  void insertText(String text, [int? offset]) => _insertText(text, offset);

  void insertImage(Uint8List imageData) => _insertImage(imageData);

  void setPostList(PostList postList, int? forumId, String? poUserHash) =>
      _setPostList(postList, forumId, poUserHash);

  void focusInput() => _focusInput?.call();
}

/// 仿 Telegram Desktop 的按串自动保存草稿缓存（切换串时不打断、切回自动恢复）
abstract class InlineThreadDraftStore {
  static final Map<int, EditPostController> _drafts = <int, EditPostController>{};

  static EditPostController? get(int threadId) => _drafts[threadId];

  static void save(int threadId, EditPostController draft) {
    if (draft.hasText || draft.imageData != null || draft.imagePath != null) {
      _drafts[threadId] = draft;
    } else {
      _drafts.remove(threadId);
    }
  }

  static void clear(int threadId) => _drafts.remove(threadId);
}

/// 主从分栏串详情「底部行内回复条 + 右侧第 4 栏表情/工具常驻面板」共享控制器
class InlineThreadComposerController extends ChangeNotifier {
  ThreadTypeController? _thread;
  late PostList _postList;
  int? _forumId;
  String? _poUserHash;

  final TextEditingController titleController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController contentController = TextEditingController();
  final FocusNode contentFocusNode = FocusNode();

  String? imagePath;
  Uint8List? imageData;
  int? imageWidth;
  int? imageHeight;
  bool isWatermark = false;
  ImageConfig? imageConfig;
  bool isAttachDeviceInfo = true;
  bool isExpanded = false;

  /// 当前右侧第 4 栏展开的标签；为 null 表示右侧常驻面板收起
  ComposerPanelTab? dockedPanelTab;

  /// 模式切换前若已主动将草稿写入缓存，卸载时跳过重复覆盖，避免旧实例覆盖新实例输入
  bool _skipSaveDraftOnDispose = false;

  bool get hasThread => _thread != null;
  int? get threadId => _thread?.id;
  PostList get postList => _postList;
  int? get forumId => _forumId ?? _thread?.forumId;
  String? get poUserHash => _poUserHash ?? _thread?.mainPost?.userHash;

  bool get canAttachDeviceInfo =>
      _thread != null && _thread!.id == AppRoutes.feedbackId;

  bool get hasDraftContent =>
      titleController.text.isNotEmpty ||
      nameController.text.isNotEmpty ||
      contentController.text.isNotEmpty ||
      imageData != null ||
      imagePath != null;

  InlineThreadComposerController() {
    if (Get.isRegistered<SettingsService>() &&
        SettingsService.to.isReady.value) {
      isWatermark = SettingsService.to.isWatermark;
    }
    contentController.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    _skipSaveDraftOnDispose = false;
    notifyListeners();
  }

  /// 将当前正在编辑的草稿立刻写入按串草稿缓存（用于切换分栏/瀑布流前避免卸载顺序竞态）
  void saveDraftToStore({bool skipSaveOnDispose = false}) {
    if (_thread != null) {
      InlineThreadDraftStore.save(_thread!.id, toEditPostController());
      if (skipSaveOnDispose) {
        _skipSaveDraftOnDispose = true;
      }
    }
  }

  /// 重新声明本控制器为当前活跃的行内回复回调目标（切回标签页或弹出上层串后恢复）
  void activateCallback() {
    _registerCallback();
  }

  /// 绑定或切换到新的串详情控制器（自动保存旧串草稿并恢复新串草稿）
  void bindThread(ThreadTypeController thread) {
    if (_thread?.id == thread.id &&
        _thread?.postListType == thread.postListType) {
      _thread = thread;
      _forumId = thread.forumId ?? _forumId;
      _poUserHash = thread.mainPost?.userHash ?? _poUserHash;
      _registerCallback();
      return;
    }

    if (_thread != null) {
      InlineThreadDraftStore.save(_thread!.id, toEditPostController());
    }

    _thread = thread;
    _postList = PostList.fromController(thread);
    _forumId = thread.forumId;
    _poUserHash = thread.mainPost?.userHash;

    final restored = InlineThreadDraftStore.get(thread.id);
    if (restored != null) {
      titleController.text = restored.title ?? '';
      nameController.text = restored.name ?? '';
      contentController.text = restored.content ?? '';
      contentController.selection =
          TextSelection.collapsed(offset: contentController.text.length);
      imagePath = restored.imagePath;
      imageData = restored.imageData;
      isWatermark = restored.isWatermark ?? SettingsService.to.isWatermark;
      imageConfig = restored.imageConfig?.copy();
      isAttachDeviceInfo = restored.isAttachDeviceInfo ?? true;
      isExpanded =
          titleController.text.isNotEmpty || nameController.text.isNotEmpty;
    } else {
      _clearFields(notify: false);
    }

    _registerCallback();
    notifyListeners();
  }

  void unbindThread({bool saveDraft = true}) {
    if (_thread != null) {
      if (saveDraft && !_skipSaveDraftOnDispose) {
        InlineThreadDraftStore.save(_thread!.id, toEditPostController());
      }
      _thread = null;
    }
    _skipSaveDraftOnDispose = false;
    if (identical(EditPostCallback.inlineReply, _registeredInlineCallback)) {
      EditPostCallback.inlineReply = null;
    }
    _registeredInlineCallback = null;
    dockedPanelTab = null;
  }

  EditPostCallback? _registeredInlineCallback;

  void _registerCallback() {
    if (_thread == null) return;
    _registeredInlineCallback = EditPostCallback._internal(
      targetId: _thread!.id,
      isPosted: () => false,
      toController: toEditPostController,
      insertText: (text, [offset]) {
        insertText(text, offset);
      },
      insertImage: (bytes) {
        setImage(bytes: bytes, path: null);
      },
      setPostList: (pl, fId, po) {
        _postList = pl;
        _forumId = fId;
        _poUserHash = po;
        notifyListeners();
      },
      focusInput: focusComposer,
      isEmoticonOpen: () => dockedPanelTab == ComposerPanelTab.emoticons,
    );
    EditPostCallback.inlineReply = _registeredInlineCallback;
  }

  EditPostController toEditPostController() => EditPostController(
        postListType: _thread?.postListType ?? PostListType.thread,
        id: _thread?.id ?? 0,
        forumId: forumId,
        poUserHash: poUserHash,
        title: titleController.text,
        name: nameController.text,
        content: contentController.text,
        imagePath: imagePath,
        imageData: imageData,
        isWatermark: isWatermark,
        imageConfig: imageConfig?.copy(),
        isAttachDeviceInfo: isAttachDeviceInfo,
      );

  void applyEditPostController(
    EditPostController result, {
    bool openEmoticonPanel = false,
  }) {
    _skipSaveDraftOnDispose = false;
    _forumId = result.forumId ?? _forumId;
    _poUserHash = result.poUserHash ?? _poUserHash;
    titleController.text = result.title ?? '';
    nameController.text = result.name ?? '';
    contentController.text = result.content ?? '';
    contentController.selection =
        TextSelection.collapsed(offset: contentController.text.length);
    imagePath = result.imagePath;
    imageData = result.imageData;
    isWatermark = result.isWatermark ?? SettingsService.to.isWatermark;
    imageConfig = result.imageConfig?.copy();
    isAttachDeviceInfo = result.isAttachDeviceInfo ?? true;
    isExpanded =
        titleController.text.isNotEmpty || nameController.text.isNotEmpty;
    if (openEmoticonPanel) {
      dockedPanelTab = ComposerPanelTab.emoticons;
    }
    notifyListeners();
  }

  void focusComposer() {
    contentFocusNode.requestFocus();
    notifyListeners();
  }

  void toggleExpanded() {
    isExpanded = !isExpanded;
    notifyListeners();
  }

  void toggleDockedTab(ComposerPanelTab tab) {
    if (dockedPanelTab == tab) {
      dockedPanelTab = null;
    } else {
      dockedPanelTab = tab;
    }
    notifyListeners();
  }

  void setDockedTab(ComposerPanelTab? tab) {
    if (dockedPanelTab == tab) return;
    dockedPanelTab = tab;
    notifyListeners();
  }

  void insertText(String text, [int? offset]) {
    contentController.insertText(text, offset);
    contentFocusNode.requestFocus();
    notifyListeners();
  }

  void insertSpoiler() {
    contentController.wrapSelection('[h]', '[/h]');
    contentFocusNode.requestFocus();
    notifyListeners();
  }

  void insertFullWidthSpace() {
    contentController.insertText('　');
    contentFocusNode.requestFocus();
    notifyListeners();
  }

  void setImage({required Uint8List? bytes, String? path}) {
    imagePath = path;
    imageData = bytes;
    imageConfig = null;
    imageWidth = null;
    imageHeight = null;
    if (bytes == null && path == null && dockedPanelTab == ComposerPanelTab.image) {
      dockedPanelTab = ComposerPanelTab.emoticons;
    }
    notifyListeners();
  }

  void setImageDimensions(int width, int height) {
    imageWidth = width;
    imageHeight = height;
  }

  void setWatermark(bool value) {
    isWatermark = value;
    notifyListeners();
  }

  void setImageConfig(ImageConfig? config) {
    imageConfig = config;
    notifyListeners();
  }

  void setAttachDeviceInfo(bool value) {
    isAttachDeviceInfo = value;
    notifyListeners();
  }

  void loadDraft(PostDraftData draft) {
    titleController.text = draft.title ?? '';
    nameController.text = draft.name ?? '';
    contentController.text = draft.content ?? '';
    contentController.selection =
        TextSelection.collapsed(offset: contentController.text.length);
    isExpanded =
        titleController.text.isNotEmpty || nameController.text.isNotEmpty;
    contentFocusNode.requestFocus();
    notifyListeners();
  }

  void appendDraft(PostDraftData draft) {
    if (draft.content?.isNotEmpty ?? false) {
      insertText(draft.content!);
    }
  }

  void saveCurrentDraft() {
    final title = titleController.text;
    final name = nameController.text;
    final content = contentController.text;
    if (title.isNotEmpty || name.isNotEmpty || content.isNotEmpty) {
      PostDraftListService.to.addDraft(PostDraftData(
        title: title.isNotEmpty ? title : null,
        name: name.isNotEmpty ? name : null,
        content: content.isNotEmpty ? content : null,
      ));
      showToast('已保存为草稿');
    } else {
      showToast('当前内容为空');
    }
  }

  Future<void> paintImage() async {
    final data = await AppRoutes.toPaint(
      imageData != null ? PaintController(imageData) : null,
    );
    if (data is Uint8List) {
      setImage(bytes: data, path: null);
    }
  }

  Future<void> openFullPage() async {
    if (_thread == null) return;
    final result = await AppRoutes.toEditPost(
      postListType: _thread!.postListType,
      id: _thread!.id,
      forumId: forumId,
      poUserHash: poUserHash,
      title: titleController.text,
      name: nameController.text,
      content: contentController.text,
      imagePath: imagePath,
      imageData: imageData,
      isWatermark: isWatermark,
      isAttachDeviceInfo: isAttachDeviceInfo,
    );
    if (result is EditPostController) {
      applyEditPostController(result);
    } else if (result is bool && result) {
      _clearFields();
      InlineThreadDraftStore.clear(_thread!.id);
    }
  }

  Future<void> submit() async {
    if (_thread == null) return;
    final activeThread = _thread!;
    await _PostSubmitter.submit(
      postList: PostList.fromController(activeThread),
      forumId: forumId,
      poUserHash: poUserHash,
      isWatermark: isWatermark,
      imageConfig: imageConfig,
      imageData: imageData,
      reportReason: null,
      isPainted: imagePath == null && imageData != null,
      isAttachDeviceInfo: canAttachDeviceInfo && isAttachDeviceInfo,
      title: titleController.text,
      name: nameController.text,
      content: contentController.text,
      onDispatched: () {
        InlineThreadDraftStore.clear(activeThread.id);
        _clearFields();
      },
    );
  }

  void _clearFields({bool notify = true}) {
    titleController.clear();
    nameController.clear();
    contentController.clear();
    imagePath = null;
    imageData = null;
    imageWidth = null;
    imageHeight = null;
    imageConfig = null;
    isExpanded = false;
    if (dockedPanelTab == ComposerPanelTab.image) {
      dockedPanelTab = ComposerPanelTab.emoticons;
    }
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    unbindThread();
    contentController.removeListener(_onTextChanged);
    titleController.dispose();
    nameController.dispose();
    contentController.dispose();
    contentFocusNode.dispose();
    super.dispose();
  }
}

/// Telegram Desktop 风格：串详情底部的行内快捷回复条
class InlineThreadComposerBar extends StatefulWidget {
  final InlineThreadComposerController controller;
  final bool canDockRightPanel;
  final bool dropEnabled;

  const InlineThreadComposerBar({
    super.key,
    required this.controller,
    required this.canDockRightPanel,
    this.dropEnabled = true,
  });

  @override
  State<InlineThreadComposerBar> createState() =>
      _InlineThreadComposerBarState();
}

class _InlineThreadComposerBarState extends State<InlineThreadComposerBar> {
  final GlobalKey<TelegramHoverPopoverTriggerState> _emojiHoverKey =
      GlobalKey<TelegramHoverPopoverTriggerState>();

  InlineThreadComposerController get _c => widget.controller;

  void _openTabOrPopover(BuildContext anchorContext, ComposerPanelTab tab) {
    _emojiHoverKey.currentState?.dismissPeek();
    if (widget.canDockRightPanel) {
      _c.toggleDockedTab(tab);
      return;
    }
    showAnchoredPopover<void>(
      anchorContext: anchorContext,
      width: AppResponsive.popoverWidth,
      maxHeight: AppResponsive.popoverMaxHeight,
      placement: PopoverPlacement.above,
      matchAnchorHeight: true,
      builder: (popoverContext) => _StatefulPopoverPanel(
        initialTab: tab,
        buildPanel: (currentTab, onTabChanged) => _buildPanel(
          activeTab: currentTab,
          onTabChanged: onTabChanged,
          onAutoDismiss: () => Navigator.of(popoverContext).maybePop(),
        ),
      ),
    );
  }

  Widget _buildPanel({
    required ComposerPanelTab activeTab,
    required ValueChanged<ComposerPanelTab> onTabChanged,
    VoidCallback? onAutoDismiss,
  }) =>
      ComposerSidePanel(
        activeTab: activeTab,
        onTabChanged: onTabChanged,
        onInsertText: _c.insertText,
        onInsertSpoiler: _c.insertSpoiler,
        onInsertFullWidthSpace: _c.insertFullWidthSpace,
        mainPostId: _c.threadId,
        poUserHash: _c.poUserHash,
        onLoadDraft: _c.loadDraft,
        onAppendDraft: _c.appendDraft,
        onDraftImage: (bytes) => _c.setImage(bytes: bytes, path: null),
        onSaveCurrentDraft: _c.saveCurrentDraft,
        imageData: _c.imageData,
        isWatermark: _c.isWatermark,
        imageConfig: _c.imageConfig,
        imageWidth: _c.imageWidth,
        imageHeight: _c.imageHeight,
        onWatermarkChanged: _c.setWatermark,
        onImageConfigChanged: _c.setImageConfig,
        onPaintImage: _c.paintImage,
        onRemoveImage: () => _c.setImage(bytes: null, path: null),
        onAutoDismiss: onAutoDismiss,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fillColor = isDark
        ? AppTheme.editPostFilledColorDark
        : AppTheme.editPostFilledColorLight;

    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final hasImage = _c.imageData != null || _c.imagePath != null;
        final canSend =
            _c.contentController.text.isNotEmpty || _c.imageData != null;
        final dockedTab =
            widget.canDockRightPanel ? _c.dockedPanelTab : null;

        return DesktopImageDropTarget(
          enabled: widget.dropEnabled,
          textController: _c.contentController,
          onImageImported: (img) => _c.setImage(
            bytes: img.bytes,
            path: img.path,
          ),
          child: CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.enter, control: true):
                  _c.submit,
              const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                  _c.submit,
            },
            child: Container(
            decoration: BoxDecoration(
              color: theme.cardColor,
              border: Border(
                top: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.4),
                  width: 1.0,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(8.0, 6.0, 8.0, 6.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_c.isExpanded) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _c.titleController,
                            style: theme.textTheme.bodyMedium,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: '标题（可选）',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8.0,
                                vertical: 6.0,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8.0),
                        Expanded(
                          child: TextField(
                            controller: _c.nameController,
                            style: theme.textTheme.bodyMedium,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: '名称（可选）',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8.0,
                                vertical: 6.0,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '涂鸦画板',
                          icon: const Icon(Icons.brush_outlined, size: 19.0),
                          onPressed: _c.paintImage,
                        ),
                        Builder(
                          builder: (btnCtx) => IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '草稿箱',
                            color: dockedTab == ComposerPanelTab.drafts
                                ? theme.colorScheme.primary
                                : null,
                            icon: const Icon(Icons.edit_note, size: 20.0),
                            onPressed: () => _openTabOrPopover(
                              btnCtx,
                              ComposerPanelTab.drafts,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: '全屏编辑',
                          icon: const Icon(Icons.open_in_new, size: 18.0),
                          onPressed: _c.openFullPage,
                        ),
                      ],
                    ),
                  ),
                ],
                if (hasImage)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6.0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _Image(
                        maxWidth: 160.0,
                        maxHeight: 110.0,
                        imagePath: _c.imagePath,
                        imageData: _c.imageData,
                        isWatermark: _c.isWatermark,
                        imageConfig: _c.imageConfig,
                        onCancel: () => _c.setImage(bytes: null, path: null),
                        onWatermark: _c.setWatermark,
                        onImageConfig: _c.setImageConfig,
                        onLoadImageFile: (bytes) =>
                            _c.setImage(bytes: bytes, path: _c.imagePath),
                        onPaintImage: (bytes) =>
                            _c.setImage(bytes: bytes, path: null),
                        onImageDimensions: _c.setImageDimensions,
                        onOpenImageSettings: (btnCtx) => _openTabOrPopover(
                          btnCtx,
                          ComposerPanelTab.image,
                        ),
                      ),
                    ),
                  ),
                if (_c.canAttachDeviceInfo && _c.isExpanded)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4.0),
                    child: _AttachDeviceInfo(
                      isChecked: _c.isAttachDeviceInfo,
                      onCheck: _c.setAttachDeviceInfo,
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _c.isExpanded ? '收起更多选项' : '展开标题/名称/草稿/画板',
                      color: _c.isExpanded ? theme.colorScheme.primary : null,
                      icon: Icon(
                        _c.isExpanded
                            ? Icons.expand_more
                            : Icons.add_circle_outline,
                        size: 21.0,
                      ),
                      onPressed: _c.toggleExpanded,
                    ),
                    PickImageBytes(
                      onPickImage: (picked) => _c.setImage(
                        bytes: picked.bytes,
                        path: picked.path,
                      ),
                    ),
                    const SizedBox(width: 2.0),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 156.0),
                        child: TextField(
                          controller: _c.contentController,
                          focusNode: _c.contentFocusNode,
                          style: theme.textTheme.bodyMedium,
                          minLines: 1,
                          maxLines: 6,
                          keyboardType: TextInputType.multiline,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: _c.threadId != null
                                ? '回复 ${_c.threadId!.toPostNumber()}… (Ctrl+Enter 发送)'
                                : '输入回复内容…',
                            hintStyle: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.hintColor,
                            ),
                            filled: true,
                            fillColor: fillColor,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12.0,
                              vertical: 9.0,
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
                                color: theme.colorScheme.primary
                                    .withValues(alpha: 0.5),
                                width: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2.0),
                    Builder(
                      builder: (btnCtx) => IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '骰子与快捷排版',
                        color: dockedTab == ComposerPanelTab.tools
                            ? theme.colorScheme.primary
                            : null,
                        icon: const Icon(AppIcons.dice, size: 18.0),
                        onPressed: () =>
                            _openTabOrPopover(btnCtx, ComposerPanelTab.tools),
                      ),
                    ),
                    TelegramHoverPopoverTrigger(
                      key: _emojiHoverKey,
                      enableHoverPeek: dockedTab == null,
                      popoverWidth: AppResponsive.popoverWidth,
                      popoverMaxHeight: 410.0,
                      placement: PopoverPlacement.above,
                      popoverBuilder: (overlayCtx, dismiss) =>
                          EmoticonPickerView(
                        onInsert: _c.insertText,
                        onInsertSpoiler: _c.insertSpoiler,
                        onInsertFullWidthSpace: _c.insertFullWidthSpace,
                        onQuickDice: () => _c.insertText('[1,100]'),
                      ),
                      childBuilder: (btnCtx, isPeeking) => IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: widget.canDockRightPanel
                            ? (dockedTab == ComposerPanelTab.emoticons
                                ? '收起右侧表情面板'
                                : '表情与字符画（悬停预览 / 点击常驻右侧）')
                            : '表情与字符画',
                        color: (dockedTab == ComposerPanelTab.emoticons ||
                                isPeeking)
                            ? theme.colorScheme.primary
                            : null,
                        icon: const Icon(Icons.insert_emoticon, size: 22.0),
                        onPressed: () => _openTabOrPopover(
                          btnCtx,
                          ComposerPanelTab.emoticons,
                        ),
                      ),
                    ),
                    _CookieButton(
                      mainPostId: _c.threadId,
                      poUserHash: _c.poUserHash,
                      isHighlighted: dockedTab == ComposerPanelTab.cookie,
                      onOpenCookiePicker: (btnCtx) =>
                          _openTabOrPopover(btnCtx, ComposerPanelTab.cookie),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '发送 (Ctrl+Enter)',
                      color: canSend
                          ? (isDark
                              ? AppTheme.colorDark
                              : theme.colorScheme.primary)
                          : theme.disabledColor,
                      icon: const Icon(Icons.send_rounded, size: 21.0),
                      onPressed: _c.submit,
                    ),
                  ],
                ),
              ],
            ),
          ),
          ),
        );
      },
    );
  }
}

/// Telegram Desktop 风格第 4 栏：与串详情并排常驻的右侧表情/工具侧边栏
class InlineThreadRightPanel extends StatelessWidget {
  final InlineThreadComposerController controller;

  const InlineThreadRightPanel({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final tab = controller.dockedPanelTab;
        if (tab == null) {
          return const SizedBox.shrink();
        }
        return Material(
          color: theme.cardColor,
          child: Container(
            width: AppResponsive.rightPanelWidth,
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.35),
                  width: 1.0,
                ),
              ),
            ),
            child: ComposerSidePanel(
              activeTab: tab,
              onTabChanged: controller.setDockedTab,
              onClose: () => controller.setDockedTab(null),
              onInsertText: controller.insertText,
              onInsertSpoiler: controller.insertSpoiler,
              onInsertFullWidthSpace: controller.insertFullWidthSpace,
              mainPostId: controller.threadId,
              poUserHash: controller.poUserHash,
              onLoadDraft: controller.loadDraft,
              onAppendDraft: controller.appendDraft,
              onDraftImage: (bytes) =>
                  controller.setImage(bytes: bytes, path: null),
              onSaveCurrentDraft: controller.saveCurrentDraft,
              imageData: controller.imageData,
              isWatermark: controller.isWatermark,
              imageConfig: controller.imageConfig,
              imageWidth: controller.imageWidth,
              imageHeight: controller.imageHeight,
              onWatermarkChanged: controller.setWatermark,
              onImageConfigChanged: controller.setImageConfig,
              onPaintImage: controller.paintImage,
              onRemoveImage: () => controller.setImage(bytes: null, path: null),
            ),
          ),
        );
      },
    );
  }
}

class _StatefulPopoverPanel extends StatefulWidget {
  final ComposerPanelTab initialTab;
  final Widget Function(
    ComposerPanelTab currentTab,
    ValueChanged<ComposerPanelTab> onTabChanged,
  ) buildPanel;

  const _StatefulPopoverPanel({
    required this.initialTab,
    required this.buildPanel,
  });

  @override
  State<_StatefulPopoverPanel> createState() => _StatefulPopoverPanelState();
}

class _StatefulPopoverPanelState extends State<_StatefulPopoverPanel> {
  late ComposerPanelTab _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) =>
      widget.buildPanel(_tab, (next) => setState(() => _tab = next));
}

/// 通用发串/回串编辑器（同时适配手机底部抽屉、宽屏双栏悬浮窗、独立全页、主从分栏右侧发新串）
class EditPost extends StatefulWidget {
  static const int dutyRoomId = 18;

  final PostList postList;

  final double? height;

  final EditPostLayoutMode? layoutMode;

  final int? forumId;

  final String? poUserHash;

  final String? title;

  final String? name;

  final String? content;

  final String? imagePath;

  final Uint8List? imageData;

  final bool? isWatermark;

  final ImageConfig? imageConfig;

  final String? reportReason;

  final bool? isAttachDeviceInfo;

  /// dockedPane 模式下关闭面板的回调
  final VoidCallback? onClose;

  /// 自定义提交后关闭回调（不提供时默认执行 `Get.back(result: true)`）
  final VoidCallback? onSubmitted;

  /// 组件销毁前同步快照当前草稿与提交态（防止 0ms 退场动画下 `EditPostCallback.bottomSheet` 提前清空丢失草稿提示）
  final void Function(EditPostController draft, bool isPosted)?
      onDisposeSnapshot;

  const EditPost({
    super.key,
    required this.postList,
    this.height,
    this.layoutMode,
    this.forumId,
    this.poUserHash,
    this.title,
    this.name,
    this.content,
    this.imagePath,
    this.imageData,
    this.isWatermark,
    this.imageConfig,
    this.reportReason,
    this.isAttachDeviceInfo,
    this.onClose,
    this.onSubmitted,
    this.onDisposeSnapshot,
  });

  EditPost.fromController({
    Key? key,
    required EditPostController controller,
    double? height,
    EditPostLayoutMode? layoutMode,
    VoidCallback? onClose,
    VoidCallback? onSubmitted,
    void Function(EditPostController draft, bool isPosted)? onDisposeSnapshot,
  }) : this(
          key: key,
          postList: PostList(
            postListType: controller.postListType,
            id: controller.id,
          ),
          height: height,
          layoutMode: layoutMode,
          forumId: controller.forumId,
          poUserHash: controller.poUserHash,
          title: controller.title,
          name: controller.name,
          content: controller.content,
          imagePath: controller.imagePath,
          imageData: controller.imageData,
          isWatermark: controller.isWatermark,
          imageConfig: controller.imageConfig,
          reportReason: controller.reportReason,
          isAttachDeviceInfo: controller.isAttachDeviceInfo,
          onClose: onClose,
          onSubmitted: onSubmitted,
          onDisposeSnapshot: onDisposeSnapshot,
        );

  @override
  State<EditPost> createState() => _EditPostState();
}

class _EditPostState extends State<EditPost> {
  final GlobalKey<TelegramHoverPopoverTriggerState> _emojiHoverKey =
      GlobalKey<TelegramHoverPopoverTriggerState>();

  late final Rx<PostList> _postList;
  late final RxnInt _forumId;
  late final RxnString _poUserHash;

  late final TextEditingController _titleController;
  late final TextEditingController _nameController;
  late final TextEditingController _contentController;
  final FocusNode _contentFocusNode = FocusNode();

  late final RxnString _imagePath;
  late final Rxn<Uint8List> _imageData;
  int? _imageWidth;
  int? _imageHeight;

  late final RxBool _isWatermark;
  late final Rxn<ImageConfig> _imageConfig;
  late final RxnString _reportReason;
  late final RxBool _isAttachDeviceInfo;
  late final RxBool _isExpanded;

  /// 手机底部抽屉模式下是否展示底部颜文字面板
  final RxBool _showMobileEmoticon = false.obs;

  /// 宽屏双栏模式下右侧常驻面板当前标签（null = 收起）
  late final Rxn<ComposerPanelTab> _wideSideTab;

  EditPostCallback? _registeredCallback;

  bool _isPosted = false;

  EditPostLayoutMode get _mode =>
      widget.layoutMode ??
      (widget.height != null
          ? EditPostLayoutMode.bottomSheet
          : EditPostLayoutMode.fullPage);

  bool get _isMobileBottomSheet => _mode == EditPostLayoutMode.bottomSheet;

  bool get _canAttachDeviceInfo {
    final postList = _postList.value;
    return postList.postListType.isThreadType &&
        postList.id == AppRoutes.feedbackId;
  }

  EditPostController _toController() => EditPostController(
        postListType: _postList.value.postListType,
        id: _postList.value.id!,
        forumId: _forumId.value,
        poUserHash: _poUserHash.value,
        title: _titleController.text,
        name: _nameController.text,
        content: _contentController.text,
        imagePath: _imagePath.value,
        imageData: _imageData.value,
        isWatermark: _isWatermark.value,
        imageConfig: _imageConfig.value?.copy(),
        reportReason: _reportReason.value,
        isAttachDeviceInfo: _isAttachDeviceInfo.value,
      );

  void _insertText(String text, [int? offset]) {
    _contentController.insertText(text, offset);
    if (!_isMobileBottomSheet || !GetPlatform.isMobile) {
      _contentFocusNode.requestFocus();
    }
  }

  void _insertSpoiler() {
    _contentController.wrapSelection('[h]', '[/h]');
    if (!_isMobileBottomSheet || !GetPlatform.isMobile) {
      _contentFocusNode.requestFocus();
    }
  }

  void _insertFullWidthSpace() {
    _contentController.insertText('　');
    if (!_isMobileBottomSheet || !GetPlatform.isMobile) {
      _contentFocusNode.requestFocus();
    }
  }

  void _insertImage(Uint8List imageData) {
    _imagePath.value = null;
    _imageData.value = imageData;
    _imageConfig.value = null;
    _imageWidth = null;
    _imageHeight = null;
  }

  void _setPostList(PostList postList, int? forumId, String? poUserHash) {
    _postList.value = postList;
    _forumId.value =
        forumId ?? (postList.postListType.isForum ? postList.id : null);
    _poUserHash.value = poUserHash;
  }

  void _saveCurrentDraft() {
    final title = _titleController.text;
    final name = _nameController.text;
    final content = _contentController.text;

    if (title.isNotEmpty || name.isNotEmpty || content.isNotEmpty) {
      PostDraftListService.to.addDraft(PostDraftData(
        title: title.isNotEmpty ? title : null,
        name: name.isNotEmpty ? name : null,
        content: content.isNotEmpty ? content : null,
      ));
      showToast('已保存为草稿');
    } else {
      showToast('当前内容为空');
    }
  }

  void _loadDraft(PostDraftData draft) {
    _titleController.text = draft.title ?? '';
    _nameController.text = draft.name ?? '';
    _contentController.text = draft.content ?? '';
    _contentController.selection =
        TextSelection.collapsed(offset: _contentController.text.length);
    _isExpanded.value =
        _titleController.text.isNotEmpty || _nameController.text.isNotEmpty;
    _contentFocusNode.requestFocus();
  }

  void _appendDraft(PostDraftData draft) {
    if (draft.content?.isNotEmpty ?? false) {
      _insertText(draft.content!);
    }
  }

  Future<void> _openPaint() async {
    final data = await AppRoutes.toPaint(
      _imageData.value != null ? PaintController(_imageData.value) : null,
    );
    if (data is Uint8List) {
      _insertImage(data);
    }
  }

  Future<void> _submit() async {
    await _PostSubmitter.submit(
      postList: _postList.value,
      forumId: _forumId.value,
      poUserHash: _poUserHash.value,
      isWatermark: _isWatermark.value,
      imageConfig: _imageConfig.value,
      imageData: _imageData.value,
      reportReason: (_postList.value.postListType.isForum &&
              _forumId.value == EditPost.dutyRoomId)
          ? _reportReason.value
          : null,
      isPainted: _imagePath.value == null && _imageData.value != null,
      isAttachDeviceInfo: _canAttachDeviceInfo && _isAttachDeviceInfo.value,
      title: _titleController.text,
      name: _nameController.text,
      content: _contentController.text,
      onDispatched: () {
        _isPosted = true;
        if (widget.onSubmitted != null) {
          widget.onSubmitted!();
        } else {
          Get.back<bool>(result: true);
        }
      },
    );
  }

  void _persistSidePanelPref(bool open) {
    if (Get.isRegistered<PersistentDataService>() &&
        PersistentDataService.to.isReady.value) {
      PersistentDataService.to.wideComposerSidePanelOpen = open;
    }
  }

  void _toggleWideSideTab(
    BuildContext anchorContext,
    ComposerPanelTab tab, {
    required bool useDualPane,
  }) {
    _emojiHoverKey.currentState?.dismissPeek();

    if (useDualPane) {
      if (_wideSideTab.value == tab) {
        _wideSideTab.value = null;
        _persistSidePanelPref(false);
      } else {
        _wideSideTab.value = tab;
        _persistSidePanelPref(true);
      }
      return;
    }

    if (_isMobileBottomSheet) {
      if (tab == ComposerPanelTab.emoticons) {
        final data = PersistentDataService.to;
        if (data.isKeyboardVisible) {
          FocusManager.instance.primaryFocus?.unfocus();
          _showMobileEmoticon.trigger(true);
        } else {
          _showMobileEmoticon.value = !_showMobileEmoticon.value;
        }
        return;
      }
      if (tab == ComposerPanelTab.tools) {
        Get.dialog(_DiceDialog(onDice: _insertText));
        return;
      }
      if (tab == ComposerPanelTab.cookie) {
        Get.dialog(_CookieList(
          mainPostId:
              _postList.value.postListType.isThreadType ? _postList.value.id : null,
          poUserHash: _poUserHash.value,
        ));
        return;
      }
      if (tab == ComposerPanelTab.drafts) {
        _openMobileDraftsPage();
        return;
      }
      if (tab == ComposerPanelTab.forum) {
        Get.dialog(SelectForum(
          isOnlyForum: true,
          onSelect: (forum) {
            _forumId.value = forum.id;
            Get.back();
          },
        ));
        return;
      }
    }

    showAnchoredPopover<void>(
      anchorContext: anchorContext,
      width: AppResponsive.popoverWidth,
      maxHeight: AppResponsive.popoverMaxHeight,
      placement: PopoverPlacement.above,
      matchAnchorHeight: true,
      builder: (popoverContext) => _StatefulPopoverPanel(
        initialTab: tab,
        buildPanel: (currentTab, onTabChanged) => _buildSidePanel(
          activeTab: currentTab,
          onTabChanged: onTabChanged,
          onAutoDismiss: () => Navigator.of(popoverContext).maybePop(),
        ),
      ),
    );
  }

  Future<void> _openMobileDraftsPage() async {
    final result = await AppRoutes.toPostDrafts();
    if (result is PostDraftData) {
      _loadDraft(result);
    } else if (result is Uint8List) {
      _insertImage(result);
    }
  }

  Widget _buildSidePanel({
    required ComposerPanelTab activeTab,
    required ValueChanged<ComposerPanelTab> onTabChanged,
    VoidCallback? onClose,
    VoidCallback? onAutoDismiss,
  }) =>
      Obx(() => ComposerSidePanel(
            activeTab: activeTab,
            onTabChanged: onTabChanged,
            onClose: onClose,
            onInsertText: _insertText,
            onInsertSpoiler: _insertSpoiler,
            onInsertFullWidthSpace: _insertFullWidthSpace,
            mainPostId: _postList.value.postListType.isThreadType
                ? _postList.value.id
                : null,
            poUserHash: _poUserHash.value,
            showForumTab: _postList.value.postListType.isTimeline,
            selectedForumId: _forumId.value,
            onSelectForum: (forum) => _forumId.value = forum.id,
            onLoadDraft: _loadDraft,
            onAppendDraft: _appendDraft,
            onDraftImage: _insertImage,
            onSaveCurrentDraft: _saveCurrentDraft,
            imageData: _imageData.value,
            isWatermark: _isWatermark.value,
            imageConfig: _imageConfig.value,
            imageWidth: _imageWidth,
            imageHeight: _imageHeight,
            onWatermarkChanged: (v) => _isWatermark.value = v,
            onImageConfigChanged: (cfg) => _imageConfig.value = cfg,
            onPaintImage: _openPaint,
            onRemoveImage: () {
              _imagePath.value = null;
              _imageData.value = null;
              _imageConfig.value = null;
            },
            onAutoDismiss: onAutoDismiss,
          ));

  @override
  void initState() {
    super.initState();

    _postList = Rx(widget.postList);
    _forumId = RxnInt(widget.forumId ??
        (widget.postList.postListType.isForum ? widget.postList.id : null));
    _poUserHash = RxnString(widget.poUserHash);

    _titleController = _initController(widget.title);
    _nameController = _initController(widget.name);
    _contentController = _initController(widget.content);

    final bool hasHeaderFields = (widget.title?.isNotEmpty ?? false) ||
        (widget.name?.isNotEmpty ?? false);
    _isExpanded = (hasHeaderFields ||
            ((_mode == EditPostLayoutMode.dockedPane ||
                    _mode == EditPostLayoutMode.wideDialog) &&
                widget.postList.postListType.isForumType))
        .obs;

    _imagePath = RxnString(widget.imagePath);
    _imageData = Rxn(widget.imageData);
    _isWatermark = (widget.isWatermark ??
            (Get.isRegistered<SettingsService>() &&
                    SettingsService.to.isReady.value
                ? SettingsService.to.isWatermark
                : false))
        .obs;
    _imageConfig = Rxn(widget.imageConfig?.copy());
    _reportReason = RxnString(widget.reportReason);
    _isAttachDeviceInfo = (widget.isAttachDeviceInfo ?? true).obs;

    final defaultPanelOpen = Get.isRegistered<PersistentDataService>() &&
            PersistentDataService.to.isReady.value
        ? PersistentDataService.to.wideComposerSidePanelOpen
        : true;
    _wideSideTab = Rxn<ComposerPanelTab>(
      defaultPanelOpen ? ComposerPanelTab.emoticons : null,
    );

    if (_mode == EditPostLayoutMode.fullPage) {
      _registeredCallback = EditPostCallback._internal(
        isPosted: () => _isPosted,
        toController: _toController,
        insertText: _insertText,
        insertImage: _insertImage,
        setPostList: _setPostList,
        focusInput: () => _contentFocusNode.requestFocus(),
        isEmoticonOpen: () => _wideSideTab.value == ComposerPanelTab.emoticons,
      );
      EditPostCallback.page = _registeredCallback;
    } else {
      _registeredCallback = EditPostCallback._internal(
        isPosted: () => _isPosted,
        toController: _toController,
        insertText: _insertText,
        insertImage: _insertImage,
        setPostList: _setPostList,
        focusInput: () => _contentFocusNode.requestFocus(),
        isEmoticonOpen: () => _isMobileBottomSheet
            ? _showMobileEmoticon.value
            : _wideSideTab.value == ComposerPanelTab.emoticons,
      );
      EditPostCallback.bottomSheet = _registeredCallback;
    }

    if (_mode == EditPostLayoutMode.wideDialog ||
        _mode == EditPostLayoutMode.dockedPane ||
        _mode == EditPostLayoutMode.fullPage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _contentFocusNode.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    widget.onDisposeSnapshot?.call(_toController(), _isPosted);
    if (_mode == EditPostLayoutMode.fullPage) {
      if (identical(EditPostCallback.page, _registeredCallback)) {
        EditPostCallback.page = null;
      }
    } else {
      if (identical(EditPostCallback.bottomSheet, _registeredCallback)) {
        EditPostCallback.bottomSheet = null;
      }
    }
    _registeredCallback = null;

    _titleController.dispose();
    _nameController.dispose();
    _contentController.dispose();
    _contentFocusNode.dispose();

    super.dispose();
  }

  Widget _buildEditorColumn(
    BuildContext context, {
    required bool useDualPane,
  }) {
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodyMedium;
    final isDark = theme.brightness == Brightness.dark;
    final fillColor = isDark
        ? AppTheme.editPostFilledColorDark
        : AppTheme.editPostFilledColorLight;
    final border = OutlineInputBorder(
      borderSide: BorderSide(color: fillColor),
      borderRadius: BorderRadius.circular(10.0),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0),
      child: Column(
        children: [
          // 顶部信息栏
          Obx(() {
            final activeTab = useDualPane ? _wideSideTab.value : null;
            return SizedBox(
              height: 44.0,
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _isExpanded.value ? '隐藏标题与名称' : '展开标题与名称',
                    color: _isExpanded.value ? theme.colorScheme.primary : null,
                    onPressed: () => _isExpanded.value = !_isExpanded.value,
                    icon: const Icon(Icons.more_horiz, size: 20.0),
                  ),
                  const SizedBox(width: 4.0),
                  Flexible(
                    child: _ForumName(
                      postListType: _postList.value.postListType,
                      forumId: _forumId.value,
                      onSelect: (forum) => _forumId.value = forum.id,
                      onOpenForumPicker: (btnCtx) => _toggleWideSideTab(
                        btnCtx,
                        ComposerPanelTab.forum,
                        useDualPane: useDualPane,
                      ),
                    ),
                  ),
                  if (_postList.value.postListType.isThreadType) ...[
                    const SizedBox(width: 8.0),
                    Text(
                      _postList.value.id!.toPostNumber(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.hintColor,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Builder(
                    builder: (btnCtx) => IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '草稿箱',
                      color: activeTab == ComposerPanelTab.drafts
                          ? theme.colorScheme.primary
                          : null,
                      onPressed: () => _toggleWideSideTab(
                        btnCtx,
                        ComposerPanelTab.drafts,
                        useDualPane: useDualPane,
                      ),
                      icon: const Icon(Icons.edit_note, size: 21.0),
                    ),
                  ),
                  if (_mode == EditPostLayoutMode.bottomSheet ||
                      _mode == EditPostLayoutMode.wideDialog ||
                      _mode == EditPostLayoutMode.dockedPane)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '在独立页面中编辑',
                      onPressed: () async {
                        final result = await AppRoutes.toEditPost(
                          postListType: _postList.value.postListType,
                          id: _postList.value.id!,
                          forumId: _forumId.value,
                          poUserHash: _poUserHash.value,
                          title: _titleController.text,
                          name: _nameController.text,
                          content: _contentController.text,
                          imagePath: _imagePath.value,
                          imageData: _imageData.value,
                          isWatermark: _isWatermark.value,
                          reportReason: _reportReason.value,
                          isAttachDeviceInfo: _isAttachDeviceInfo.value,
                        );

                        if (result is EditPostController && mounted) {
                          _forumId.value = result.forumId;
                          _poUserHash.value = result.poUserHash;
                          _titleController.text = result.title ?? '';
                          _nameController.text = result.name ?? '';
                          _contentController.text = result.content ?? '';
                          _imagePath.value = result.imagePath;
                          _imageData.value = result.imageData;
                          _isWatermark.value = result.isWatermark ??
                              SettingsService.to.isWatermark;
                          _imageConfig.value = result.imageConfig?.copy();
                          _reportReason.value = result.reportReason;
                          _isAttachDeviceInfo.value =
                              result.isAttachDeviceInfo ?? true;
                          _isExpanded.value =
                              _titleController.text.isNotEmpty ||
                                  _nameController.text.isNotEmpty;
                        } else if (result is bool && result) {
                          _isPosted = true;
                          if (widget.onSubmitted != null) {
                            widget.onSubmitted!();
                          } else {
                            Get.back();
                          }
                        }
                      },
                      icon: const Icon(Icons.open_in_new, size: 19.0),
                    ),
                  if (useDualPane)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _wideSideTab.value != null
                          ? '收起右侧表情/工具栏'
                          : '展开右侧表情/工具栏',
                      color: _wideSideTab.value != null
                          ? theme.colorScheme.primary
                          : null,
                      icon: Icon(
                        _wideSideTab.value != null
                            ? Icons.view_sidebar
                            : Icons.view_sidebar_outlined,
                        size: 20.0,
                      ),
                      onPressed: () {
                        if (_wideSideTab.value != null) {
                          _wideSideTab.value = null;
                          _persistSidePanelPref(false);
                        } else {
                          _wideSideTab.value = ComposerPanelTab.emoticons;
                          _persistSidePanelPref(true);
                        }
                      },
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '关闭发串面板',
                      icon: const Icon(Icons.close, size: 20.0),
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            );
          }),

          // 正文与可选头字段输入区
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // autocorrect: false
                final lineHeight = getLineHeight(context, 'A啊', textStyle);
                // autocorrect: true

                return SingleChildScrollViewWithScrollbar(
                  child: Obx(
                    () => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_isExpanded.value) ...[
                          if (constraints.maxWidth >= 420.0)
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _titleController,
                                    style: textStyle,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      hintText: '标题（可选）',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12.0),
                                Expanded(
                                  child: TextField(
                                    controller: _nameController,
                                    style: textStyle,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      hintText: '名称（可选）',
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            TextField(
                              controller: _titleController,
                              style: textStyle,
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: '标题',
                              ),
                            ),
                            TextField(
                              controller: _nameController,
                              style: textStyle,
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: '名称',
                              ),
                            ),
                          ],
                          const SizedBox(height: 8.0),
                        ],
                        if (_postList.value.postListType.isForum &&
                            _forumId.value == EditPost.dutyRoomId) ...[
                          _ReportReason(
                            reportReason: _reportReason.value,
                            onReportReason: (text) =>
                                _reportReason.value = text,
                          ),
                          const SizedBox(height: 6.0),
                        ],
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_imagePath.value != null ||
                                _imageData.value != null) ...[
                              _Image(
                                maxWidth: constraints.maxWidth / 3.0,
                                maxHeight: max(120.0, constraints.maxHeight - 40.0),
                                imagePath: _imagePath.value,
                                imageData: _imageData.value,
                                isWatermark: _isWatermark.value,
                                imageConfig: _imageConfig.value,
                                onCancel: () {
                                  _imagePath.value = null;
                                  _imageData.value = null;
                                  _imageConfig.value = null;
                                },
                                onWatermark: (v) => _isWatermark.value = v,
                                onImageConfig: (cfg) =>
                                    _imageConfig.value = cfg,
                                onLoadImageFile: (bytes) =>
                                    _imageData.value = bytes,
                                onPaintImage: _insertImage,
                                onImageDimensions: (w, h) {
                                  _imageWidth = w;
                                  _imageHeight = h;
                                },
                                onOpenImageSettings: (btnCtx) =>
                                    _toggleWideSideTab(
                                  btnCtx,
                                  ComposerPanelTab.image,
                                  useDualPane: useDualPane,
                                ),
                              ),
                              const SizedBox(width: 8.0),
                            ],
                            Expanded(
                              child: TextField(
                                controller: _contentController,
                                focusNode: _contentFocusNode,
                                style: textStyle,
                                maxLines: null,
                                minLines: max(
                                  ((constraints.maxHeight -
                                              (_isExpanded.value ? 64.0 : 28.0)) ~/
                                          max(lineHeight, 16.0)),
                                  4,
                                ),
                                textAlignVertical: TextAlignVertical.top,
                                decoration: InputDecoration(
                                  isDense: true,
                                  contentPadding: const EdgeInsets.all(12.0),
                                  hintText: '正文 (Ctrl+Enter 发送)',
                                  filled: true,
                                  fillColor: fillColor,
                                  enabledBorder: border,
                                  focusedBorder: OutlineInputBorder(
                                    borderSide: BorderSide(
                                      color: theme.colorScheme.primary
                                          .withValues(alpha: 0.55),
                                    ),
                                    borderRadius: BorderRadius.circular(10.0),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          Obx(
            () => _canAttachDeviceInfo
                ? _AttachDeviceInfo(
                    isChecked: _isAttachDeviceInfo.value,
                    onCheck: (v) => _isAttachDeviceInfo.value = v,
                  )
                : const SizedBox.shrink(),
          ),

          // 底部工具栏
          Obx(() {
            final activeTab = useDualPane ? _wideSideTab.value : null;
            final mobileEmoticonActive =
                _isMobileBottomSheet && _showMobileEmoticon.value;

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4.0),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TelegramHoverPopoverTrigger(
                            key: _emojiHoverKey,
                            enableHoverPeek:
                                !_isMobileBottomSheet && activeTab == null,
                            popoverWidth: AppResponsive.popoverWidth,
                            popoverMaxHeight: 400.0,
                            placement: PopoverPlacement.above,
                            popoverBuilder: (overlayCtx, dismiss) =>
                                EmoticonPickerView(
                              onInsert: _insertText,
                              onInsertSpoiler: _insertSpoiler,
                              onInsertFullWidthSpace: _insertFullWidthSpace,
                              onQuickDice: () => _insertText('[1,100]'),
                            ),
                            childBuilder: (btnCtx, isPeeking) => IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: useDualPane
                                  ? '表情与字符画（悬停预览 / 点击展开右侧栏）'
                                  : '表情与字符画',
                              color: (activeTab == ComposerPanelTab.emoticons ||
                                      mobileEmoticonActive ||
                                      isPeeking)
                                  ? theme.colorScheme.primary
                                  : null,
                              onPressed: () => _toggleWideSideTab(
                                btnCtx,
                                ComposerPanelTab.emoticons,
                                useDualPane: useDualPane,
                              ),
                              icon: const Icon(Icons.insert_emoticon),
                            ),
                          ),
                          PickImageBytes(onPickImage: (picked) {
                            debugPrint('picked image: ${picked.name}');
                            _imagePath.value = picked.path;
                            _imageData.value = picked.bytes;
                            _imageConfig.value = null;
                          }),
                          Builder(
                            builder: (btnCtx) => IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: '骰子与快捷排版',
                              color: activeTab == ComposerPanelTab.tools
                                  ? theme.colorScheme.primary
                                  : null,
                              onPressed: () => _toggleWideSideTab(
                                btnCtx,
                                ComposerPanelTab.tools,
                                useDualPane: useDualPane,
                              ),
                              icon: const Icon(AppIcons.dice, size: 18.0),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '防剧透 [h][/h]',
                            onPressed: _insertSpoiler,
                            icon: const Icon(AppIcons.spoiler, size: 18.0),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '全角空格',
                            onPressed: _insertFullWidthSpace,
                            icon: const Icon(AppIcons.fullWidthSpace, size: 18.0),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '涂鸦画板',
                            onPressed: _openPaint,
                            icon: const Icon(Icons.brush, size: 20.0),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: '保存为草稿',
                            onPressed: _saveCurrentDraft,
                            icon: const Icon(Icons.save_outlined, size: 20.0),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4.0),
                  _CookieButton(
                    mainPostId: _postList.value.postListType.isThreadType
                        ? _postList.value.id
                        : null,
                    poUserHash: _poUserHash.value,
                    isHighlighted: activeTab == ComposerPanelTab.cookie,
                    onOpenCookiePicker: (btnCtx) => _toggleWideSideTab(
                      btnCtx,
                      ComposerPanelTab.cookie,
                      useDualPane: useDualPane,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '发送 (Ctrl+Enter)',
                    color: isDark
                        ? AppTheme.colorDark
                        : theme.colorScheme.primary,
                    onPressed: _submit,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildWideOrPage(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool canDualPane = constraints.maxWidth >= 660.0;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _buildEditorColumn(
                context,
                useDualPane: canDualPane,
              ),
            ),
            if (canDualPane)
              Obx(() {
                final activeTab = _wideSideTab.value;
                return AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.centerLeft,
                  child: activeTab != null
                      ? Container(
                          width: min(
                            AppResponsive.rightPanelWidth,
                            constraints.maxWidth * 0.44,
                          ),
                          decoration: BoxDecoration(
                            color: theme.cardColor,
                            border: Border(
                              left: BorderSide(
                                color:
                                    theme.dividerColor.withValues(alpha: 0.35),
                                width: 1.0,
                              ),
                            ),
                          ),
                          child: _buildSidePanel(
                            activeTab: activeTab,
                            onTabChanged: (t) => _wideSideTab.value = t,
                            onClose: () {
                              _wideSideTab.value = null;
                              _persistSidePanelPref(false);
                            },
                          ),
                        )
                      : const SizedBox.shrink(),
                );
              }),
          ],
        );
      },
    );
  }

  Widget _buildMobileBottomSheet(BuildContext context) {
    final data = PersistentDataService.to;
    final size = MediaQuery.sizeOf(context);

    return ValueListenableBuilder<double>(
      valueListenable: data.bottomHeight,
      builder: (context, value, child) => Obx(() {
        final viewPadding = getViewPadding(context);
        final padding = getPadding(context);
        final paddingBottom = !data.isKeyboardVisible ? padding.bottom : 0.0;

        final fullHeight = size.height -
            viewPadding.top -
            PostListAppBar.height -
            paddingBottom;
        final dynamicHeight = value > 0.0 ? (fullHeight - value) : fullHeight;
        final lessHeight = fullHeight -
            (data.keyboardHeight ?? _MobileEmoticonSheet.defaultHeight) +
            (_showMobileEmoticon.value ? paddingBottom : 0.0);

        final editorHeight = (data.isKeyboardVisible || _showMobileEmoticon.value)
            ? max(min(widget.height!, lessHeight), 0.0)
            : max(min(widget.height!, dynamicHeight), 0.0);

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: editorHeight,
              child: _buildEditorColumn(context, useDualPane: false),
            ),
            if (_showMobileEmoticon.value)
              _MobileEmoticonSheet(
                isAtBottom: true,
                onTap: _insertText,
                onInsertSpoiler: _insertSpoiler,
                onInsertFullWidthSpace: _insertFullWidthSpace,
              ),
            if (!_showMobileEmoticon.value &&
                !data.isKeyboardVisible &&
                padding.bottom > 0.0)
              SizedBox(height: padding.bottom),
          ],
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DesktopImageDropTarget(
      textController: _contentController,
      acceptDropAnywhere: _mode == EditPostLayoutMode.fullPage ||
          _mode == EditPostLayoutMode.wideDialog,
      onImageImported: (img) {
        _imagePath.value = img.path;
        _imageData.value = img.bytes;
        _imageConfig.value = null;
        _imageWidth = null;
        _imageHeight = null;
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              _submit,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
        },
        child: _isMobileBottomSheet
            ? _buildMobileBottomSheet(context)
            : _buildWideOrPage(context),
      ),
    );
  }
}

TextEditingController _initController(String? text) {
  final controller = TextEditingController(text: text);
  if (text != null) {
    controller.selection = TextSelection.collapsed(offset: text.length);
  }
  return controller;
}

Future<String?> _getDeviceInfo() async {
  final deviceInfo = DeviceInfoPlugin();

  if (kIsWeb) {
    final info = await deviceInfo.webBrowserInfo;
    return 'Web ${info.browserName.name} ${info.platform ?? ''}';
  } else if (GetPlatform.isAndroid) {
    final info = await deviceInfo.androidInfo;
    final version = info.version;
    return 'Android ${info.brand} ${info.device} ${info.display} ${version.release} ${version.sdkInt}';
  } else if (GetPlatform.isIOS) {
    final info = await deviceInfo.iosInfo;
    final utsname = info.utsname;
    return 'iOS ${info.systemVersion} ${utsname.machine} ${utsname.release}';
  } else if (GetPlatform.isLinux) {
    final info = await deviceInfo.linuxInfo;
    final message = StringBuffer('Linux ${info.prettyName}');
    if (info.variant != null) {
      message.write(' ${info.variant}');
    }
    return message.toString();
  } else if (GetPlatform.isMacOS) {
    final info = await deviceInfo.macOsInfo;
    return 'macOS ${info.model} ${info.arch} ${info.osRelease}';
  } else if (GetPlatform.isWindows) {
    final info = await deviceInfo.windowsInfo;
    return 'Windows ${info.productName}';
  }

  return null;
}
