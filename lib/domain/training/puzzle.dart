import 'dart:convert';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../chess/chess_game.dart';
import '../chess/position_utils.dart';
import '../engine/uci_protocol.dart';
import '../review/game_review.dart';

/// Where a puzzle came from.
enum PuzzleKind {
  blunder,
  tactic,
  opening,
  endgame;

  String get label => switch (this) {
        PuzzleKind.blunder => 'From your game',
        PuzzleKind.tactic => 'Tactic',
        PuzzleKind.opening => 'Opening',
        PuzzleKind.endgame => 'Endgame',
      };
}

/// A single training puzzle: a position, the move to find, and provenance.
class Puzzle {
  const Puzzle({
    required this.id,
    required this.kind,
    required this.fen,
    required this.solutionUci,
    required this.solutionSan,
    required this.side,
    required this.explanation,
    required this.createdAt,
    this.sourceGameId,
    this.sourceGameName,
    this.sourcePly,
    this.rating = 1500,
    this.replyUci,
  });

  final String id;
  final PuzzleKind kind;
  final String fen;

  /// Correct first move in `dartchess` UCI (castling encoded as king-onto-rook).
  final String solutionUci;
  final String solutionSan;

  /// Side the solver plays.
  final Side side;
  final String explanation;
  final DateTime createdAt;
  final String? sourceGameId;
  final String? sourceGameName;

  /// 0-based ply in the source game where this position occurred.
  final int? sourcePly;

  /// Difficulty estimate used to seed spaced repetition.
  final int rating;

  /// Engine-format UCI (`e1g1`) of the opponent's expected reply, if known.
  final String? replyUci;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'fen': fen,
        'solutionUci': solutionUci,
        'solutionSan': solutionSan,
        'side': side.name,
        'explanation': explanation,
        'createdAt': createdAt.toUtc().toIso8601String(),
        if (sourceGameId != null) 'sourceGameId': sourceGameId,
        if (sourceGameName != null) 'sourceGameName': sourceGameName,
        if (sourcePly != null) 'sourcePly': sourcePly,
        'rating': rating,
        if (replyUci != null) 'replyUci': replyUci,
      };

  factory Puzzle.fromJson(Map<String, dynamic> json) => Puzzle(
        id: json['id'] as String,
        kind: PuzzleKind.values.firstWhere(
          (k) => k.name == json['kind'],
          orElse: () => PuzzleKind.blunder,
        ),
        fen: json['fen'] as String,
        solutionUci: json['solutionUci'] as String,
        solutionSan: json['solutionSan'] as String? ?? '',
        side: json['side'] == 'black' ? Side.black : Side.white,
        explanation: json['explanation'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        sourceGameId: json['sourceGameId'] as String?,
        sourceGameName: json['sourceGameName'] as String?,
        sourcePly: (json['sourcePly'] as num?)?.toInt(),
        rating: (json['rating'] as num?)?.toInt() ?? 1500,
        replyUci: json['replyUci'] as String?,
      );
}

/// Generates puzzles from reviewed games.
abstract final class PuzzleGenerator {
  /// Builds puzzles from the player's mistakes and blunders in [review].
  ///
  /// [playerSide] is the side whose moves become puzzles; when omitted, both
  /// sides are used (useful for imported games and testing). Only positions
  /// with a clear best move and a meaningful win-probability loss qualify.
  static List<Puzzle> fromReview({
    required ChessGame game,
    required GameReview review,
    Side? playerSide,
    int maxPuzzles = 6,
    DateTime? now,
  }) {
    final created = now ?? DateTime.now();
    final positions = game.positions();
    final out = <Puzzle>[];
    final seen = <String>{};

    final candidates = review.moves
        .where((m) =>
            (m.label == MoveLabel.blunder || m.label == MoveLabel.mistake) &&
            (playerSide == null || m.side == playerSide) &&
            m.winLoss >= 8.0)
        .toList()
      ..sort((a, b) => b.winLoss.compareTo(a.winLoss));

    for (final m in candidates) {
      if (out.length >= maxPuzzles) break;
      if (m.bestMoveUci.isEmpty) continue;
      final pos = positions[m.ply];
      final best = Move.parse(m.bestMoveUci);
      if (best == null || !pos.isLegal(best)) continue;
      final fen = pos.fen;
      final id = puzzleId(fen, m.bestMoveUci);
      if (!seen.add(id)) continue;
      final (_, san) = pos.makeSan(best);
      final after = pos.play(best);
      // Opponent's expected reply in the line after the solution, if any.
      String? replyEngineUci;
      if (m.bestLine.length > 1) replyEngineUci = m.bestLine[1];
      final explanation =
          'You played ${m.san}, but ${m.side == Side.white ? 'White' : 'Black'} had a much stronger move.';
      out.add(Puzzle(
        id: id,
        kind: PuzzleKind.blunder,
        fen: fen,
        solutionUci: m.bestMoveUci,
        solutionSan: san,
        side: pos.turn,
        explanation: explanation,
        createdAt: created,
        sourceGameId: game.id,
        sourceGameName: '${game.white} vs ${game.black}',
        sourcePly: m.ply,
        rating: (1400 + m.winLoss * 25).round().clamp(1000, 2400),
        replyUci: replyEngineUci,
      ));
      // Keep `after` referenced for clarity in debugging.
      assert(after.fullmoves >= pos.fullmoves);
    }
    return out;
  }

