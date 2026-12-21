import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/engine/evaluation.dart';
import '../../domain/review/game_review.dart';
import '../board/board_artist.dart';
import '../theme.dart';

/// Rounded, softly elevated surface used across the app.
///
/// Tappable cards gently scale down while pressed so the whole app feels
/// responsive without needing bespoke ripple work on every screen.
class AppCard extends StatefulWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.borderColor,
    this.gradient,
    this.radius = 20,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final Gradient? gradient;
  final double radius;
  final bool shadow;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(widget.radius);
    final card = Container(
      decoration: BoxDecoration(
        color: widget.gradient != null ? null : (widget.color ?? theme.cardTheme.color),
        gradient: widget.gradient,
        borderRadius: radius,
        border: Border.all(color: widget.borderColor ?? theme.colorScheme.outlineVariant.withValues(alpha: 0.5)),
        boxShadow: widget.shadow
            ? [
                BoxShadow(
                  color: (isDark ? Colors.black : const Color(0xFF1B2A22)).withValues(alpha: isDark ? 0.26 : 0.06),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                  spreadRadius: -8,
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: widget.onTap == null ? null : (value) => setState(() => _pressed = value),
          borderRadius: radius,
          splashColor: theme.colorScheme.primary.withValues(alpha: 0.08),
          highlightColor: theme.colorScheme.primary.withValues(alpha: 0.04),
          child: Padding(padding: widget.padding, child: widget.child),
        ),
      ),
    );
    if (widget.onTap == null) return card;
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: card,
    );
  }
}

/// Full-width primary call-to-action with a gradient fill and soft glow.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.colors,
    this.height = 52,
    this.radius = 16,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final List<Color>? colors;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onPressed != null;
    final isDark = theme.brightness == Brightness.dark;
    final palette = colors ??
        (isDark
            ? const [Color(0xFF2A9D74), Color(0xFF1F7A5A)]
            : const [Color(0xFF23845F), Color(0xFF175F48)]);
    final borderRadius = BorderRadius.circular(radius);
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: palette),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: palette.last.withValues(alpha: isDark ? 0.35 : 0.32),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                    spreadRadius: -6,
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: borderRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            borderRadius: borderRadius,
            splashColor: Colors.white.withValues(alpha: 0.16),
            highlightColor: Colors.white.withValues(alpha: 0.07),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: Colors.white),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 0.1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades and slides its child in once on mount. Used to give long screens a
/// gentle, staggered entrance without any looping animation.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.delay = Duration.zero, this.offset = 16});

  final Widget child;
  final Duration delay;
  final double offset;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final CurvedAnimation _curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _curve,
      child: SlideTransition(
        position: Tween<Offset>(begin: Offset(0, widget.offset / 100), end: Offset.zero).animate(_curve),
        child: widget.child,
      ),
    );
  }
}

