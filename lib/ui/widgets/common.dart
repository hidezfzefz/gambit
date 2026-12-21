import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/engine/evaluation.dart';
import '../../domain/review/game_review.dart';
import '../board/board_artist.dart';
import '../theme.dart';

/// Rounded surface used across the app.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color, this.borderColor});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = Container(
      decoration: BoxDecoration(
        color: color ?? theme.cardTheme.color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor ?? theme.colorScheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return card;
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, this.color, this.icon, this.filled = false});

  final String label;
  final Color? color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = color ?? theme.colorScheme.primary;
    final fg = filled ? Colors.white : c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? c : c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: filled ? null : Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: theme.colorScheme.primaryContainer.withValues(alpha: 0.6), shape: BoxShape.circle),
            child: Icon(icon, size: 30, color: theme.colorScheme.primary),
          ),
          const SizedBox(height: 12),
          Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

/// Small progress/stat tile.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.icon, this.accent});

  final String label;
  final String value;
  final IconData? icon;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = accent ?? theme.colorScheme.primary;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) Icon(icon, size: 18, color: color),
          if (icon != null) const SizedBox(height: 8),
          Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.4)),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

Color labelColor(MoveLabel label) => switch (label) {
      MoveLabel.brilliant => const Color(0xFF00A7B5),
      MoveLabel.great => const Color(0xFF1E78D6),
      MoveLabel.best => const Color(0xFF2E8B57),
      MoveLabel.good => const Color(0xFF5E7D6B),
      MoveLabel.inaccuracy => const Color(0xFFD99A00),
      MoveLabel.mistake => const Color(0xFFE0701A),
      MoveLabel.blunder => const Color(0xFFD9343A),
    };

Color resultColor(BuildContext context, String result) => switch (result) {
      '1-0' || 'White wins' => const Color(0xFFF2EFE8),
      '0-1' || 'Black wins' => const Color(0xFF1E1B18),
      _ => const Color(0xFF9E9E9E),
    };

/// Horizontal evaluation bar filled from White's winning chances.
class EvalBar extends StatelessWidget {
  const EvalBar({super.key, required this.evalWhite, this.label, this.height = 10, this.showLabel = true});

  final Eval evalWhite;
  final String? label;
  final double height;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final whiteShare = (evalWhite.winPercent / 100).clamp(0.0, 1.0);
    final text = label ?? evalWhite.format();
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: height,
              child: Row(
                children: [
                  Expanded(flex: math.max(1, (whiteShare * 1000).round()), child: Container(color: const Color(0xFFF5F1E8))),
                  Expanded(flex: math.max(1, ((1 - whiteShare) * 1000).round()), child: Container(color: const Color(0xFF2B2824))),
                ],
              ),
            ),
          ),
        ),
        if (showLabel) ...[
          const SizedBox(width: 10),
          SizedBox(
            width: 58,
            child: Text(
              text,
              textAlign: TextAlign.right,
              style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ],
      ],
    );
  }
}

/// Small non-interactive board preview for theme pickers and setup.
class MiniBoard extends StatelessWidget {
  const MiniBoard({
    super.key,
    this.position,
    this.theme = const BoardTheme(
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
    this.pieceSet = PieceSetStyle.classic,
    this.showCoordinates = false,
    this.blindfold = false,
    this.arrows = const [],
    this.selected,
    this.legalTargets = const {},
    this.flipped = false,
  });

  final Position? position;
  final BoardTheme theme;
  final PieceSetStyle pieceSet;
  final bool showCoordinates;
  final bool blindfold;
  final List<BoardArrow> arrows;
  final Square? selected;
  final Set<Square> legalTargets;
  final bool flipped;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: CustomPaint(
          painter: StaticBoardPainter(BoardPaintData(
            position: position ?? Chess.initial,
            theme: theme,
            pieceSet: pieceSet,
            showCoordinates: showCoordinates,
            blindfold: blindfold,
            arrows: arrows,
            selected: selected,
            legalTargets: legalTargets,
            flipped: flipped,
          )),
        ),
      ),
    );
  }
}

/// Simple polyline chart used for rating and accuracy trends.
class SparkLine extends StatelessWidget {
  const SparkLine({super.key, required this.values, this.color, this.height = 48, this.filled = true, this.minValue, this.maxValue});

  final List<double> values;
  final Color? color;
  final double height;
  final bool filled;
  final double? minValue;
  final double? maxValue;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SparkPainter(values: values, color: c, filled: filled, minValue: minValue, maxValue: maxValue),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter({required this.values, required this.color, required this.filled, this.minValue, this.maxValue});

