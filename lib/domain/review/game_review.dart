import 'package:dartchess/dartchess.dart';

import '../engine/evaluation.dart';
import '../engine/engine_types.dart';

/// The quality label assigned to a move by game review.
enum MoveLabel {
  brilliant,
  great,
  best,
  good,
  inaccuracy,
  mistake,
  blunder;

  String get title => switch (this) {
        MoveLabel.brilliant => 'Brilliant',
        MoveLabel.great => 'Great',
        MoveLabel.best => 'Best',
        MoveLabel.good => 'Good',
        MoveLabel.inaccuracy => 'Inaccuracy',
        MoveLabel.mistake => 'Mistake',
        MoveLabel.blunder => 'Blunder',
      };

  /// Short symbol used on compact move badges.
  String get glyph => switch (this) {
        MoveLabel.brilliant => '!!',
        MoveLabel.great => '!',
        MoveLabel.best => '★',
        MoveLabel.good => '✓',
        MoveLabel.inaccuracy => '?!',
        MoveLabel.mistake => '?',
        MoveLabel.blunder => '??',
      };

  String get explanation => switch (this) {
        MoveLabel.brilliant => 'A winning sacrifice that was also the engine\'s top choice.',
        MoveLabel.great => 'Nearly as good as the best move.',
        MoveLabel.best => 'The engine\'s top choice.',
        MoveLabel.good => 'A reasonable move that keeps the position.',
        MoveLabel.inaccuracy => 'Lets some of the advantage slip.',
        MoveLabel.mistake => 'A serious error that changes the evaluation.',
        MoveLabel.blunder => 'A decisive error.',
      };

  bool get isMistakeLike => this == MoveLabel.mistake || this == MoveLabel.blunder;
}

/// One move with its full review context.
class ReviewedMove {
  const ReviewedMove({
    required this.ply,
    required this.san,
    required this.uci,
    required this.fenBefore,
    required this.fenAfter,
    required this.side,
    required this.evalBefore,
    required this.evalAfter,
    required this.bestMoveUci,
    required this.bestLine,
    required this.linesBefore,
    required this.winBefore,
    required this.winAfter,
    required this.winLoss,
    required this.accuracy,
    required this.label,
    required this.isSacrifice,
    required this.isOnlyMove,
  });

  /// Zero-based index into the game's move list.
  final int ply;
  final String san;

  /// `dartchess` UCI (castling as king-onto-rook).
  final String uci;
  final String fenBefore;
  final String fenAfter;
  final Side side;

  /// White-POV evaluation of the best move available before this move.
  final Eval evalBefore;

  /// White-POV evaluation of the position after this move was played.
  final Eval evalAfter;

  /// Engine's best move in the position before this move, as `dartchess` UCI.
  final String bestMoveUci;

  /// Best line (engine UCI) from the position before this move.
  final List<String> bestLine;

  /// MultiPV lines in the position before this move.
  final List<PvLine> linesBefore;

  /// Mover's win percentage before (with best play) and after (as played).
  final double winBefore;
  final double winAfter;

  /// Percentage points of winning chances given away (never negative).
  final double winLoss;
  final double accuracy;
  final MoveLabel label;
  final bool isSacrifice;
  final bool isOnlyMove;

  /// True when the played move is the engine's first choice.
  bool get isEngineBest => uci == bestMoveUci;

  /// Eval after, from the mover's point of view.
  Eval get evalAfterMoverPov => side == Side.white ? evalAfter : evalAfter.negated;

  /// Eval before, from the mover's point of view.
  Eval get evalBeforeMoverPov => side == Side.white ? evalBefore : evalBefore.negated;

  String get moveNumberLabel => side == Side.white ? '${(ply ~/ 2) + 1}.' : '${(ply ~/ 2) + 1}...';

  Map<String, dynamic> toJson() => {
        'ply': ply,
        'san': san,
        'uci': uci,
        'side': side.name,
        'evalBefore': evalBefore.format(),
        'evalAfter': evalAfter.format(),
        'bestMoveUci': bestMoveUci,
        'bestLine': bestLine,
        'winBefore': winBefore,
        'winAfter': winAfter,
        'winLoss': winLoss,
        'accuracy': accuracy,
        'label': label.name,
        'isSacrifice': isSacrifice,
        'isOnlyMove': isOnlyMove,
      };
}

/// Complete review of one game.
class GameReview {
  const GameReview({
    required this.gameId,
    required this.moves,
    required this.whiteAccuracy,
    required this.blackAccuracy,
    required this.criticalPlies,
    required this.finalEval,
    required this.linesByPly,
    required this.engineDepth,
    required this.configLabel,
  });

  final String gameId;
  final List<ReviewedMove> moves;
  final double whiteAccuracy;
  final double blackAccuracy;

  /// Indexes into [moves] of the 3–5 turning points, in game order.
  final List<int> criticalPlies;
  final Eval finalEval;

  /// MultiPV snapshot for every position, including the final one
  /// (`linesByPly.length == moves.length + 1`).
  final List<List<PvLine>> linesByPly;
  final int engineDepth;
  final String configLabel;

