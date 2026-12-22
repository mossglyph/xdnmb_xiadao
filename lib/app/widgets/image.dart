import 'package:align_positioned/align_positioned.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:xdnmb_api/xdnmb_api.dart' hide Image;

import '../data/services/image.dart';
import '../data/services/persistent.dart';
import '../data/services/settings.dart';
import '../modules/image.dart';
import '../modules/paint.dart';
import '../routes/routes.dart';
import '../utils/extensions.dart';
import '../utils/image.dart';
import '../utils/navigation.dart';
import '../utils/platform_file.dart';
import '../utils/toast.dart';
import 'anchored_popover.dart';
import 'dialog.dart';
import 'loading.dart';
import 'post_list_scope.dart';

/// 串详情页内为图片查看器提供同串多图列表上下文（支持 ← / → 左右切图）
class ThreadImageGalleryScope extends InheritedWidget {
  final ValueGetter<List<PostBase>> getImagePosts;

  const ThreadImageGalleryScope({
    super.key,
    required this.getImagePosts,
    required super.child,
  });

  static ThreadImageGalleryScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ThreadImageGalleryScope>();

  @override
  bool updateShouldNotify(covariant ThreadImageGalleryScope oldWidget) =>
      getImagePosts != oldWidget.getImagePosts;
}

bool _shouldOffsetAutoHideAppBar(BuildContext context) =>
    SettingsService.to.isEffectiveAutoHideAppBar &&
    !PostListScope.isInSplitPane(context);

double? _getWidgetOffset(BuildContext context) {
  final renderBox = context.findRenderObject();
  if (renderBox != null) {
    final viewport = RenderAbstractViewport.of(renderBox);
    var offset = viewport.getOffsetToReveal(renderBox, 0.0).offset;
    final controller = PostListScope.controllerOf(context);
    if (_shouldOffsetAutoHideAppBar(context)) {
      offset -= controller.appBarHeight;
    }

    return offset;
  }

  return null;
}

class _ThumbImageLayout extends StatelessWidget {
  final Widget child;

  // ignore: unused_element
  const _ThumbImageLayout({required this.child});

  @override
  Widget build(BuildContext context) {
    final isWaterfallCard = WaterfallGridScope.isWaterfallOf(context);
    final maxThumbExtent =
        isWaterfallCard ? ThumbImage.waterfallMaxExtent : ThumbImage.maxWidth;

    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: ThumbImage.minWidth,
          maxWidth: (constraints.maxWidth / 3.0)
              .clamp(ThumbImage.minWidth, maxThumbExtent),
          minHeight: ThumbImage.minHeight,
          maxHeight: maxThumbExtent,
        ),
        child: child,
      ),
    );
  }
}

class _RawThumbImage extends StatelessWidget {
  final String imageUrl;

  final String cacheKey;

  final ProgressIndicatorBuilder? progressIndicatorBuilder;

  final LoadingErrorWidgetBuilder? errorWidget;

  const _RawThumbImage(
      // ignore: unused_element
      {required this.imageUrl,
      required this.cacheKey,
      this.progressIndicatorBuilder,
      this.errorWidget});

  @override
  Widget build(BuildContext context) => _ThumbImageLayout(
        child: CachedNetworkImage(
          imageUrl: imageUrl,
          cacheKey: cacheKey,
          cacheManager: xdnmbImageCacheManagerOrNull,
          fit: BoxFit.contain,
          progressIndicatorBuilder: progressIndicatorBuilder,
          errorWidget: errorWidget,
        ),
      );
}

class _LargeImageDialog extends StatelessWidget {
  final PostBase post;

  /// 涂鸦后调用，参数是图片数据
  final ValueSetter<Uint8List>? onPaintImage;

  final bool canReturnImageData;

  final VoidCallback toImage;

  final VoidCallback rotate;

  final VoidCallback mirror;

  const _LargeImageDialog(
      // ignore: unused_element
      {required this.post,
      this.onPaintImage,
      this.canReturnImageData = false,
      required this.toImage,
      required this.rotate,
      required this.mirror});

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.titleMedium;

