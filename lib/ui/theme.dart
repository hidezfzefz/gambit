import 'package:material_ui/material_ui.dart';

/// Colour scheme for the chess board and its overlays.
class BoardTheme {
  const BoardTheme({
    required this.id,
    required this.name,
    required this.light,
    required this.dark,
    required this.lastMove,
    required this.selected,
    required this.legal,
    required this.check,
    required this.arrow,
    required this.premove,
    required this.coordOnLight,
    required this.coordOnDark,
  });

  final String id;
  final String name;
  final Color light;
  final Color dark;
  final Color lastMove;
  final Color selected;
  final Color legal;
  final Color check;
  final Color arrow;
  final Color premove;
  final Color coordOnLight;
  final Color coordOnDark;

  static const List<BoardTheme> all = [
    BoardTheme(
      id: 'walnut',
      name: 'Walnut',
      light: Color(0xFFF0D9B5),
      dark: Color(0xFFB58863),
      lastMove: Color(0x66F7D046),
      selected: Color(0xAA20A060),
      legal: Color(0x55206040),
      check: Color(0xCCE53935),
      arrow: Color(0xDD2E9E5B),
      premove: Color(0xDDEF8A2B),
      coordOnLight: Color(0xFF8A623F),
      coordOnDark: Color(0xFFF5E7D3),
    ),
    BoardTheme(
      id: 'emerald',
      name: 'Emerald',
      light: Color(0xFFEEEED2),
      dark: Color(0xFF769656),
      lastMove: Color(0x66F6F669),
      selected: Color(0xAA1F7A4D),
      legal: Color(0x55223D1C),
      check: Color(0xCCE53935),
      arrow: Color(0xDD1565C0),
      premove: Color(0xDDF57C00),
      coordOnLight: Color(0xFF4E6B3A),
      coordOnDark: Color(0xFFF1F3E0),
    ),
    BoardTheme(
      id: 'ocean',
      name: 'Ocean',
      light: Color(0xFFDCE7F0),
      dark: Color(0xFF5C87A6),
      lastMove: Color(0x66FFE082),
      selected: Color(0xAA0D6E9E),
      legal: Color(0x55203A55),
      check: Color(0xCCE53935),
      arrow: Color(0xDD0A6E6A),
      premove: Color(0xDDE65100),
      coordOnLight: Color(0xFF3E607A),
      coordOnDark: Color(0xFFF2F7FB),
    ),
    BoardTheme(
      id: 'rosewood',
      name: 'Rosewood',
      light: Color(0xFFF4E1D2),
      dark: Color(0xFFB07D62),
      lastMove: Color(0x66F9E79F),
      selected: Color(0xAA8E3B5B),
      legal: Color(0x553A1F2B),
      check: Color(0xCCD32F2F),
      arrow: Color(0xDD8E3B5B),
      premove: Color(0xDDEF6C00),
      coordOnLight: Color(0xFF8A5948),
      coordOnDark: Color(0xFFFBEFE6),
    ),
    BoardTheme(
      id: 'slate',
      name: 'Slate',
      light: Color(0xFFCFD8DC),
      dark: Color(0xFF607D8B),
      lastMove: Color(0x66FFCA28),
      selected: Color(0xAA00796B),
      legal: Color(0x55263238),
      check: Color(0xCCD32F2F),
      arrow: Color(0xDD00695C),
      premove: Color(0xDDE65100),
      coordOnLight: Color(0xFF40545E),
      coordOnDark: Color(0xFFECEFF1),
    ),
    BoardTheme(
      id: 'midnight',
      name: 'Midnight',
      light: Color(0xFF8D9BAE),
      dark: Color(0xFF3B475A),
      lastMove: Color(0x66F9D65C),
      selected: Color(0xAA35C2A0),
      legal: Color(0x66101822),
      check: Color(0xCCEF5350),
      arrow: Color(0xEE4DD0B0),
      premove: Color(0xEEFFA726),
      coordOnLight: Color(0xFF263243),
      coordOnDark: Color(0xFFE7ECF3),
    ),
  ];

  static BoardTheme byId(String id) => all.firstWhere((t) => t.id == id, orElse: () => all.first);
}

/// Visual treatment for chess pieces.
class PieceSetStyle {
  const PieceSetStyle({
    required this.id,
    required this.name,
    required this.kind,
    this.strokeWidth = 0.035,
  });

  final String id;
  final String name;
  final PieceSetKind kind;
  final double strokeWidth;

  static const PieceSetStyle classic = PieceSetStyle(id: 'classic', name: 'Classic', kind: PieceSetKind.classic);
  static const PieceSetStyle outline = PieceSetStyle(id: 'outline', name: 'Outline', kind: PieceSetKind.outline, strokeWidth: 0.05);
  static const PieceSetStyle flat = PieceSetStyle(id: 'flat', name: 'Flat', kind: PieceSetKind.flat, strokeWidth: 0.018);
  static const PieceSetStyle letters = PieceSetStyle(id: 'letters', name: 'Letters', kind: PieceSetKind.letters);

