import 'package:dartchess/dartchess.dart';

/// Standard piece values in centipawns used for material and sacrifice logic.
int pieceValue(Role role) => switch (role) {
      Role.pawn => 100,
      Role.knight => 320,
      Role.bishop => 330,
      Role.rook => 500,
      Role.queen => 900,
      Role.king => 0,
    };

/// Total material value of [side]'s pieces currently on the board.
int materialFor(Position position, Side side) {
  var total = 0;
  for (final role in Role.values) {
    final count = position.board.piecesOf(side, role).size;
    total += count * pieceValue(role);
  }
  return total;
}

/// Material balance from [side]'s point of view (positive = ahead).
int materialBalance(Position position, Side side) =>
    materialFor(position, side) - materialFor(position, side.opposite);

/// Whether [move] is a capture in [position] (including en passant).
bool isCapture(Position position, Move move) {
  if (move is! NormalMove) return false;
  if (position.board.occupied.has(move.to)) return true;
  final piece = position.board.pieceAt(move.from);
  return piece != null &&
      piece.role == Role.pawn &&
      move.from.file != move.to.file &&
      move.to == position.epSquare;
}

/// All legal moves in [position].
List<Move> legalMoves(Position position) {
  final moves = <Move>[];
  final side = position.turn;
  for (final from in position.board.bySide(side).squares) {
    final targets = position.legalMovesOf(from);
    final piece = position.board.pieceAt(from);
    for (final to in targets.squares) {
      Role? promotion;
      if (piece != null && piece.role == Role.pawn && (to >> 3 == 0 || to >> 3 == 7)) {
        promotion = Role.queen;
      }
      final move = NormalMove(from: from, to: to, promotion: promotion);
      if (position.isLegal(move)) moves.add(move);
    }
  }
  return moves;
}

/// True when [move] gives check.
bool givesCheck(Position position, Move move) {
  try {
    return position.play(move).isCheck;
  } catch (_) {
    return false;
  }
}

/// True when [move] castles.
bool isCastling(Position position, Move move) {
  if (move is! NormalMove) return false;
  final piece = position.board.pieceAt(move.from);
  if (piece == null || piece.role != Role.king) return false;
  if ((move.to - move.from).abs() == 2) return true;
  final target = position.board.pieceAt(move.to);
  return target != null && target.role == Role.rook && target.color == position.turn;
}

/// True when [move] is an en passant capture.
bool isEnPassant(Position position, Move move) {
  if (move is! NormalMove) return false;
  final piece = position.board.pieceAt(move.from);
  return piece != null &&
      piece.role == Role.pawn &&
      move.to == position.epSquare &&
      !position.board.occupied.has(move.to) &&
      move.from.file != move.to.file;
}
