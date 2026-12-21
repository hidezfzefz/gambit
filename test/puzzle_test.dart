import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/core/utils/fen_validator.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/chess/position_utils.dart';
import 'package:gambit/domain/engine/engine_types.dart';
import 'package:gambit/domain/review/game_review.dart';
import 'package:gambit/domain/review/game_reviewer.dart';
import 'package:gambit/domain/training/endgame_drills.dart';
import 'package:gambit/domain/training/puzzle.dart';

SearchRequest reqFor(String fen) => SearchRequest(
      fen: fen,
      limits: const SearchLimits.movetime(20),
      multiPv: 3,
    );

SearchResult res({
  required String fen,
  int cp = 0,
  int? mate,
  String? best,
  List<String>? pv,
}) =>
    SearchResult(
      request: reqFor(fen),
      lines: [
        PvLine(
          multipv: 1,
          depth: 12,
          cp: mate == null ? cp : null,
          mate: mate,
          pv: pv ?? [?best],
        ),
      ],
      bestMoveUci: best,
      complete: true,
      depth: 12,
    );

ChessGame buildTestGame(
  List<String> sans, {
  String? startFen,
  GameResult result = GameResult.whiteWins,
  String id = 'puzzle-game',
  Side? playerColor,
}) {
  final builder = GameBuilder(startFen: startFen);
  for (final san in sans) {
    expect(builder.playSan(san), isNotNull, reason: 'illegal SAN $san');
  }
  return ChessGame.fromBuilder(
    id: id,
    builder: builder,
    headers: const {'White': 'Alice', 'Black': 'Bob'},
    result: result,
    createdAt: DateTime.utc(2026, 2, 3, 4, 5, 6),
    playerColor: playerColor,
  );
}

/// Game where White blunders Ra2 (best was Ra3) on move 1.
({ChessGame game, GameReview review}) blunderGame() {
  final game = buildTestGame(
    ['Ra2', 'Kh7'],
    startFen: '7k/8/8/8/8/8/8/R3K3 w - - 0 1',
    result: GameResult.blackWins,
    playerColor: Side.white,
  );
  final positions = game.positions();
  final results = [
    res(fen: positions[0].fen, cp: 0, best: 'a1a3', pv: ['a1a3', 'h8g8']),
    // Black to move after Ra2; +300 for Black => -300 White POV (blunder).
    res(fen: positions[1].fen, cp: 300, best: 'h8g8', pv: ['h8g8']),
    // White to move after Kh7; Black's move was fine.
    res(fen: positions[2].fen, cp: -300, best: 'a2a3', pv: ['a2a3']),
  ];
  final review = GameReviewer.buildReview(game: game, positionResults: results);
  return (game: game, review: review);
}

