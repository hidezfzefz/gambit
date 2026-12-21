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

/// Material 3 theme for Gambit.
abstract final class GambitTheme {
  static const Color seed = Color(0xFF2E7D5B);
  static const Color gold = Color(0xFFD9A441);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final isDark = brightness == Brightness.dark;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      scaffoldBackgroundColor: isDark ? const Color(0xFF111815) : const Color(0xFFF5F3EE),
      visualDensity: VisualDensity.standard,
    );
    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: base.scaffoldBackgroundColor,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? const Color(0xFF1A2420) : Colors.white,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF202C27) : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? const Color(0xFF17201C) : Colors.white,
        indicatorColor: scheme.primaryContainer,
        elevation: 3,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      dialogTheme: DialogThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22))),
      bottomSheetTheme: const BottomSheetThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24)))),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: 0.5), thickness: 1),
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