  /// Stable puzzle ID from FEN and solution (FNV-1a 64-bit-ish).
  static String puzzleId(String fen, String solutionUci) {
    const offset = 0xcbf29ce484222325;
    const prime = 0x100000001b3;
    var hash = offset;
    for (final unit in utf8.encode('$fen|$solutionUci')) {
      hash ^= unit;
      hash = (hash * prime) & 0x7fffffffffffffff;
    }
    return 'pz_${hash.toRadixString(16)}';
  }
}

/// Spaced-repetition state for one puzzle (SM-2 family).
class SrsCard {
  const SrsCard({
    required this.puzzleId,
    this.ease = 2.5,
    this.intervalDays = 0,
    this.repetitions = 0,
    this.lapses = 0,
    this.dueAt,
    this.lastReviewedAt,
    this.lastQuality = 0,
  });

  final String puzzleId;

  /// Ease factor, clamped 1.3–2.8.
  final double ease;

  /// Current interval in days (0 for a new/lapsed card).
  final int intervalDays;
  final int repetitions;

  /// Times the card was failed after having been learned.
  final int lapses;
  final DateTime? dueAt;
  final DateTime? lastReviewedAt;

  /// Last review quality, 0–5.
  final int lastQuality;

  bool get isNew => lastReviewedAt == null;

  bool isDue(DateTime now) {
    if (dueAt == null) return true;
    return !dueAt!.isAfter(now);
  }

  Map<String, dynamic> toJson() => {
        'puzzleId': puzzleId,
        'ease': ease,
        'intervalDays': intervalDays,
        'repetitions': repetitions,
        'lapses': lapses,
        if (dueAt != null) 'dueAt': dueAt!.toUtc().toIso8601String(),
        if (lastReviewedAt != null) 'lastReviewedAt': lastReviewedAt!.toUtc().toIso8601String(),
        'lastQuality': lastQuality,
      };

  factory SrsCard.fromJson(Map<String, dynamic> json) => SrsCard(
        puzzleId: json['puzzleId'] as String,
        ease: (json['ease'] as num?)?.toDouble() ?? 2.5,
        intervalDays: (json['intervalDays'] as num?)?.toInt() ?? 0,
        repetitions: (json['repetitions'] as num?)?.toInt() ?? 0,
        lapses: (json['lapses'] as num?)?.toInt() ?? 0,
        dueAt: DateTime.tryParse(json['dueAt'] as String? ?? '')?.toLocal(),
        lastReviewedAt: DateTime.tryParse(json['lastReviewedAt'] as String? ?? '')?.toLocal(),
        lastQuality: (json['lastQuality'] as num?)?.toInt() ?? 0,
      );
}

/// SM-2 scheduler with a few pragmatic adjustments for short daily sessions.
abstract final class SrsScheduler {
  static const double minEase = 1.3;
  static const double maxEase = 2.8;

