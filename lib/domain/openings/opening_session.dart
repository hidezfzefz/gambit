import 'package:dartchess/dartchess.dart';

import '../openings/eco_book.dart';

/// Progress state of an opening drill.
enum OpeningDrillStatus {
  /// The line is complete and the user played every move correctly.
  completed,

  /// The user still has to play the next move of the line.
  userTurn,

  /// The trainer has to play the book reply before the user moves again.
  opponentTurn,

  /// The user deviated from the line; the trainer flagged it.
  offBook,
}

/// Feedback returned after a user attempt.
class OpeningFeedback {
  const OpeningFeedback({
    required this.correct,
    required this.playedSan,
    required this.expectedSan,
    required this.status,
    this.message,
  });

  final bool correct;
  final String playedSan;
  final String expectedSan;
  final OpeningDrillStatus status;
  final String? message;
}

/// A pure, testable opening-line drill.
///
/// The user replays one side of an [EcoLine]. Book replies for the opponent
/// are played automatically. Any deviation is flagged as out of book and the
/// line is offered again from the previous position.
class OpeningSession {
  OpeningSession({
    required this.line,
    required this.userSide,
  }) {
    _position = Chess.initial;
    // If the user trains Black, White's first book move is played for them.
    if (userSide == Side.black) {
      _autoPlayOpponent();
    }
  }

  final EcoLine line;
  final Side userSide;

  late Position _position;
  int _nextPly = 0;
  final List<String> _playedSan = [];
  OpeningDrillStatus _status = OpeningDrillStatus.userTurn;
  bool _dirty = false;

  Position get position => _position;

  /// SAN of moves played so far in the drill (including auto replies).
  List<String> get playedSan => List.unmodifiable(_playedSan);

  /// 0-based index of the next book ply.
  int get nextPly => _nextPly;

  OpeningDrillStatus get status => _status;

  bool get isComplete => _status == OpeningDrillStatus.completed;

  int get totalPlies => line.moves.length;

  /// Number of user moves in the line.
  int get totalUserMoves =>
      line.moves.length ~/ 2 + ((line.moves.length.isOdd && userSide == Side.white) ? 1 : 0);

  /// How many user moves have been answered correctly.
  int get solvedUserMoves {
    var count = 0;
    for (var i = 0; i < _nextPly && i < line.moves.length; i++) {
      final mover = i.isEven ? Side.white : Side.black;
      if (mover == userSide) count++;
    }
    return count;
  }

  /// The SAN the user is expected to play now, or `null` when it is not the
  /// user's turn or the line is done.
  String? get expectedSan {
    if (_status != OpeningDrillStatus.userTurn) return null;
    if (_nextPly >= line.moves.length) return null;
    return EcoBook.normalizeSan(line.moves[_nextPly]);
  }

  /// True when the current drill position is still following the book line.
  bool get inBook => EcoBook.isInBook(_playedSan);

  /// User attempts [san]. On a wrong answer the drill stays on the same move
  /// (status becomes [OpeningDrillStatus.offBook]) and can be retried.
  OpeningFeedback playUserSan(String san) {
    if (_status == OpeningDrillStatus.completed) {
      return OpeningFeedback(
        correct: false,
        playedSan: san,
        expectedSan: '',
        status: _status,
        message: 'Line complete. Start another line to keep training.',
      );
    }
    if (_status == OpeningDrillStatus.opponentTurn) {
      _autoPlayOpponent();
      if (_status == OpeningDrillStatus.completed) {
        return OpeningFeedback(
          correct: false,
          playedSan: san,
          expectedSan: '',
          status: _status,
          message: 'Line complete.',
        );
      }
    }
    final expected = EcoBook.normalizeSan(line.moves[_nextPly]);
    final attempt = EcoBook.normalizeSan(san);
    final parsed = _position.parseSan(san.trim());
    if (attempt != expected || parsed == null || !_position.isLegal(parsed)) {
      _status = OpeningDrillStatus.offBook;
      _dirty = true;
      // Still expose expectedSan through the feedback so the UI can show it.
      return OpeningFeedback(
        correct: false,
        playedSan: san,
        expectedSan: expected,
        status: _status,
        message: parsed == null
            ? '$san is not legal here. The book move is $expected.'
            : '$san is out of book. The line continues with $expected.',
      );
    }

    // Correct: apply it.
    _position = _position.play(parsed);
    _playedSan.add(expected);
    _nextPly++;
    _status = OpeningDrillStatus.userTurn;
    _dirty = false;

    if (_nextPly >= line.moves.length) {
      _status = OpeningDrillStatus.completed;
      return OpeningFeedback(
        correct: true,
        playedSan: expected,
        expectedSan: expected,
        status: _status,
        message: 'Line complete — ${line.code} ${line.name}.',
      );
    }
    _autoPlayOpponent();
    final nextExpected = _status == OpeningDrillStatus.userTurn ? expectedSan : null;
    return OpeningFeedback(
      correct: true,
      playedSan: expected,
      expectedSan: nextExpected ?? '',
      status: _status,
      message: 'Correct.',
    );
  }

  /// Retries after an out-of-book attempt: the position was not changed, so we
  /// simply return to the user's turn.
  void retry() {
    if (_status == OpeningDrillStatus.offBook) {
      _status = OpeningDrillStatus.userTurn;
      _dirty = false;
    }
  }

  /// Plays any opponent book replies until it is the user's turn or the line
  /// is finished.
  void _autoPlayOpponent() {
    while (_nextPly < line.moves.length) {
      final mover = _nextPly.isEven ? Side.white : Side.black;
      if (mover == userSide) {
        _status = OpeningDrillStatus.userTurn;
        return;
      }
      final san = EcoBook.normalizeSan(line.moves[_nextPly]);
      final move = _position.parseSan(san);
      if (move == null || !_position.isLegal(move)) {
        // Should be impossible for a validated line; fail safe as completed.
        _nextPly = line.moves.length;
        _status = OpeningDrillStatus.completed;
        return;
      }
      _position = _position.play(move);
      _playedSan.add(san);
      _nextPly++;
      _dirty = true;
    }
    _status = OpeningDrillStatus.completed;
  }

  /// Whether the session was advanced by an opponent move since the last call.
  bool takeDirty() {
    final value = _dirty;
    _dirty = false;
    return value;
  }
}
