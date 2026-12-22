import 'dart:async';
import 'dart:math';

import 'package:expandable_text/expandable_text.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html_to_text/html_to_text.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/tag.dart';
import '../data/services/settings.dart';
import '../data/services/tag.dart';
import '../data/services/time.dart';
import '../data/services/user.dart';
import '../utils/desktop_interaction.dart';
import '../utils/extensions.dart';
import '../utils/theme.dart';
import '../utils/time.dart';
import '../utils/toast.dart';
import 'content.dart';
import 'desktop_interactions.dart';
import 'dialog.dart';
import 'forum_name.dart';
import 'listenable.dart';
import 'post_list_scope.dart';
import 'scroll.dart';
import 'tag.dart';
import 'time.dart';
import 'tooltip.dart';

class _PostUser extends StatelessWidget {
  final String userHash;

  final bool isAdmin;

  final bool isPo;

  final bool showPoTag;

  final TextStyle? textStyle;

  const _PostUser(
      // ignore: unused_element
      {required this.userHash,
      this.isAdmin = false,
      this.isPo = false,
      this.showPoTag = false,
      this.textStyle});

  @override
  Widget build(BuildContext context) {
    final user = UserService.to;
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: Listenable.merge([
        if (showPoTag && isPo) settings.showPoCookieTagListenable,
        if (!isAdmin && isPo) settings.poCookieColorListenable,
        settings.showUserCookieNoteListenable,
        if (!isAdmin) settings.showUserCookieColorListenable,
        user.cookieNotifier,
      ]),
      builder: (context, child) {
        TextStyle style = (textStyle ?? AppTheme.postHeaderTextStyle).merge(
          TextStyle(
            color: isAdmin
                ? Colors.red
                : ((settings.showUserCookieColor
                        ? user.getCookieColor(userHash)
                        : null) ??
                    (isPo ? settings.poCookieColor : null)),
          ),
        );
        final fontWeight = style.fontWeight;
        if ((isAdmin || isPo) &&
            (fontWeight == null ||
                fontWeight.toInt() < FontWeight.bold.toInt())) {
          style = style.merge(const TextStyle(fontWeight: FontWeight.bold));
        }

        Widget cookie = RichText(
          text: htmlToTextSpan(context, userHash, textStyle: style),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          strutStyle: style.sameHeightStrutStyle,
        );

        if (showPoTag && isPo && settings.showPoCookieTag) {
          final tagStyle =
              style.merge(const TextStyle(fontWeight: FontWeight.normal));

          cookie = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Tag(
                  text: 'Po',
                  textStyle: tagStyle,
                  strutStyle: tagStyle.sameHeightStrutStyle,
                ),
              ),
              const SizedBox(width: 3.0),
              Flexible(flex: 2, child: cookie),
            ],
          );
        }

        final String? note =
            settings.showUserCookieNote ? user.getCookieNote(userHash) : null;

        return note != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  cookie,
                  Text(
                    note,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                    strutStyle: style.sameHeightStrutStyle,
                  ),
                ],
              )
            : cookie;
      },
    );
  }
}

class _PostTime extends StatefulWidget {
  final DateTime postTime;

  final bool showFullTime;

  final bool longPressPostTimeToSwitch;

  final TextStyle? textStyle;

  const _PostTime(
      // ignore: unused_element
      {required this.postTime,
      this.showFullTime = true,
      this.longPressPostTimeToSwitch = true,
      this.textStyle});

  @override
  State<_PostTime> createState() => _PostTimeState();
}

