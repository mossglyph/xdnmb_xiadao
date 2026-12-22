import 'dart:collection';
import 'dart:typed_data';

import 'package:float_column/float_column.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:html_to_text/html_to_text.dart';
import 'package:xdnmb_api/xdnmb_api.dart' hide Image;

import '../data/services/settings.dart';
import '../routes/routes.dart';
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/regex.dart';
import '../utils/text.dart';
import '../utils/url.dart';
import 'desktop_interactions.dart';
import 'image.dart';
import 'listenable.dart';

Map<String, OnTagCallback> onHiddenTag(OnTagCallback onHiddenText) =>
    HashMap.fromEntries([MapEntry('h', onHiddenText)]);

/// 解析内部引用链接 `/reference?postId=123456` 中的串号；非引用链接返回 null
int? _tryParseReferencePostId(String link) {
  final uri = Uri.tryParse(link);
  if (uri == null || uri.host.isNotEmpty) return null;
  if (uri.pathSegments.isEmpty || uri.pathSegments.first != PathNames.reference) {
    return null;
  }
  return uri.queryParameters['postId'].tryParseInt();
}

class TextContent extends StatefulWidget {
  final String text;

  final int? maxLines;

  final OnTapLinkCallback? onTapLink;

  final OnImageCallback? onImage;

  const TextContent(
      {super.key,
      required this.text,
      this.maxLines,
      this.onTapLink,
      this.onImage});

  @override
  State<TextContent> createState() => _TextContentState();
}

class _TextContentState extends State<TextContent> {
  late final HtmlText _htmlText;

  @override
  void initState() {
    super.initState();

    _htmlText = HtmlText(
      context,
      widget.text,
      onTapLink: widget.onTapLink,
      onText: (context, text) => Regex.onText(text),
      isParsingTextRecursively: true,
      onImage: widget.onImage,
    );
  }

  @override
  void dispose() {
    _htmlText.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RichText(
        text: _htmlText.toTextSpan(),
        maxLines: widget.maxLines,
        overflow: widget.maxLines.textOverflow,
      );
}

class Content extends StatefulWidget {
  final PostBase post;

  final int? mainPostId;

  final String? poUserHash;

  final int? maxLines;

  final OnTapLinkCallback? onTapLink;

  /// 涂鸦后调用，参数是图片数据
  final ValueSetter<Uint8List>? onPaintImage;

  final bool displayImage;

  final bool canReturnImageData;

  final bool canTapHiddenText;

  final bool allowShowLargeImageInPlace;

  final bool enableTextSelection;

  final bool enableLinkHoverPreview;

  final Color? hiddenTextColor;

  final TextStyle? textStyle;

  final OnTextCallback? onText;

  const Content(
      {super.key,
      required this.post,
      this.mainPostId,
      this.poUserHash,
      this.maxLines,
      this.onTapLink,
      this.onPaintImage,
      this.displayImage = true,
      this.canReturnImageData = false,
      this.canTapHiddenText = false,
      this.allowShowLargeImageInPlace = true,
      this.enableTextSelection = false,
      this.enableLinkHoverPreview = true,
      this.hiddenTextColor,
      this.textStyle,
      this.onText})
      : assert(onPaintImage == null || displayImage),
        assert(!canReturnImageData || (displayImage && onPaintImage != null)),
        assert(!canTapHiddenText || onTapLink != null);

  @override
  State<Content> createState() => _ContentState();
}

class _ContentState extends State<Content> {
  HtmlText? _htmlText;

  late final String? _text;

  final List<HiddenText> _hiddenTextList = [];

  final List<TapGestureRecognizer> _linkRecognizers = [];

  bool get _hasHiddenText => _text != null;

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  void _disposeLinkRecognizers() {
    for (final r in _linkRecognizers) {
      r.dispose();
    }
    _linkRecognizers.clear();
  }

  String? _onText(BuildContext context, String text) {
    final text_ = widget.onText?.call(context, text);

    return Regex.onText(text_ ?? text) ?? text_;
  }

  void _handleLinkTap(
    BuildContext ctx,
    String link,
    String spanText,
    bool openInBackgroundTab,
  ) {
    HoverReferencePreviewController.instance.dismiss();
    HoverLinkTooltipController.instance.dismiss();

    if (openInBackgroundTab) {
      parseUrl(
        url: link,
        mainPostId: widget.mainPostId,
        poUserHash: widget.poUserHash,
        openInBackgroundTab: true,
      );
      return;
    }
    widget.onTapLink?.call(ctx, link, spanText);
  }

