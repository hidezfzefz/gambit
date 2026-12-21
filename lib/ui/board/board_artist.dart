import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/review/game_review.dart' show BoardArrow;
import '../theme.dart';

/// Immutable snapshot of everything the board painter needs.
class BoardPaintData {
  const BoardPaintData({
    required this.position,
    this.boardOverride,
    required this.theme,
    required this.pieceSet,
    this.flipped = false,
    this.selected,
    this.legalTargets = const {},
    this.lastMove,
    this.checkSquare,
    this.arrows = const [],
    this.premove,
    this.blindfold = false,
    this.showCoordinates = true,
    this.dragFrom,
    this.dragPosition,
  });

  final Position position;

  /// Optional raw board to draw instead of [position.board] (used by the FEN
  /// editor while the position is still incomplete and cannot be a valid
  /// dartchess Position).
  final Board? boardOverride;

  /// The board actually rendered.
  Board get board => boardOverride ?? position.board;

  final BoardTheme theme;
  final PieceSetStyle pieceSet;
  final bool flipped;
  final Square? selected;
  final Set<Square> legalTargets;
  final ({Square from, Square to})? lastMove;
  final Square? checkSquare;
  final List<BoardArrow> arrows;
  final ({Square from, Square to})? premove;
  final bool blindfold;
  final bool showCoordinates;
  final Square? dragFrom;

  /// Pointer position in board-local logical pixels while dragging.
  final Offset? dragPosition;
}

/// Geometry helpers shared by the widget and export code.
abstract final class BoardGeometry {
  static double cell(double side) => side / 8;

  static Offset centerOf(Square square, double side, {bool flipped = false}) {
    final c = cell(side);
    final file = square.file.value;
    final rank = square.rank.value;
    final col = flipped ? 7 - file : file;
    final row = flipped ? rank : 7 - rank;
    return Offset((col + 0.5) * c, (row + 0.5) * c);
  }

  static Rect rectOf(Square square, double side, {bool flipped = false}) {
    final c = cell(side);
    final file = square.file.value;
    final rank = square.rank.value;
    final col = flipped ? 7 - file : file;
    final row = flipped ? rank : 7 - rank;
    return Rect.fromLTWH(col * c, row * c, c, c);
  }

  static Square? squareAt(Offset local, double side, {bool flipped = false}) {
    if (side <= 0) return null;
    final c = cell(side);
    final col = (local.dx / c).floor();
    final row = (local.dy / c).floor();
    if (col < 0 || col > 7 || row < 0 || row > 7) return null;
    final file = flipped ? 7 - col : col;
    final rank = flipped ? row : 7 - row;
    return Square(rank * 8 + file);
  }
}

/// Paints a complete chess board with pieces and annotations.
///
/// Used directly by [BoardView], and by PNG/GIF export so shared images look
/// exactly like the live board.
class BoardPainter extends CustomPainter {
  BoardPainter(this.data);

  final BoardPaintData data;

  static const Map<Role, int> _solidGlyphs = {
    Role.king: 0x265A,
    Role.queen: 0x265B,
    Role.rook: 0x265C,
    Role.bishop: 0x265D,
    Role.knight: 0x265E,
    Role.pawn: 0x265F,
  };

  static const Map<Role, String> _letters = {
    Role.king: 'K',
    Role.queen: 'Q',
    Role.rook: 'R',
    Role.bishop: 'B',
    Role.knight: 'N',
    Role.pawn: 'P',
  };

  static const Color _whitePiece = Color(0xFFFAF7EF);
  static const Color _whiteOutline = Color(0xFF2A241E);
  static const Color _blackPiece = Color(0xFF27221E);
  static const Color _blackOutline = Color(0xFFE9E1D4);

  /// Paints onto an arbitrary canvas of [side] logical pixels.
  static void paintBoard(Canvas canvas, double side, BoardPaintData data) {
    BoardPainter(data).paint(canvas, Size(side, side));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    paintWithSide(canvas, side);
  }