  /// Applies a review outcome and returns the next card state.
  ///
  /// [quality] follows SM-2: 0–2 = failed, 3 = correct with difficulty,
  /// 4 = correct, 5 = easy. [correct] is a convenience overload that maps a
  /// clean solve to quality 4 and a miss to quality 1.
  static SrsCard review(
    SrsCard card, {
    required DateTime now,
    int? quality,
    bool? correct,
    double? elapsedSeconds,
  }) {
    final q = quality ?? (correct == true ? 4 : 1);
    final clampedQ = q.clamp(0, 5);

    if (clampedQ < 3) {
      // Failed: relearn tomorrow. Keep a little ease so a single slip doesn't
      // destroy a well-known card, and count a lapse only after it was learned.
      final newEase = (card.ease - 0.2).clamp(minEase, maxEase);
      return SrsCard(
        puzzleId: card.puzzleId,
        ease: newEase,
        intervalDays: 1,
        repetitions: 0,
        lapses: card.repetitions > 0 || card.intervalDays > 0 ? card.lapses + 1 : card.lapses,
        dueAt: now.add(const Duration(days: 1)),
        lastReviewedAt: now,
        lastQuality: clampedQ,
      );
    }

    // Accuracy bonus for quick, confident solutions.
    var easeDelta = 0.0;
    if (clampedQ == 5) easeDelta = 0.12;
    if (clampedQ == 4) easeDelta = 0.0;
    if (clampedQ == 3) easeDelta = -0.14;
    if (elapsedSeconds != null && elapsedSeconds <= 10 && clampedQ >= 4) easeDelta += 0.04;
    final newEase = (card.ease + easeDelta).clamp(minEase, maxEase);

    final reps = card.repetitions + 1;
    final int interval;
    if (reps == 1) {
      interval = 1;
    } else if (reps == 2) {
      interval = clampedQ == 5 ? 4 : 3;
    } else {
      final factor = clampedQ == 3 ? 1.2 : newEase;
      interval = math.max(card.intervalDays + 1, (card.intervalDays * factor).round());
    }
    final capped = interval.clamp(1, 180);
    return SrsCard(
      puzzleId: card.puzzleId,
      ease: newEase,
      intervalDays: capped,
      repetitions: reps,
      lapses: card.lapses,
      dueAt: now.add(Duration(days: capped)),
      lastReviewedAt: now,
      lastQuality: clampedQ,
    );
  }

  /// How many cards are due at [now].
  static int dueCount(Iterable<SrsCard> cards, DateTime now) => cards.where((c) => c.isDue(now)).length;
}

/// Result of submitting an answer to a puzzle, used by both UI and tests.
class PuzzleAnswer {
  const PuzzleAnswer({
    required this.correct,
    required this.expectedSan,
    this.message,
  });

  final bool correct;
  final String expectedSan;
  final String? message;
}

/// Validates a user's move against a puzzle.
PuzzleAnswer checkPuzzleMove({
  required Puzzle puzzle,
  required Position position,
  required Move move,
}) {
  final expected = puzzleSolutionMove(puzzle, position) ?? Move.parse(puzzle.solutionUci);
  final correct = expected != null && move.uci == expected.uci;
  if (correct) {
    return PuzzleAnswer(correct: true, expectedSan: puzzle.solutionSan, message: 'Correct! ${puzzle.solutionSan} is the move.');
  }
  // Give a directional hint: was the right piece moved?
  String? hint;
  if (expected is NormalMove && move is NormalMove) {
    if (expected.from != move.from) {
      final piece = position.board.pieceAt(expected.from);
      final name = piece == null ? 'piece' : piece.role.name;
      hint = 'Hint: look at a different $name.';
    } else if (isCapture(position, expected)) {
      hint = 'Hint: the key move is a capture.';
    } else if (givesCheck(position, expected)) {
      hint = 'Hint: the key move gives check.';
    } else {
      hint = 'Hint: try a different destination for that piece.';
    }
  }
  return PuzzleAnswer(correct: false, expectedSan: puzzle.solutionSan, message: hint);
}

/// Convenience for UI: converts the stored solution to a legal move in
/// [position], accepting both UCI dialects.
Move? puzzleSolutionMove(Puzzle puzzle, Position position) {
  // `EngineMoves.fromEngine` accepts both UCI dialects and normalises
  // castling to dartchess king-onto-rook form, matching moves produced by
  // the board UI.
  final normalised = EngineMoves.fromEngine(position, puzzle.solutionUci);
  if (normalised != null) return normalised;
  final direct = Move.parse(puzzle.solutionUci);
  if (direct != null && position.isLegal(direct)) return direct;
  return null;
}
