import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Default monospace font fallback list (cross-platform).
const List<String> trJsonMonospaceFallback = <String>[
  'JetBrains Mono',
  'Fira Code',
  'SF Mono',
  'Menlo',
  'Consolas',
  'Roboto Mono',
  'Courier New',
  'monospace',
];

/// Visual style configuration for [TrJsonView].
///
/// Derive with `TrJsonViewStyle.fromColorScheme(scheme)` and customize with
/// `copyWith`.
@immutable
final class TrJsonViewStyle {
  const TrJsonViewStyle({
    required this.backgroundColor,
    required this.surfaceColor,
    required this.toolbarColor,
    required this.borderColor,
    required this.textColor,
    required this.mutedTextColor,
    required this.accentColor,
    required this.keyColor,
    required this.stringColor,
    required this.numberColor,
    required this.booleanColor,
    required this.nullColor,
    required this.bracketColor,
    required this.errorColor,
    required this.matchColor,
    required this.activeMatchColor,
    required this.hoverColor,
    required this.selectedColor,
    required this.baseTextStyle,
    required this.keyTextStyle,
    required this.stringTextStyle,
    required this.numberTextStyle,
    required this.booleanTextStyle,
    required this.nullTextStyle,
    required this.bracketTextStyle,
    required this.toolbarTextStyle,
    required this.statusTextStyle,
    required this.radius,
    this.fontSize = 13,
    this.rowHeight = 34,
    this.indentWidth = 20,
    this.fontFamily,
    this.fontFamilyFallback = trJsonMonospaceFallback,
    this.borderWidth = 1,
  })  : assert(fontSize > 0, 'fontSize must be positive'),
        assert(rowHeight > 0, 'rowHeight must be positive'),
        assert(indentWidth >= 0, 'indentWidth must not be negative'),
        assert(borderWidth >= 0, 'borderWidth must not be negative');

  /// Derives a style from a Material [ColorScheme].
  factory TrJsonViewStyle.fromColorScheme(
    ColorScheme scheme, {
    BorderRadiusGeometry radius = const BorderRadius.all(Radius.circular(12)),
    double borderWidth = 1.0,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final bg = scheme.surface;
    final surface = scheme.surfaceContainerLowest;
    final toolbar = scheme.surfaceContainerLow;
    final border = scheme.outlineVariant;
    final text = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final accent = scheme.primary;

    final key = isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
    final string = isDark ? const Color(0xFF86EFAC) : const Color(0xFF166534);
    final number = isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
    final boolean = isDark ? const Color(0xFFC4B5FD) : const Color(0xFF7C3AED);
    final nullCol = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final bracket = muted;
    final error = scheme.error;
    final match = isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7);
    final activeMatch =
        isDark ? const Color(0xFFB45309) : const Color(0xFFF59E0B);
    final hover = scheme.surfaceContainerHighest.withValues(alpha: 0.5);
    final selected = scheme.primaryContainer.withValues(alpha: 0.6);

    TextStyle mono(Color color, {FontWeight? weight}) => TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: weight,
          fontFamily: 'JetBrains Mono',
          fontFamilyFallback: trJsonMonospaceFallback,
          height: 1.4,
        );