/// App mark: rounded gradient tile with a white knight.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 42});

  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark ? const [Color(0xFF2FA37A), Color(0xFF175E49)] : const [Color(0xFF2A8A66), Color(0xFF17533F)],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1F7A5A).withValues(alpha: isDark ? 0.35 : 0.3),
            blurRadius: 12,
            offset: const Offset(0, 5),
            spreadRadius: -4,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text('♞', style: TextStyle(fontFamily: 'GambitPieces', fontSize: size * 0.64, color: Colors.white, height: 1)),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.subtitle, this.trailing, this.accent});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = accent ?? theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            width: 4,
            height: 20,
            margin: const EdgeInsets.only(right: 9, bottom: 1),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [color, Color.lerp(color, GambitColors.gold, 0.65)!],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.2)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
          if (trailing != null) Padding(padding: const EdgeInsets.only(bottom: 2), child: trailing!),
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
    final isDark = theme.brightness == Brightness.dark;
    final needsLift = isDark && c.computeLuminance() < 0.35;
    final accent = needsLift ? Color.lerp(c, Colors.white, 0.42)! : c;
    final fg = filled ? Colors.white : accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? c : c.withValues(alpha: isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(20),
        border: filled ? null : Border.all(color: accent.withValues(alpha: 0.35)),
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
      padding: const EdgeInsets.all(12),
      shadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
          if (icon != null) const SizedBox(height: 8),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.2),
          ),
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
    final radius = BorderRadius.circular(99);
    return Row(
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45)),
            ),
            padding: const EdgeInsets.all(1.5),
            child: ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                height: height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Color(0xFF2B2824)),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: whiteShare),
                      duration: const Duration(milliseconds: 340),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: value.clamp(0.02, 0.98),
                          heightFactor: 1,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFFFCFAF5), Color(0xFFECE4D5)],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.center,
                      child: Container(width: 1.5, color: Colors.black.withValues(alpha: 0.22)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (showLabel) ...[
          const SizedBox(width: 10),
          Container(
            width: 62,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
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
    final pad = 6.0;
    final drawSize = Size(size.width, math.max(1, size.height - pad * 2));

    // Quiet horizontal guide lines.
    final gridPaint = Paint()
      ..color = color.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final y = pad + drawSize.height * i / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? size.width / 2 : i * (size.width / (values.length - 1));
      final t = hi - lo < 1e-9 ? 0.5 : ((values[i] - lo) / (hi - lo)).clamp(0.0, 1.0);
      final y = pad + (1 - t) * drawSize.height;
      points.add(Offset(x, y));
    }
    final path = _smoothPath(points);
    if (filled && points.length > 1) {
      final fillPath = Path.from(path)
        ..lineTo(points.last.dx, size.height)
        ..lineTo(points.first.dx, size.height)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.3), color.withValues(alpha: 0.0)],
          ).createShader(Offset.zero & size),
      );
    }
    // Soft glow under the stroke, then the stroke itself.
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (points.length <= 24) {
      for (final p in points) {
        canvas.drawCircle(p, 3.2, Paint()..color = Colors.white.withValues(alpha: 0.9));
        canvas.drawCircle(p, 3.2, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.8);
      }
    }
    final last = points.last;
    canvas.drawCircle(last, 7, Paint()..color = color.withValues(alpha: 0.2));
    canvas.drawCircle(last, 4.4, Paint()..color = Colors.white);
    canvas.drawCircle(last, 4.4, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2.2);
  }

  static Path _smoothPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) return path;
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = i == 0 ? pts[i] : pts[i - 1];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < pts.length ? pts[i + 2] : p2;
      final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
      final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.color != color ||
      oldDelegate.filled != filled ||
      oldDelegate.minValue != minValue ||
      oldDelegate.maxValue != maxValue;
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
    // Soft backdrop and guide lines at 25/50/75%.
    final bg = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14));
    canvas.drawRRect(bg, Paint()..color = gridColor.withValues(alpha: 0.16));
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, h * 0.25), Offset(w, h * 0.25), grid);
    canvas.drawLine(Offset(0, h * 0.75), Offset(w, h * 0.75), grid);
    canvas.drawLine(
      Offset(0, h * 0.5),
      Offset(w, h * 0.5),
      Paint()
        ..color = gridColor.withValues(alpha: 0.95)
        ..strokeWidth = 1.2,
    );

    if (winPercents.isEmpty) {
      _label(canvas, 'Run analysis to see the evaluation graph', Offset(w / 2, h / 2), align: TextAlign.center, width: w);
      return;
    }
    final n = winPercents.length;
    double xFor(int i) => n <= 1 ? w / 2 : i * (w / (n - 1));
    double yFor(double pct) => (1 - (pct.clamp(0.0, 100.0) / 100)) * h;

    // Top half = black advantage, bottom half = white advantage.
    final points = [for (var i = 0; i < n; i++) Offset(xFor(i), yFor(winPercents[i]))];
    final line = _smoothPath(points);
    final area = Path.from(line)
      ..lineTo(xFor(n - 1), h / 2)
      ..lineTo(xFor(0), h / 2)
      ..close();

    canvas.save();
    canvas.clipRRect(bg);
    // The area between the curve and the 50% line shows who is better:
    // dark on the top half (Black), primary-tinted on the bottom half (White).
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, w, h / 2));
    canvas.drawPath(area, Paint()..color = const Color(0xFF22201D).withValues(alpha: 0.85));
    canvas.restore();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, h / 2, w, h / 2));
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fillColor.withValues(alpha: 0.5), fillColor.withValues(alpha: 0.2)],
        ).createShader(Rect.fromLTWH(0, h / 2, w, h / 2)),
    );
    canvas.restore();
    canvas.restore();

    // Glow then curve.
    canvas.drawPath(
      line,
      Paint()
        ..color = selectedColor.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    // Critical moment markers.
    for (final idx in criticalIndexes) {
      if (idx < 0 || idx >= n) continue;
      final p = Offset(xFor(idx), yFor(winPercents[idx]));
      canvas.drawCircle(p, 7, Paint()..color = criticalColor.withValues(alpha: 0.22));
      canvas.drawCircle(p, 4.6, Paint()..color = Colors.white);
      canvas.drawCircle(p, 3.4, Paint()..color = criticalColor);
    }

    // Selected move cursor.
    final sel = selectedIndex;
    if (sel != null && sel >= 0 && sel < n) {
      final x = xFor(sel);
      final y = yFor(winPercents[sel]);
      canvas.drawLine(
        Offset(x, 6),
        Offset(x, h - 6),
        Paint()
          ..color = selectedColor.withValues(alpha: 0.5)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(Offset(x, y), 7.5, Paint()..color = selectedColor.withValues(alpha: 0.25));
      canvas.drawCircle(Offset(x, y), 5.2, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(x, y), 3.4, Paint()..color = selectedColor);
    }
  }

  static Path _smoothPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 1) return path;
    for (var i = 0; i < pts.length - 1; i++) {
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final midX = (p1.dx + p2.dx) / 2;
      // Horizontal handles keep the curve monotone so sharp evaluation swings
      // never overshoot past the real values.
      path.cubicTo(midX, p1.dy, midX, p2.dy, p2.dx, p2.dy);
    }
    return path;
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