  static const List<PieceSetStyle> all = [classic, outline, flat, letters];

  static PieceSetStyle byId(String id) => all.firstWhere((s) => s.id == id, orElse: () => classic);
}

enum PieceSetKind { classic, outline, flat, letters }

/// The four available synthesised sound packs.
class SoundPack {
  const SoundPack({required this.id, required this.name, required this.description});

  final String id;
  final String name;
  final String description;

  static const List<SoundPack> all = [
    SoundPack(id: 'wood', name: 'Wood', description: 'Warm wooden knocks'),
    SoundPack(id: 'glass', name: 'Glass', description: 'Bright glass taps'),
    SoundPack(id: 'arcade', name: 'Arcade', description: '8-bit chiptune blips'),
  ];

  static SoundPack byId(String id) => all.firstWhere((p) => p.id == id, orElse: () => all.first);
}

/// Brand colours used for expressive surfaces outside the generated scheme.
abstract final class GambitColors {
  static const emerald = Color(0xFF1F7A5A);
  static const deepEmerald = Color(0xFF0F4D3B);
  static const mint = Color(0xFF57C99A);
  static const gold = Color(0xFFD9A441);
  static const amber = Color(0xFFD9891A);
  static const coral = Color(0xFFD9534F);
  static const violet = Color(0xFF7A4FD0);
  static const sky = Color(0xFF2F6FD8);
  static const ink = Color(0xFF16211D);
}

/// Material 3 theme for Gambit.
abstract final class GambitTheme {
  static const Color seed = Color(0xFF2E7D5B);
  static const Color gold = Color(0xFFD9A441);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness).copyWith(
      surface: isDark ? const Color(0xFF111916) : const Color(0xFFFAF8F4),
      surfaceContainerLowest: isDark ? const Color(0xFF0B110F) : Colors.white,
      surfaceContainerLow: isDark ? const Color(0xFF151F1B) : const Color(0xFFF4F1EA),
      surfaceContainer: isDark ? const Color(0xFF18231F) : const Color(0xFFEFEBE2),
      surfaceContainerHigh: isDark ? const Color(0xFF1C2924) : const Color(0xFFE9E4D9),
      surfaceContainerHighest: isDark ? const Color(0xFF22312B) : const Color(0xFFE2DCD0),
    );
    final scaffold = isDark ? const Color(0xFF0F1613) : const Color(0xFFF6F3ED);
    final cardColor = isDark ? const Color(0xFF17221E) : Colors.white;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      scaffoldBackgroundColor: scaffold,
      visualDensity: VisualDensity.standard,
    );

    // Slightly tighter, more confident type scale for headings.
    final textTheme = base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.8),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.7),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.1),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.1),
      labelMedium: base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      labelSmall: base.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.15),
    );

    return base.copyWith(
      textTheme: textTheme,
      splashFactory: InkSparkle.splashFactory,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w900, letterSpacing: -0.4),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1C2823) : Colors.white,
        hintStyle: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant.withValues(alpha: 0.75)),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.primary, width: 1.8)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 15, letterSpacing: 0.1),
          elevation: isDark ? 0 : 1.5,
          shadowColor: scheme.primary.withValues(alpha: 0.45),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.75)),
        labelStyle: textTheme.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: scheme.onSurface),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w800, color: scheme.onSecondaryContainer),
        selectedColor: scheme.secondaryContainer,
        checkmarkColor: scheme.onSecondaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.all(textTheme.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
          visualDensity: const VisualDensity(horizontal: -1, vertical: -1),
          shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 6,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.primary.withValues(alpha: 0.16),
        thumbColor: isDark ? GambitColors.mint : scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.14),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9, elevation: 2),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      switchTheme: const SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: scheme.primaryContainer.withValues(alpha: isDark ? 0.85 : 0.9),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall!.copyWith(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(size: 24, color: selected ? scheme.primary : scheme.onSurfaceVariant);
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        elevation: 4,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: isDark ? const Color(0xFF1A2622) : Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
        showDragHandle: true,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.45), thickness: 1),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: isDark ? const Color(0xFF24332D) : const Color(0xFF1D2A25), borderRadius: BorderRadius.circular(9)),
        textStyle: textTheme.labelSmall?.copyWith(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primary.withValues(alpha: 0.12),
        circularTrackColor: scheme.primary.withValues(alpha: 0.12),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}

/// Common spacing constants so screens stay visually consistent.
abstract final class Insets {
  static const double page = 16;
  static const double card = 16;
  static const double gap = 12;
  static const double gapLarge = 20;
}