class _PostTimeState extends State<_PostTime> {
  @override
  void initState() {
    super.initState();

    final time = TimeService.to;
    if (SettingsService.to.showRelativeTime &&
        widget.postTime.isAfter(time.now)) {
      time.updateTime();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final time = TimeService.to;
    final textStyle = widget.textStyle ?? AppTheme.postHeaderTextStyle;
    final strutStyle = widget.textStyle != null
        ? StrutStyle.fromTextStyle(widget.textStyle!)
        : AppTheme.postHeaderStrutStyle;

    return ListenBuilder(
      listenable: settings.showRelativeTimeListenable,
      builder: (context, child) => PostTime(
        enableSwitch: widget.longPressPostTimeToSwitch,
        isShowRelativeTime: settings.showRelativeTime,
        relativeTime: (context) => Text(
          time.relativeTime(widget.postTime),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: textStyle,
          strutStyle: strutStyle,
        ),
        absoluteTime: Text(
          widget.showFullTime
              ? fullFormatTime(widget.postTime)
              : formatTime(widget.postTime),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: textStyle,
          strutStyle: strutStyle,
        ),
      ),
    );
  }
}

class _PostId extends StatelessWidget {
  final int postId;

  final bool longPressPostIdToCopy;

  /// 串号被按时调用，参数是串号
  final ValueSetter<int>? onTapPostId;

  final TextStyle? textStyle;

  const _PostId(
      // ignore: unused_element
      {required this.postId,
      this.longPressPostIdToCopy = true,
      this.onTapPostId,
      this.textStyle});

  @override
  Widget build(BuildContext context) {
    final text = Text(postId.toPostNumber(),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: textStyle ?? AppTheme.postHeaderTextStyle,
        strutStyle: textStyle != null
            ? StrutStyle.fromTextStyle(textStyle!)
            : AppTheme.postHeaderStrutStyle);

    return (longPressPostIdToCopy || onTapPostId != null)
        ? MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onTapPostId != null ? () => onTapPostId!(postId) : null,
              onLongPress: longPressPostIdToCopy
                  ? () async {
                      await Clipboard.setData(
                          ClipboardData(text: postId.toPostReference()));
                      showToast('已复制 ${postId.toPostReference()}');
                    }
                  : null,
              child: text,
            ),
          )
        : text;
  }
}

class _PostReplyCount extends StatelessWidget {
  final int replyCount;

  final TextStyle? textStyle;

  const _PostReplyCount(
      // ignore: unused_element
      {required this.replyCount,
      this.textStyle});

  @override
  Widget build(BuildContext context) {
    final style = textStyle ?? AppTheme.postHeaderTextStyle;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
            padding: const EdgeInsets.only(top: 2.0, right: 2.0),
            child: Icon(
              Icons.mode_comment_outlined,
              size: style.fontSize != null ? (style.fontSize! + 2.0) : 16.0,
              color: AppTheme.headerColor,
            )),
        Flexible(
          child: Text(
            '$replyCount',
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: style,
            strutStyle: textStyle != null
                ? StrutStyle.fromTextStyle(textStyle!)
                : AppTheme.postHeaderStrutStyle,
          ),
        ),
      ],
    );
  }
}

class _PostTitle extends StatelessWidget {
  final String title;

  final TextStyle? textStyle;

  // ignore: unused_element
  const _PostTitle({required this.title, this.textStyle});

  @override
  Widget build(BuildContext context) {
    TextStyle spanTextStyle = (textStyle ?? AppTheme.postContentTextStyle);
    final fontWeight = spanTextStyle.fontWeight?.toInt();
    if (fontWeight == null || fontWeight < FontWeight.bold.toInt()) {
      spanTextStyle =
          spanTextStyle.merge(const TextStyle(fontWeight: FontWeight.bold));
    }

    return RichText(
      text: TextSpan(
        text: '标题：',
        children: [
          htmlToTextSpan(
            context,
            title,
            textStyle: spanTextStyle,
          ),
        ],
        style: (textStyle ?? AppTheme.postContentTextStyle).merge(
          const TextStyle(
            color: AppTheme.headerColor,
            fontWeight: FontWeight.normal,
          ),
        ),
      ),
      strutStyle: spanTextStyle.sameHeightStrutStyle,
    );
  }
}

