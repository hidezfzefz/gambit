import 'package:dartchess/dartchess.dart';

import '../errors.dart';

/// Result of validating a FEN string.
///
/// A [FenCheck] is the only way Gambit obtains a [Position] from raw user or
/// file input. The engine layer calls [FenValidator.check] again immediately
/// before sending `position fen ...`, so an invalid position can never reach
/// Stockfish 19 (which aborts with a CRITICAL ERROR on bad FENs).
class FenCheck {
  const FenCheck._({
    required this.isValid,
    this.position,
    this.normalized,
    this.errorCode,
    this.errorMessage,
  });

  factory FenCheck.valid(Position position) => FenCheck._(
        isValid: true,
        position: position,
        normalized: position.fen,
      );

  factory FenCheck.invalid(String code, String message) => FenCheck._(
        isValid: false,
        errorCode: code,
        errorMessage: message,
      );

  final bool isValid;

  /// The parsed, fully validated position.
  final Position? position;

  /// Canonical 6-field FEN of [position]. This is what gets sent to the engine.
  final String? normalized;

  /// Stable machine-readable error code (see [FenValidator] error codes).
  final String? errorCode;

  /// Human-readable explanation.
  final String? errorMessage;

  /// Returns the validated position or throws [InvalidFenException].
  Position requirePosition(String rawFen) {
    final pos = position;
    if (!isValid || pos == null) {
      throw InvalidFenException(
        rawFen,
        errorCode ?? 'invalid',
        errorMessage ?? 'Invalid FEN',
      );
    }
    return pos;
  }

  @override
  String toString() => isValid ? 'FenCheck(valid: $normalized)' : 'FenCheck(invalid: $errorCode)';
}

/// Strict FEN validation on top of `dartchess`.
///
/// `dartchess` is deliberately relaxed when parsing FENs (it fills in missing
/// fields and accepts X-FEN castling notation). Stockfish is not relaxed, so
/// this validator adds the checks the engine needs to stay alive.
abstract final class FenValidator {
  static const int maxLength = 160;

  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _boardChars = RegExp(r'^[prnbqkPRNBQK1-8/]+$');
  static final RegExp _digits = RegExp(r'^\d+$');
  static final RegExp _castlingChars = RegExp(r'^[KQkqA-Ha-h-]+$');