  void paintWithSide(Canvas canvas, double side) {
    final c = BoardGeometry.cell(side);
    final rect = Rect.fromLTWH(0, 0, side, side);
    canvas.save();
    canvas.clipRect(rect);

    // Squares.
    final lightPaint = Paint()..color = data.theme.light;
    final darkPaint = Paint()..color = data.theme.dark;
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        final isLight = (row + col).isEven;
        canvas.drawRect(Rect.fromLTWH(col * c, row * c, c, c), isLight ? lightPaint : darkPaint);
      }
    }

    // Last move highlight.
    final last = data.lastMove;
    if (last != null) {
      final highlight = Paint()..color = data.theme.lastMove;
      canvas.drawRect(BoardGeometry.rectOf(last.from, side, flipped: data.flipped), highlight);
      canvas.drawRect(BoardGeometry.rectOf(last.to, side, flipped: data.flipped), highlight);
    }

    // Check highlight (radial red glow).
    final check = data.checkSquare;
    if (check != null) {
      final center = BoardGeometry.centerOf(check, side, flipped: data.flipped);
      final glow = Paint()
        ..shader = RadialGradient(colors: [data.theme.check, data.theme.check.withValues(alpha: 0.0)]).createShader(Rect.fromCircle(center: center, radius: c * 0.72));
      canvas.drawRect(BoardGeometry.rectOf(check, side, flipped: data.flipped), glow);
    }

    // Selected square.
    final selected = data.selected ?? data.dragFrom;
    if (selected != null) {
      final highlight = Paint()..color = data.theme.selected.withValues(alpha: 0.65);
      canvas.drawRect(BoardGeometry.rectOf(selected, side, flipped: data.flipped), highlight);
    }

    // Legal move indicators.
    for (final target in data.legalTargets) {
      final center = BoardGeometry.centerOf(target, side, flipped: data.flipped);
      final occupied = data.board.occupied.has(target) ||
          (data.board.pieceAt(target) != null) ||
          target == data.position.epSquare;
      if (occupied) {
        canvas.drawCircle(
          center,
          c * 0.43,
          Paint()
            ..color = data.theme.legal
            ..style = PaintingStyle.stroke
            ..strokeWidth = c * 0.09,
        );
      } else {
        canvas.drawCircle(center, c * 0.16, Paint()..color = data.theme.legal.withValues(alpha: 0.55));
      }
    }

    // Premove arrow.
    final premove = data.premove;
    if (premove != null) {
      _drawArrow(
        canvas,
        side,
        from: BoardGeometry.centerOf(premove.from, side, flipped: data.flipped),
        to: BoardGeometry.centerOf(premove.to, side, flipped: data.flipped),
        color: data.theme.premove,
        width: c * 0.11,
      );
    }

    // Coordinates.
    if (data.showCoordinates) {
      final style = TextStyle(fontFamily: 'Roboto', fontSize: (c * 0.2).clamp(8.0, 15.0), fontWeight: FontWeight.w800, height: 1.0);
      for (var file = 0; file < 8; file++) {
        final col = data.flipped ? 7 - file : file;
        final label = String.fromCharCode(0x61 + file);
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: style.copyWith(color: col == 0 ? data.theme.coordOnLight : data.theme.coordOnDark),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(canvas, Offset(col * c + c * 0.06, side - painter.height - c * 0.05));
      }
      for (var rank = 0; rank < 8; rank++) {
        final row = data.flipped ? rank : 7 - rank;
        final label = '${rank + 1}';
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: style.copyWith(color: row == 7 ? data.theme.coordOnDark : data.theme.coordOnLight),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(canvas, Offset(c * 0.06, row * c + c * 0.05));
      }
    }

    // Pieces.
    if (!data.blindfold) {
      for (var rank = 0; rank < 8; rank++) {
        for (var file = 0; file < 8; file++) {
          final square = Square(rank * 8 + file);
          final piece = data.board.pieceAt(square);
          if (piece == null) continue;
          final center = BoardGeometry.centerOf(square, side, flipped: data.flipped);
          _drawPiece(canvas, center, c, piece);
        }
      }
    }

    // Best-line arrows on top of the pieces.
    for (final arrow in data.arrows) {
      _drawArrow(
        canvas,
        side,
        from: BoardGeometry.centerOf(arrow.from, side, flipped: data.flipped),
        to: BoardGeometry.centerOf(arrow.to, side, flipped: data.flipped),
        color: _arrowColor(arrow.colorIndex),
        width: c * 0.13,
      );
    }

    // Dragged piece under the finger.
    final dragFrom = data.dragFrom;
    final dragPos = data.dragPosition;
    if (!data.blindfold && dragFrom != null && dragPos != null) {
      final piece = data.board.pieceAt(dragFrom);
      if (piece != null) {
        canvas.save();
        canvas.translate(dragPos.dx, dragPos.dy);
        // Soft shadow.
        canvas.drawCircle(Offset(0, c * 0.04), c * 0.36, Paint()..color = Colors.black.withValues(alpha: 0.18));
        canvas.restore();
        _drawPiece(canvas, dragPos, c * 1.18, piece);
      }
    }

    canvas.restore();
  }

  static Color _arrowColor(int index) => switch (index % 3) {
        0 => const Color(0xE02E9E5B),
        1 => const Color(0xE02F6FD8),
        _ => const Color(0xE0E0A100),
      };

  void _drawPiece(Canvas canvas, Offset center, double cellSize, Piece piece) {
    final style = data.pieceSet;
    final isWhite = piece.color == Side.white;
    final fill = isWhite ? _whitePiece : _blackPiece;
    final outline = isWhite ? _whiteOutline : _blackOutline;

    if (style.kind == PieceSetKind.letters) {
      final radius = cellSize * 0.36;
      // Light disc for black pieces and dark disc for white? Keep piece colour
      // semantics: white pieces are ivory discs with dark lettering, black are
      // dark discs with light lettering, each with a contrasting rim.
      canvas.drawCircle(center, radius, Paint()..color = fill);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = cellSize * 0.03,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: _letters[piece.role],
          style: TextStyle(
            color: isWhite ? const Color(0xFF26211D) : const Color(0xFFF8F3EA),
            fontSize: cellSize * 0.48,
            fontWeight: FontWeight.w900,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
      return;
    }

    final glyph = String.fromCharCode(_solidGlyphs[piece.role]!);
    final fontSize = cellSize * 0.86;
    final baseStyle = TextStyle(fontFamily: 'GambitPieces', fontSize: fontSize, height: 1.0);

    // A subtle shadow beneath every piece keeps it readable on busy squares.
    if (style.kind == PieceSetKind.classic || style.kind == PieceSetKind.flat) {
      final shadow = TextPainter(
        text: TextSpan(
          text: glyph,
          style: baseStyle.copyWith(
            foreground: Paint()
              ..color = Colors.black.withValues(alpha: 0.22)
              ..style = PaintingStyle.fill,
            shadows: [Shadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: cellSize * 0.03, offset: Offset(0, cellSize * 0.025))],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      shadow.paint(canvas, center - Offset(shadow.width / 2, shadow.height / 2));
    }

    switch (style.kind) {
      case PieceSetKind.classic:
        _paintGlyph(canvas, center, glyph, baseStyle, fill: fill, stroke: outline, strokeWidth: cellSize * style.strokeWidth);
      case PieceSetKind.flat:
        _paintGlyph(canvas, center, glyph, baseStyle, fill: fill, stroke: outline, strokeWidth: cellSize * style.strokeWidth);
      case PieceSetKind.outline:
        _paintGlyph(canvas, center, glyph, baseStyle, fill: isWhite ? data.theme.light.withValues(alpha: 0.0) : data.theme.dark.withValues(alpha: 0.0), stroke: fill, strokeWidth: cellSize * style.strokeWidth);
      case PieceSetKind.letters:
        break;
    }
  }

  void _paintGlyph(
    Canvas canvas,
    Offset center,
    String glyph,
    TextStyle base, {
    required Color fill,
    required Color stroke,
    required double strokeWidth,
  }) {
    if (strokeWidth > 0) {
      final strokePainter = TextPainter(
        text: TextSpan(
          text: glyph,
          style: base.copyWith(
            foreground: Paint()
              ..color = stroke
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeJoin = StrokeJoin.round,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      strokePainter.paint(canvas, center - Offset(strokePainter.width / 2, strokePainter.height / 2));
    }
    if (fill.a > 0) {
      final fillPainter = TextPainter(
        text: TextSpan(
          text: glyph,
          style: base.copyWith(foreground: Paint()..color = fill..style = PaintingStyle.fill),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      fillPainter.paint(canvas, center - Offset(fillPainter.width / 2, fillPainter.height / 2));
    }
  }

  void _drawArrow(
    Canvas canvas,
    double side, {
    required Offset from,
    required Offset to,
    required Color color,
    required double width,
  }) {
    final delta = to - from;
    final distance = delta.distance;
    if (distance < 1) return;
    final dir = delta / distance;
    final headLength = math.min(distance * 0.36, width * 2.6);
    final headWidth = width * 2.3;
    final start = from + dir * (width * 0.8);
    final headBase = to - dir * headLength;
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    canvas.drawLine(start, headBase, paint);
    final perp = Offset(-dir.dy, dir.dx);
    final path = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(headBase.dx + perp.dx * headWidth / 2, headBase.dy + perp.dy * headWidth / 2)
      ..lineTo(headBase.dx - perp.dx * headWidth / 2, headBase.dy - perp.dy * headWidth / 2)
      ..close();
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant BoardPainter oldDelegate) => true;
}

/// Paints a static board into an image-friendly square canvas.
class StaticBoardPainter extends CustomPainter {
  StaticBoardPainter(this.data);
  final BoardPaintData data;

  @override
  void paint(Canvas canvas, Size size) {
    BoardPainter(data).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant StaticBoardPainter oldDelegate) => true;
}