class _PostName extends StatelessWidget {
  final String name;

  final TextStyle? textStyle;

  // ignore: unused_element
  const _PostName({required this.name, this.textStyle});

  @override
  Widget build(BuildContext context) {
    TextStyle spanTextStyle = (textStyle ?? AppTheme.postContentTextStyle);
    final fontWeight = spanTextStyle.fontWeight?.toInt();
    if (fontWeight == null || fontWeight < FontWeight.bold.toInt()) {
      spanTextStyle =
          spanTextStyle.merge(const TextStyle(fontWeight: FontWeight.bold));
    }

    return RichText(
      text: TextSpan(
        text: '名称：',
        children: [
          htmlToTextSpan(
            context,
            name,
            textStyle: spanTextStyle,
          ),
        ],
        style: (textStyle ?? AppTheme.postContentTextStyle).merge(
          const TextStyle(
            color: AppTheme.headerColor,
            fontWeight: FontWeight.normal,
          ),
        ),
      ),
      strutStyle: spanTextStyle.sameHeightStrutStyle,
    );
  }
}

class _PostSage extends StatelessWidget {
  final TextStyle? textStyle;

  // ignore: unused_element
  const _PostSage({this.textStyle});

  @override
  Widget build(BuildContext context) {
    final style = textStyle ?? AppTheme.postContentTextStyle;
    final fontSize = style.fontSize;
    final fontWeight = style.fontWeight;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.ideographic,
      children: [
        // autocorrect: false
        Flexible(
            child: Text(
          '本串已经被SAGE',
          style: style.merge(TextStyle(
            color: Colors.red,
            fontWeight: (fontWeight == null ||
                    fontWeight.toInt() < FontWeight.bold.toInt())
                ? FontWeight.bold
                : fontWeight,
          )),
          strutStyle: textStyle != null
              ? StrutStyle.fromTextStyle(textStyle!)
              : AppTheme.postContentStrutStyle,
        )),
        const SizedBox(width: 5.0),
        QuestionTooltip(
          message: '被SAGE的串不会因为新回复而被顶上来，且一定时间后无法回复',
          size: fontSize != null ? (fontSize - 2.0) : null,
        ),
      ],
      // autocorrect: true
    );
  }
}

class _PostTagDialog extends StatelessWidget {
  final PostBase post;

  final TagData tag;

  final ValueSetter<int>? onDeleteTag;

  const _PostTagDialog(
      // ignore: unused_element
      {required this.post,
      required this.tag,
      this.onDeleteTag});

  @override
  Widget build(BuildContext context) => SimpleDialog(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (post.isNormalPost) Text(post.toPostNumber()),
            Flexible(child: Tag.fromTagData(tag: tag)),
          ].withSpaceBetween(width: 5.0),
        ),
        children: [
          AddOrReplacePostTag(post: post),
          AddOrEditTag(editedTag: tag),
          AddOrReplacePostTag(
              post: post, replacedTag: tag, onDeleteTag: onDeleteTag),
          DeletePostTag(postId: post.id, tag: tag, onDelete: onDeleteTag),
          ToTaggedPostList(tag.id),
          NewTabToTaggedPostList(tag),
          NewTabBackgroundToTaggedPostList(tag),
        ],
      );
}

class _PostTag extends StatefulWidget {
  final PostBase post;

  final bool isPinned;

  final TextStyle? textStyle;

  final ValueSetter<int>? onDeleteTag;

  const _PostTag(
      // ignore: unused_element
      {required this.post,
      this.isPinned = false,
      this.textStyle,
      this.onDeleteTag});

  @override
  State<_PostTag> createState() => _PostTagState();
}

class _PostTagState extends State<_PostTag> {
  late Stream<List<int>?> _stream;

  PostBase get _post => widget.post;

  void _setStream() =>
      _stream = TagService.getPostTagsIdStream(_post.id).map((event) {
        if (event.isNotEmpty) {
          debugPrint('串 ${_post.toPostNumber()} 有标签');
        }

        return event.isNotEmpty ? event.last : null;
      });

