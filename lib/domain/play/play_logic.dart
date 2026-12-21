import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../chess/chess_game.dart';
import '../chess/position_utils.dart';

/// Pure, UI-independent game helpers: clock, premoves, result detection and
/// move construction. Keeping these here makes them straightforward to test.

/// A simple two-player chess clock with increment.
class GameClock {
  GameClock({
    required this.timeControl,
    this.activeSide,
    double? whiteSeconds,
    double? blackSeconds,
  })  : white = whiteSeconds ?? timeControl.initialSeconds.toDouble(),
        black = blackSeconds ?? timeControl.initialSeconds.toDouble();

  final TimeControl timeControl;

  /// Side whose clock is currently ticking; `null` when no clock is running.
  Side? activeSide;
  double white;
  double black;

  /// `true` once either side's clock reaches zero.
  bool flagged = false;

  bool get isEnabled => !timeControl.isUnlimited;

  double secondsFor(Side side) => side == Side.white ? white : black;

  void start(Side side) {
    if (isEnabled) activeSide = side;
  }

  void pause() => activeSide = null;

  void resume(Side side) {
    if (isEnabled && !flagged) activeSide = side;
  }

  /// Expires [elapsed] from the active side. Returns `true` if the flag fell.
  bool tick(Duration elapsed) {
    final side = activeSide;
    if (side == null || flagged || !isEnabled) return flagged;
    final seconds = elapsed.inMicroseconds / 1e6;
    if (side == Side.white) {
      white = math.max(0, white - seconds);
      if (white <= 0) flagged = true;
    } else {
      black = math.max(0, black - seconds);
      if (black <= 0) flagged = true;
    }
    return flagged;
  }

  /// Call after [mover] completes a move. Adds the increment (except when the
  /// game has already ended), then hands the clock to the opponent.
  void completeMove(Side mover, {bool gameOver = false}) {
    if (!isEnabled) return;
    if (mover == Side.white) {
      white += timeControl.incrementSeconds;
    } else {
      black += timeControl.incrementSeconds;
    }
    activeSide = gameOver ? null : mover.opposite;
  }

  /// Formats remaining time as `m:ss` or `m:ss.d` under 20 seconds.
  String format(Side side) {
    final seconds = math.max(0.0, secondsFor(side));
    final whole = seconds.floor();
    final minutes = whole ~/ 60;
    final secs = whole % 60;
    if (seconds < 20 && timeControl.incrementSeconds > 0) {
      final tenths = ((seconds - whole) * 10).floor();
      return '$minutes:${secs.toString().padLeft(2, '0')}.$tenths';
    }
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }
}

/// Static helpers for legal moves and move construction.
abstract final class PlayRules {
  static bool hasPieceOfTurn(Position position, Square square) {
    final piece = position.board.pieceAt(square);
    return piece != null && piece.color == position.turn;
  }

  /// Destination squares for a legal move from [from], or an empty set.
  static Set<Square> legalTargetsFrom(Position position, Square from) {
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != position.turn) return const {};
    final targets = position.legalMovesOf(from);
    return targets.squares.toSet();
  }

  /// Whether the move [from]→[to] would promote a pawn.
  static bool isPromotionMove(Position position, Square from, Square to) {
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.role != Role.pawn) return false;
    final promotionRank = piece.color == Side.white ? 7 : 0;
    return to.rank.value == promotionRank;
  }

  /// Builds a legal move for [from]→[to], choosing [promotion] for pawns
  /// reaching the last rank. Returns `null` when illegal.
  static Move? buildMove(
    Position position,
    Square from,
    Square to, {
    Role? promotion,
    bool autoQueen = true,
  }) {
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != position.turn) return null;
    final targets = position.legalMovesOf(from);
    if (!targets.has(to)) return null;
    Role? promo;
    if (piece.role == Role.pawn && isPromotionMove(position, from, to)) {
      promo = promotion ?? (autoQueen ? Role.queen : null);
      if (promo == null) return null;
    }
    final move = NormalMove(from: from, to: to, promotion: promo);
    return position.isLegal(move) ? move : null;
  }
}

/// Ensures castling input is fine via [PlayRules.buildMove]; dartchess accepts
/// both king-destination and king-onto-rook castling moves in `isLegal`.

/// A single pending premove.
class Premove {
  const Premove({required this.from, required this.to, this.promotion});

  final Square from;
  final Square to;
  final Role? promotion;

  ({Square from, Square to}) get squares => (from: from, to: to);

  Map<String, dynamic> toJson() => {
        'from': from.value,
        'to': to.value,
        if (promotion != null) 'promotion': promotion!.name,
      };

  factory Premove.fromJson(Map<String, dynamic> json) => Premove(
        from: Square((json['from'] as num).toInt()),
        to: Square((json['to'] as num).toInt()),
        promotion: json['promotion'] == null
            ? null
            : Role.values.firstWhere((r) => r.name == json['promotion'], orElse: () => Role.queen),
      );
}