  InlineSpan _buildTextSpan(
    BuildContext ctx,
    String spanText,
    TextStyle spanStyle,
    String? link,
  ) {
    if (link == null) {
      return TextSpan(text: spanText, style: spanStyle);
    }

    TapGestureRecognizer? recognizer;
    if (widget.onTapLink != null) {
      recognizer = TapGestureRecognizer()
        ..onTap = () => _handleLinkTap(
              ctx,
              link,
              spanText,
              DesktopInteractionHub.isCtrlOrMetaPressed(),
            );
      _linkRecognizers.add(recognizer);
    }

    final int? refPostId = _tryParseReferencePostId(link);
    return TextSpan(
      text: spanText,
      style: spanStyle,
      recognizer: recognizer,
      mouseCursor:
          widget.onTapLink != null ? SystemMouseCursors.click : null,
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (!widget.enableLinkHoverPreview ||
            !SettingsService.isDesktopHoverEnabledSafe) {
          return;
        }
        if (refPostId != null) {
          HoverReferencePreviewController.instance.scheduleShow(
            context: ctx,
            postId: refPostId,
            globalPosition: event.position,
            mainPostId: widget.mainPostId,
            poUserHash: widget.poUserHash,
          );
        } else {
          HoverLinkTooltipController.instance.scheduleShow(
            context: ctx,
            url: link,
            globalPosition: event.position,
          );
        }
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (refPostId != null) {
          HoverReferencePreviewController.instance.scheduleClose();
        } else {
          HoverLinkTooltipController.instance.dismiss();
        }
      },
    );
  }

  void _setHtmlText() {
    if (!_hasHiddenText) {
      _disposeLinkRecognizers();
      _htmlText = HtmlText(
        context,
        widget.post.content,
        onTapLink: widget.onTapLink,
        onText: _onText,
        isParsingTextRecursively: true,
        buildText: widget.onTapLink != null ? _buildTextSpan : null,
        textStyle: widget.textStyle,
      );
    }
  }

  void _setHiddenText() {
    if (_hasHiddenText) {
      int index = 0;
      _disposeLinkRecognizers();
      _htmlText?.dispose();

      _htmlText = HtmlText(
        context,
        _text!,
        onTapLink: widget.onTapLink,
        onText: _onText,
        isParsingTextRecursively: true,
        buildText: widget.onTapLink != null ? _buildTextSpan : null,
        onTags: onHiddenTag(
          (context, element, textStyle) {
            if (widget.canTapHiddenText) {
              late final HiddenText text;
              if (index == _hiddenTextList.length) {
                text = HiddenText();
                _hiddenTextList.add(text);
              } else if (index < _hiddenTextList.length) {
                text = _hiddenTextList[index];
              } else {
                debugPrint('无效的_hiddenTextList index：$index');
                return null;
              }
              index++;

              return getHiddenText(
                context: context,
                element: element,
                textStyle: textStyle,
                hiddenColor: widget.hiddenTextColor,
                getHiddenText: () => text,
                refresh: _refresh,
                onTapLink: widget.onTapLink,
                onTapLinkWithModifier: _handleLinkTap,
              );
            } else {
              return getHiddenText(
                context: context,
                element: element,
                textStyle: textStyle,
                hiddenColor: widget.hiddenTextColor,
              );
            }
          },
        ),
        textStyle: widget.textStyle,
      );
    }
  }

  @override
  void initState() {
    super.initState();

    _text = Regex.replaceHiddenTag(widget.post.content);

    _setHtmlText();
  }

  @override
  void didUpdateWidget(covariant Content oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!_hasHiddenText &&
        (widget.textStyle != oldWidget.textStyle ||
            widget.post.content != oldWidget.post.content ||
            widget.mainPostId != oldWidget.mainPostId ||
            widget.poUserHash != oldWidget.poUserHash)) {
      assert(_hiddenTextList.isEmpty);

      _htmlText?.dispose();
      _setHtmlText();
    }
  }

  @override
  void dispose() {
    _disposeLinkRecognizers();
    for (final text in _hiddenTextList) {
      text.dispose();
    }
    _htmlText?.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    _setHiddenText();

    Widget buildRichText(BuildContext textContext) => RichText(
          text: _htmlText!.toTextSpan(),
          maxLines: widget.maxLines,
          overflow: widget.maxLines.textOverflow,
          strutStyle: widget.textStyle.sameHeightStrutStyle,
          selectionRegistrar: widget.enableTextSelection
              ? SelectionContainer.maybeOf(textContext)
              : null,
          selectionColor: widget.enableTextSelection
              ? Theme.of(textContext).textSelectionTheme.selectionColor
              : null,
        );

    final Widget text = widget.enableTextSelection
        ? SelectionArea(child: Builder(builder: buildRichText))
        : buildRichText(context);

    return ListenBuilder(
      listenable: settings.showImageListenable,
      builder: (context, child) =>
          (settings.showImage && widget.displayImage && widget.post.hasImage)
              ? FloatColumn(
                  children: [
                    Floatable(
                      float: FCFloat.start,
                      padding: const EdgeInsets.only(right: 5.0),
                      child: ThumbImage(
                        post: widget.post,
                        poUserHash: widget.poUserHash,
                        onPaintImage: widget.onPaintImage,
                        canReturnImageData: widget.canReturnImageData,
                        allowShowLargeImageInPlace:
                            widget.allowShowLargeImageInPlace,
                      ),
                    ),
                    text,
                  ],
                )
              : text,
    );
  }
}