  @override
  void initState() {
    super.initState();

    _setStream();
  }

  @override
  void didUpdateWidget(covariant _PostTag oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.post.id != oldWidget.post.id) {
      _setStream();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tagService = TagService.to;

    return StreamBuilder<List<int>?>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          debugPrint('获取串 ${_post.toPostNumber()} 标签失败：${snapshot.error}');
        }

        if (snapshot.hasData) {
          return ListenBuilder(
            listenable: tagService.tagListenable(snapshot.data!),
            builder: (context, child) {
              final Widget wrap = Wrap(
                alignment: WrapAlignment.end,
                spacing: 10.0,
                runSpacing: 5.0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final tag in tagService.getTagsData(snapshot.data!))
                    Tag.fromTagData(
                      tag: tag,
                      textStyle:
                          widget.textStyle ?? AppTheme.postContentTextStyle,
                      strutStyle: widget.textStyle == null
                          ? AppTheme.postContentStrutStyle
                          : null,
                      onTap: () => postListDialog(_PostTagDialog(
                        post: _post,
                        tag: tag,
                        onDeleteTag: widget.onDeleteTag,
                      )),
                    ),
                ],
              );

              return widget.isPinned
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Icon(Icons.push_pin, size: widget.textStyle?.fontSize),
                        const SizedBox(width: 10.0),
                        Flexible(child: wrap),
                      ],
                    )
                  : wrap;
            },
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}

class PostDraft extends StatelessWidget {
  final String? title;

  final String? name;

  final String? content;

  final int? contentMaxLines;

  final TextStyle? textStyle;

  PostDraft(
      {super.key,
      this.title,
      this.name,
      this.content,
      this.contentMaxLines,
      TextStyle? textStyle})
      : assert((title?.isNotEmpty ?? false) ||
            (name?.isNotEmpty ?? false) ||
            (content?.isNotEmpty ?? false)),
        textStyle = textStyle != null
            ? SettingsService.to.postContentTextStyle(textStyle)
            : null;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5.0, horizontal: 10.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title?.isNotEmpty ?? false)
              _PostTitle(title: title!, textStyle: textStyle),
            if (name?.isNotEmpty ?? false)
              _PostName(name: name!, textStyle: textStyle),
            if (content?.isNotEmpty ?? false)
              contentMaxLines != null
                  ? ExpandableText(
                      content!,
                      expandText: '展开',
                      collapseText: '收起',
                      linkColor: AppTheme.highlightColor,
                      maxLines: contentMaxLines!,
                      style: textStyle ?? AppTheme.postContentTextStyle,
                    )
                  : Text(
                      content!,
                      style: textStyle,
                      strutStyle: textStyle != null
                          ? StrutStyle.fromTextStyle(textStyle!)
                          : AppTheme.postContentStrutStyle,
                    ),
          ],
        ),
      );
}

typedef AttachmentBuilder = Widget Function(TextStyle? textStyle);

class PostContent extends StatelessWidget {
  late final Content content;

  final bool showFullTime;

  final bool showPostId;

  final bool showForumName;

  final bool showReplyCount;

  final bool showPoTag;

  final bool showPostTags;

  final bool isPinned;

  final bool longPressPostTimeToSwitch;

  final bool longPressPostIdToCopy;

  final double? headerHeight;

  final double? contentMaxHeight;

  /// 串号被按时调用，参数是串号
  final ValueSetter<int>? onTapPostId;

  /// 标签被删除时调用，参数是标签 ID
  final ValueSetter<int>? onDeleteTag;

  late final TextStyle? headerTextStyle;

  final AttachmentBuilder? header;

  final AttachmentBuilder? footer;

  PostBase get post => content.post;

  String? get poUserHash => content.poUserHash;

  TextStyle get contentTextStyle => content.textStyle!;

