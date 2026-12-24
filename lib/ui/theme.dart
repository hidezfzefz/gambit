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

/// Brand colours for the app.
abstract final class GambitColors {
  static const emerald = Color(0xFF1F6E52);
  static const deepEmerald = Color(0xFF154C39);
  static const mint = Color(0xFF7FD3B0);
  static const gold = Color(0xFFC9973B);
  static const amber = Color(0xFFC47F1C);
  static const coral = Color(0xFFC9584F);
  static const violet = Color(0xFF6E5BB8);
  static const sky = Color(0xFF3B6FB5);
  static const ink = Color(0xFF17201D);
}

/// Material 3 theme for Gambit: calm surfaces, one emerald accent and clear
/// type. Decoration is kept minimal so the board and the next action are the
/// focus on every screen.
abstract final class GambitTheme {
  static const Color seed = Color(0xFF1F6E52);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness).copyWith(
      primary: isDark ? const Color(0xFF6FCBA2) : const Color(0xFF1B664C),
      onPrimary: isDark ? const Color(0xFF08281C) : Colors.white,
      primaryContainer: isDark ? const Color(0xFF1D4739) : const Color(0xFFD5EFE3),
      onPrimaryContainer: isDark ? const Color(0xFFB9EBD5) : const Color(0xFF0C3B2B),
      surface: isDark ? const Color(0xFF101613) : const Color(0xFFF7F5F0),
      surfaceContainerLowest: isDark ? const Color(0xFF0B100E) : Colors.white,
      surfaceContainerLow: isDark ? const Color(0xFF141B18) : const Color(0xFFF1EEE7),
      surfaceContainer: isDark ? const Color(0xFF1A231F) : const Color(0xFFECE8E0),
      surfaceContainerHigh: isDark ? const Color(0xFF212B27) : const Color(0xFFE6E1D8),
      surfaceContainerHighest: isDark ? const Color(0xFF2A3530) : const Color(0xFFDFD9CE),
      outline: isDark ? const Color(0xFF8A9B93) : const Color(0xFF7A847E),
      outlineVariant: isDark ? const Color(0xFF35423C) : const Color(0xFFD8D3C8),
    );
    final scaffold = isDark ? const Color(0xFF101613) : const Color(0xFFF7F5F0);
    final cardColor = isDark ? const Color(0xFF18211D) : Colors.white;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      scaffoldBackgroundColor: scaffold,
      visualDensity: VisualDensity.standard,
    );

    // Readable, moderate weights: confident without shouting.
    final textTheme = base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -1.0),
      headlineLarge: base.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.7),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.1),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.4),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.4),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      labelMedium: base.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      labelSmall: base.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w500, letterSpacing: 0.1),
    );

    return base.copyWith(
      textTheme: textTheme,
      splashFactory: InkRipple.splashFactory,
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
        titleTextStyle: textTheme.titleLarge?.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1A231F) : Colors.white,
        hintStyle: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: scheme.outlineVariant)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: scheme.outlineVariant)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 15),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: scheme.outlineVariant)),
        side: BorderSide(color: scheme.outlineVariant),
        labelStyle: textTheme.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.all(textTheme.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600)),
          visualDensity: const VisualDensity(horizontal: -1, vertical: -1),
          shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected) ? scheme.primaryContainer : scheme.surfaceContainerLowest;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected) ? scheme.onPrimaryContainer : scheme.onSurface;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            return BorderSide(
              color: states.contains(WidgetState.selected) ? scheme.primary.withValues(alpha: 0.5) : scheme.outlineVariant,
            );
          }),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 4,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.primary.withValues(alpha: 0.18),
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      switchTheme: const SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: isDark ? const Color(0xFF141B18) : Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: isDark ? const Color(0xFF1F4A3B) : const Color(0xFFD5EFE3),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelSmall!.copyWith(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        elevation: 2,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        backgroundColor: isDark ? const Color(0xFF1A231F) : Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        showDragHandle: true,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.7), thickness: 1),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: isDark ? const Color(0xFF2A3530) : const Color(0xFF1F2A25), borderRadius: BorderRadius.circular(8)),
        textStyle: textTheme.labelSmall?.copyWith(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primary.withValues(alpha: 0.12),
        circularTrackColor: scheme.primary.withValues(alpha: 0.12),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
