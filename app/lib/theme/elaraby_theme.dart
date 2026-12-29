import 'package:material_ui/material_ui.dart';

/// Semantic color and subtle neon glow tokens shared across all ELARABY VPN
/// screens in both dark and light themes.
@immutable
class ElarabyVisualTokens extends ThemeExtension<ElarabyVisualTokens> {
  const ElarabyVisualTokens({
    required this.isDark,
    required this.accent,
    required this.accentGlow,
    required this.connectedAccent,
    required this.connectingAccent,
    required this.disconnectedAccent,
    required this.errorAccent,
    required this.activeCardBorder,
    required this.subtleBorder,
    required this.elevatedSurface,
  });

  final bool isDark;
  final Color accent;
  final Color accentGlow;
  final Color connectedAccent;
  final Color connectingAccent;
  final Color disconnectedAccent;
  final Color errorAccent;
  final Color activeCardBorder;
  final Color subtleBorder;
  final Color elevatedSurface;

  static const ElarabyVisualTokens darkTokens = ElarabyVisualTokens(
    isDark: true,
    accent: ElarabyTheme.accentColor,
    accentGlow: Color(0xFF3B82F6),
    connectedAccent: Color(0xFF14B8A6),
    connectingAccent: Color(0xFFF59E0B),
    disconnectedAccent: Color(0xFF64748B),
    errorAccent: Color(0xFFEF4444),
    activeCardBorder: Color(0xFF3B82F6),
    subtleBorder: Color(0xFF1E293B),
    elevatedSurface: Color(0xFF162033),
  );

  static const ElarabyVisualTokens lightTokens = ElarabyVisualTokens(
    isDark: false,
    accent: ElarabyTheme.lightAccentColor,
    accentGlow: ElarabyTheme.lightAccentColor,
    connectedAccent: Color(0xFF0D9488),
    connectingAccent: Color(0xFFD97706),
    disconnectedAccent: Color(0xFF64748B),
    errorAccent: Color(0xFFDC2626),
    activeCardBorder: ElarabyTheme.lightAccentColor,
    subtleBorder: Color(0xFFCBD5E1),
    elevatedSurface: Color(0xFFFFFFFF),
  );

  /// Resolves [ElarabyVisualTokens] from [context], falling back safely by
  /// brightness if a test uses a minimal [ThemeData].
  static ElarabyVisualTokens of(BuildContext context) {
    final theme = Theme.of(context);
    final extension = theme.extension<ElarabyVisualTokens>();
    if (extension != null) {
      return extension;
    }
    return theme.brightness == Brightness.dark ? darkTokens : lightTokens;
  }

  /// Lightweight, calm neon glow shadows for active controls and focus rings.
  /// Uses plain [BoxShadow] layers without blur filters to preserve 60fps
  /// scrolling and text legibility.
  List<BoxShadow> glowFor(Color color, {double intensity = 1.0}) {
    final clamped = intensity.clamp(0.0, 1.5);
    if (clamped == 0.0) return const <BoxShadow>[];

    if (isDark) {
      return <BoxShadow>[
        BoxShadow(
          color: color.withAlpha((72 * clamped).round().clamp(0, 255)),
          blurRadius: 22 * clamped,
          spreadRadius: 1,
        ),
        BoxShadow(
          color: color.withAlpha((34 * clamped).round().clamp(0, 255)),
          blurRadius: 42 * clamped,
          spreadRadius: 4,
        ),
      ];
    }

    return <BoxShadow>[
      BoxShadow(
        color: color.withAlpha((28 * clamped).round().clamp(0, 255)),
        blurRadius: 16 * clamped,
        offset: const Offset(0, 5),
      ),
    ];
  }

  @override
  ElarabyVisualTokens copyWith({
    bool? isDark,
    Color? accent,
    Color? accentGlow,
    Color? connectedAccent,
    Color? connectingAccent,
    Color? disconnectedAccent,
    Color? errorAccent,
    Color? activeCardBorder,
    Color? subtleBorder,
    Color? elevatedSurface,
  }) {
    return ElarabyVisualTokens(
      isDark: isDark ?? this.isDark,
      accent: accent ?? this.accent,
      accentGlow: accentGlow ?? this.accentGlow,
      connectedAccent: connectedAccent ?? this.connectedAccent,
      connectingAccent: connectingAccent ?? this.connectingAccent,
      disconnectedAccent: disconnectedAccent ?? this.disconnectedAccent,
      errorAccent: errorAccent ?? this.errorAccent,
      activeCardBorder: activeCardBorder ?? this.activeCardBorder,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      elevatedSurface: elevatedSurface ?? this.elevatedSurface,
    );
  }

