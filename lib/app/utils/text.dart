import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Element;
import 'package:html_to_text/html_to_text.dart';

import '../data/services/settings.dart';
import '../routes/routes.dart';
import '../widgets/desktop_interactions.dart';
import 'desktop_interaction.dart';
import 'extensions.dart';
import 'regex.dart';
import 'theme.dart';

/// 解析内部引用链接 `/reference?postId=123456` 中的串号；非引用链接返回 null
int? tryParseReferencePostId(String link) {
  final uri = Uri.tryParse(link);
  if (uri == null || uri.host.isNotEmpty) return null;
  if (uri.pathSegments.isEmpty || uri.pathSegments.first != PathNames.reference) {
    return null;
  }
  return uri.queryParameters['postId'].tryParseInt();
}

/// 支持桌面端鼠标中键按下拦截的链接手势识别器：
/// - 左键沿用 [TapGestureRecognizer]；
/// - 中键按下时在 `RenderParagraph` 阶段同步触发 [onMiddlePointerDown]，
///   提前向 [MiddleClickCoordinator] 声明命中链接，避免误入自动滚屏。
class LinkTapGestureRecognizer extends TapGestureRecognizer {
  void Function(PointerDownEvent event)? onMiddlePointerDown;

  @override
  void addPointer(PointerDownEvent event) {
    if (onMiddlePointerDown != null &&
        event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kMiddleMouseButton) != 0) {
      onMiddlePointerDown!(event);
      return;
    }
    super.addPointer(event);
  }
}

class HiddenText {
  HtmlText? _text;

  final List<TapGestureRecognizer> _recognizers = [];

  bool _isVisible = false;

  bool _isHovering = false;

  bool get isRevealed => _isVisible || _isHovering;

  HiddenText();

  void _trigger() => _isVisible = !_isVisible;

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  void dispose() {
    _clearRecognizers();
    _text?.dispose();
  }
}

TextSpan getHiddenText({
  required BuildContext context,
  required Element element,
  required TextStyle textStyle,
  Color? hiddenColor,
  ValueGetter<HiddenText>? getHiddenText,
  VoidCallback? refresh,
  OnTapLinkCallback? onTapLink,
  void Function(BuildContext context, String link, String text,
          bool openInBackgroundTab)?
      onTapLinkWithModifier,
  void Function(
    PointerDownEvent event,
    BuildContext context,
    String link,
    String spanText,
  )? onMiddlePointerDownLink,
  int? mainPostId,
  String? poUserHash,
  bool enableLinkHoverPreview = true,
}) {
  assert((getHiddenText != null && refresh != null && onTapLink != null) ||
      (getHiddenText == null && refresh == null && onTapLink == null));

  final content = element.innerHtml;
  final size = getTextSize(context, '啊$content', textStyle);

  if (getHiddenText != null && refresh != null && onTapLink != null) {
    final hiddenText = getHiddenText();
    hiddenText._clearRecognizers();
    final bool revealed = hiddenText.isRevealed;
    final TextStyle overrideStyle = TextStyle(
      decoration: revealed ? null : TextDecoration.lineThrough,
      decorationColor: revealed ? null : (hiddenColor ?? AppTheme.textColor),
      decorationThickness: revealed ? null : (size.height + 5.0),
    );

    late final HtmlText text;
    text = HtmlText(
      context,
      content,
      onText: (context, text) => Regex.onText(text),
      isParsingTextRecursively: true,
      textStyle: textStyle,
      overrodeTextStyle: overrideStyle,
      buildText: (ctx, spanText, spanStyle, link) {
        final int? refPostId =
            link != null ? tryParseReferencePostId(link) : null;
        final recognizer = LinkTapGestureRecognizer()
          ..onTap = () {
            if (link != null && hiddenText.isRevealed) {
              if (onTapLinkWithModifier != null) {
                onTapLinkWithModifier(
                  ctx,
                  link,
                  spanText,
                  DesktopInteractionHub.isCtrlOrMetaPressed(),
                );
              } else {
                onTapLink(ctx, link, spanText);
              }
            } else {
              hiddenText._trigger();
              refresh();
            }
          }
          ..onMiddlePointerDown = (link != null &&
                  onMiddlePointerDownLink != null)
              ? (event) {
                  if (hiddenText.isRevealed) {
                    onMiddlePointerDownLink(event, ctx, link, spanText);
                  }
                }
              : null;
        hiddenText._recognizers.add(recognizer);

        return TextSpan(
          text: spanText,
          style: spanStyle.merge(overrideStyle),
          recognizer: recognizer,
          mouseCursor: SystemMouseCursors.click,
          onEnter: (event) {
            if (event.kind != PointerDeviceKind.mouse) return;
            if (!SettingsService.isDesktopHoverEnabledSafe) return;
            if (!hiddenText._isHovering) {
              hiddenText._isHovering = true;
              refresh();
            }
            if (link != null && enableLinkHoverPreview) {
              if (refPostId != null) {
                HoverReferencePreviewController.instance.scheduleShow(
                  context: ctx,
                  postId: refPostId,
                  globalPosition: event.position,
                  mainPostId: mainPostId,
                  poUserHash: poUserHash,
                );
              } else {
                HoverLinkTooltipController.instance.scheduleShow(
                  context: ctx,
                  url: link,
                  globalPosition: event.position,
                );
              }
            }
          },
          onExit: (event) {
            if (event.kind != PointerDeviceKind.mouse) return;
            if (!identical(hiddenText._text, text)) return;
            if (hiddenText._isHovering) {
              hiddenText._isHovering = false;
              refresh();
            }
            if (link != null) {
              if (refPostId != null) {
                HoverReferencePreviewController.instance.scheduleClose();
              } else {
                HoverLinkTooltipController.instance.dismiss();
              }
            }
          },
        );
      },
    );

    hiddenText._text?.dispose();
    hiddenText._text = text;

    return text.toTextSpan();
  }

  return htmlToTextSpan(
    context,
    content,
    onText: (context, text) => Regex.onText(text),
    isParsingTextRecursively: true,
    textStyle: textStyle,
    overrodeTextStyle: TextStyle(
      decoration: TextDecoration.lineThrough,
      decorationColor: hiddenColor ?? AppTheme.textColor,
      decorationThickness: size.height + 5.0,
    ),
  );
}

String htmlToPlainText(BuildContext context, String html) =>
    htmlToTextSpan(context, html).toPlainText();

Size getTextSize(BuildContext context, String text, TextStyle? style) {
  final TextPainter textPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr)
    ..layout();

  return Size(textPainter.width, textPainter.height);
}

double getLineHeight(BuildContext context, String text, TextStyle? style) {
  final TextPainter textPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr);

  return textPainter.preferredLineHeight;
}