  PostContent(
      {super.key,
      required PostBase post,
      int? mainPostId,
      String? poUserHash,
      int? contentMaxLines,
      OnTapLinkCallback? onTapLink,
      ValueSetter<Uint8List>? onPaintImage,
      bool displayImage = true,
      bool canReturnImageData = false,
      bool canTapHiddenText = false,
      bool allowShowLargeImageInPlace = true,
      bool enableTextSelection = false,
      Color? hiddenTextColor,
      TextStyle? contentTextStyle,
      OnTextCallback? onText,
      this.showFullTime = true,
      this.showPostId = true,
      this.showForumName = true,
      this.showReplyCount = true,
      this.showPoTag = false,
      this.showPostTags = true,
      this.isPinned = false,
      this.longPressPostTimeToSwitch = true,
      this.longPressPostIdToCopy = true,
      this.headerHeight,
      this.contentMaxHeight,
      this.onTapPostId,
      this.onDeleteTag,
      TextStyle? headerTextStyle,
      this.header,
      this.footer}) {
    final settings = SettingsService.to;

    this.headerTextStyle = headerTextStyle != null
        ? settings
            .postHeaderTextStyle(headerTextStyle)
            .apply(color: AppTheme.headerColor)
        : null;

    content = Content(
        post: post,
        mainPostId: mainPostId,
        poUserHash: poUserHash,
        maxLines: contentMaxLines,
        onTapLink: onTapLink,
        onPaintImage: onPaintImage,
        displayImage: displayImage,
        canReturnImageData: canReturnImageData,
        canTapHiddenText: canTapHiddenText,
        allowShowLargeImageInPlace: allowShowLargeImageInPlace,
        enableTextSelection: enableTextSelection,
        hiddenTextColor: hiddenTextColor,
        textStyle: contentTextStyle != null
            ? settings.postContentTextStyle(contentTextStyle)
            : AppTheme.postContentTextStyle,
        onText: onText);
  }

  @override
  Widget build(BuildContext context) {
    final forumId = post.forumId;
    final replyCount = post.replyCount;
    final isSage = post.isSage;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5.0, horizontal: 10.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            _PostHeader(
              fontSize:
                  (headerTextStyle ?? AppTheme.postHeaderTextStyle).fontSize,
              height: headerHeight,
              child: header!(headerTextStyle),
            ),
          if (post.isTipType)
            // autocorrect: false
            Text(
              '来自X岛揭示版官方的内容',
              style: headerTextStyle ?? AppTheme.postHeaderTextStyle,
              strutStyle: headerTextStyle != null
                  ? StrutStyle.fromTextStyle(headerTextStyle!)
                  : AppTheme.postHeaderStrutStyle,
            ),
          // autocorrect: true
          _PostHeader(
            fontSize:
                (headerTextStyle ?? AppTheme.postHeaderTextStyle).fontSize,
            height: headerHeight,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  flex: 2,
                  child: _PostUser(
                    userHash: post.userHash,
                    isAdmin: post.isAdmin,
                    isPo: post.userHash == poUserHash,
                    showPoTag: showPoTag,
                    textStyle: headerTextStyle,
                  ),
                ),
                Flexible(
                  flex: 2,
                  child: _PostTime(
                    postTime: post.postTime,
                    showFullTime: showFullTime,
                    longPressPostTimeToSwitch: longPressPostTimeToSwitch,
                    textStyle: headerTextStyle,
                  ),
                ),
                if (showPostId)
                  Flexible(
                    flex: 2,
                    child: _PostId(
                      postId: post.id,
                      longPressPostIdToCopy: longPressPostIdToCopy,
                      onTapPostId: onTapPostId,
                      textStyle: headerTextStyle,
                    ),
                  ),
                if (showForumName && forumId != null)
                  Flexible(
                    flex: 2,
                    child: ForumName(
                      forumId: forumId,
                      maxLines: 1,
                      textStyle:
                          headerTextStyle ?? AppTheme.postHeaderTextStyle,
                    ),
                  ),
                if (showReplyCount && replyCount != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 68.0),
                    child: _PostReplyCount(
                      replyCount: replyCount,
                      textStyle: headerTextStyle,
                    ),
                  ),
              ].withSpaceBetween(width: 6.0),
            ),
          ),
          if (post.title.isNotEmpty && post.title != '无标题')
            _PostTitle(title: post.title, textStyle: contentTextStyle),
          if (post.name.isNotEmpty && post.name != '无名氏')
            _PostName(name: post.name, textStyle: contentTextStyle),
          if (isSage != null && isSage) _PostSage(textStyle: contentTextStyle),
          if (contentMaxHeight != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                  minWidth: double.infinity, maxHeight: contentMaxHeight!),
              child: SingleChildScrollViewWithScrollbar(child: content),
            )
          else
            content,
          if (showPostTags && !post.isTipType)
            _PostTag(
              post: post,
              isPinned: isPinned,
              textStyle: contentTextStyle,
              onDeleteTag: onDeleteTag,
            ),
          if (footer != null) footer!(headerTextStyle),
        ].withSpaceBetween(height: 5.0),
      ),
    );
  }
}

