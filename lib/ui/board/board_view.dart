import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/review/game_review.dart' show BoardArrow;
import '../theme.dart';
import 'board_artist.dart';

/// Interactive chess board with tap-to-move and drag-to-move.
///
/// Owns no chess rules: it reports square taps and drag drops and draws
/// whatever highlights, arrows and premove markers the parent supplies.
class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.position,
    this.boardOverride,
    this.flipped = false,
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
    this.selected,
    this.legalTargets = const {},
    this.lastMove,
    this.checkSquare,
    this.arrows = const [],
    this.premove,
    this.blindfold = false,
    this.showCoordinates = true,
    this.interactive = true,
    this.borderRadius = 12,
    this.onSquareTap,
    this.onDrop,
    this.semanticLabel,
  });

  final Position position;

  /// Draws this raw board instead of `position.board` (for incomplete FEN
  /// editor positions). Interaction still reports squares normally.
  final Board? boardOverride;

  final bool flipped;
  final BoardTheme theme;
  final PieceSetStyle pieceSet;
  final Square? selected;
  final Set<Square> legalTargets;
  final ({Square from, Square to})? lastMove;
  final Square? checkSquare;
  final List<BoardArrow> arrows;
  final ({Square from, Square to})? premove;
  final bool blindfold;
  final bool showCoordinates;
  final bool interactive;
  final double borderRadius;
  final void Function(Square square)? onSquareTap;
  final void Function(Square from, Square to)? onDrop;
  final String? semanticLabel;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  Square? _dragFrom;
  Offset? _dragPosition;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        final data = BoardPaintData(
          position: widget.position,
          boardOverride: widget.boardOverride,
          theme: widget.theme,
          pieceSet: widget.pieceSet,
          flipped: widget.flipped,
          selected: widget.selected,
          legalTargets: widget.legalTargets,
          lastMove: widget.lastMove,
          checkSquare: widget.checkSquare,
          arrows: widget.arrows,
          premove: widget.premove,
          blindfold: widget.blindfold,
          showCoordinates: widget.showCoordinates,
          dragFrom: _dragFrom,
          dragPosition: _dragPosition,
        );
        final board = Semantics(
          label: widget.semanticLabel ?? 'Chess board',
          image: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: CustomPaint(
              size: Size.square(side),
              painter: BoardPainter(data),
            ),
          ),
        );
        if (!widget.interactive) return SizedBox.square(dimension: side, child: board);

        return SizedBox.square(
          dimension: side,
          child: LayoutBuilder(builder: (context, inner) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final square = BoardGeometry.squareAt(details.localPosition, side, flipped: widget.flipped);
                if (square != null) widget.onSquareTap?.call(square);
              },
              onPanStart: (details) {
                final square = BoardGeometry.squareAt(details.localPosition, side, flipped: widget.flipped);
                if (square == null) return;
                // Only start a drag when there is something to pick up.
                if (widget.position.board.pieceAt(square) == null) return;
                setState(() {
                  _dragFrom = square;
                  _dragPosition = details.localPosition;
                });
              },
              onPanUpdate: (details) {
                if (_dragFrom == null) return;
                setState(() => _dragPosition = details.localPosition);
              },
              onPanEnd: (details) {
                final from = _dragFrom;
                final pos = _dragPosition;
                setState(() {
                  _dragFrom = null;
                  _dragPosition = null;
                });
                if (from == null || pos == null) return;
                final target = BoardGeometry.squareAt(pos, side, flipped: widget.flipped);
                if (target != null && target != from) {
                  widget.onDrop?.call(from, target);
                } else if (target == from) {
                  widget.onSquareTap?.call(from);
                }
              },
              onPanCancel: () {
                setState(() {
                  _dragFrom = null;
                  _dragPosition = null;
                });
              },
              child: board,
            );
          }),
        );
      },
    );
  }

}
