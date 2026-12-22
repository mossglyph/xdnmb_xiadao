import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:extended_image/extended_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:xdnmb_api/xdnmb_api.dart' hide Image;

import '../data/services/settings.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/image.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../widgets/dialog.dart';
import '../widgets/loading.dart';
import '../widgets/post.dart';
import '../widgets/size.dart';
import 'paint.dart';

const Duration _overlayDuration = Duration(milliseconds: 260);
const Duration _scaleAnimationDuration = Duration(milliseconds: 220);

/// 图片查看器的缩放适配模式
enum ImageViewerFitMode {
  /// 完整适应窗口（大图等比缩放完整显示，小图保持原尺寸不糊化）
  fitScreen,

  /// 物理像素 1:1 实际大小
  actualSize,

  /// 适应窗口宽度（长图阅读模式）
  fitWidth,

  /// 适应窗口高度（宽屏全景图阅读模式）
  fitHeight,
}

/// 基于窗口尺寸与图片原始尺寸计算的缩放指标（纯函数，便于测试）
@immutable
class ImageViewerMetrics {
  /// `BoxFit.scaleDown` 下 `totalScale == 1.0` 时的基础显示尺寸（逻辑像素）
  final Size baseSize;

  /// 原图 1:1 物理像素对应的 `totalScale`
  final double actualScale;

  /// 撑满窗口宽度对应的 `totalScale`
  final double fitWidthScale;

  /// 撑满窗口高度对应的 `totalScale`
  final double fitHeightScale;

  /// 允许的最大缩放倍率
  final double maxScale;

  /// 当前视口与图片组合的默认模式
  final ImageViewerFitMode defaultMode;

  const ImageViewerMetrics({
    required this.baseSize,
    required this.actualScale,
    required this.fitWidthScale,
    required this.fitHeightScale,
    required this.maxScale,
    required this.defaultMode,
  });

  static ImageViewerMetrics compute({
    required Size viewportSize,
    required Size imageSize,
    double devicePixelRatio = 1.0,
  }) {
    final double vpW = max(viewportSize.width, 1.0);
    final double vpH = max(viewportSize.height, 1.0);
    final double imgW = max(imageSize.width, 1.0);
    final double imgH = max(imageSize.height, 1.0);
    final double dpr = max(devicePixelRatio, 1.0);

    final FittedSizes fitted = applyBoxFit(
      BoxFit.scaleDown,
      Size(imgW, imgH),
      Size(vpW, vpH),
    );
    final Size baseSize = Size(
      max(fitted.destination.width, 1.0),
      max(fitted.destination.height, 1.0),
    );

    final double rawFitWidthScale = max(vpW / baseSize.width, 1.0);
    final double rawFitHeightScale = max(vpH / baseSize.height, 1.0);
    final double logicalActualWidth = imgW / dpr;
    final double rawActualScale = max(logicalActualWidth / baseSize.width, 1.0);

    final double maxScale = max(
      8.0,
      max(
        max(rawFitWidthScale, rawFitHeightScale) * 2.5,
        rawActualScale * 4.0,
      ),
    ).clamp(8.0, 40.0);

    final double fitWidthScale = rawFitWidthScale.clamp(1.0, maxScale);
    final double fitHeightScale = rawFitHeightScale.clamp(1.0, maxScale);
    final double actualScale = rawActualScale.clamp(1.0, maxScale);

    // 仅在手机竖屏（紧凑窄屏 + 竖向视口）下对超长竖图自动启用“适应宽度”，
    // 桌面端 / 平板 / 横屏等大屏默认始终完整适应窗口，避免撑满全宽导致无法浏览。
    final bool isCompactPortrait =
        AppResponsive.isCompactWidth(vpW) && vpH > vpW;
    final bool isUltraLongPortrait =
        imgH > vpH && (imgH / imgW) > (vpH / vpW) * 1.5;
    final ImageViewerFitMode defaultMode =
        (isCompactPortrait && isUltraLongPortrait)
            ? ImageViewerFitMode.fitWidth
            : ImageViewerFitMode.fitScreen;

    return ImageViewerMetrics(
      baseSize: baseSize,
      actualScale: actualScale,
      fitWidthScale: fitWidthScale,
      fitHeightScale: fitHeightScale,
      maxScale: maxScale,
      defaultMode: defaultMode,
    );
  }

  double scaleForMode(ImageViewerFitMode mode) {
    switch (mode) {
      case ImageViewerFitMode.fitScreen:
        return 1.0;
      case ImageViewerFitMode.actualSize:
        return actualScale;
      case ImageViewerFitMode.fitWidth:
        return fitWidthScale;
      case ImageViewerFitMode.fitHeight:
        return fitHeightScale;
    }
  }

  InitialAlignment alignmentForMode(
    ImageViewerFitMode mode,
    Size viewportSize,
  ) {
    final double scale = scaleForMode(mode);
    final double scaledW = baseSize.width * scale;
    final double scaledH = baseSize.height * scale;

    switch (mode) {
      case ImageViewerFitMode.fitScreen:
        return InitialAlignment.center;
      case ImageViewerFitMode.fitWidth:
        return scaledH > viewportSize.height + 1.0
            ? InitialAlignment.topCenter
            : InitialAlignment.center;
      case ImageViewerFitMode.fitHeight:
        return scaledW > viewportSize.width + 1.0
            ? InitialAlignment.centerLeft
            : InitialAlignment.center;
      case ImageViewerFitMode.actualSize:
        if (scaledH > viewportSize.height + 1.0 &&
            scaledW <= viewportSize.width + 1.0) {
          return InitialAlignment.topCenter;
        }
        return InitialAlignment.center;
    }
  }

  /// 双击缩放的目标倍率（尽量对齐到 1:1 清晰尺寸，同时保证明显的放大反馈）
  double doubleTapTargetScale() {
    if (actualScale > 1.35) {
      return actualScale.clamp(1.5, min(maxScale, 4.0));
    }
    return 2.0.clamp(1.0, maxScale);
  }
}

/// 在旋转（90° 整数倍）或水平镜像时对图像帧进行 GPU 变换，
/// 使 [ExtendedImage] 获得真实交换后的宽高与 100% 屏幕坐标手势（平移/缩放/边界/侧滑退出）。
class _TransformedImageKey {
  final Object innerKey;
  final int quarterTurns;
  final bool mirror;
  final ImageConfiguration configuration;