class PostInkWell extends StatelessWidget {
  final PostContent content;

  /// 按下时调用，参数是被按的串的数据
  final ValueSetter<PostBase>? onTap;

  /// 长按时调用，参数是被按的串的数据
  final ValueSetter<PostBase>? onLongPress;

  /// 桌面端右键点击时调用（携带全局坐标，便于在指针处弹出 Telegram 风格快捷菜单）
  final void Function(PostBase post, Offset globalPosition)? onSecondaryTapUp;

  /// 桌面端中键点击时调用（与按住滚轮拖动自动滚屏自动协调不冲突）
  final ValueSetter<PostBase>? onMiddleTap;

  /// 桌面端鼠标悬停时右上角浮现的快捷操作项
  final List<HoverQuickAction>? hoverActions;

  final MouseCursor? mouseCursor;

  final Color? hoverColor;

  PostBase get post => content.post;

  PostInkWell(
      {super.key,
      required PostBase post,
      int? mainPostId,
      String? poUserHash,
      int? contentMaxLines,
      OnTapLinkCallback? onTapLink,
      ValueSetter<Uint8List>? onPaintImage,
      bool displayImage = true,
      bool canReturnImageData = false,
      bool canTapHiddenText = false,
      bool allowShowLargeImageInPlace = true,
      bool enableTextSelection = false,
      Color? hiddenTextColor,
      TextStyle? contentTextStyle,
      OnTextCallback? onText,
      bool showFullTime = true,
      bool showPostId = true,
      bool showForumName = true,
      bool showReplyCount = true,
      bool showPoTag = false,
      bool showPostTags = true,
      bool isPinned = false,
      bool longPressPostTimeToSwitch = true,
      bool longPressPostIdToCopy = true,
      double? headerHeight,
      double? contentMaxHeight,
      ValueSetter<int>? onTapPostId,
      ValueSetter<int>? onDeleteTag,
      TextStyle? headerTextStyle,
      AttachmentBuilder? header,
      AttachmentBuilder? footer,
      this.onTap,
      this.onLongPress,
      this.onSecondaryTapUp,
      this.onMiddleTap,
      this.hoverActions,
      this.mouseCursor,
      this.hoverColor})
      : content = PostContent(
            post: post,
            mainPostId: mainPostId,
            poUserHash: poUserHash,
            contentMaxLines: contentMaxLines,
            onTapLink: onTapLink,
            onPaintImage: onPaintImage,
            displayImage: displayImage,
            canReturnImageData: canReturnImageData,
            canTapHiddenText: canTapHiddenText,
            allowShowLargeImageInPlace: allowShowLargeImageInPlace,
            enableTextSelection: enableTextSelection,
            hiddenTextColor: hiddenTextColor,
            contentTextStyle: contentTextStyle,
            onText: onText,
            showFullTime: showFullTime,
            showPostId: showPostId,
            showForumName: showForumName,
            showReplyCount: showReplyCount,
            showPoTag: showPoTag,
            showPostTags: showPostTags,
            isPinned: isPinned,
            longPressPostTimeToSwitch: longPressPostTimeToSwitch,
            longPressPostIdToCopy: longPressPostIdToCopy,
            headerHeight: headerHeight,
            contentMaxHeight: contentMaxHeight,
            onTapPostId: onTapPostId,
            onDeleteTag: onDeleteTag,
            headerTextStyle: headerTextStyle,
            header: header,
            footer: footer);

