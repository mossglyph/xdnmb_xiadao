import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Element;
import 'package:html_to_text/html_to_text.dart';

import '../data/services/settings.dart';
import 'desktop_interaction.dart';
import 'regex.dart';
import 'theme.dart';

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

    final text = HtmlText(
      context,
      content,
      onText: (context, text) => Regex.onText(text),
      isParsingTextRecursively: true,
      textStyle: textStyle,
      overrodeTextStyle: overrideStyle,
      buildText: (ctx, spanText, spanStyle, link) {
        final recognizer = TapGestureRecognizer()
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
          };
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
          },
          onExit: (event) {
            if (event.kind != PointerDeviceKind.mouse) return;
            if (hiddenText._isHovering) {
              hiddenText._isHovering = false;
              refresh();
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