  double accuracyFor(Side side) => side == Side.white ? whiteAccuracy : blackAccuracy;

  Iterable<ReviewedMove> movesBy(Side side) => moves.where((m) => m.side == side);

  List<ReviewedMove> get criticalMoments =>
      criticalPlies.map((i) => moves[i]).toList(growable: false);

  ReviewedMove? moveAt(int ply) => ply >= 0 && ply < moves.length ? moves[ply] : null;

  /// Counts of each label for [side].
  Map<MoveLabel, int> labelCounts(Side side) {
    final counts = {for (final l in MoveLabel.values) l: 0};
    for (final m in movesBy(side)) {
      counts[m.label] = (counts[m.label] ?? 0) + 1;
    }
    return counts;
  }

  /// Positions to show arrows on, for the best line in the position before
  /// move [ply]: list of (from, to, promotion) in `dartchess` squares.
  List<BoardArrow> bestLineArrows(int ply, {Position? position, int maxArrows = 3}) {
    final move = moveAt(ply);
    if (move == null) return const [];
    // Prefer the stored review PV; recompute legal moves if a position is given.
    final List<String> pv = move.linesBefore.isNotEmpty ? move.linesBefore.first.pv : move.bestLine;
    final arrows = <BoardArrow>[];
    if (position == null) {
      // Without a board we can still show the first arrow from UCI text, but
      // castling normalisation needs a position. The UI always passes one.
      return const [];
    }
    var pos = position;
    for (final text in pv) {
      if (arrows.length >= maxArrows) break;
      final parsed = _parseForArrow(pos, text);
      if (parsed == null) break;
      arrows.add(BoardArrow(from: parsed.from, to: parsed.to, promotion: parsed.promotion));
      pos = pos.play(parsed.move);
    }
    return arrows;
  }

  static _ArrowMove? _parseForArrow(Position position, String engineUci) {
    // Local conversion (kept here so the review model stays engine-agnostic).
    final raw = Move.parse(engineUci);
    if (raw is! NormalMove) return null;
    var m = raw;
    final piece = position.board.pieceAt(m.from);
    if (piece != null && piece.role == Role.king && (m.to - m.from).abs() == 2) {
      final side = m.to > m.from ? CastlingSide.king : CastlingSide.queen;
      final rook = position.castles.rookOf(position.turn, side);
      if (rook != null) m = NormalMove(from: m.from, to: rook);
    }
    if (!position.isLegal(m)) return null;
    return _ArrowMove(m);
  }
}

class _ArrowMove {
  _ArrowMove(this.move);
  final NormalMove move;
  Square get from => move.from;
  Square get to => move.to;
  Role? get promotion => move.promotion;
}

/// A single arrow to draw on the board. Squares are in board coordinates
/// (independent of orientation; the board widget flips them when needed).
class BoardArrow {
  const BoardArrow({required this.from, required this.to, this.promotion, this.colorIndex = 0});

  final Square from;
  final Square to;
  final Role? promotion;

  /// Lets the UI pick from a palette (0 = primary, 1 = secondary, ...).
  final int colorIndex;

  @override
  bool operator ==(Object other) =>
      other is BoardArrow && other.from == from && other.to == to && other.promotion == promotion;

  @override
  int get hashCode => Object.hash(from, to, promotion);
}

/// Builds the list of critical moments (3–5 turning points) from reviewed moves.
List<int> pickCriticalPlies(List<ReviewedMove> moves) {
  if (moves.isEmpty) return const [];
  final scored = <(int, double)>[];
  for (final m in moves) {
    // Ignore swings in positions that were already decided: coming back from
    // -9 to -7 is not a turning point.
    final competitiveBefore = m.winBefore > 4.0;
    final swing = m.winLoss;
    if (competitiveBefore && swing > 0) {
      scored.add((m.ply, swing));
    }
  }
  scored.sort((a, b) {
    final bySwing = b.$2.compareTo(a.$2);
    return bySwing != 0 ? bySwing : a.$1.compareTo(b.$1);
  });

  final selected = <int>[];
  // Strong turning points first: at least a 6-point win-probability swing.
  for (final (ply, swing) in scored) {
    if (selected.length >= 5) break;
    if (swing >= 6.0) selected.add(ply);
  }
  // Always give the carousel something useful: top 3 swings if the game was
  // quiet, and at least 3 whenever the game has 3 moves with any swing.
  final targetMin = moves.length >= 3 ? 3 : moves.length;
  for (final (ply, _) in scored) {
    if (selected.length >= targetMin) break;
    if (!selected.contains(ply)) selected.add(ply);
  }
  // If too few moves had a measurable swing, top up from the end of the game
  // so the carousel always has 3–5 entries (and still explains the result).
  for (var i = moves.length - 1; i >= 0 && selected.length < targetMin; i--) {
    final ply = moves[i].ply;
    if (!selected.contains(ply)) selected.add(ply);
  }
  // If literally every move had zero swing (e.g. a 1-move game), fall back to
  // the last move so the carousel still explains the result.
  if (selected.isEmpty) selected.add(moves.last.ply);
  selected.sort();
  return List.unmodifiable(selected);
}