  @override
  Widget build(BuildContext context) {
    Widget result = InkWell(
      onTap: onTap != null ? () => onTap!(post) : null,
      onLongPress: onLongPress != null ? () => onLongPress!(post) : null,
      onSecondaryTapUp: onSecondaryTapUp != null
          ? (details) => onSecondaryTapUp!(post, details.globalPosition)
          : null,
      onSecondaryTap: (onSecondaryTapUp == null && onLongPress != null)
          ? () => onLongPress!(post)
          : null,
      mouseCursor: mouseCursor,
      hoverColor: hoverColor,
      child: content,
    );

    if (onMiddleTap != null) {
      result = PostMiddleClickListener(
        onMiddleTap: () => onMiddleTap!(post),
        child: result,
      );
    }

    if (hoverActions != null && hoverActions!.isNotEmpty) {
      result = WaterfallGridScope.isWaterfallOf(context)
          ? _WaterfallHoverActionOverlay(
              actions: hoverActions!,
              child: result,
            )
          : PostHoverActionOverlay(
              actions: hoverActions!,
              child: result,
            );
    }

    return result;
  }
}

/// 严格追踪中键指针 ID、按下坐标与取消事件的中键点击监听器：
/// 避免不可滚动列表拖动误触发新标签、按住中键时误松开左键触发、或手势取消后 coordinator 锁死。
class PostMiddleClickListener extends StatefulWidget {
  final VoidCallback onMiddleTap;
  final Widget child;

  const PostMiddleClickListener({
    super.key,
    required this.onMiddleTap,
    required this.child,
  });

  @override
  State<PostMiddleClickListener> createState() =>
      _PostMiddleClickListenerState();
}

class _PostMiddleClickListenerState extends State<PostMiddleClickListener> {
  static const double _maxTapMoveDistance = 8.0;

  int? _activePointer;
  Offset? _pressPosition;
  bool _invalidated = false;

  void _clearAndReset() {
    if (_activePointer != null) {
      _activePointer = null;
      _pressPosition = null;
      _invalidated = false;
      MiddleClickCoordinator.reset();
    }
  }

  @override
  void dispose() {
    _clearAndReset();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (event.kind == PointerDeviceKind.mouse &&
              event.buttons == kMiddleMouseButton &&
              _activePointer == null) {
            _activePointer = event.pointer;
            _pressPosition = event.position;
            _invalidated = false;
            MiddleClickCoordinator.beginLinkTargetPress();
          }
        },
        onPointerMove: (event) {
          if (_activePointer != event.pointer) return;
          if ((event.buttons & kMiddleMouseButton) == 0 ||
              (event.buttons & ~kMiddleMouseButton) != 0) {
            _invalidated = true;
            return;
          }
          final pressPos = _pressPosition;
          if (pressPos != null &&
              (event.position - pressPos).distance >= _maxTapMoveDistance) {
            _invalidated = true;
          }
        },
        onPointerUp: (event) {
          if (_activePointer != event.pointer) return;
          final pressPos = _pressPosition;
          final invalidated = _invalidated;
          _activePointer = null;
          _pressPosition = null;
          _invalidated = false;

          if (event.kind != PointerDeviceKind.mouse ||
              invalidated ||
              (pressPos != null &&
                  (event.position - pressPos).distance >=
                      _maxTapMoveDistance)) {
            MiddleClickCoordinator.reset();
            return;
          }
          if (MiddleClickCoordinator.completeLinkTargetPress()) {
            widget.onMiddleTap();
          }
        },
        onPointerCancel: (event) {
          if (_activePointer == event.pointer) {
            _clearAndReset();
          }
        },
        child: widget.child,
      );
}