  const _TransformedImageKey({
    required this.innerKey,
    required this.quarterTurns,
    required this.mirror,
    required this.configuration,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _TransformedImageKey &&
          innerKey == other.innerKey &&
          quarterTurns == other.quarterTurns &&
          mirror == other.mirror;

  @override
  int get hashCode => Object.hash(innerKey, quarterTurns, mirror);
}

class _TransformedImageProvider extends ImageProvider<_TransformedImageKey> {
  final ImageProvider<Object> provider;
  final int quarterTurns;
  final bool mirror;

  _TransformedImageProvider({
    required this.provider,
    required int quarterTurns,
    required this.mirror,
  })  : quarterTurns = quarterTurns % 4,
        assert(quarterTurns % 4 != 0 || mirror);

  @override
  Future<_TransformedImageKey> obtainKey(ImageConfiguration configuration) =>
      provider.obtainKey(configuration).then(
            (innerKey) => _TransformedImageKey(
              innerKey: innerKey,
              quarterTurns: quarterTurns,
              mirror: mirror,
              configuration: configuration,
            ),
          );

  @override
  ImageStreamCompleter loadImage(
    _TransformedImageKey key,
    ImageDecoderCallback decode,
  ) =>
      _TransformedImageStreamCompleter(
        provider: provider,
        configuration: key.configuration,
        quarterTurns: quarterTurns,
        mirror: mirror,
      );
}

class _TransformedImageStreamCompleter extends ImageStreamCompleter {
  static const double _maxTextureDimension = 4096.0;

  final ImageProvider<Object> provider;
  final ImageConfiguration configuration;
  final int quarterTurns;
  final bool mirror;

  ImageStream? _sourceStream;
  late final ImageStreamListener _listener;
  bool _isListening = false;
  int _generation = 0;

  _TransformedImageStreamCompleter({
    required this.provider,
    required this.configuration,
    required this.quarterTurns,
    required this.mirror,
  }) {
    _listener = ImageStreamListener(
      _onSourceImage,
      onError: (Object exception, StackTrace? stackTrace) {
        reportError(
          context: ErrorDescription('transforming image frame'),
          exception: exception,
          stack: stackTrace,
        );
      },
    );
    addOnLastListenerRemovedCallback(_unsubscribe);
    _subscribe();
  }

  void _subscribe() {
    if (_isListening) return;
    _sourceStream ??= provider.resolve(configuration);
    _sourceStream!.addListener(_listener);
    _isListening = true;
  }

  void _unsubscribe() {
    if (!_isListening) return;
    _generation++;
    _sourceStream?.removeListener(_listener);
    _isListening = false;
  }

  @override
  void addListener(ImageStreamListener listener) {
    _subscribe();
    super.addListener(listener);
  }

  Future<void> _onSourceImage(ImageInfo info, bool synchronousCall) async {
    final int token = ++_generation;
    final ui.Image src = info.image;
    final double srcW = src.width.toDouble();
    final double srcH = src.height.toDouble();
    final bool swapped = quarterTurns.isOdd;
    final double rawDstW = swapped ? srcH : srcW;
    final double rawDstH = swapped ? srcW : srcH;
    final double maxDim = max(rawDstW, rawDstH);
    final double downscale =
        maxDim > _maxTextureDimension ? _maxTextureDimension / maxDim : 1.0;
    final int dstW = max((rawDstW * downscale).round(), 1);
    final int dstH = max((rawDstH * downscale).round(), 1);

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    canvas.translate(dstW / 2.0, dstH / 2.0);
    if (mirror) {
      canvas.scale(-1.0, 1.0);
    }
    if (downscale != 1.0) {
      canvas.scale(downscale, downscale);
    }
    if (quarterTurns != 0) {
      canvas.rotate(quarterTurns * pi * 0.5);
    }
    canvas.drawImage(
      src,
      Offset(-srcW / 2.0, -srcH / 2.0),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final ui.Picture picture = recorder.endRecording();

    try {
      final ui.Image transformed = await picture.toImage(dstW, dstH);
      if (!_isListening || token != _generation) {
        transformed.dispose();
        return;
      }
      setImage(
        ImageInfo(
          image: transformed,
          scale: info.scale,
          debugLabel: info.debugLabel,
        ),
      );
    } catch (e, st) {
      reportError(
        context: ErrorDescription('rasterizing rotated/mirrored image'),
        exception: e,
        stack: st,
      );
    } finally {
      picture.dispose();
      info.dispose();
    }
  }
}

class _TopOverlay extends StatelessWidget {
  final PostBase post;
  final String? poUserHash;
  final RxBool isShown;

  const _TopOverlay({
    required this.post,
    required this.isShown,
    this.poUserHash,
  });

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;

    return ChildSizeNotifier(
      builder: (context, size, child) => Obx(
        () => AnimatedPositioned(
          left: 0.0,
          right: 0.0,
          top: isShown.value
              ? 0.0
              : size.height <= 0.0
                  ? -10000.0
                  : -size.height,
          curve: AppTheme.slideCurve,
          duration: _overlayDuration,
          child: child!,
        ),
      ),
      child: ColoredBox(
        color: AppTheme.overlayBackgroundColor,
        child: Padding(
          padding: EdgeInsets.only(top: topPadding),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: AppTheme.colorDark),
            child: PostContent(
              post: post,
              poUserHash: poUserHash,
              contentMaxLines: 5,
              displayImage: false,
              hiddenTextColor: AppTheme.colorDark,
              showForumName: false,
              showReplyCount: false,
              showPoTag: true,
              showPostTags: false,
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomOverlay extends StatelessWidget {
  final RxBool isShown;
  final ValueListenable<double> scaleListenable;
  final ValueListenable<ImageViewerFitMode?> fitModeListenable;
  final ValueListenable<bool> mirrorListenable;
  final Uint8List? imageData;
  final bool isPainted;
  final bool canReturnImageData;
  final Size viewportSize;
  final VoidCallback onBack;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final ValueChanged<ImageViewerFitMode> onSelectFitMode;
  final VoidCallback onRotate;
  final VoidCallback onToggleMirror;
  final VoidCallback onPaint;
  final VoidCallback onSaveImage;
  final VoidCallback onOpenMoreMenu;
  final int galleryIndex;
  final int galleryCount;
  final VoidCallback? onPrevImage;
  final VoidCallback? onNextImage;

  const _BottomOverlay({
    required this.isShown,
    required this.scaleListenable,
    required this.fitModeListenable,
    required this.mirrorListenable,
    required this.imageData,
    required this.isPainted,
    required this.canReturnImageData,
    required this.viewportSize,
    required this.onBack,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onSelectFitMode,
    required this.onRotate,
    required this.onToggleMirror,
    required this.onPaint,
    required this.onSaveImage,
    required this.onOpenMoreMenu,
    this.galleryIndex = 0,
    this.galleryCount = 0,
    this.onPrevImage,
    this.onNextImage,
  });

  Widget _modeButton({
    required ImageViewerFitMode mode,
    required ImageViewerFitMode? activeMode,
    required String tooltip,
    required Widget icon,
  }) {
    final bool selected = activeMode == mode;
    final Color fg = selected ? Colors.white : AppTheme.colorDark;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? Colors.white.withValues(alpha: 0.18) : Colors.transparent,
        borderRadius: BorderRadius.circular(8.0),
        child: InkWell(
          borderRadius: BorderRadius.circular(8.0),
          onTap: () => onSelectFitMode(mode),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9.0, vertical: 8.0),
            child: IconTheme.merge(
              data: IconThemeData(color: fg, size: 20.0),
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: fg,
                  fontSize: 13.0,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
                child: icon,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _zoomBadge() {
    return ValueListenableBuilder<double>(
      valueListenable: scaleListenable,
      builder: (context, scale, _) {
        final int percent = (scale * 100).round();
        return Tooltip(
          message: '点击重置为适应窗口 (0)',
          child: InkWell(
            borderRadius: BorderRadius.circular(8.0),
            onTap: () => onSelectFitMode(ImageViewerFitMode.fitScreen),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 46.0),
                child: Text(
                  '$percent%',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.colorDark,
                    fontSize: 13.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _divider() => Container(
        width: 1.0,
        height: 20.0,
        margin: const EdgeInsets.symmetric(horizontal: 4.0),
        color: Colors.white24,
      );

  Widget _buildWideToolbar(double bottomPadding) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 16.0 + bottomPadding),
      child: Center(
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xCC1E1E1E),
            borderRadius: BorderRadius.circular(14.0),
            border: Border.all(color: Colors.white12),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 16.0,
                offset: Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '返回 (Esc)',
                  onPressed: onBack,
                  icon: Icon(Icons.arrow_back, color: AppTheme.colorDark),
                ),
                if (galleryCount > 1) ...[
                  _divider(),
                  IconButton(
                    tooltip: '上一张 (← / [)',
                    onPressed: onPrevImage,
                    icon: Icon(
                      Icons.chevron_left,
                      color: onPrevImage != null
                          ? AppTheme.colorDark
                          : Colors.white24,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4.0),
                    child: Text(
                      '${galleryIndex + 1} / $galleryCount',
                      style: TextStyle(
                        color: AppTheme.colorDark,
                        fontSize: 12.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '下一张 (→ / ])',
                    onPressed: onNextImage,
                    icon: Icon(
                      Icons.chevron_right,
                      color: onNextImage != null
                          ? AppTheme.colorDark
                          : Colors.white24,
                    ),
                  ),
                ],
                _divider(),
                IconButton(
                  tooltip: '缩小 (-)',
                  onPressed: onZoomOut,
                  icon: Icon(Icons.zoom_out, color: AppTheme.colorDark),
                ),
                _zoomBadge(),
                IconButton(
                  tooltip: '放大 (+)',
                  onPressed: onZoomIn,
                  icon: Icon(Icons.zoom_in, color: AppTheme.colorDark),
                ),
                _divider(),
                ValueListenableBuilder<ImageViewerFitMode?>(
                  valueListenable: fitModeListenable,
                  builder: (context, activeMode, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _modeButton(
                        mode: ImageViewerFitMode.fitScreen,
                        activeMode: activeMode,
                        tooltip: '适应窗口 (0)',
                        icon: const Icon(Icons.fit_screen),
                      ),
                      const SizedBox(width: 2.0),
                      _modeButton(
                        mode: ImageViewerFitMode.actualSize,
                        activeMode: activeMode,
                        tooltip: '原图 1:1 (1)',
                        icon: const Text('1:1'),
                      ),
                      const SizedBox(width: 2.0),
                      _modeButton(
                        mode: ImageViewerFitMode.fitWidth,
                        activeMode: activeMode,
                        tooltip: '适应宽度 (W)',
                        icon: const Icon(Icons.swap_horiz),
                      ),
                      const SizedBox(width: 2.0),
                      _modeButton(
                        mode: ImageViewerFitMode.fitHeight,
                        activeMode: activeMode,
                        tooltip: '适应高度 (H)',
                        icon: const Icon(Icons.swap_vert),
                      ),
                    ],
                  ),
                ),
                _divider(),
                IconButton(
                  tooltip: '旋转 (R)',
                  onPressed: onRotate,
                  icon: Icon(Icons.rotate_right, color: AppTheme.colorDark),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: mirrorListenable,
                  builder: (context, isMirrored, _) => IconButton(
                    tooltip: '镜像 (M)',
                    onPressed: onToggleMirror,
                    icon: Icon(
                      Icons.flip,
                      color: isMirrored ? Colors.white : AppTheme.colorDark,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '涂鸦',
                  onPressed: onPaint,
                  icon: Icon(Icons.brush, color: AppTheme.colorDark),
                ),
                IconButton(
                  tooltip: '保存 (Ctrl+S)',
                  onPressed: onSaveImage,
                  icon: Icon(Icons.save_alt, color: AppTheme.colorDark),
                ),
                if (isPainted && canReturnImageData && imageData != null)
                  IconButton(
                    tooltip: '应用涂鸦',
                    onPressed: () {
                      Get.back<Uint8List>(result: imageData);
                    },
                    icon: Icon(Icons.check, color: AppTheme.colorDark),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactToolbar(double bottomPadding) {
    final Widget row = Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        Flexible(
          child: BackButton(
            onPressed: onBack,
            color: AppTheme.colorDark,
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: '放大',
            onPressed: onZoomIn,
            icon: Icon(Icons.zoom_in, color: AppTheme.colorDark),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: '缩小',
            onPressed: onZoomOut,
            icon: Icon(Icons.zoom_out, color: AppTheme.colorDark),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: '缩放模式与更多',
            onPressed: onOpenMoreMenu,
            icon: Icon(Icons.aspect_ratio, color: AppTheme.colorDark),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: '旋转',
            onPressed: onRotate,
            icon: Icon(Icons.rotate_right, color: AppTheme.colorDark),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: '涂鸦',
            onPressed: onPaint,
            icon: Icon(Icons.brush, color: AppTheme.colorDark),
          ),
        ),
        Flexible(
          child: IconButton(
            tooltip: '保存',
            onPressed: onSaveImage,
            icon: Icon(Icons.save_alt, color: AppTheme.colorDark),
          ),
        ),
        if (isPainted && canReturnImageData && imageData != null)
          Flexible(
            child: IconButton(
              tooltip: '应用涂鸦',
              onPressed: () {
                Get.back<Uint8List>(result: imageData);
              },
              icon: Icon(Icons.check, color: AppTheme.colorDark),
            ),
          ),
      ],
    );

    return ColoredBox(
      color: AppTheme.overlayBackgroundColor,
      child: bottomPadding > 0.0
          ? Padding(
              padding: EdgeInsets.only(bottom: bottomPadding),
              child: row,
            )
          : row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final bool isWide = !AppResponsive.isCompactWidth(viewportSize.width);

    return ChildSizeNotifier(
      builder: (context, size, child) => Obx(
        () => AnimatedPositioned(
          left: 0.0,
          right: 0.0,
          bottom: isShown.value
              ? 0.0
              : size.height <= 0.0
                  ? -10000.0
                  : -size.height,
          curve: AppTheme.slideCurve,
          duration: _overlayDuration,
          child: child!,
        ),
      ),
      child: isWide
          ? _buildWideToolbar(bottomPadding)
          : _buildCompactToolbar(bottomPadding),
    );
  }
}

class _ImageDialog extends StatelessWidget {
  final ImageViewerFitMode? activeFitMode;
  final VoidCallback saveImage;
  final VoidCallback paint;
  final VoidCallback rotate;
  final VoidCallback mirror;
  final ValueChanged<ImageViewerFitMode> selectFitMode;

  const _ImageDialog({
    required this.activeFitMode,
    required this.saveImage,
    required this.paint,
    required this.rotate,
    required this.mirror,
    required this.selectFitMode,
  });

  Widget _modeOption(
    BuildContext context, {
    required ImageViewerFitMode mode,
    required String label,
    required String toast,
  }) {
    final textStyle = Theme.of(context).textTheme.titleMedium;
    final bool selected = activeFitMode == mode;
    return SimpleDialogOption(
      onPressed: () {
        selectFitMode(mode);
        showToast(toast);
        Get.back();
      },
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: textStyle),
          if (selected) const Icon(Icons.check, size: 18.0),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.titleMedium;

    return SimpleDialog(
      children: [
        SimpleDialogOption(
          onPressed: () {
            saveImage();
            Get.back();
          },
          child: Text('保存', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () {
            paint();
            Get.back();
          },
          child: Text('涂鸦', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () {
            rotate();
            Get.back();
          },
          child: Text('旋转', style: textStyle),
        ),
        SimpleDialogOption(
          onPressed: () {
            mirror();
            Get.back();
          },
          child: Text('镜像', style: textStyle),
        ),
        const Divider(height: 1.0),
        _modeOption(
          context,
          mode: ImageViewerFitMode.fitScreen,
          label: '适应窗口',
          toast: '已切换为适应窗口',
        ),
        _modeOption(
          context,
          mode: ImageViewerFitMode.actualSize,
          label: '原图 1:1',
          toast: '已切换为原图 1:1',
        ),
        _modeOption(
          context,
          mode: ImageViewerFitMode.fitWidth,
          label: '适应宽度',
          toast: '已切换为适应宽度',
        ),
        _modeOption(
          context,
          mode: ImageViewerFitMode.fitHeight,
          label: '适应高度',
          toast: '已切换为适应高度',
        ),
      ],
    );
  }
}

class _ExtendedImageCanvas extends StatefulWidget {
  final UniqueKey heroTag;
  final bool enableHero;
  final ImageProvider<Object> provider;
  final Size viewportSize;
  final int initialQuarterTurns;
  final bool initialMirror;
  final bool enableSlideOutPage;
  final ValueNotifier<double>? scaleNotifier;
  final ValueNotifier<ImageViewerFitMode?>? fitModeNotifier;
  final ValueNotifier<bool>? mirrorNotifier;

  const _ExtendedImageCanvas({
    super.key,
    required this.heroTag,
    required this.provider,
    required this.viewportSize,
    this.enableHero = true,
    this.initialQuarterTurns = 0,
    this.initialMirror = false,
    this.enableSlideOutPage = true,
    this.scaleNotifier,
    this.fitModeNotifier,
    this.mirrorNotifier,
  });

  @override
  State<_ExtendedImageCanvas> createState() => _ExtendedImageCanvasState();
}

class _ExtendedImageCanvasState extends State<_ExtendedImageCanvas>
    with SingleTickerProviderStateMixin {
  final GlobalKey<ExtendedImageGestureState> _gestureKey = GlobalKey();
  late final AnimationController _scaleAnimationController;
  Animation<double>? _scaleAnimation;
  VoidCallback? _scaleAnimationListener;

  late int _quarterTurns;
  late bool _mirror;
  ImageViewerFitMode? _selectedFitMode;
  ImageViewerMetrics? _lastMetrics;
  ({double scale, Offset offset})? _wheelPanOverride;

  bool get _isVerticallyScrollable {
    final metrics = _lastMetrics;
    final details = _gestureKey.currentState?.gestureDetails;
    if (metrics == null || details == null) return false;
    final double scale = details.totalScale ?? 1.0;
    return metrics.baseSize.height * scale > widget.viewportSize.height + 2.0;
  }

  bool get _isHorizontallyScrollable {
    final metrics = _lastMetrics;
    final details = _gestureKey.currentState?.gestureDetails;
    if (metrics == null || details == null) return false;
    final double scale = details.totalScale ?? 1.0;
    return metrics.baseSize.width * scale > widget.viewportSize.width + 2.0;
  }

  /// 通过方向键或长图普通滚轮平滑平移当前缩放画面；若该方向已无法继续平移则返回 false
  bool panBy(Offset delta) {
    final state = _gestureKey.currentState;
    final details = state?.gestureDetails;
    if (state == null || details == null) return false;

    if (delta.dx != 0 && delta.dy == 0) {
      if (!_isHorizontallyScrollable) return false;
      if (delta.dx > 0 && details.boundary.left) return false;
      if (delta.dx < 0 && details.boundary.right) return false;
    }
    if (delta.dy != 0 && delta.dx == 0) {
      if (!_isVerticallyScrollable) return false;
      if (delta.dy > 0 && details.boundary.top) return false;
      if (delta.dy < 0 && details.boundary.bottom) return false;
    }

    state.gestureDetails = GestureDetails(
      offset: (details.offset ?? Offset.zero) + delta,
      totalScale: details.totalScale,
      gestureDetails: details,
      actionType: ActionType.pan,
      userOffset: true,
    );
    return true;
  }

  void _onInnerPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent &&
        event.kind == PointerDeviceKind.mouse &&
        _isVerticallyScrollable &&
        !DesktopInteractionHub.isCtrlOrMetaPressed()) {
      final details = _gestureKey.currentState?.gestureDetails;
      if (details != null) {
        _wheelPanOverride = (
          scale: details.totalScale ?? 1.0,
          offset: (details.offset ?? Offset.zero) +
              Offset(-event.scrollDelta.dx, -event.scrollDelta.dy),
        );
      }
    }
  }

  void _onOuterPointerSignal(PointerSignalEvent event) {
    final override = _wheelPanOverride;
    _wheelPanOverride = null;
    if (override == null) return;
    final state = _gestureKey.currentState;
    final current = state?.gestureDetails;
    if (state == null || current == null) return;
    state.gestureDetails = GestureDetails(
      offset: override.offset,
      totalScale: override.scale,
      gestureDetails: current,
      actionType: ActionType.pan,
      userOffset: true,
    );
  }

  @override
  void initState() {
    super.initState();
    _quarterTurns = widget.initialQuarterTurns % 4;
    _mirror = widget.initialMirror;
    _syncNotifier(widget.mirrorNotifier, _mirror);
    _scaleAnimationController = AnimationController(
      vsync: this,
      duration: _scaleAnimationDuration,
    );
  }

  @override
  void didUpdateWidget(covariant _ExtendedImageCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.provider != oldWidget.provider) {
      _quarterTurns = widget.initialQuarterTurns % 4;
      _mirror = widget.initialMirror;
      _syncNotifier(widget.mirrorNotifier, _mirror);
      _selectedFitMode = null;
      _lastMetrics = null;
    }
  }

  @override
  void dispose() {
    _stopScaleAnimation();
    _scaleAnimationController.dispose();
    super.dispose();
  }

  void _syncNotifier<T>(ValueNotifier<T>? notifier, T value) {
    if (notifier == null || notifier.value == value) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && notifier.value != value) {
          notifier.value = value;
        }
      });
    } else {
      notifier.value = value;
    }
  }

  void _stopScaleAnimation() {
    if (_scaleAnimationListener != null) {
      _scaleAnimation?.removeListener(_scaleAnimationListener!);
      _scaleAnimationListener = null;
    }
    _scaleAnimation = null;
    if (_scaleAnimationController.isAnimating) {
      _scaleAnimationController.stop();
    }
    _scaleAnimationController.reset();
  }

  Offset _globalViewportCenter() {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      return box.localToGlobal(box.size.center(Offset.zero));
    }
    return Offset(
      widget.viewportSize.width * 0.5,
      widget.viewportSize.height * 0.5,
    );
  }

  void _animateScale({
    required ExtendedImageGestureState state,
    required double targetScale,
    required Offset focalPoint,
  }) {
    final double begin = state.gestureDetails?.totalScale ?? 1.0;
    final double maxScale =
        state.imageGestureConfig?.maxScale ?? _lastMetrics?.maxScale ?? 8.0;
    final double minScale = state.imageGestureConfig?.minScale ?? 1.0;
    final double end = targetScale.clamp(minScale, maxScale);
    if ((end - begin).abs() < 0.005) {
      return;
    }

    _stopScaleAnimation();
    final CurvedAnimation curved = CurvedAnimation(
      parent: _scaleAnimationController,
      curve: Curves.easeOutCubic,
    );
    _scaleAnimation = Tween<double>(begin: begin, end: end).animate(curved);
    _scaleAnimationListener = () {
      final double? value = _scaleAnimation?.value;
      if (value != null && state.mounted) {
        state.handleDoubleTap(scale: value, doubleTapPosition: focalPoint);
      }
    };
    _scaleAnimation!.addListener(_scaleAnimationListener!);
    _scaleAnimationController.forward();
  }

  void _onDoubleTap(ExtendedImageGestureState state) {
    final double current = state.gestureDetails?.totalScale ?? 1.0;
    final Offset focalPoint =
        state.pointerDownPosition ?? _globalViewportCenter();
    if (current > 1.05) {
      _selectedFitMode = ImageViewerFitMode.fitScreen;
      _syncNotifier(widget.fitModeNotifier, ImageViewerFitMode.fitScreen);
      _animateScale(state: state, targetScale: 1.0, focalPoint: focalPoint);
    } else {
      final double target = _lastMetrics?.doubleTapTargetScale() ?? 2.0;
      _selectedFitMode = null;
      _animateScale(state: state, targetScale: target, focalPoint: focalPoint);
    }
  }

  void zoomIn() {
    final ExtendedImageGestureState? state = _gestureKey.currentState;
    if (state == null) return;
    final double current = state.gestureDetails?.totalScale ?? 1.0;
    _animateScale(
      state: state,
      targetScale: current * 1.5,
      focalPoint: _globalViewportCenter(),
    );
  }

  void zoomOut() {
    final ExtendedImageGestureState? state = _gestureKey.currentState;
    if (state == null) return;
    final double current = state.gestureDetails?.totalScale ?? 1.0;
    _animateScale(
      state: state,
      targetScale: current / 1.5,
      focalPoint: _globalViewportCenter(),
    );
  }

  void setFitMode(ImageViewerFitMode mode) {
    _stopScaleAnimation();
    final ExtendedImageGestureState? state = _gestureKey.currentState;
    final ImageViewerMetrics? metrics = _lastMetrics;
    setState(() {
      _selectedFitMode = mode;
    });
    _syncNotifier(widget.fitModeNotifier, mode);

    if (state != null && metrics != null) {
      final double targetScale = metrics.scaleForMode(mode);
      final InitialAlignment alignment =
          metrics.alignmentForMode(mode, widget.viewportSize);
      state.gestureDetails = GestureDetails(
        totalScale: targetScale,
        offset: Offset.zero,
        initialAlignment: alignment,
      );
      _syncNotifier(widget.scaleNotifier, targetScale);
    } else {
      state?.reset();
    }
  }

  void rotate() {
    _stopScaleAnimation();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      _selectedFitMode = ImageViewerFitMode.fitScreen;
      _lastMetrics = null;
    });
    _syncNotifier(widget.fitModeNotifier, ImageViewerFitMode.fitScreen);
    _syncNotifier(widget.scaleNotifier, 1.0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _gestureKey.currentState?.gestureDetails = GestureDetails(
        totalScale: 1.0,
        offset: Offset.zero,
        initialAlignment: InitialAlignment.center,
      );
    });
  }

  void toggleMirror() {
    setState(() {
      _mirror = !_mirror;
    });
    _syncNotifier(widget.mirrorNotifier, _mirror);
  }

  ImageViewerFitMode? _inferModeForScale(
    double scale,
    ImageViewerMetrics? metrics,
  ) {
    if (metrics == null) {
      return (scale - 1.0).abs() < 0.03 ? ImageViewerFitMode.fitScreen : null;
    }
    if (_selectedFitMode != null &&
        (scale - metrics.scaleForMode(_selectedFitMode!)).abs() < 0.03) {
      return _selectedFitMode;
    }
    if ((scale - 1.0).abs() < 0.03) {
      return ImageViewerFitMode.fitScreen;
    }
    if (metrics.actualScale > 1.03 &&
        (scale - metrics.actualScale).abs() < 0.03) {
      return ImageViewerFitMode.actualSize;
    }
    if (metrics.fitWidthScale > 1.03 &&
        (scale - metrics.fitWidthScale).abs() < 0.03) {
      return ImageViewerFitMode.fitWidth;
    }
    if (metrics.fitHeightScale > 1.03 &&
        (scale - metrics.fitHeightScale).abs() < 0.03) {
      return ImageViewerFitMode.fitHeight;
    }
    return null;
  }

  void _onGestureDetailsChanged(GestureDetails? details) {
    final double scale = details?.totalScale ?? 1.0;
    _syncNotifier(widget.scaleNotifier, scale);
    _syncNotifier(
      widget.fitModeNotifier,
      _inferModeForScale(scale, _lastMetrics),
    );
  }

  GestureConfig _buildGestureConfig(ExtendedImageState state) {
    final ui.Image? img = state.extendedImageInfo?.image;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final ImageViewerMetrics metrics = img != null
        ? ImageViewerMetrics.compute(
            viewportSize: widget.viewportSize,
            imageSize: Size(img.width.toDouble(), img.height.toDouble()),
            devicePixelRatio: dpr,
          )
        : ImageViewerMetrics.compute(
            viewportSize: widget.viewportSize,
            imageSize: widget.viewportSize,
            devicePixelRatio: dpr,
          );
    _lastMetrics = metrics;

    final ImageViewerFitMode effectiveMode =
        _selectedFitMode ?? metrics.defaultMode;
    final double initialScale = metrics.scaleForMode(effectiveMode);
    final InitialAlignment initialAlignment =
        metrics.alignmentForMode(effectiveMode, widget.viewportSize);

    final double? liveScale =
        _gestureKey.currentState?.gestureDetails?.totalScale;
    final double currentScale = liveScale ?? initialScale;
    _syncNotifier(
      widget.fitModeNotifier,
      liveScale != null
          ? _inferModeForScale(liveScale, metrics)
          : effectiveMode,
    );
    _syncNotifier(widget.scaleNotifier, currentScale);

    return GestureConfig(
      minScale: 1.0,
      animationMinScale: 0.75,
      maxScale: metrics.maxScale,
      animationMaxScale: metrics.maxScale * 1.15,
      speed: 1.0,
      inertialSpeed: 100.0,
      initialScale: initialScale,
      initialAlignment: initialAlignment,
      inPageView: false,
      cacheGesture: false,
      hitTestBehavior: HitTestBehavior.opaque,
      reverseMousePointerScrollDirection: true,
      gestureDetailsIsChanged: _onGestureDetailsChanged,
    );
  }

  ImageProvider<Object> _effectiveProvider() {
    if (_quarterTurns == 0 && !_mirror) {
      return widget.provider;
    }
    return _TransformedImageProvider(
      provider: widget.provider,
      quarterTurns: _quarterTurns,
      mirror: _mirror,
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: _onOuterPointerSignal,
        child: ExtendedImage(
          image: _effectiveProvider(),
          width: double.infinity,
          height: double.infinity,
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          mode: ExtendedImageMode.gesture,
          extendedImageGestureKey: _gestureKey,
          enableSlideOutPage: widget.enableSlideOutPage,
          initGestureConfigHandler: _buildGestureConfig,
          onDoubleTap: _onDoubleTap,
          heroBuilderForSlidingPage: (Widget result) {
            final Widget wrapped = Listener(
              behavior: HitTestBehavior.translucent,
              onPointerSignal: _onInnerPointerSignal,
              child: result,
            );
            if (!widget.enableHero) return wrapped;
            return Hero(
              tag: widget.heroTag,
              transitionOnUserGestures: true,
              child: wrapped,
            );
          },
        ),
      ),
    );
  }
}

class ImageController {
  final UniqueKey heroTag;
  final Rxn<PostBase> post;
  final String? poUserHash;
  final Rxn<Uint8List> imageData;
  final bool canReturnImageData;
  final int quarterTurns;
  final bool mirror;
  final List<PostBase> galleryPosts;
  final RxInt galleryIndex;

  bool _isPainted = false;

  bool get hasGallery => galleryPosts.length > 1;

  bool get canGoPrev => hasGallery && galleryIndex.value > 0;

  bool get canGoNext =>
      hasGallery && galleryIndex.value < galleryPosts.length - 1;

  bool selectGalleryIndex(int index) {
    if (!hasGallery || index < 0 || index >= galleryPosts.length) {
      return false;
    }
    if (index == galleryIndex.value) return false;
    galleryIndex.value = index;
    post.value = galleryPosts[index];
    imageData.value = null;
    _isPainted = false;
    return true;
  }

  ImageController({
    required this.heroTag,
    PostBase? post,
    this.poUserHash,
    Uint8List? imageData,
    this.canReturnImageData = false,
    this.quarterTurns = 0,
    this.mirror = false,
    this.galleryPosts = const [],
    int initialGalleryIndex = 0,
  })  : assert(post == null || post.hasImage),
        assert((post != null && imageData == null) ||
            (post == null && imageData != null)),
        post = Rxn(post),
        imageData = Rxn(imageData),
        galleryIndex = initialGalleryIndex
            .clamp(0, max(galleryPosts.length - 1, 0))
            .toInt()
            .obs;
}

class ImageView extends StatefulWidget {
  final ImageController? controller;

  const ImageView({super.key, this.controller});

  @override
  State<ImageView> createState() => _ImageViewState();
}

class _ImageViewState extends State<ImageView> {
  late final ImageController _controller;
  final GlobalKey<_ExtendedImageCanvasState> _canvasKey = GlobalKey();
  final GlobalKey<ExtendedImageSlidePageState> _slidePageKey = GlobalKey();

  late final RxBool _isOverlayShown;
  final ValueNotifier<double> _scaleNotifier = ValueNotifier<double>(1.0);
  final ValueNotifier<ImageViewerFitMode?> _fitModeNotifier =
      ValueNotifier<ImageViewerFitMode?>(ImageViewerFitMode.fitScreen);
  final ValueNotifier<bool> _mirrorNotifier = ValueNotifier<bool>(false);

  bool _isPoppingDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? Get.arguments as ImageController;
    _isOverlayShown = (kIsWeb || GetPlatform.isDesktop).obs;
    _mirrorNotifier.value = _controller.mirror;
    DesktopInteractionHub.instance.pushMainShortcutsSuppression();
  }

  @override
  void dispose() {
    DesktopInteractionHub.instance.popMainShortcutsSuppression();
    _scaleNotifier.dispose();
    _fitModeNotifier.dispose();
    _mirrorNotifier.dispose();
    super.dispose();
  }

  void _goPrevImage() {
    if (_controller.canGoPrev) {
      _controller.selectGalleryIndex(_controller.galleryIndex.value - 1);
    }
  }

  void _goNextImage() {
    if (_controller.canGoNext) {
      _controller.selectGalleryIndex(_controller.galleryIndex.value + 1);
    }
  }

  void _handleArrowLeft() {
    final bool panned =
        _canvasKey.currentState?.panBy(const Offset(96.0, 0.0)) ?? false;
    if (!panned) {
      _goPrevImage();
    }
  }

  void _handleArrowRight() {
    final bool panned =
        _canvasKey.currentState?.panBy(const Offset(-96.0, 0.0)) ?? false;
    if (!panned) {
      _goNextImage();
    }
  }

  int get _disposeDistance => Get.isRegistered<SettingsService>()
      ? SettingsService.to.imageDisposeDistance
      : 120;

  Future<Uint8List?> _loadImage() async {
    if (_canvasKey.currentState != null) {
      final post = _controller.post.value;
      if (post != null) {
        return loadImage(post);
      } else {
        return _controller.imageData.value;
      }
    }
    return null;
  }

  Future<void> _paint() async {
    final data = await _loadImage();
    if (data != null) {
      final result = await AppRoutes.toPaint(PaintController(data));
      if (result is Uint8List) {
        _controller.post.value = null;
        _controller.imageData.value = result;
        _controller._isPainted = true;
      }
    }
  }

  Future<void> _saveImage() async {
    if (_canvasKey.currentState != null) {
      final post = _controller.post.value;
      if (post != null) {
        savePostImage(post);
      } else if (_controller.imageData.value != null) {
        saveImageData(_controller.imageData.value!);
      }
    } else {
      showToast('图片正在加载或者加载失败，无法保存');
    }
  }

  void _toggleOverlay() => _isOverlayShown.value = !_isOverlayShown.value;

  void _hideOverlay() {
    if (_isOverlayShown.value) {
      _isOverlayShown.value = false;
    }
  }

  void _openMenu() {
    _hideOverlay();
    Get.dialog(
      _ImageDialog(
        activeFitMode: _fitModeNotifier.value,
        saveImage: _saveImage,
        paint: _paint,
        rotate: () => _canvasKey.currentState?.rotate(),
        mirror: () => _canvasKey.currentState?.toggleMirror(),
        selectFitMode: (mode) => _canvasKey.currentState?.setFitMode(mode),
      ),
    );
  }

  Future<void> _handlePopRequest() async {
    if (_isPoppingDialogOpen) return;

    if (_controller._isPainted && _controller.imageData.value != null) {
      _isPoppingDialogOpen = true;
      try {
        final result = await Get.dialog(
          ApplyImageDialog(
            onApply: _controller.canReturnImageData
                ? () => Get.back(result: _controller.imageData.value)
                : null,
            onSave: !_controller.canReturnImageData
                ? () async {
                    await saveImageData(_controller.imageData.value!);
                    Get.back(result: true);
                  }
                : null,
            onCancel: () => Get.back(result: false),
            onNotSave: () => Get.back(result: true),
          ),
        );

        if (result is bool && result) {
          Get.back<Uint8List>();
        } else if (result is Uint8List) {
          Get.back<Uint8List>(result: result);
        }
      } finally {
        _isPoppingDialogOpen = false;
      }
    } else {
      _hideOverlay();
      Get.back<Uint8List>();
    }
  }

  Widget _buildImageBody(Size viewportSize) {
    final PostBase? post = _controller.post.value;
    final Uint8List? imageData = _controller.imageData.value;

    if (post != null) {
      final Widget thumbImage = CachedNetworkImage(
        imageUrl: post.thumbImageUrl!,
        cacheKey: post.thumbImageKey!,
        cacheManager: xdnmbImageCacheManagerOrNull,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        errorWidget: (context, url, error) =>
            loadingImageErrorBuilder(context, url, error, showError: false),
        imageBuilder: (context, imageProvider) => _ExtendedImageCanvas(
          heroTag: _controller.heroTag,
          enableHero: false,
          provider: imageProvider,
          viewportSize: viewportSize,
          initialQuarterTurns: _controller.quarterTurns,
          initialMirror: _controller.mirror,
          enableSlideOutPage: true,
        ),
      );

      return CachedNetworkImage(
        imageUrl: post.imageUrl!,
        cacheKey: post.imageKey!,
        cacheManager: xdnmbImageCacheManagerOrNull,
        fadeInDuration: Duration.zero,
        fadeOutDuration: Duration.zero,
        progressIndicatorBuilder: (context, url, progress) => Stack(
          children: [
            thumbImage,
            const TopCenterLoadingText(),
            if (progress.progress != null)
              Center(
                child: CircularProgressIndicator(value: progress.progress),
              ),
          ],
        ),
        errorWidget: (context, url, error) => Stack(
          children: [
            thumbImage,
            Align(
              alignment: Alignment.topCenter,
              child: Text(
                '图片加载失败：$error',
                style: AppTheme.boldRedPostContentTextStyle,
                strutStyle: AppTheme.boldRedPostContentStrutStyle,
              ),
            ),
          ],
        ),
        imageBuilder: (context, imageProvider) => _ExtendedImageCanvas(
          key: _canvasKey,
          heroTag: _controller.heroTag,
          enableHero: true,
          provider: imageProvider,
          viewportSize: viewportSize,
          initialQuarterTurns: _controller.quarterTurns,
          initialMirror: _controller.mirror,
          enableSlideOutPage: true,
          scaleNotifier: _scaleNotifier,
          fitModeNotifier: _fitModeNotifier,
          mirrorNotifier: _mirrorNotifier,
        ),
      );
    }

    if (imageData != null) {
      return _ExtendedImageCanvas(
        key: _canvasKey,
        heroTag: _controller.heroTag,
        enableHero: true,
        provider: MemoryImage(imageData),
        viewportSize: viewportSize,
        initialQuarterTurns: _controller.quarterTurns,
        initialMirror: _controller.mirror,
        enableSlideOutPage: true,
        scaleNotifier: _scaleNotifier,
        fitModeNotifier: _fitModeNotifier,
        mirrorNotifier: _mirrorNotifier,
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handlePopRequest();
      },
      child: ExtendedImageSlidePage(
        key: _slidePageKey,
        slideAxis: SlideAxis.both,
        slideType: SlideType.onlyImage,
        slidePageBackgroundHandler: (offset, pageSize) =>
            defaultSlidePageBackgroundHandler(
          offset: offset,
          pageSize: pageSize,
          color: Colors.black,
          pageGestureAxis: SlideAxis.both,
        ),
        slideEndHandler: (
          offset, {
          ExtendedImageSlidePageState? state,
          ScaleEndDetails? details,
        }) {
          final double threshold = max(_disposeDistance.toDouble(), 1.0);
          final bool shouldPop =
              offset.dx.abs() >= threshold || offset.dy.abs() >= threshold;
          if (shouldPop && _controller._isPainted) {
            _handlePopRequest();
            return false;
          }
          return shouldPop;
        },
        onSlidingPage: (state) {
          if (state.isSliding) {
            _hideOverlay();
          }
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewportSize = Size(
              constraints.maxWidth,
              max(constraints.maxHeight - topPadding, 1.0),
            );

            return Obx(() {
              final PostBase? post = _controller.post.value;
              final Uint8List? imageData = _controller.imageData.value;
              final int galleryIndex = _controller.galleryIndex.value;
              final bool hasGallery = _controller.hasGallery;

              return CallbackShortcuts(
                bindings: <ShortcutActivator, VoidCallback>{
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _handlePopRequest,
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _canvasKey.currentState?.panBy(const Offset(0.0, 96.0)),
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _canvasKey.currentState?.panBy(const Offset(0.0, -96.0)),
                  const SingleActivator(LogicalKeyboardKey.arrowLeft):
                      _handleArrowLeft,
                  const SingleActivator(LogicalKeyboardKey.arrowRight):
                      _handleArrowRight,
                  const SingleActivator(LogicalKeyboardKey.pageUp):
                      _goPrevImage,
                  const SingleActivator(LogicalKeyboardKey.pageDown):
                      _goNextImage,
                  const SingleActivator(LogicalKeyboardKey.bracketLeft):
                      _goPrevImage,
                  const SingleActivator(LogicalKeyboardKey.bracketRight):
                      _goNextImage,
                  const SingleActivator(LogicalKeyboardKey.equal): () =>
                      _canvasKey.currentState?.zoomIn(),
                  const SingleActivator(LogicalKeyboardKey.numpadAdd): () =>
                      _canvasKey.currentState?.zoomIn(),
                  const SingleActivator(LogicalKeyboardKey.minus): () =>
                      _canvasKey.currentState?.zoomOut(),
                  const SingleActivator(LogicalKeyboardKey.numpadSubtract): () =>
                      _canvasKey.currentState?.zoomOut(),
                  const SingleActivator(LogicalKeyboardKey.digit0): () =>
                      _canvasKey.currentState
                          ?.setFitMode(ImageViewerFitMode.fitScreen),
                  const SingleActivator(LogicalKeyboardKey.numpad0): () =>
                      _canvasKey.currentState
                          ?.setFitMode(ImageViewerFitMode.fitScreen),
                  const SingleActivator(LogicalKeyboardKey.digit1): () =>
                      _canvasKey.currentState
                          ?.setFitMode(ImageViewerFitMode.actualSize),
                  const SingleActivator(LogicalKeyboardKey.numpad1): () =>
                      _canvasKey.currentState
                          ?.setFitMode(ImageViewerFitMode.actualSize),
                  const SingleActivator(LogicalKeyboardKey.keyW): () =>
                      _canvasKey.currentState
                          ?.setFitMode(ImageViewerFitMode.fitWidth),
                  const SingleActivator(LogicalKeyboardKey.keyH): () =>
                      _canvasKey.currentState
                          ?.setFitMode(ImageViewerFitMode.fitHeight),
                  const SingleActivator(LogicalKeyboardKey.keyR): () =>
                      _canvasKey.currentState?.rotate(),
                  const SingleActivator(LogicalKeyboardKey.keyM): () =>
                      _canvasKey.currentState?.toggleMirror(),
                  const SingleActivator(
                    LogicalKeyboardKey.keyS,
                    control: true,
                  ): _saveImage,
                  const SingleActivator(
                    LogicalKeyboardKey.keyS,
                    meta: true,
                  ): _saveImage,
                },
                child: Focus(
                  autofocus: true,
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    body: Stack(
                      children: [
                        Padding(
                          padding: EdgeInsets.only(top: topPadding),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: _toggleOverlay,
                            onLongPress: _openMenu,
                            onSecondaryTap: _handlePopRequest,
                            child: _buildImageBody(viewportSize),
                          ),
                        ),
                        if (hasGallery && _isOverlayShown.value) ...[
                          if (_controller.canGoPrev)
                            Positioned(
                              left: 16.0,
                              top: 0.0,
                              bottom: 0.0,
                              child: Center(
                                child: Material(
                                  color: const Color(0x991E1E1E),
                                  shape: const CircleBorder(),
                                  child: IconButton(
                                    tooltip: '上一张 (← / [)',
                                    iconSize: 28.0,
                                    color: Colors.white,
                                    icon: const Icon(Icons.chevron_left),
                                    onPressed: _goPrevImage,
                                  ),
                                ),
                              ),
                            ),
                          if (_controller.canGoNext)
                            Positioned(
                              right: 16.0,
                              top: 0.0,
                              bottom: 0.0,
                              child: Center(
                                child: Material(
                                  color: const Color(0x991E1E1E),
                                  shape: const CircleBorder(),
                                  child: IconButton(
                                    tooltip: '下一张 (→ / ])',
                                    iconSize: 28.0,
                                    color: Colors.white,
                                    icon: const Icon(Icons.chevron_right),
                                    onPressed: _goNextImage,
                                  ),
                                ),
                              ),
                            ),
                        ],
                        if (post != null)
                          _TopOverlay(
                            post: post,
                            poUserHash: _controller.poUserHash,
                            isShown: _isOverlayShown,
                          ),
                        _BottomOverlay(
                          isShown: _isOverlayShown,
                          scaleListenable: _scaleNotifier,
                          fitModeListenable: _fitModeNotifier,
                          mirrorListenable: _mirrorNotifier,
                          imageData: imageData,
                          isPainted: _controller._isPainted,
                          canReturnImageData: _controller.canReturnImageData,
                          viewportSize: viewportSize,
                          galleryIndex: galleryIndex,
                          galleryCount: _controller.galleryPosts.length,
                          onPrevImage:
                              _controller.canGoPrev ? _goPrevImage : null,
                          onNextImage:
                              _controller.canGoNext ? _goNextImage : null,
                          onBack: _handlePopRequest,
                          onZoomIn: () => _canvasKey.currentState?.zoomIn(),
                          onZoomOut: () => _canvasKey.currentState?.zoomOut(),
                          onSelectFitMode: (mode) =>
                              _canvasKey.currentState?.setFitMode(mode),
                          onRotate: () => _canvasKey.currentState?.rotate(),
                          onToggleMirror: () =>
                              _canvasKey.currentState?.toggleMirror(),
                          onPaint: _paint,
                          onSaveImage: _saveImage,
                          onOpenMoreMenu: _openMenu,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            });
          },
        ),
      ),
    );
  }
}