/// Premove logic for the human player.
abstract final class PremoveRules {
  /// Whether [from]→[to] is plausible as a premove: a piece belonging to
  /// [humanSide] is on [from], the destination is not occupied by a friendly
  /// piece, and the move is not a null move. Full legality is checked once the
  /// opponent has actually moved.
  static bool looksLikePremove(Position position, Side humanSide, Square from, Square to, {bool autoQueen = true}) {
    if (from == to) return false;
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != humanSide) return false;
    final target = position.board.pieceAt(to);
    // Castling is entered by moving the king onto its own rook.
    if (piece.role == Role.king &&
        target != null &&
        target.color == humanSide &&
        target.role == Role.rook &&
        to.rank == from.rank) {
      return true;
    }
    if (target != null && target.color == humanSide) return false;
    if (piece.role == Role.pawn) {
      final dir = humanSide == Side.white ? 1 : -1;
      final df = to.file.value - from.file.value;
      final dr = to.rank.value - from.rank.value;
      final doubleStep = (humanSide == Side.white && from.rank.value == 1 && dr == 2) ||
          (humanSide == Side.black && from.rank.value == 6 && dr == -2);
      if (df == 0 && (dr == dir || doubleStep)) {
        // Straight pushes may not capture.
        return target == null;
      }
      if (df.abs() == 1 && dr == dir) return true;
      return false;
    }
    // Light geometric sanity check for pieces: a friendly piece is never a
    // target, and impossible "teleports" for king/knight are rejected.
    switch (piece.role) {
      case Role.king:
        return (to.file.value - from.file.value).abs() <= 2 && (to.rank.value - from.rank.value).abs() <= 1;
      case Role.knight:
        final df = (to.file.value - from.file.value).abs();
        final dr = (to.rank.value - from.rank.value).abs();
        return (df == 1 && dr == 2) || (df == 2 && dr == 1);
      case Role.pawn:
        return false;
      default:
        return true;
    }
  }

  /// Tries to realise [premove] in the new [position] for [humanSide].
  /// Returns the legal move, or `null` if the premove is no longer possible.
  static Move? realise(Premove premove, Position position, Side humanSide, {bool autoQueen = true}) {
    if (position.turn != humanSide) return null;
    final piece = position.board.pieceAt(premove.from);
    if (piece == null || piece.color != humanSide) return null;
    return PlayRules.buildMove(
      position,
      premove.from,
      premove.to,
      promotion: premove.promotion ?? (autoQueen ? Role.queen : null),
      autoQueen: autoQueen,
    );
  }
}

/// How a game ended.
enum EndReason {
  checkmate,
  stalemate,
  insufficientMaterial,
  fiftyMove,
  threefold,
  timeout,
  resignation,
  drawAgreed,
  engineFailure,
  aborted;

  String get label => switch (this) {
        EndReason.checkmate => 'Checkmate',
        EndReason.stalemate => 'Stalemate',
        EndReason.insufficientMaterial => 'Insufficient material',
        EndReason.fiftyMove => 'Fifty-move rule',
        EndReason.threefold => 'Threefold repetition',
        EndReason.timeout => 'Time forfeit',
        EndReason.resignation => 'Resignation',
        EndReason.drawAgreed => 'Draw agreed',
        EndReason.engineFailure => 'Engine failure',
        EndReason.aborted => 'Game aborted',
      };

  String get pgnTermination => switch (this) {
        EndReason.timeout => 'time forfeit',
        EndReason.aborted => 'abandoned',
        EndReason.engineFailure => 'abandoned',
        _ => 'normal',
      };
}

/// The detected end of a game.
class EndState {
  const EndState({required this.result, required this.reason, this.winner});

  final GameResult result;
  final EndReason reason;
  final Side? winner;
}

/// Detects rule-based game endings from the position alone.
abstract final class EndgameDetector {
  static EndState? detect(Position position, {List<Position>? history}) {
    if (position.isCheckmate) {
      final winner = position.turn.opposite;
      return EndState(
        result: winner == Side.white ? GameResult.whiteWins : GameResult.blackWins,
        reason: EndReason.checkmate,
        winner: winner,
      );
    }
    if (position.isStalemate) {
      return const EndState(result: GameResult.draw, reason: EndReason.stalemate);
    }
    if (position.isInsufficientMaterial) {
      return const EndState(result: GameResult.draw, reason: EndReason.insufficientMaterial);
    }
    if (position.halfmoves >= 100) {
      return const EndState(result: GameResult.draw, reason: EndReason.fiftyMove);
    }
    if (history != null && isThreefold(history)) {
      return const EndState(result: GameResult.draw, reason: EndReason.threefold);
    }
    return null;
  }

  /// Repetition key: piece placement, side to move, castling rights, possible
  /// en-passant square.
  static String repetitionKey(Position position) {
    final parts = position.fen.split(' ');
    return parts.take(4).join(' ');
  }

  /// True when the final position in [history] has appeared at least three
  /// times.
  static bool isThreefold(List<Position> history) {
    if (history.length < 5) return false;
    final key = repetitionKey(history.last);
    var count = 0;
    for (final p in history) {
      if (repetitionKey(p) == key) {
        count++;
        if (count >= 3) return true;
      }
    }
    return false;
  }
}

/// Tracks the three hints available per game.
class HintBudget {
  HintBudget({this.maxHints = 3}) : remaining = maxHints;

  final int maxHints;
  int remaining;

  bool get hasHint => remaining > 0;

  bool consume() {
    if (remaining <= 0) return false;
    remaining--;
    return true;
  }

  void reset() => remaining = maxHints;
}

/// Result of trying to play a human move, used by the play screen.
enum HumanMoveKind { played, needsPromotion, needsConfirmation, illegal, notTurn }

/// Helper to determine the sound for a move in a position.
bool moveIsCastle(Position before, Move move) => isCastling(before, move);

bool moveIsEnPassant(Position before, Move move) => isEnPassant(before, move);
