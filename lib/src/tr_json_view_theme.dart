import 'package:material_ui/material_ui.dart';
import 'package:trama_json_view/src/tr_json_view_style.dart';

/// Theme extension for [TrJsonView].
///
/// Register in `ThemeData.extensions` or let [TrJsonView] derive a default
/// from the ambient [ColorScheme].
///
/// ```dart
/// MaterialApp(
///   theme: ThemeData(
///     extensions: [TrJsonViewTheme.light()],
///   ),
/// );
/// ```
@immutable
final class TrJsonViewTheme extends ThemeExtension<TrJsonViewTheme> {
  const TrJsonViewTheme({required this.style});

  /// Derives a theme from a Material [ColorScheme].
  factory TrJsonViewTheme.fromColorScheme(
    ColorScheme scheme, {
    BorderRadiusGeometry radius = const BorderRadius.all(Radius.circular(12)),
    double borderWidth = 1.0,
  }) {
    return TrJsonViewTheme(
      style: TrJsonViewStyle.fromColorScheme(
        scheme,
        radius: radius,
        borderWidth: borderWidth,
      ),
    );
  }

  /// Light theme derived from Material 3 default light scheme.
  factory TrJsonViewTheme.light() => TrJsonViewTheme.fromColorScheme(
      ColorScheme.fromSeed(seedColor: const Color(0xFF6366F1)));

  /// Dark theme derived from Material 3 default dark scheme.
  factory TrJsonViewTheme.dark() => TrJsonViewTheme.fromColorScheme(
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF818CF8),
          brightness: Brightness.dark,
        ),
      );

  static final Expando<TrJsonViewTheme> _derivedCache =
      Expando<TrJsonViewTheme>('TrJsonViewTheme.derived');

  /// Resolves the theme from [context]; derives from the ambient [ColorScheme]
  /// when no extension is registered (never returns null).
  ///
  /// The derived theme is cached weakly per [ColorScheme] instance to avoid
  /// reallocating styles and `TextStyle`s on every build.
  static TrJsonViewTheme of(BuildContext context) {
    final theme = Theme.of(context);
    final extension = theme.extension<TrJsonViewTheme>();
    if (extension != null) return extension;
    final scheme = theme.colorScheme;
    return _derivedCache[scheme] ??= TrJsonViewTheme.fromColorScheme(scheme);
  }

  /// Full visual style of the editor.
  final TrJsonViewStyle style;

  /// Shorthand for the base monospace style.
  TextStyle get monoStyle => style.monoStyle;

  @override
  TrJsonViewTheme copyWith({TrJsonViewStyle? style}) {
    return TrJsonViewTheme(style: style ?? this.style);
  }

  @override
  TrJsonViewTheme lerp(ThemeExtension<TrJsonViewTheme>? other, double t) {
    if (other is! TrJsonViewTheme) return this;
    return TrJsonViewTheme(style: TrJsonViewStyle.lerp(style, other.style, t));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrJsonViewTheme && other.style == style);

  @override
  int get hashCode => style.hashCode;
}