    return SimpleDialog(
      children: [
        SimpleDialogOption(
          onPressed: () {
            postListBack();
            toImage();
          },
          child: Text('查看', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () async {
            postListBack();
            await savePostImage(post);
          },
          child: Text('保存', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () async {
            postListBack();
            final data = await loadImage(post);
            if (data != null) {
              final result = await AppRoutes.toPaint(
                  PaintController(data, canReturnImageData));
              if (onPaintImage != null && result is Uint8List) {
                onPaintImage!(result);
              }
            }
          },
          child: Text('涂鸦', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () {
            postListBack();
            rotate();
          },
          child: Text('旋转', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () {
            postListBack();
            mirror();
          },
          child: Text('镜像', style: textStyle),
        ),
      ],
    );
  }
}

class _LargeImage extends StatefulWidget {
  final PostBase post;

  /// 涂鸦后调用，参数是图片数据
  final ValueSetter<Uint8List>? onPaintImage;

  final bool canReturnImageData;

  final VoidCallback toImage;

  _LargeImage(
      {super.key,
      required this.post,
      this.onPaintImage,
      this.canReturnImageData = false,
      required this.toImage})
      : assert(post.hasImage);

  @override
  State<_LargeImage> createState() => _LargeImageState();
}

class _LargeImageState extends State<_LargeImage> {
  final RxInt _quarterTurns = 0.obs;

  final RxBool _mirror = false.obs;

  PostBase get _post => widget.post;

  void _jumpToPosition(BuildContext context) {
    final offset = _getWidgetOffset(context);
    if (offset != null) {
      final scrollController =
          PostListScope.controllerOf(context).scrollController;
      if (scrollController != null && scrollController.hasClients) {
        final position = scrollController.position;
        if (offset < position.pixels) {
          scrollController.jumpTo(
              offset.clamp(position.minScrollExtent, position.maxScrollExtent));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => CachedNetworkImage(
        imageUrl: _post.imageUrl!,
        cacheKey: _post.imageKey!,
        cacheManager: xdnmbImageCacheManagerOrNull,
        progressIndicatorBuilder: (context, url, progress) =>
            AlignPositioned.relative(
          alignment: Alignment.center,
          container: _RawThumbImage(
              imageUrl: _post.thumbImageUrl!, cacheKey: _post.thumbImageKey!),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LoadingText(),
              const SizedBox(height: 5.0),
              Visibility.maintain(
                  visible: progress.progress != null,
                  child: CircularProgressIndicator(value: progress.progress)),
            ],
          ),
        ),
        errorWidget: (context, url, error) => _ThumbImageLayout(
            child: loadingImageErrorBuilder(context, url, error,
                showError: false)),
        imageBuilder: (context, imageProvider) => Padding(
          padding: const EdgeInsets.only(bottom: 5.0),
          child: SizedBox(
            width: double.infinity,
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                    minWidth: ThumbImage.minWidth,
                    minHeight: ThumbImage.minHeight),
                child: GestureDetector(
                  onLongPress: () => postListDialog(_LargeImageDialog(
                    post: _post,
                    onPaintImage: widget.onPaintImage,
                    canReturnImageData: widget.canReturnImageData,
                    toImage: widget.toImage,
                    rotate: () {
                      _quarterTurns.value += 1;
                      _jumpToPosition(context);
                    },
                    mirror: () => _mirror.value = !_mirror.value,
                  )),
                  child: Obx(
                    () => RotatedBox(
                      quarterTurns: _quarterTurns.value,
                      child: Transform(
                        transform: mirrorTransform(_mirror.value),
                        alignment: Alignment.center,
                        child: Image(image: imageProvider, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class ThumbImage extends StatefulWidget {
  static const double minWidth = 70.0;

  static const double maxWidth = 250.0;

  static const double waterfallMaxExtent = 112.0;

  static const double minHeight = minWidth;

  static const double maxHeight = maxWidth;

  final PostBase post;

  final String? poUserHash;

  /// 涂鸦后调用，参数是图片数据
  final ValueSetter<Uint8List>? onPaintImage;

  final bool canReturnImageData;

  final bool allowShowLargeImageInPlace;

  ThumbImage(
      {super.key,
      required this.post,
      this.poUserHash,
      this.onPaintImage,
      this.canReturnImageData = false,
      this.allowShowLargeImageInPlace = true})
      : assert(post.hasImage);

  @override
  State<ThumbImage> createState() => _ThumbImageState();
}

class _ThumbImageState extends State<ThumbImage> {
  final UniqueKey _heroTag = UniqueKey();

  final GlobalKey<_LargeImageState> _largeImageKey =
      GlobalKey<_LargeImageState>();

  bool _hasError = false;

  bool _isShowingLargeImage = false;

  double? _onTapScrollPosition;

  PostBase get _post => widget.post;

  Future<void> _toImage() async {
    List<PostBase> galleryPosts = const [];
    int initialIndex = 0;
    final scope = ThreadImageGalleryScope.maybeOf(context);
    if (scope != null) {
      final list = scope.getImagePosts();
      final idx = list.indexWhere((p) => p.id == _post.id);
      if (idx >= 0 && list.length > 1) {
        galleryPosts = list;
        initialIndex = idx;
      }
    }

    final result = await AppRoutes.toImage(ImageController(
        heroTag: _heroTag,
        post: _post,
        poUserHash: widget.poUserHash,
        canReturnImageData: widget.canReturnImageData,
        quarterTurns: _largeImageKey.currentState?._quarterTurns.value ?? 0,
        mirror: _largeImageKey.currentState?._mirror.value ?? false,
        galleryPosts: galleryPosts,
        initialGalleryIndex: initialIndex));
    if (widget.onPaintImage != null && result is Uint8List) {
      widget.onPaintImage!(result);
    }
  }

  void _showThumbContextMenu(BuildContext context, Offset globalPosition) {
    showCursorContextMenu(
      context: context,
      globalPosition: globalPosition,
      header: '图片操作',
      items: [
        CursorContextMenuItem(
          icon: Icons.open_in_full,
          label: '查看大图',
          onTap: _toImage,
        ),
        CursorContextMenuItem(
          icon: Icons.download_outlined,
          label: '保存原图',
          onTap: () => savePostImage(_post),
        ),
        CursorContextMenuItem(
          icon: Icons.brush_outlined,
          label: '涂鸦',
          onTap: () async {
            final data = await loadImage(_post);
            if (data != null) {
              final result = await AppRoutes.toPaint(
                  PaintController(data, widget.canReturnImageData));
              if (widget.onPaintImage != null && result is Uint8List) {
                widget.onPaintImage!(result);
              }
            }
          },
        ),
        if (_post.imageUrl != null)
          CursorContextMenuItem(
            icon: Icons.link,
            label: '复制图片链接',
            dividerBefore: true,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: _post.imageUrl!));
              showToast('已复制图片链接');
            },
          ),
      ],
    );
  }

  void _setScrollPosition() {
    final controller = PostListScope.controllerOf(context);
    final scrollController = controller.scrollController;
    if (scrollController != null && scrollController.hasClients) {
      final pixels = scrollController.position.pixels;
      _onTapScrollPosition = _shouldOffsetAutoHideAppBar(context)
          ? (pixels + controller.appBarHeight)
          : pixels;
    } else {
      _onTapScrollPosition = null;
    }
  }

  void _jumpToPosition() {
    final offset = _getWidgetOffset(context);
    if (offset != null) {
      final controller = PostListScope.controllerOf(context);
      final scrollController = controller.scrollController;
      if (scrollController != null && scrollController.hasClients) {
        final position = scrollController.position;
        final pixels = position.pixels;
        var pos = _onTapScrollPosition;
        if (pos != null) {
          if (_shouldOffsetAutoHideAppBar(context)) {
            pos -= controller.appBarHeight;
          }
          if (pos > offset && offset < pixels) {
            scrollController.jumpTo(
                pos.clamp(position.minScrollExtent, position.maxScrollExtent));
            return;
          }
        }
        if (offset < pixels) {
          scrollController.jumpTo(
              offset.clamp(position.minScrollExtent, position.maxScrollExtent));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final isWaterfallCard = WaterfallGridScope.isWaterfallOf(context);
    final allowInPlaceLargeImage =
        widget.allowShowLargeImageInPlace && !isWaterfallCard;
    final showLargeImage = _isShowingLargeImage && allowInPlaceLargeImage;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (details) =>
            _showThumbContextMenu(context, details.globalPosition),
        onTap: () async {
        if (showLargeImage) {
          if (mounted) {
            _jumpToPosition();
            setState(() => _isShowingLargeImage = false);
          }
        } else if (allowInPlaceLargeImage && settings.showLargeImageInPost) {
          if (mounted) {
            _setScrollPosition();
            setState(() => _isShowingLargeImage = true);
          }
        } else {
          await _toImage();
        }
      },
      child: Hero(
        tag: _heroTag,
        transitionOnUserGestures: true,
        child: showLargeImage
            ? _LargeImage(
                key: _largeImageKey,
                post: _post,
                onPaintImage: widget.onPaintImage,
                canReturnImageData: widget.canReturnImageData,
                toImage: _toImage)
            : _RawThumbImage(
                imageUrl: _hasError ? _post.imageUrl! : _post.thumbImageUrl!,
                cacheKey: _hasError ? _post.imageKey! : _post.thumbImageKey!,
                progressIndicatorBuilder: loadingThumbImageIndicatorBuilder,
                errorWidget: (context, url, error) {
                  // 因为部分 GIF 略缩图显示会出错，所以小图加载错误就加载大图
                  if (!_hasError) {
                    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                      if (mounted) {
                        setState(() => _hasError = true);
                      }
                    });
                  }

                  return _hasError
                      ? loadingImageErrorBuilder(context, url, error,
                          showError: false)
                      : const SizedBox.shrink();
                },
              ),
      ),
      ),
    );
  }
}

Future<void> pickImage(ValueSetter<String> onPickImage) async {
  if (kIsWeb) {
    showToast('当前网页环境请使用字节流图片选择器');
    return;
  }
  final data = PersistentDataService.to;
  final image = ImageService.to;

  if (image.hasStoragePermission && image.hasPhotoLibraryPermission) {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'xdnmb',
        initialDirectory: GetPlatform.isDesktop ? data.pictureDirectory : null,
        type: GetPlatform.isIOS ? FileType.image : FileType.custom,
        allowedExtensions:
            GetPlatform.isIOS ? null : ['gif', 'jpeg', 'jpg', 'png'],
        windowsOptions: const WindowsOptions(lockParentWindow: true),
        linuxOptions: const LinuxOptions(lockParentWindow: true),
      );

      if (file != null) {
        final path = file.path;
        if (path != null) {
          if (GetPlatform.isDesktop) {
            data.pictureDirectory = p.dirname(path);
          }
          onPickImage(path);
        } else {
          showToast('无法获取图片具体路径');
        }
      }
    } catch (e) {
      showToast('选取图片失败：$e');
    }
  } else {
    showToast('没有权限读取图片');
  }
}

class PickedImageResult {
  final String name;
  final Uint8List bytes;
  final String? path;

  const PickedImageResult({
    required this.name,
    required this.bytes,
    this.path,
  });
}

Future<void> pickImageBytes(ValueSetter<PickedImageResult> onPick) async {
  final data = PersistentDataService.to;
  final image = ImageService.to;

  if (image.hasStoragePermission && image.hasPhotoLibraryPermission) {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: '霞岛EX',
        initialDirectory:
            (!kIsWeb && GetPlatform.isDesktop) ? data.pictureDirectory : null,
        type: (!kIsWeb && GetPlatform.isIOS) ? FileType.image : FileType.custom,
        allowedExtensions: (!kIsWeb && GetPlatform.isIOS)
            ? null
            : ['gif', 'jpeg', 'jpg', 'png'],
        windowsOptions: const WindowsOptions(lockParentWindow: true),
        linuxOptions: const LinuxOptions(lockParentWindow: true),
      );

      if (file != null) {
        Uint8List? bytes;
        String? path;
        if (!kIsWeb) {
          path = file.path;
          if (path != null && GetPlatform.isDesktop) {
            data.pictureDirectory = p.dirname(path);
          }
          if (path != null) {
            bytes = await readLocalFileBytes(path);
          }
        }
        bytes ??= await file.readAsBytes();
        onPick(PickedImageResult(name: file.name, bytes: bytes, path: path));
      }
    } catch (e) {
      showToast('选取图片失败：$e');
    }
  } else {
    showToast('没有权限读取图片');
  }
}

class PickImage extends StatelessWidget {
  /// 选取图片后调用，参数为图片路径
  final ValueSetter<String> onPickImage;

  const PickImage({super.key, required this.onPickImage});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: '加载图片',
        onPressed: () => pickImage(onPickImage),
        icon: const Icon(Icons.image),
      );
}

class PickImageBytes extends StatelessWidget {
  final ValueSetter<PickedImageResult> onPickImage;

  const PickImageBytes({super.key, required this.onPickImage});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: '加载图片',
        onPressed: () => pickImageBytes(onPickImage),
        icon: const Icon(Icons.image),
      );
}