  final List<double> values;
  final Color color;
  final bool filled;
  final double? minValue;
  final double? maxValue;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final lo = minValue ?? values.reduce(math.min);
    final hi = maxValue ?? values.reduce(math.max);
    final pad = 4.0;
    final drawSize = Size(size.width, math.max(1, size.height - pad * 2));
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? size.width / 2 : i * (size.width / (values.length - 1));
      final t = hi - lo < 1e-9 ? 0.5 : ((values[i] - lo) / (hi - lo)).clamp(0.0, 1.0);
      final y = pad + (1 - t) * drawSize.height;
      points.add(Offset(x, y));
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    if (filled && points.length > 1) {
      final fillPath = Path.from(path)
        ..lineTo(points.last.dx, size.height)
        ..lineTo(points.first.dx, size.height)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)]).createShader(Offset.zero & size),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (points.length <= 24) {
      for (final p in points) {
        canvas.drawCircle(p, 3, Paint()..color = color);
      }
    }
    canvas.drawCircle(points.last, 4.5, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(points.last, 2.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color || oldDelegate.filled != filled;
}

/// Evaluation graph for game review: White's winning chances across the game.
class EvalGraph extends StatelessWidget {
  const EvalGraph({
    super.key,
    required this.winPercents,
    this.selectedIndex,
    this.criticalIndexes = const {},
    this.height = 130,
    this.onTapIndex,
  });

  /// One value (0..100, White's win probability) per position.
  final List<double> winPercents;
  final int? selectedIndex;
  final Set<int> criticalIndexes;
  final double height;
  final ValueChanged<int>? onTapIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      void handleTap(TapUpDetails details) {
        if (onTapIndex == null || winPercents.isEmpty) return;
        final n = winPercents.length;
        final idx = n <= 1 ? 0 : ((details.localPosition.dx / width) * (n - 1)).round().clamp(0, n - 1);
        onTapIndex!(idx);
      }

      return GestureDetector(
        onTapUp: onTapIndex == null ? null : handleTap,
        child: SizedBox(
          height: height,
          width: width,
          child: CustomPaint(
            painter: _EvalGraphPainter(
              winPercents: winPercents,
              selectedIndex: selectedIndex,
              criticalIndexes: criticalIndexes,
              fillColor: primary,
              gridColor: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              selectedColor: theme.colorScheme.primary,
              criticalColor: const Color(0xFFD99A00),
              textColor: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    });
  }
}

class _EvalGraphPainter extends CustomPainter {
  _EvalGraphPainter({
    required this.winPercents,
    required this.selectedIndex,
    required this.criticalIndexes,
    required this.fillColor,
    required this.gridColor,
    required this.selectedColor,
    required this.criticalColor,
    required this.textColor,
  });

  final List<double> winPercents;
  final int? selectedIndex;
  final Set<int> criticalIndexes;
  final Color fillColor;
  final Color gridColor;
  final Color selectedColor;
  final Color criticalColor;
  final Color textColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Grid lines at 0, 50, 100%.
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, h * 0.25), Offset(w, h * 0.25), grid);
    canvas.drawLine(Offset(0, h * 0.75), Offset(w, h * 0.75), grid);
    canvas.drawLine(Offset(0, h * 0.5), Offset(w, h * 0.5), Paint()..color = gridColor.withValues(alpha: 0.8)..strokeWidth = 1.2);

    if (winPercents.isEmpty) {
      _label(canvas, 'Run analysis to see the evaluation graph', Offset(w / 2, h / 2), align: TextAlign.center, width: w);
      return;
    }
    final n = winPercents.length;
    double xFor(int i) => n <= 1 ? w / 2 : i * (w / (n - 1));
    double yFor(double pct) => (1 - (pct.clamp(0.0, 100.0) / 100)) * h;

    // Top half = black advantage, bottom half = white advantage.
    final line = Path()..moveTo(xFor(0), yFor(winPercents[0]));
    for (var i = 1; i < n; i++) {
      line.lineTo(xFor(i), yFor(winPercents[i]));
    }
    final area = Path.from(line)
      ..lineTo(xFor(n - 1), h / 2)
      ..lineTo(xFor(0), h / 2)
      ..close();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, w, h / 2));
    canvas.drawPath(area, Paint()..color = const Color(0xFF22201D).withValues(alpha: 0.82));
    canvas.restore();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, h / 2, w, h / 2));
    canvas.drawPath(area, Paint()..color = fillColor.withValues(alpha: 0.28));
    canvas.restore();
    canvas.drawPath(
      line,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Critical moment markers.
    for (final idx in criticalIndexes) {
      if (idx < 0 || idx >= n) continue;
      final p = Offset(xFor(idx), yFor(winPercents[idx]));
      canvas.drawCircle(p, 5.5, Paint()..color = criticalColor.withValues(alpha: 0.25));
      canvas.drawCircle(p, 3.2, Paint()..color = criticalColor);
    }

    // Selected move cursor.
    final sel = selectedIndex;
    if (sel != null && sel >= 0 && sel < n) {
      final x = xFor(sel);
      final y = yFor(winPercents[sel]);
      canvas.drawLine(Offset(x, 0), Offset(x, h), Paint()..color = selectedColor.withValues(alpha: 0.55)..strokeWidth = 1.5);
      canvas.drawCircle(Offset(x, y), 5, Paint()..color = selectedColor);
      canvas.drawCircle(Offset(x, y), 2.2, Paint()..color = Colors.white);
    }
  }

  void _label(Canvas canvas, String text, Offset anchor, {TextAlign align = TextAlign.left, double? width}) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: textColor, fontSize: 12)),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width ?? 300);
    tp.paint(canvas, anchor - Offset(width != null ? width / 2 : tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _EvalGraphPainter oldDelegate) =>
      oldDelegate.winPercents != winPercents || oldDelegate.selectedIndex != selectedIndex || oldDelegate.criticalIndexes != criticalIndexes;
}

/// Formats a date as "Today", "Yesterday" or `d MMM yyyy` without intl setup.
String friendlyDate(DateTime date, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final d = DateTime(date.year, date.month, date.day);
  final t = DateTime(today.year, today.month, today.day);
  final diff = t.difference(d).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final sameYear = date.year == today.year;
  return '${date.day} ${months[date.month - 1]}${sameYear ? '' : ' ${date.year}'}';
}

/// Formats seconds as `m:ss`.
String formatClock(double seconds) {
  final s = math.max(0, seconds.floor());
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Unicode chess glyph for a role (solid black glyphs used with custom colours).
String pieceGlyph(Role role) => String.fromCharCode(switch (role) {
      Role.king => 0x265A,
      Role.queen => 0x265B,
      Role.rook => 0x265C,
      Role.bishop => 0x265D,
      Role.knight => 0x265E,
      Role.pawn => 0x265F,
    });
