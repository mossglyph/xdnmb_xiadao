import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../utils/extensions.dart';

abstract class AppTheme {
  static final Color primaryColorLight = Colors.red.shade300;

  static final Color primaryColorDark = Colors.grey.shade700;

  static final Color colorDark = Colors.blueGrey.shade200;

  static const Color overlayBackgroundColor = Color(0x80303030);

  static const Color buttonOverlayColorLight = Color(0x0a000000);

  static const Color buttonOverlayColorDark = Color(0x0affffff);

  static const Color linkTextColor = Color(0xff0077dd);

  static const Color iconColor = Color(0xff898989);

  static final Color editPostFilledColorLight = Colors.grey.shade200;

  static const Color editPostFilledColorDark = Color(0xff4d4d4d);

  static const Color headerColor = Colors.grey;

  //static const Color cardColorLight = Colors.white;

  //static const Color cardColorDark = Color(0xff424242);

  static Color get specialTextColor =>
      Get.isDarkMode ? AppTheme.colorDark : AppTheme.primaryColorLight;

  static Color get textColor =>
      Get.isDarkMode ? AppTheme.colorDark : Colors.black;

  static Color get highlightColor =>
      Get.isDarkMode ? Colors.white : AppTheme.primaryColorLight;

  static Color get inactiveSettingColor =>
      Get.isDarkMode ? const Color(0xff848284) : Colors.grey;

  static const String defaultFontFamily = 'Source Han Sans SC';

  static const List<String> defaultFontFamilyFallback = ['Go Noto CJKCore'];

  static String? get fontFamily =>
      SettingsService.isFixMissingFont ? defaultFontFamily : null;

  static List<String>? get fontFamilyFallback =>
      SettingsService.isFixMissingFont ? defaultFontFamilyFallback : null;

  static TextTheme _buildBaseTextTheme() {
    final base = (Typography.material2018(platform: defaultTargetPlatform).black)
        .apply(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
    );
    if (!SettingsService.isLargeScreenDevice) {
      return base;
    }
    return base.copyWith(
      titleLarge: base.titleLarge?.copyWith(fontSize: 20.0),
      titleMedium: base.titleMedium?.copyWith(fontSize: 16.5),
      titleSmall: base.titleSmall?.copyWith(fontSize: 15.0),
      bodyLarge: base.bodyLarge?.copyWith(fontSize: 16.0),
      bodyMedium: base.bodyMedium?.copyWith(fontSize: 15.0),
      bodySmall: base.bodySmall?.copyWith(fontSize: 13.0),
      labelLarge: base.labelLarge?.copyWith(fontSize: 15.0),
    );
  }

  static final TextTheme textTheme = _buildBaseTextTheme();

  static final TextTheme textThemeLight = textTheme;

  static final TextTheme textThemeDark =
      textTheme.apply(displayColor: colorDark, bodyColor: colorDark);

  static const Curve slideCurve = Curves.easeOutQuart;

  static const TextStyle boldRed =
      TextStyle(color: Colors.red, fontWeight: FontWeight.bold);

  static TextStyle? _postHeaderTextStyle;
  static StrutStyle? _postHeaderStrutStyle;
  static TextStyle? _postContentTextStyle;
  static StrutStyle? _postContentStrutStyle;
  static TextStyle? _boldRedPostContentTextStyle;
  static StrutStyle? _boldRedPostContentStrutStyle;
  static FontWeight? _postContentBoldFontWeight;

  /// 初始化或刷新串首与串内容的全局缓存样式（支持大屏默认初始化及字体设置页免重启即时生效）
  static void updatePostTextStyles() {
    final settings = SettingsService.to;
    _postHeaderTextStyle =
        settings.postHeaderTextStyle().apply(color: headerColor);
    _postHeaderStrutStyle = StrutStyle.fromTextStyle(_postHeaderTextStyle!);
    _postContentTextStyle = settings.postContentTextStyle();
    _postContentStrutStyle = StrutStyle.fromTextStyle(_postContentTextStyle!);
    _boldRedPostContentTextStyle =
        settings.postContentTextStyle(AppTheme.boldRed);
    _boldRedPostContentStrutStyle =
        StrutStyle.fromTextStyle(_boldRedPostContentTextStyle!);
    _postContentBoldFontWeight = (_postContentTextStyle!.fontWeight != null &&
            _postContentTextStyle!.fontWeight!.toInt() >
                FontWeight.bold.toInt())
        ? _postContentTextStyle!.fontWeight!
        : FontWeight.bold;
  }