  /// Validates [raw] and returns a canonical position.
  static FenCheck check(String raw) {
    if (raw.contains('\n') || raw.contains('\r') || raw.contains('\u0000')) {
      return FenCheck.invalid('format', 'A FEN must be a single line of text.');
    }
    final input = raw.trim();
    if (input.isEmpty) {
      return FenCheck.invalid('empty', 'Paste a FEN to load a position.');
    }
    if (input.length > maxLength) {
      return FenCheck.invalid('too_long', 'That FEN is far too long to be a chess position.');
    }

    final parts = input.split(_spaces);
    if (parts.length < 4 || parts.length > 6) {
      return FenCheck.invalid(
        'field_count',
        'A FEN needs 6 fields: pieces, side to move, castling, en passant, halfmove clock and fullmove number.',
      );
    }
    while (parts.length < 6) {
      // Missing halfmove/fullmove counters are safe to default, but they are
      // always normalised to six fields before the engine sees them.
      parts.add(parts.length == 4 ? '0' : '1');
    }

    final boardPart = parts[0];
    if (boardPart.contains('[') || boardPart.contains(']')) {
      return FenCheck.invalid('variant', 'Crazyhouse pockets are not supported; this is a standard chess app.');
    }
    if (!_boardChars.hasMatch(boardPart)) {
      return FenCheck.invalid('board_chars', 'The piece placement contains invalid characters.');
    }
    if (boardPart.split('/').length != 8) {
      return FenCheck.invalid('board_ranks', 'The piece placement must have exactly 8 ranks separated by "/".');
    }
    if (parts[1] != 'w' && parts[1] != 'b') {
      return FenCheck.invalid('turn', 'Side to move must be "w" or "b".');
    }
    if (!_castlingChars.hasMatch(parts[2])) {
      return FenCheck.invalid('castling', 'Castling rights may only contain K, Q, k, q or "-".');
    }
    if (!_digits.hasMatch(parts[4]) || !_digits.hasMatch(parts[5])) {
      return FenCheck.invalid('counters', 'Halfmove clock and fullmove number must be non-negative integers.');
    }
    final halfmoves = int.tryParse(parts[4]);
    final fullmoves = int.tryParse(parts[5]);
    if (halfmoves == null || halfmoves > 200) {
      return FenCheck.invalid('halfmove', 'Halfmove clock must be between 0 and 200.');
    }
    if (fullmoves == null || fullmoves < 1 || fullmoves > 100000) {
      return FenCheck.invalid('fullmove', 'Fullmove number must be 1 or greater.');
    }

    final Setup setup;
    try {
      setup = Setup.parseFen(parts.join(' '));
    } on FenException catch (e) {
      return FenCheck.invalid('fen_${e.cause.name}', _describeFenCause(e.cause));
    } catch (_) {
      return FenCheck.invalid('fen_format', 'The FEN could not be parsed.');
    }

    if (setup.pockets != null && setup.pockets!.size > 0) {
      return FenCheck.invalid('variant', 'Crazyhouse pockets are not supported; this is a standard chess app.');
    }

    final board = setup.board;

    // --- King / material sanity (matches Stockfish's own validation) --------
    for (final side in Side.values) {
      final kings = board.piecesOf(side, Role.king).size;
      if (kings != 1) {
        return FenCheck.invalid(
          'kings',
          'Each side must have exactly one king (${side.name} has $kings).',
        );
      }
    }
    if (board.occupied.size > 32) {
      return FenCheck.invalid('piece_count', 'A legal chess position has at most 32 pieces.');
    }
    for (final side in Side.values) {
      if (board.bySide(side).size > 16) {
        return FenCheck.invalid('piece_count', 'A side cannot have more than 16 pieces.');
      }
    }
    if (board.pawns.isIntersected(SquareSet.backranks)) {
      return FenCheck.invalid('pawn_backrank', 'Pawns cannot stand on the first or eighth rank.');
    }

    // --- Castling rights must agree with the actual king/rook placement ----
    final castlingError = _checkCastling(board, setup.castlingRights);
    if (castlingError != null) return FenCheck.invalid('castling_rights', castlingError);

    // --- En passant square must describe a real double pawn push ------------
    final epError = _checkEnPassant(board, setup.turn, setup.epSquare);
    if (epError != null) return FenCheck.invalid('en_passant', epError);

    // --- Full legality (checkers, impossible checks, side not to move) ------
    final Position position;
    try {
      position = Chess.fromSetup(setup);
    } on PositionSetupException catch (e) {
      return FenCheck.invalid('illegal_${e.cause.name}', _describeSetupCause(e.cause));
    } on FenException catch (e) {
      return FenCheck.invalid('fen_${e.cause.name}', _describeFenCause(e.cause));
    } catch (_) {
      return FenCheck.invalid('illegal', 'This is not a legal chess position.');
    }

    // The engine cannot be given a position where the side that is *not* to
    // move is in check; dartchess checks this in validate(), repeat it here
    // against the constructed position as a belt-and-braces guard.
    final waiting = position.turn.opposite;
    if (position.kingAttackers(position.board.kingOf(waiting)!, position.turn).isNotEmpty) {
      return FenCheck.invalid('opposite_check', 'The side that just moved is still in check.');
    }

    return FenCheck.valid(position);
  }

  /// Whether [raw] is a FEN that can be sent to Stockfish.
  static bool isValid(String raw) => check(raw).isValid;

  /// Validates and returns the canonical FEN, or throws [InvalidFenException].
  static String normalize(String raw) {
    final result = check(raw);
    return result.requirePosition(raw).fen;
  }