void main() {
  group('PuzzleGenerator', () {
    test('creates a puzzle from a reviewed blunder with full provenance', () {
      final f = blunderGame();
      final review = f.review;
      final blunder = review.moves.first;
      expect(blunder.label, MoveLabel.blunder);
      expect(blunder.winLoss, greaterThanOrEqualTo(8));

      final now = DateTime.utc(2026, 4, 5, 6, 7, 8);
      final puzzles = PuzzleGenerator.fromReview(
        game: f.game,
        review: review,
        playerSide: Side.white,
        maxPuzzles: 6,
        now: now,
      );
      expect(puzzles, hasLength(1));
      final p = puzzles.single;
      expect(p.id, PuzzleGenerator.puzzleId(p.fen, 'a1a3'));
      expect(p.id, startsWith('pz_'));
      expect(p.kind, PuzzleKind.blunder);
      expect(p.fen, f.game.positions().first.fen);
      expect(p.solutionUci, 'a1a3');
      expect(p.solutionSan, 'Ra3');
      expect(p.side, Side.white);
      expect(p.explanation, contains('Ra2'));
      expect(p.sourceGameId, 'puzzle-game');
      expect(p.sourceGameName, 'Alice vs Bob');
      expect(p.sourcePly, 0);
      expect(p.rating, (1400 + blunder.winLoss * 25).round().clamp(1000, 2400));
      expect(p.replyUci, 'h8g8');
      expect(p.createdAt, now);

      // The stored solution is legal in the puzzle's position.
      final pos = f.game.positions().first;
      final solutionMove = puzzleSolutionMove(p, pos)!;
      expect(solutionMove.uci, 'a1a3');
      expect(pos.isLegal(solutionMove), isTrue);
      expect(pos.makeSan(solutionMove).$2, 'Ra3');
    });

    test('filters by player side and maxPuzzles', () {
      final f = blunderGame();
      expect(
        PuzzleGenerator.fromReview(
          game: f.game,
          review: f.review,
          playerSide: Side.black,
        ),
        isEmpty,
      );
      expect(
        PuzzleGenerator.fromReview(
          game: f.game,
          review: f.review,
          playerSide: Side.white,
          maxPuzzles: 0,
        ),
        isEmpty,
      );
      final both = PuzzleGenerator.fromReview(
        game: f.game,
        review: f.review,
        maxPuzzles: 1,
      );
      expect(both, hasLength(1));
    });

    test('ignores good moves and small losses below the threshold', () {
      final game = buildTestGame(
        ['Ra2', 'Kh7'],
        startFen: '7k/8/8/8/8/8/8/R3K3 w - - 0 1',
        result: GameResult.ongoing,
      );
      final positions = game.positions();
      final results = [
        res(fen: positions[0].fen, cp: 0, best: 'a1a2', pv: ['a1a2']),
        res(fen: positions[1].fen, cp: 0, best: 'h8g8', pv: ['h8g8']),
        // Tiny loss (~0.9 win%): great/good, not a puzzle.
        res(fen: positions[2].fen, cp: 10, best: 'a2a3', pv: ['a2a3']),
      ];
      final review = GameReviewer.buildReview(game: game, positionResults: results);
      expect(
        PuzzleGenerator.fromReview(game: game, review: review, maxPuzzles: 6),
        isEmpty,
      );
    });

    test('puzzleId is stable and distinct', () {
      final a = PuzzleGenerator.puzzleId('f1', 'e2e4');
      final b = PuzzleGenerator.puzzleId('f1', 'e2e4');
      final c = PuzzleGenerator.puzzleId('f2', 'e2e4');
      final d = PuzzleGenerator.puzzleId('f1', 'd2d4');
      expect(a, b);
      expect(a, isNot(c));
      expect(a, isNot(d));
      expect(a, matches(RegExp(r'^pz_[0-9a-f]+$')));
    });
  });

  group('Puzzle model and solving helpers', () {
    test('JSON round-trip preserves every field', () {
      final created = DateTime.utc(2026, 1, 2, 3, 4, 5);
      final p = Puzzle(
        id: 'pz_abc',
        kind: PuzzleKind.tactic,
        fen: '7k/8/8/8/8/8/8/R3K3 w - - 0 1',
        solutionUci: 'a1a8',
        solutionSan: 'Ra8+',
        side: Side.white,
        explanation: 'Back rank check.',
        createdAt: created,
        sourceGameId: 'g1',
        sourceGameName: 'A vs B',
        sourcePly: 12,
        rating: 1850,
        replyUci: 'h8g7',
      );
      final json = p.toJson();
      final back = Puzzle.fromJson(json);
      expect(back.id, p.id);
      expect(back.kind, p.kind);
      expect(back.fen, p.fen);
      expect(back.solutionUci, p.solutionUci);
      expect(back.solutionSan, p.solutionSan);
      expect(back.side, p.side);
      expect(back.explanation, p.explanation);
      expect(back.createdAt.toUtc(), created);
      expect(back.sourceGameId, p.sourceGameId);
      expect(back.sourceGameName, p.sourceGameName);
      expect(back.sourcePly, p.sourcePly);
      expect(back.rating, p.rating);
      expect(back.replyUci, p.replyUci);
      expect(p.toJson()['replyUci'], 'h8g7');
    });

    test('fromJson tolerates missing optional fields', () {
      final p = Puzzle.fromJson({
        'id': 'pz_min',
        'kind': 'unknown-kind',
        'fen': '7k/8/8/8/8/8/8/R3K3 w - - 0 1',
        'solutionUci': 'a1a8',
        'side': 'black',
      });
      expect(p.kind, PuzzleKind.blunder);
      expect(p.side, Side.black);
      expect(p.solutionSan, '');
      expect(p.explanation, '');
      expect(p.rating, 1500);
      expect(p.replyUci, isNull);
      expect(p.sourcePly, isNull);
      expect(p.createdAt, isA<DateTime>());
      expect(p.toJson().containsKey('replyUci'), isFalse);
    });

    test('checkPuzzleMove accepts the solution and gives directional hints', () {
      const fen = '7k/8/8/8/8/8/8/R3K3 w - - 0 1';
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      final puzzle = Puzzle(
        id: 'pz_solve',
        kind: PuzzleKind.tactic,
        fen: fen,
        solutionUci: 'a1a8',
        solutionSan: 'Ra8+',
        side: Side.white,
        explanation: 'Back rank.',
        createdAt: DateTime.utc(2026),
      );

      final good = checkPuzzleMove(puzzle: puzzle, position: pos, move: pos.parseSan('Ra8+')!);
      expect(good.correct, isTrue);
      expect(good.expectedSan, 'Ra8+');
      expect(good.message, contains('Correct'));

      // Same piece, wrong destination.
      final wrongDest = checkPuzzleMove(puzzle: puzzle, position: pos, move: pos.parseSan('Ra2')!);
      expect(wrongDest.correct, isFalse);
      expect(wrongDest.expectedSan, 'Ra8+');
      expect(wrongDest.message, contains('gives check'));

      // Different piece.
      final wrongPiece = checkPuzzleMove(puzzle: puzzle, position: pos, move: pos.parseSan('Kf2')!);
      expect(wrongPiece.correct, isFalse);
      expect(wrongPiece.message, contains('different rook'));

      // Hint when the key move is a capture.
      final capturePos = Chess.fromSetup(Setup.parseFen('7k/8/8/8/8/8/r7/R3K3 w - - 0 1'));
      final capturePuzzle = Puzzle(
        id: 'pz_cap',
        kind: PuzzleKind.tactic,
        fen: capturePos.fen,
        solutionUci: 'a1a2',
        solutionSan: 'Rxa2',
        side: Side.white,
        explanation: 'Win the rook.',
        createdAt: DateTime.utc(2026),
      );
      final solved = checkPuzzleMove(
        puzzle: capturePuzzle,
        position: capturePos,
        move: capturePos.parseSan('Rxa2')!,
      );
      expect(solved.correct, isTrue);
      final wrongDestCap = checkPuzzleMove(
        puzzle: capturePuzzle,
        position: capturePos,
        move: capturePos.parseSan('Rb1')!,
      );
      expect(wrongDestCap.correct, isFalse);
      expect(wrongDestCap.message, contains('capture'));
      final wrongPieceCap = checkPuzzleMove(
        puzzle: capturePuzzle,
        position: capturePos,
        move: capturePos.parseSan('Kd1')!,
      );
      expect(wrongPieceCap.correct, isFalse);
      expect(wrongPieceCap.message, contains('different rook'));
    });

    test('puzzleSolutionMove accepts engine castling UCI as a fallback', () {
      const fen = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      final puzzle = Puzzle(
        id: 'pz_castle',
        kind: PuzzleKind.opening,
        fen: fen,
        solutionUci: 'e1g1',
        solutionSan: 'O-O',
        side: Side.white,
        explanation: 'Castle.',
        createdAt: DateTime.utc(2026),
      );
      final move = puzzleSolutionMove(puzzle, pos);
      expect(move, isNotNull);
      expect(move!.uci, 'e1h1');
      expect(pos.isLegal(move), isTrue);
    });
  });

  group('SrsScheduler', () {
    final now = DateTime.utc(2026, 6, 1, 12);

    test('new cards are due immediately', () {
      const card = SrsCard(puzzleId: 'p1');
      expect(card.isNew, isTrue);
      expect(card.isDue(now), isTrue);
      expect(card.ease, 2.5);
      expect(card.intervalDays, 0);
      expect(card.repetitions, 0);
      expect(card.lapses, 0);
      final future = SrsCard(
        puzzleId: 'p2',
        dueAt: now.add(const Duration(days: 2)),
        lastReviewedAt: now,
      );
      expect(future.isNew, isFalse);
      expect(future.isDue(now), isFalse);
      expect(future.isDue(now.add(const Duration(days: 2))), isTrue);
      expect(SrsScheduler.dueCount([card, future], now), 1);
    });

    test('a failed review schedules one day later and counts lapses only after learning', () {
      const fresh = SrsCard(puzzleId: 'p1');
      final failed = SrsScheduler.review(fresh, now: now, correct: false);
      expect(failed.puzzleId, 'p1');
      expect(failed.intervalDays, 1);
      expect(failed.repetitions, 0);
      expect(failed.lapses, 0, reason: 'fresh card was never learned');
      expect(failed.ease, closeTo(2.3, 1e-9));
      expect(failed.dueAt, now.add(const Duration(days: 1)));
      expect(failed.lastReviewedAt, now);
      expect(failed.lastQuality, 1);

      final learned = const SrsCard(puzzleId: 'p1', repetitions: 2, intervalDays: 6, ease: 1.35);
      final lapsed = SrsScheduler.review(learned, now: now, quality: 2);
      expect(lapsed.lapses, 1);
      expect(lapsed.repetitions, 0);
      expect(lapsed.ease, closeTo(1.3, 1e-9), reason: 'clamped to minEase');
      expect(lapsed.lastQuality, 2);
    });

    test('successful reviews grow the interval in SM-2 style', () {
      var card = const SrsCard(puzzleId: 'p1');
      final first = SrsScheduler.review(card, now: now, correct: true);
      expect(first.repetitions, 1);
      expect(first.intervalDays, 1);
      expect(first.ease, closeTo(2.5, 1e-9));
      expect(first.dueAt, now.add(const Duration(days: 1)));
      expect(first.lastQuality, 4);

      final second = SrsScheduler.review(first, now: now, correct: true);
      expect(second.repetitions, 2);
      expect(second.intervalDays, 3);
      final third = SrsScheduler.review(second, now: now, correct: true);
      expect(third.repetitions, 3);
      expect(third.intervalDays, (3 * third.ease).round().clamp(1, 180));
      expect(third.dueAt, now.add(Duration(days: third.intervalDays)));

      // Easy + fast bonus raises ease and gives a 4-day second interval.
      final easy = SrsScheduler.review(
        first,
        now: now,
        quality: 5,
        elapsedSeconds: 4,
      );
      expect(easy.ease, closeTo(2.5 + 0.12 + 0.04, 1e-9));
      expect(easy.repetitions, 2);
      expect(easy.intervalDays, 4);
      // Slow easy does not get the speed bonus.
      final slowEasy = SrsScheduler.review(
        const SrsCard(puzzleId: 'p1'),
        now: now,
        quality: 5,
        elapsedSeconds: 60,
      );
      expect(slowEasy.ease, closeTo(2.62, 1e-9));

      // Hard (quality 3) lowers ease and uses a gentler growth factor.
      final hard = SrsScheduler.review(
        const SrsCard(puzzleId: 'p1', repetitions: 2, intervalDays: 6, ease: 2.5),
        now: now,
        quality: 3,
      );
      expect(hard.ease, closeTo(2.36, 1e-9));
      expect(hard.repetitions, 3);
      expect(hard.intervalDays, (6 * 1.2).round());
      card = hard;
      expect(card.intervalDays, greaterThan(6));
    });

    test('ease clamps between 1.3 and 2.8 and interval caps at 180 days', () {
      var easy = const SrsCard(puzzleId: 'p1', ease: 2.75);
      easy = SrsScheduler.review(easy, now: now, quality: 5);
      expect(easy.ease, 2.8);
      var hard = const SrsCard(puzzleId: 'p1', ease: 1.4);
      hard = SrsScheduler.review(hard, now: now, quality: 3);
      expect(hard.ease, closeTo(1.3, 1e-9));

      final long = SrsScheduler.review(
        const SrsCard(puzzleId: 'p1', repetitions: 10, intervalDays: 170, ease: 2.5),
        now: now,
        correct: true,
      );
      expect(long.intervalDays, 180);
      expect(long.dueAt, now.add(const Duration(days: 180)));
      // Quality is clamped into 0..5.
      final over = SrsScheduler.review(const SrsCard(puzzleId: 'p1'), now: now, quality: 99);
      expect(over.lastQuality, 5);
      final under = SrsScheduler.review(const SrsCard(puzzleId: 'p1'), now: now, quality: -3);
      expect(under.lastQuality, 0);
      expect(under.intervalDays, 1);
    });

    test('SrsCard JSON round-trip', () {
      final card = SrsCard(
        puzzleId: 'p1',
        ease: 2.36,
        intervalDays: 12,
        repetitions: 4,
        lapses: 1,
        dueAt: now.add(const Duration(days: 12)),
        lastReviewedAt: now,
        lastQuality: 4,
      );
      final back = SrsCard.fromJson(card.toJson());
      expect(back.puzzleId, card.puzzleId);
      expect(back.ease, card.ease);
      expect(back.intervalDays, card.intervalDays);
      expect(back.repetitions, card.repetitions);
      expect(back.lapses, card.lapses);
      expect(back.dueAt!.toUtc(), card.dueAt!.toUtc());
      expect(back.lastReviewedAt!.toUtc(), card.lastReviewedAt!.toUtc());
      expect(back.lastQuality, card.lastQuality);
      final minimal = SrsCard.fromJson({'puzzleId': 'p2'});
      expect(minimal.ease, 2.5);
      expect(minimal.dueAt, isNull);
      expect(minimal.isNew, isTrue);
    });
  });

  group('EndgameDrill catalogue', () {
    test('contains the four core drills with valid, playable FENs', () {
      expect(EndgameDrill.allDrills, hasLength(4));
      expect(
        EndgameDrill.allDrills.map((d) => d.id).toList(),
        ['kp-opposition', 'kp-key-squares', 'lucena', 'philidor'],
      );
      expect(EndgameDrill.allDrills.map((d) => d.id).toSet(), hasLength(4));
      for (final drill in EndgameDrill.allDrills) {
        expect(drill.name, isNotEmpty);
        expect(drill.subtitle, isNotEmpty);
        expect(drill.category, isNotEmpty);
        expect(drill.goal.length, greaterThan(10));
        expect(drill.tips, isNotEmpty);
        final check = FenValidator.check(drill.fen);
        expect(check.isValid, isTrue, reason: '${drill.id}: ${check.errorMessage}');
        expect(
          check.position!.turn,
          anyOf(drill.userSide, drill.userSide.opposite),
          reason: '${drill.id} must be a legal side-to-move position',
        );
        expect(legalMoves(check.position!), isNotEmpty);
      }
      final philidor = EndgameDrill.allDrills.firstWhere((d) => d.id == 'philidor');
      expect(philidor.isDrawDrill, isTrue);
      expect(philidor.userSide, Side.black);
      // The Philidor drill starts with White (the engine) to move.
      expect(FenValidator.check(philidor.fen).position!.turn, Side.white);
      for (final drill in EndgameDrill.allDrills.where((d) => d.id != 'philidor')) {
        expect(FenValidator.check(drill.fen).position!.turn, drill.userSide);
      }
      expect(EndgameDrill.allDrills.first.isDrawDrill, isFalse);
    });

    test('PuzzleKind labels are user friendly', () {
      expect(PuzzleKind.blunder.label, 'From your game');
      expect(PuzzleKind.tactic.label, 'Tactic');
      expect(PuzzleKind.opening.label, 'Opening');
      expect(PuzzleKind.endgame.label, 'Endgame');
    });
  });
}