  static TextStyle get postHeaderTextStyle {
    if (_postHeaderTextStyle == null) updatePostTextStyles();
    return _postHeaderTextStyle!;
  }

  static StrutStyle get postHeaderStrutStyle {
    if (_postHeaderStrutStyle == null) updatePostTextStyles();
    return _postHeaderStrutStyle!;
  }

  static TextStyle get postContentTextStyle {
    if (_postContentTextStyle == null) updatePostTextStyles();
    return _postContentTextStyle!;
  }

  static StrutStyle get postContentStrutStyle {
    if (_postContentStrutStyle == null) updatePostTextStyles();
    return _postContentStrutStyle!;
  }

  static TextStyle get boldRedPostContentTextStyle {
    if (_boldRedPostContentTextStyle == null) updatePostTextStyles();
    return _boldRedPostContentTextStyle!;
  }

  static StrutStyle get boldRedPostContentStrutStyle {
    if (_boldRedPostContentStrutStyle == null) updatePostTextStyles();
    return _boldRedPostContentStrutStyle!;
  }

  static FontWeight get postContentBoldFontWeight {
    if (_postContentBoldFontWeight == null) updatePostTextStyles();
    return _postContentBoldFontWeight!;
  }

  static final InputDecorationTheme lightInputDecorationTheme =
      InputDecorationTheme(
    focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: AppTheme.primaryColorLight)),
    border: UnderlineInputBorder(
        borderSide: BorderSide(color: AppTheme.primaryColorLight)),
    floatingLabelStyle: TextStyle(color: AppTheme.primaryColorLight),
  );

  static final InputDecorationTheme darkInputDecorationTheme =
      InputDecorationTheme(
    focusedBorder:
        UnderlineInputBorder(borderSide: BorderSide(color: AppTheme.colorDark)),
    border:
        UnderlineInputBorder(borderSide: BorderSide(color: AppTheme.colorDark)),
    floatingLabelStyle: TextStyle(color: AppTheme.colorDark),
  );

  static final ThemeData theme = ThemeData(
    useMaterial3: false,
    brightness: Brightness.light,
    primaryColor: primaryColorLight,
    colorScheme: ColorScheme.light(
        primary: primaryColorLight,
        secondary: primaryColorLight,
        onPrimary: Colors.white,
        onSurface: Colors.black,
        onSecondary: Colors.white),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    appBarTheme: AppBarTheme(backgroundColor: primaryColorLight),
    progressIndicatorTheme:
        ProgressIndicatorThemeData(color: primaryColorLight),
    textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
            foregroundColor:
                WidgetStateColor.resolveWith((states) => primaryColorLight),
            overlayColor: _ButtonDefaultOverlay(buttonOverlayColorLight))),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
            backgroundColor: ButtonStyleButton.allOrNull(primaryColorLight))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
            foregroundColor:
                WidgetStateColor.resolveWith((states) => primaryColorLight),
            overlayColor: _ButtonDefaultOverlay(buttonOverlayColorLight))),
    inputDecorationTheme: lightInputDecorationTheme,
    dropdownMenuTheme:
        DropdownMenuThemeData(inputDecorationTheme: lightInputDecorationTheme),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: AppTheme.primaryColorLight,
        selectionColor: AppTheme.primaryColorLight.withValues(alpha: 0.35),
        selectionHandleColor: AppTheme.primaryColorLight),
    iconTheme: const IconThemeData(color: iconColor),
    switchTheme: SwitchThemeData(
        thumbColor: _SwitchColor(AppTheme.primaryColorLight),
        trackColor: _SwitchColor(AppTheme.primaryColorLight.withOpacity(0.5))),
    checkboxTheme: CheckboxThemeData(
        fillColor: _CheckboxFillColor(primaryColorLight),
        checkColor: WidgetStateColor.resolveWith((states) => Colors.white),
        side: BorderSide(color: primaryColorLight, width: 2.0)),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: primaryColorLight,
        unselectedItemColor: Colors.grey,
        selectedLabelStyle:
            const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontSize: 14.0)),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.0)),
      elevation: 10.0,
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
      elevation: 8.0,
    ),
    textTheme: textThemeLight,
    tabBarTheme: const TabBarThemeData(indicatorColor: Colors.blue),
  );

  static final ThemeData darkTheme = ThemeData(
    useMaterial3: false,
    brightness: Brightness.dark,
    primaryColor: primaryColorDark,
    colorScheme: ColorScheme.dark(
        primary: primaryColorDark,
        secondary: primaryColorDark,
        onPrimary: colorDark,
        onSurface: colorDark,
        onSecondary: colorDark),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    appBarTheme: AppBarTheme(backgroundColor: primaryColorDark),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primaryColorDark),
    textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
            foregroundColor:
                WidgetStateColor.resolveWith((states) => Colors.white),
            overlayColor: _ButtonDefaultOverlay(buttonOverlayColorDark))),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
            backgroundColor: ButtonStyleButton.allOrNull(primaryColorDark),
            foregroundColor: ButtonStyleButton.allOrNull(colorDark))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
            foregroundColor:
                WidgetStateColor.resolveWith((states) => colorDark),
            overlayColor: _ButtonDefaultOverlay(buttonOverlayColorDark))),
    inputDecorationTheme: darkInputDecorationTheme,
    dropdownMenuTheme:
        DropdownMenuThemeData(inputDecorationTheme: darkInputDecorationTheme),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: Colors.white,
        selectionColor: Colors.white.withValues(alpha: 0.28),
        selectionHandleColor: Colors.white),
    iconTheme: const IconThemeData(color: iconColor),
    switchTheme: SwitchThemeData(
        thumbColor: _SwitchColor(AppTheme.primaryColorLight),
        trackColor: _SwitchColor(AppTheme.primaryColorLight.withOpacity(0.5))),
    checkboxTheme: CheckboxThemeData(
        fillColor: _CheckboxFillColor(Colors.white),
        checkColor: WidgetStateColor.resolveWith((states) => Colors.black),
        side: const BorderSide(color: Colors.white, width: 2.0)),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: Colors.grey,
        unselectedItemColor: primaryColorDark,
        selectedLabelStyle:
            const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontSize: 14.0)),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14.0)),
      elevation: 10.0,
    ),
    popupMenuTheme: PopupMenuThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.0)),
      elevation: 8.0,
    ),
    textTheme: textThemeDark,
    tabBarTheme: const TabBarThemeData(indicatorColor: Colors.white),
  );
}

class _ButtonDefaultOverlay extends WidgetStateProperty<Color?> {
  final Color color;

  _ButtonDefaultOverlay(this.color);

  @override
  Color? resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.hovered)) {
      return color.withOpacity(0.04);
    }
    if (states.contains(WidgetState.focused) ||
        states.contains(WidgetState.pressed)) {
      return color.withOpacity(0.12);
    }
    return null;
  }
}

class _CheckboxFillColor extends WidgetStateProperty<Color?> {
  final Color color;

  _CheckboxFillColor(this.color);

  @override
  Color? resolve(Set<WidgetState> states) => states
          .contains(WidgetState.disabled)
      ? Colors.grey.shade400
      : (states.contains(WidgetState.selected) ? color : Colors.transparent);
}

class _SwitchColor extends WidgetStateProperty<Color?> {
  final Color color;

  _SwitchColor(this.color);

  @override
  Color? resolve(Set<WidgetState> states) =>
      states.contains(WidgetState.selected) ? color : null;
}