  static String? _checkCastling(Board board, SquareSet rights) {
    if (rights.isEmpty) return null;
    const allowed = {Square.a1, Square.h1, Square.a8, Square.h8};
    for (final sq in rights.squares) {
      if (!allowed.contains(sq)) {
        return 'Castling rights can only belong to the a1, h1, a8 and h8 corners.';
      }
    }
    final whiteKing = board.kingOf(Side.white);
    final blackKing = board.kingOf(Side.black);
    final whiteRights = rights.intersect(const SquareSet.fromRank(Rank.first));
    final blackRights = rights.intersect(const SquareSet.fromRank(Rank.eighth));
    if (whiteRights.isNotEmpty) {
      if (whiteKing != Square.e1) {
        return 'White has castling rights but the white king is not on e1.';
      }
      for (final sq in whiteRights.squares) {
        final piece = board.pieceAt(sq);
        if (piece == null || piece.color != Side.white || piece.role != Role.rook) {
          return 'White has castling rights on ${sq.name} but there is no white rook there.';
        }
      }
    }
    if (blackRights.isNotEmpty) {
      if (blackKing != Square.e8) {
        return 'Black has castling rights but the black king is not on e8.';
      }
      for (final sq in blackRights.squares) {
        final piece = board.pieceAt(sq);
        if (piece == null || piece.color != Side.black || piece.role != Role.rook) {
          return 'Black has castling rights on ${sq.name} but there is no black rook there.';
        }
      }
    }
    return null;
  }

  static String? _checkEnPassant(Board board, Side turn, Square? ep) {
    if (ep == null) return null;
    final epRank = ep >> 3;
    final expectedRank = turn == Side.white ? 5 : 2; // rank 6 when white is to move, rank 3 when black is
    if (epRank != expectedRank) {
      return turn == Side.white
          ? 'With White to move, an en passant square can only be on the 6th rank.'
          : 'With Black to move, an en passant square can only be on the 3rd rank.';
    }
    if (board.pieceAt(ep) != null) {
      return 'The en passant square ${ep.name} must be empty.';
    }
    // White to move: a black pawn just went from ep+8 (one rank above) to ep-8.
    // Black to move: a white pawn just went from ep-8 to ep+8.
    final pawnSquare = Square(turn == Side.white ? ep - 8 : ep + 8);
    final originSquare = Square(turn == Side.white ? ep + 8 : ep - 8);
    final pawn = board.pieceAt(pawnSquare);
    final expectedColor = turn.opposite;
    if (pawn == null || pawn.color != expectedColor || pawn.role != Role.pawn) {
      return 'No ${expectedColor.name} pawn stands on ${pawnSquare.name} to justify the en passant square.';
    }
    if (board.pieceAt(originSquare) != null) {
      return 'The square ${originSquare.name} must be empty for a double pawn push.';
    }
    return null;
  }

  static String _describeFenCause(IllegalFenCause cause) => switch (cause) {
        IllegalFenCause.format => 'The FEN is not in the correct format.',
        IllegalFenCause.board => 'The piece placement is malformed.',
        IllegalFenCause.turn => 'Side to move must be "w" or "b".',
        IllegalFenCause.castling => 'The castling field is invalid.',
        IllegalFenCause.enPassant => 'The en passant field is not a valid square.',
        IllegalFenCause.halfmoveClock => 'The halfmove clock is invalid.',
        IllegalFenCause.fullmoveNumber => 'The fullmove number is invalid.',
        IllegalFenCause.remainingChecks => 'Three-check counters are not valid standard chess.',
        IllegalFenCause.pockets => 'Crazyhouse pockets are not supported.',
      };

  static String _describeSetupCause(IllegalSetupCause cause) => switch (cause) {
        IllegalSetupCause.empty => 'The board is empty.',
        IllegalSetupCause.oppositeCheck => 'The side that just moved is still in check.',
        IllegalSetupCause.impossibleCheck => 'The side to move is in an impossible check (too many checkers or a discovered check that could not have happened).',
        IllegalSetupCause.pawnsOnBackrank => 'Pawns cannot stand on the first or eighth rank.',
        IllegalSetupCause.kings => 'Each side must have exactly one king.',
        IllegalSetupCause.variant => 'Unsupported chess variant.',
      };
}