/// 瀑布流窄卡片专用悬停快捷操作胶囊：锚定右下角，避免遮挡右上角回复数与版块名。
class _WaterfallHoverActionOverlay extends StatefulWidget {
  final List<HoverQuickAction> actions;
  final Widget child;

  const _WaterfallHoverActionOverlay({
    required this.actions,
    required this.child,
  });

  @override
  State<_WaterfallHoverActionOverlay> createState() =>
      _WaterfallHoverActionOverlayState();
}

class _WaterfallHoverActionOverlayState
    extends State<_WaterfallHoverActionOverlay> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    if (widget.actions.isEmpty) return widget.child;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return MouseRegion(
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (!SettingsService.isDesktopHoverEnabledSafe) return;
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (_hovered) setState(() => _hovered = false);
      },
      child: Stack(
        children: [
          widget.child,
          if (_hovered)
            Positioned(
              bottom: 6.0,
              right: 8.0,
              child: Material(
                elevation: 3.0,
                shadowColor: Colors.black.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(16.0),
                color: (isDark ? const Color(0xFF2B2F36) : Colors.white)
                    .withValues(alpha: 0.95),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16.0),
                    border: Border.all(
                      color: theme.dividerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4.0,
                    vertical: 2.0,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final action in widget.actions)
                        Tooltip(
                          message: action.tooltip,
                          waitDuration: const Duration(milliseconds: 350),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12.0),
                            onTap: action.onTap,
                            child: Padding(
                              padding: const EdgeInsets.all(5.0),
                              child: Icon(
                                action.icon,
                                size: 15.0,
                                color: theme.iconTheme.color,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PostCard extends StatefulWidget {
  final bool isSelected;

  final Widget child;

  const PostCard({
    super.key,
    this.isSelected = false,
    required this.child,
  });

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final BorderRadius borderRadius = BorderRadius.circular(10.0);
    final ShapeBorder shape = widget.isSelected
        ? RoundedRectangleBorder(
            borderRadius: borderRadius,
            side: BorderSide(
              color: theme.colorScheme.primary,
              width: 1.5,
            ),
          )
        : (_hovered
            ? RoundedRectangleBorder(
                borderRadius: borderRadius,
                side: BorderSide(
                  color: theme.colorScheme.primary.withValues(alpha: 0.42),
                  width: 1.0,
                ),
              )
            : RoundedRectangleBorder(
                borderRadius: borderRadius,
              ));

    return MouseRegion(
      onEnter: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (!SettingsService.isDesktopHoverEnabledSafe) return;
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (_hovered) setState(() => _hovered = false);
      },
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 5.0),
        elevation: _hovered ? 3.5 : 2.0,
        clipBehavior: Clip.antiAlias,
        shape: shape,
        child: widget.child,
      ),
    );
  }
}

class _PostHeader extends StatelessWidget {
  final double? fontSize;

  final double? height;

  final Widget child;

  const _PostHeader(
      // ignore: unused_element
      {this.fontSize,
      this.height,
      required this.child});

  @override
  Widget build(BuildContext context) => fontSize != null
      ? Padding(
          padding: EdgeInsets.symmetric(
              vertical: fontSize! *
                  max(
                      (height ?? SettingsService.to.postHeaderLineHeight) -
                          SettingsService.defaultLineHeight,
                      0.0) *
                  0.5),
          child: child)
      : child;
}