    return TrJsonViewStyle(
      backgroundColor: bg,
      surfaceColor: surface,
      toolbarColor: toolbar,
      borderColor: border,
      textColor: text,
      mutedTextColor: muted,
      accentColor: accent,
      keyColor: key,
      stringColor: string,
      numberColor: number,
      booleanColor: boolean,
      nullColor: nullCol,
      bracketColor: bracket,
      errorColor: error,
      matchColor: match,
      activeMatchColor: activeMatch,
      hoverColor: hover,
      selectedColor: selected,
      baseTextStyle: mono(text),
      keyTextStyle: mono(key, weight: FontWeight.w600),
      stringTextStyle: mono(string),
      numberTextStyle: mono(number),
      booleanTextStyle: mono(boolean),
      nullTextStyle: mono(nullCol, weight: FontWeight.w500),
      bracketTextStyle: mono(bracket),
      toolbarTextStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: muted,
      ),
      statusTextStyle: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w400,
        color: muted,
      ),
      radius: radius,
      borderWidth: borderWidth,
    );
  }

  final Color backgroundColor;
  final Color surfaceColor;
  final Color toolbarColor;
  final Color borderColor;
  final Color textColor;
  final Color mutedTextColor;
  final Color accentColor;
  final Color keyColor;
  final Color stringColor;
  final Color numberColor;
  final Color booleanColor;
  final Color nullColor;
  final Color bracketColor;
  final Color errorColor;
  final Color matchColor;
  final Color activeMatchColor;
  final Color hoverColor;
  final Color selectedColor;

  final TextStyle baseTextStyle;
  final TextStyle keyTextStyle;
  final TextStyle stringTextStyle;
  final TextStyle numberTextStyle;
  final TextStyle booleanTextStyle;
  final TextStyle nullTextStyle;
  final TextStyle bracketTextStyle;
  final TextStyle toolbarTextStyle;
  final TextStyle statusTextStyle;

  final BorderRadiusGeometry radius;
  final double fontSize;
  final double rowHeight;
  final double indentWidth;
  final String? fontFamily;
  final List<String> fontFamilyFallback;
  final double borderWidth;

  /// Derived monospace style (with configured family/fallback).
  TextStyle get monoStyle => baseTextStyle.copyWith(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: fontSize,
      );

  TrJsonViewStyle copyWith({
    Color? backgroundColor,
    Color? surfaceColor,
    Color? toolbarColor,
    Color? borderColor,
    Color? textColor,
    Color? mutedTextColor,
    Color? accentColor,
    Color? keyColor,
    Color? stringColor,
    Color? numberColor,
    Color? booleanColor,
    Color? nullColor,
    Color? bracketColor,
    Color? errorColor,
    Color? matchColor,
    Color? activeMatchColor,
    Color? hoverColor,
    Color? selectedColor,
    TextStyle? baseTextStyle,
    TextStyle? keyTextStyle,
    TextStyle? stringTextStyle,
    TextStyle? numberTextStyle,
    TextStyle? booleanTextStyle,
    TextStyle? nullTextStyle,
    TextStyle? bracketTextStyle,
    TextStyle? toolbarTextStyle,
    TextStyle? statusTextStyle,
    BorderRadiusGeometry? radius,
    double? fontSize,
    double? rowHeight,
    double? indentWidth,
    String? fontFamily,
    List<String>? fontFamilyFallback,
    double? borderWidth,
  }) {
    return TrJsonViewStyle(
      backgroundColor: backgroundColor ?? this.backgroundColor,
      surfaceColor: surfaceColor ?? this.surfaceColor,
      toolbarColor: toolbarColor ?? this.toolbarColor,
      borderColor: borderColor ?? this.borderColor,
      textColor: textColor ?? this.textColor,
      mutedTextColor: mutedTextColor ?? this.mutedTextColor,
      accentColor: accentColor ?? this.accentColor,
      keyColor: keyColor ?? this.keyColor,
      stringColor: stringColor ?? this.stringColor,
      numberColor: numberColor ?? this.numberColor,
      booleanColor: booleanColor ?? this.booleanColor,
      nullColor: nullColor ?? this.nullColor,
      bracketColor: bracketColor ?? this.bracketColor,
      errorColor: errorColor ?? this.errorColor,
      matchColor: matchColor ?? this.matchColor,
      activeMatchColor: activeMatchColor ?? this.activeMatchColor,
      hoverColor: hoverColor ?? this.hoverColor,
      selectedColor: selectedColor ?? this.selectedColor,
      baseTextStyle: baseTextStyle ?? this.baseTextStyle,
      keyTextStyle: keyTextStyle ?? this.keyTextStyle,
      stringTextStyle: stringTextStyle ?? this.stringTextStyle,
      numberTextStyle: numberTextStyle ?? this.numberTextStyle,
      booleanTextStyle: booleanTextStyle ?? this.booleanTextStyle,
      nullTextStyle: nullTextStyle ?? this.nullTextStyle,
      bracketTextStyle: bracketTextStyle ?? this.bracketTextStyle,
      toolbarTextStyle: toolbarTextStyle ?? this.toolbarTextStyle,
      statusTextStyle: statusTextStyle ?? this.statusTextStyle,
      radius: radius ?? this.radius,
      fontSize: fontSize ?? this.fontSize,
      rowHeight: rowHeight ?? this.rowHeight,
      indentWidth: indentWidth ?? this.indentWidth,
      fontFamily: fontFamily ?? this.fontFamily,
      fontFamilyFallback: fontFamilyFallback ?? this.fontFamilyFallback,
      borderWidth: borderWidth ?? this.borderWidth,
    );
  }

  /// Linearly interpolates between two styles.
  static TrJsonViewStyle lerp(TrJsonViewStyle a, TrJsonViewStyle b, double t) {
    Color lerpColor(Color x, Color y) => Color.lerp(x, y, t) ?? x;
    TextStyle lerpStyle(TextStyle x, TextStyle y) =>
        TextStyle.lerp(x, y, t) ?? x;
    return TrJsonViewStyle(
      backgroundColor: lerpColor(a.backgroundColor, b.backgroundColor),
      surfaceColor: lerpColor(a.surfaceColor, b.surfaceColor),
      toolbarColor: lerpColor(a.toolbarColor, b.toolbarColor),
      borderColor: lerpColor(a.borderColor, b.borderColor),
      textColor: lerpColor(a.textColor, b.textColor),
      mutedTextColor: lerpColor(a.mutedTextColor, b.mutedTextColor),
      accentColor: lerpColor(a.accentColor, b.accentColor),
      keyColor: lerpColor(a.keyColor, b.keyColor),
      stringColor: lerpColor(a.stringColor, b.stringColor),
      numberColor: lerpColor(a.numberColor, b.numberColor),
      booleanColor: lerpColor(a.booleanColor, b.booleanColor),
      nullColor: lerpColor(a.nullColor, b.nullColor),
      bracketColor: lerpColor(a.bracketColor, b.bracketColor),
      errorColor: lerpColor(a.errorColor, b.errorColor),
      matchColor: lerpColor(a.matchColor, b.matchColor),
      activeMatchColor: lerpColor(a.activeMatchColor, b.activeMatchColor),
      hoverColor: lerpColor(a.hoverColor, b.hoverColor),
      selectedColor: lerpColor(a.selectedColor, b.selectedColor),
      baseTextStyle: lerpStyle(a.baseTextStyle, b.baseTextStyle),
      keyTextStyle: lerpStyle(a.keyTextStyle, b.keyTextStyle),
      stringTextStyle: lerpStyle(a.stringTextStyle, b.stringTextStyle),
      numberTextStyle: lerpStyle(a.numberTextStyle, b.numberTextStyle),
      booleanTextStyle: lerpStyle(a.booleanTextStyle, b.booleanTextStyle),
      nullTextStyle: lerpStyle(a.nullTextStyle, b.nullTextStyle),
      bracketTextStyle: lerpStyle(a.bracketTextStyle, b.bracketTextStyle),
      toolbarTextStyle: lerpStyle(a.toolbarTextStyle, b.toolbarTextStyle),
      statusTextStyle: lerpStyle(a.statusTextStyle, b.statusTextStyle),
      radius: BorderRadiusGeometry.lerp(a.radius, b.radius, t) ?? a.radius,
      fontSize: lerpDouble(a.fontSize, b.fontSize, t) ?? a.fontSize,
      rowHeight: lerpDouble(a.rowHeight, b.rowHeight, t) ?? a.rowHeight,
      indentWidth: lerpDouble(a.indentWidth, b.indentWidth, t) ?? a.indentWidth,
      fontFamily: t < 0.5 ? a.fontFamily : b.fontFamily,
      fontFamilyFallback: t < 0.5 ? a.fontFamilyFallback : b.fontFamilyFallback,
      borderWidth: lerpDouble(a.borderWidth, b.borderWidth, t) ?? a.borderWidth,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrJsonViewStyle &&
          other.backgroundColor == backgroundColor &&
          other.surfaceColor == surfaceColor &&
          other.toolbarColor == toolbarColor &&
          other.borderColor == borderColor &&
          other.textColor == textColor &&
          other.mutedTextColor == mutedTextColor &&
          other.accentColor == accentColor &&
          other.keyColor == keyColor &&
          other.stringColor == stringColor &&
          other.numberColor == numberColor &&
          other.booleanColor == booleanColor &&
          other.nullColor == nullColor &&
          other.bracketColor == bracketColor &&
          other.errorColor == errorColor &&
          other.matchColor == matchColor &&
          other.activeMatchColor == activeMatchColor &&
          other.hoverColor == hoverColor &&
          other.selectedColor == selectedColor &&
          other.baseTextStyle == baseTextStyle &&
          other.keyTextStyle == keyTextStyle &&
          other.stringTextStyle == stringTextStyle &&
          other.numberTextStyle == numberTextStyle &&
          other.booleanTextStyle == booleanTextStyle &&
          other.nullTextStyle == nullTextStyle &&
          other.bracketTextStyle == bracketTextStyle &&
          other.toolbarTextStyle == toolbarTextStyle &&
          other.statusTextStyle == statusTextStyle &&
          other.radius == radius &&
          other.fontSize == fontSize &&
          other.rowHeight == rowHeight &&
          other.indentWidth == indentWidth &&
          other.fontFamily == fontFamily &&
          _listEquals(other.fontFamilyFallback, fontFamilyFallback) &&
          other.borderWidth == borderWidth);

  @override
  int get hashCode => Object.hashAll(<Object?>[
        backgroundColor,
        surfaceColor,
        toolbarColor,
        borderColor,
        textColor,
        mutedTextColor,
        accentColor,
        keyColor,
        stringColor,
        numberColor,
        booleanColor,
        nullColor,
        bracketColor,
        errorColor,
        matchColor,
        activeMatchColor,
        hoverColor,
        selectedColor,
        baseTextStyle,
        keyTextStyle,
        stringTextStyle,
        numberTextStyle,
        booleanTextStyle,
        nullTextStyle,
        bracketTextStyle,
        toolbarTextStyle,
        statusTextStyle,
        radius,
        fontSize,
        rowHeight,
        indentWidth,
        fontFamily,
        Object.hashAll(fontFamilyFallback),
        borderWidth,
      ]);

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