  @override
  ElarabyVisualTokens lerp(
    covariant ThemeExtension<ElarabyVisualTokens>? other,
    double t,
  ) {
    if (other is! ElarabyVisualTokens) return this;
    return ElarabyVisualTokens(
      isDark: t < 0.5 ? isDark : other.isDark,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t) ?? accentGlow,
      connectedAccent:
          Color.lerp(connectedAccent, other.connectedAccent, t) ??
          connectedAccent,
      connectingAccent:
          Color.lerp(connectingAccent, other.connectingAccent, t) ??
          connectingAccent,
      disconnectedAccent:
          Color.lerp(disconnectedAccent, other.disconnectedAccent, t) ??
          disconnectedAccent,
      errorAccent: Color.lerp(errorAccent, other.errorAccent, t) ?? errorAccent,
      activeCardBorder:
          Color.lerp(activeCardBorder, other.activeCardBorder, t) ??
          activeCardBorder,
      subtleBorder:
          Color.lerp(subtleBorder, other.subtleBorder, t) ?? subtleBorder,
      elevatedSurface:
          Color.lerp(elevatedSurface, other.elevatedSurface, t) ??
          elevatedSurface,
    );
  }
}

/// Material 3 Dark-first and Light themes for ELARABY VPN anchored on
/// `#2563EB` with deep obsidian surfaces, high-contrast typography, and calm
/// neon glow tokens.
abstract final class ElarabyTheme {
  static const Color accentColor = Color(0xFF2563EB);
  static const Color lightAccentColor = Color(0xFF1E56C5);

  /// Subtle dark-mode backdrop gradient transitioning from deep navy blue
  /// to near-black.
  static const LinearGradient darkBackgroundGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[
      Color(0xFF0B1528),
      Color(0xFF070B14),
      Color(0xFF04060B),
    ],
    stops: <double>[0.0, 0.55, 1.0],
  );

  static const Color _darkSurface = Color(0xFF070B14);
  static const Color _darkSurfaceLowest = Color(0xFF0B1120);
  static const Color _darkSurfaceLow = Color(0xFF0F172A);
  static const Color _darkSurfaceContainer = Color(0xFF131C31);
  static const Color _darkSurfaceHigh = Color(0xFF162033);
  static const Color _darkSurfaceHighest = Color(0xFF1E293B);

  static const Color _lightSurface = Color(0xFFEEF2F6);
  static const Color _lightSurfaceLow = Color(0xFFFFFFFF);
  static const Color _lightSurfaceContainer = Color(0xFFE6ECF3);
  static const Color _lightSurfaceHigh = Color(0xFFDCE4EE);
  static const Color _lightSurfaceHighest = Color(0xFFCBD5E1);

  static ThemeData light() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: lightAccentColor,
      brightness: Brightness.light,
    );
    final colorScheme = baseScheme.copyWith(
      primary: lightAccentColor,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFDBEAFE),
      onPrimaryContainer: const Color(0xFF1E3A8A),
      secondary: const Color(0xFF0284C7),
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFE0F2FE),
      onSecondaryContainer: const Color(0xFF0C4A6E),
      error: const Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: const Color(0xFFFEE2E2),
      onErrorContainer: const Color(0xFF7F1D1D),
      surface: _lightSurface,
      onSurface: const Color(0xFF0F172A),
      onSurfaceVariant: const Color(0xFF475569),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: _lightSurfaceLow,
      surfaceContainer: _lightSurfaceContainer,
      surfaceContainerHigh: _lightSurfaceHigh,
      surfaceContainerHighest: _lightSurfaceHighest,
      outline: const Color(0xFF94A3B8),
      outlineVariant: const Color(0xFFCBD5E1),
    );
    return _buildTheme(
      colorScheme: colorScheme,
      tokens: ElarabyVisualTokens.lightTokens,
    );
  }

  static ThemeData dark() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.dark,
    );
    final colorScheme = baseScheme.copyWith(
      primary: const Color(0xFF60A5FA),
      onPrimary: const Color(0xFF061329),
      primaryContainer: accentColor,
      onPrimaryContainer: Colors.white,
      secondary: const Color(0xFF38BDF8),
      onSecondary: const Color(0xFF082F49),
      secondaryContainer: const Color(0xFF0F2942),
      onSecondaryContainer: const Color(0xFFBAE6FD),
      error: const Color(0xFFF87171),
      onError: const Color(0xFF450A0A),
      errorContainer: const Color(0xFF3B1219),
      onErrorContainer: const Color(0xFFFECACA),
      surface: _darkSurface,
      onSurface: const Color(0xFFF1F5F9),
      onSurfaceVariant: const Color(0xFF94A3B8),
      surfaceContainerLowest: _darkSurfaceLowest,
      surfaceContainerLow: _darkSurfaceLow,
      surfaceContainer: _darkSurfaceContainer,
      surfaceContainerHigh: _darkSurfaceHigh,
      surfaceContainerHighest: _darkSurfaceHighest,
      outline: const Color(0xFF334155),
      outlineVariant: const Color(0xFF1E293B),
    );
    return _buildTheme(
      colorScheme: colorScheme,
      tokens: ElarabyVisualTokens.darkTokens,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required ElarabyVisualTokens tokens,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final primaryActionColor = isDark ? accentColor : lightAccentColor;

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      extensions: <ThemeExtension<dynamic>>[tokens],
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: colorScheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: isDark ? 2.0 : 1.5,
        shadowColor: isDark
            ? const Color(0x40000000)
            : const Color(0x140F172A),
        margin: EdgeInsets.zero,
        color: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: tokens.subtleBorder.withAlpha(isDark ? 175 : 205),
            width: 1.0,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.subtleBorder.withAlpha(isDark ? 160 : 190),
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: tokens.subtleBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surfaceContainerLow,
        modalBackgroundColor: colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: colorScheme.outline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.subtleBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: tokens.activeCardBorder, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          backgroundColor: primaryActionColor,
          foregroundColor: Colors.white,
          disabledBackgroundColor: colorScheme.surfaceContainerHighest,
          disabledForegroundColor: colorScheme.onSurfaceVariant,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 48),
          backgroundColor: colorScheme.surfaceContainerHigh,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: tokens.subtleBorder),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          foregroundColor: colorScheme.primary,
          side: BorderSide(color: colorScheme.outline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>((
          Set<WidgetState> states,
        ) {
          if (states.contains(WidgetState.disabled)) {
            return colorScheme.onSurfaceVariant.withAlpha(110);
          }
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return colorScheme.onSurfaceVariant;
        }),
        trackColor: WidgetStateProperty.resolveWith<Color?>((
          Set<WidgetState> states,
        ) {
          if (states.contains(WidgetState.disabled)) {
            return colorScheme.surfaceContainerHighest.withAlpha(140);
          }
          if (states.contains(WidgetState.selected)) {
            return primaryActionColor;
          }
          return colorScheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith<Color?>((
          Set<WidgetState> states,
        ) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return colorScheme.outline;
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 44)),
          padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
            EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          backgroundColor: WidgetStateProperty.resolveWith<Color?>((
            Set<WidgetState> states,
          ) {
            if (states.contains(WidgetState.selected)) {
              return primaryActionColor;
            }
            return colorScheme.surfaceContainerLowest;
          }),
          foregroundColor: WidgetStateProperty.resolveWith<Color?>((
            Set<WidgetState> states,
          ) {
            if (states.contains(WidgetState.selected)) {
              return Colors.white;
            }
            return colorScheme.onSurfaceVariant;
          }),
          side: WidgetStatePropertyAll<BorderSide>(
            BorderSide(color: tokens.subtleBorder),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: isDark
            ? const Color(0x382563EB)
            : const Color(0x201E56C5),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((
          Set<WidgetState> states,
        ) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: colorScheme.primary, size: 24);
          }
          return IconThemeData(color: colorScheme.onSurfaceVariant, size: 24);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((
          Set<WidgetState> states,
        ) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colorScheme.primary,
            );
          }
          return TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colorScheme.onSurfaceVariant,
          );
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? const Color(0xFF1E293B)
            : const Color(0xFF0F172A),
        contentTextStyle: const TextStyle(
          color: Color(0xFFF8FAFC),
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: isDark
              ? const BorderSide(color: Color(0xFF334155))
              : BorderSide.none,
        ),
      ),
    );
  }
}