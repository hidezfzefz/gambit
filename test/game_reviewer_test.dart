import 'package:dartchess/dartchess.dart';
import 'package:gambit/domain/chess/position_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/core/errors.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/engine/engine_types.dart';
import 'package:gambit/domain/engine/evaluation.dart';
import 'package:gambit/domain/review/game_review.dart';
import 'package:gambit/domain/review/game_reviewer.dart';

import 'support/fake_engine.dart';

/// Builds a game from SAN moves starting at [startFen].
ChessGame gameFromSan(
  List<String> sans, {
  String? startFen,
  GameResult result = GameResult.whiteWins,
  String id = 'test-game',
  Side? playerColor,
  int? botElo,
  String? openingName,
  String? openingCode,
  String source = 'local',
  DateTime? createdAt,
}) {
  final builder = GameBuilder(startFen: startFen);
  for (final san in sans) {
    final move = builder.playSan(san);
    expect(move, isNotNull, reason: 'illegal SAN $san in test setup');
  }
  final built = ChessGame.fromBuilder(
    id: id,
    builder: builder,
    headers: const {'White': 'Alice', 'Black': 'Bob'},
    result: result,
    createdAt: createdAt ?? DateTime.utc(2026, 1, 2, 12),
    playerColor: playerColor,
    source: source,
  );
  if (openingName == null && openingCode == null) return built;
  return ChessGame(
    id: built.id,
    headers: built.headers,
    startFen: built.startFen,
    moves: built.moves,
    result: built.result,
    createdAt: built.createdAt,
    termination: built.termination,
    playerColor: built.playerColor,
    opponentName: built.opponentName,
    opponentBotId: built.opponentBotId,
    timeControl: built.timeControl,
    whiteAccuracy: built.whiteAccuracy,
    blackAccuracy: built.blackAccuracy,
    openingCode: openingCode,
    openingName: openingName,
    source: built.source,
    pgnSource: built.pgnSource,
    url: built.url,
  );
}

SearchRequest _req(String fen, {int multiPv = 3}) => SearchRequest(
      fen: fen,
      multiPv: multiPv,
      limits: const SearchLimits.movetime(20),
    );

List<SearchResult> _scholarResults(List<Position> positions) {
  final specs = <(int cp, int? mate, String best, List<String> pv)>[
    (30, null, 'e2e4', ['e2e4', 'e7e5', 'g1f3', 'b8c6']),
    (-30, null, 'e7e5', ['e7e5', 'g1f3', 'b8c6']),
    (30, null, 'd2d4', ['d2d4', 'e5d4', 'd1d4']),
    (500, null, 'b8c6', ['b8c6', 'f1c4', 'g8f6']),
    (-500, null, 'f1c4', ['f1c4', 'g8f6']),
    (500, null, 'g8f6', ['g8f6', 'h5f7']),
    (300, null, 'h5f7', ['h5f7']),
    (0, -1, '', []),
  ];
  return [
    for (var i = 0; i < positions.length; i++)
      searchResult(
        request: _req(positions[i].fen, multiPv: i == positions.length - 1 ? 1 : 3),
        cp: specs[i].$1,
        mate: specs[i].$2,
        bestMoveUci: specs[i].$3.isEmpty ? null : specs[i].$3,
        pv: specs[i].$4,
      ),
  ];
}

void main() {
  group('GameReviewer.buildReview', () {
    test('reviews a complete game, classifies moves and computes accuracy', () {
      final game = gameFromSan(
        ['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#'],
        result: GameResult.whiteWins,
      );
      final positions = game.positions();
      final results = _scholarResults(positions);
      final review = GameReviewer.buildReview(
        game: game,
        positionResults: results,
        configLabel: 'Test',
      );

      expect(review.gameId, 'test-game');
      expect(review.configLabel, 'Test');
      expect(review.moves.length, 7);
      expect(review.linesByPly.length, positions.length);
      expect(review.engineDepth, 12);
      expect(review.moves.map((m) => m.san).toList(), [
        'e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#',
      ]);

      // Best moves are labelled best with perfect accuracy.
      for (final ply in [0, 1, 3, 4, 5, 6]) {
        final m = review.moves[ply];
        expect(m.label, MoveLabel.best, reason: 'ply $ply (${m.san})');
        expect(m.accuracy, 100.0);
        expect(m.isEngineBest, isTrue);
      }

      // 2. Qh5?? threw away a winning advantage.
      final blunder = review.moves[2];
      expect(blunder.side, Side.white);
      expect(blunder.label, MoveLabel.blunder);
      expect(blunder.isEngineBest, isFalse);
      expect(blunder.bestMoveUci, 'd2d4');
      expect(blunder.winBefore, greaterThan(50));
      expect(blunder.winAfter, lessThan(15));
      expect(blunder.winLoss, greaterThan(35));
      expect(blunder.accuracy, lessThan(100));
      expect(blunder.evalBefore, const Eval(cp: 30));
      expect(blunder.evalAfter, const Eval(cp: -500));
      expect(blunder.moveNumberLabel, '2.');
      expect(review.moves[3].moveNumberLabel, '2...');

      // White's aggregate accuracy is dragged down by Qh5, Black's is perfect.
      expect(review.whiteAccuracy, lessThan(100));
      expect(review.whiteAccuracy, greaterThan(0));
      expect(review.blackAccuracy, closeTo(100, 1e-9));
      expect(review.accuracyFor(Side.white), review.whiteAccuracy);
      expect(review.accuracyFor(Side.black), review.blackAccuracy);

      // Final position is checkmate: synthetic mate -1 for Black to move means
      // mate +1 from White's point of view.
      expect(review.finalEval, const Eval(mate: 1));
      expect(review.linesByPly.last.first.mate, -1);

      // Counts add up per side.
      final whiteCounts = review.labelCounts(Side.white);
      final blackCounts = review.labelCounts(Side.black);
      expect(whiteCounts.values.reduce((a, b) => a + b), 4);
      expect(blackCounts.values.reduce((a, b) => a + b), 3);
      expect(whiteCounts[MoveLabel.blunder], 1);
      expect(blackCounts[MoveLabel.best], 3);

      // Critical moments are 3–5 valid, sorted, unique plies.
      expect(review.criticalPlies.length, inInclusiveRange(3, 5));
      expect(review.criticalPlies, orderedEquals([...review.criticalPlies]..sort()));
      expect(review.criticalPlies.toSet().length, review.criticalPlies.length);
      expect(review.criticalPlies.every((p) => p >= 0 && p < 7), isTrue);
      expect(review.criticalMoments.map((m) => m.ply).toList(), review.criticalPlies);
      expect(review.moveAt(2)!.san, 'Qh5');
      expect(review.moveAt(-1), isNull);
      expect(review.moveAt(7), isNull);
      expect(review.movesBy(Side.white).map((m) => m.ply).toList(), [0, 2, 4, 6]);
    });

    test('bestLineArrows follows the stored PV and clamps to maxArrows', () {
      final game = gameFromSan(['e4', 'e5']);
      final positions = game.positions();
      final results = [
        searchResult(
          request: _req(positions[0].fen),
          cp: 25,
          bestMoveUci: 'e2e4',
          pv: ['e2e4', 'e7e5', 'g1f3', 'b8c6'],
        ),
        searchResult(request: _req(positions[1].fen), cp: -20, bestMoveUci: 'e7e5', pv: ['e7e5']),
        searchResult(request: _req(positions[2].fen), cp: 15, bestMoveUci: 'g1f3', pv: ['g1f3']),
      ];
      final review = GameReviewer.buildReview(game: game, positionResults: results);

      final arrows = review.bestLineArrows(0, position: positions[0]);
      expect(arrows, const [
        BoardArrow(from: Square.e2, to: Square.e4),
        BoardArrow(from: Square.e7, to: Square.e5),
        BoardArrow(from: Square.g1, to: Square.f3),
      ]);
      final one = review.bestLineArrows(0, position: positions[0], maxArrows: 1);
      expect(one, const [BoardArrow(from: Square.e2, to: Square.e4)]);
      // Without a position we cannot normalise castling or validate moves.
      expect(review.bestLineArrows(0), isEmpty);
      expect(review.bestLineArrows(99, position: positions[0]), isEmpty);
    });

    test('handles castling in best moves and arrow lines', () {
      const fen = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
      final game = gameFromSan(['O-O'], startFen: fen);
      final positions = game.positions();
      expect(game.moves.single.uci, 'e1h1');
      final results = [
        searchResult(
          request: _req(positions[0].fen),
          cp: 10,
          bestMoveUci: 'e1g1',
          pv: ['e1g1', 'e8g8'],
        ),
        searchResult(request: _req(positions[1].fen), cp: 5, bestMoveUci: 'e8g8', pv: ['e8g8']),
      ];
      final review = GameReviewer.buildReview(game: game, positionResults: results);
      final move = review.moves.single;
      expect(move.bestMoveUci, 'e1h1');
      expect(move.isEngineBest, isTrue);
      expect(move.label, MoveLabel.best);
      final arrows = review.bestLineArrows(0, position: positions[0]);
      expect(arrows.first, const BoardArrow(from: Square.e1, to: Square.h1));
      // Black's castling arrow was normalised through the position.
      final blackArrows = GameReviewer.buildReview(
        game: gameFromSan(['O-O'], startFen: 'r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1'),
        positionResults: [
          searchResult(
            request: _req(fen),
            cp: 0,
            bestMoveUci: 'e8g8',
            pv: ['e8g8', 'e1g1'],
          ),
          searchResult(
            request: _req(positions[1].fen),
            cp: 0,
            bestMoveUci: 'e1g1',
            pv: ['e1g1'],
          ),
        ],
      );
      expect(blackArrows.moves.single.isEngineBest, isTrue);
    });

    test('detects a brilliant queen sacrifice that is also the best move', () {
      const fen = '6k1/7p/8/7Q/8/8/8/4K3 w - - 0 1';
      final game = gameFromSan(['Qxh7+'], startFen: fen, result: GameResult.ongoing);
      final positions = game.positions();
      final results = [
        searchResult(
          request: _req(positions[0].fen),
          cp: 0,
          bestMoveUci: 'h5h7',
          pv: ['h5h7'],
        ),
        searchResult(
          request: _req(positions[1].fen),
          cp: 0,
          bestMoveUci: 'g8h7',
          pv: ['g8h7'],
        ),
      ];
      final review = GameReviewer.buildReview(game: game, positionResults: results);
      final move = review.moves.single;
      expect(move.isEngineBest, isTrue);
      expect(move.isSacrifice, isTrue);
      expect(move.winAfter, closeTo(50, 1e-6));
      expect(move.label, MoveLabel.brilliant);
      expect(MoveLabel.brilliant.title, 'Brilliant');
      expect(MoveLabel.brilliant.glyph, '!!');
      expect(move.toJson()['label'], 'brilliant');
    });

    test('marks a forced only-move as best even when it is not the PV move', () {
      // White king on a1 is in check from the queen on b2; capturing it is the
      // only legal move.
      const fen = '8/8/8/8/8/5k2/1q6/K7 w - - 0 1';
      final pos = Chess.fromSetup(Setup.parseFen(fen));
      expect(legalMoves(pos).length, 1);
      final game = gameFromSan(['Kxb2'], startFen: fen, result: GameResult.draw);
      final positions = game.positions();
      final review = GameReviewer.buildReview(
        game: game,
        positionResults: [
          searchResult(
            request: _req(positions[0].fen),
            cp: -100,
            // Deliberately nonsense best move: the only-move rule must win.
            bestMoveUci: 'h1h2',
            pv: ['h1h2'],
          ),
          searchResult(
            request: _req(positions[1].fen),
            cp: 0,
            bestMoveUci: 'f3e4',
            pv: ['f3e4'],
          ),
        ],
      );
      final move = review.moves.single;
      expect(move.isEngineBest, isFalse);
      expect(move.isOnlyMove, isTrue);
      expect(move.label, MoveLabel.best);
      expect(move.accuracy, 100.0);
    });

    test('classifies non-best moves by win-probability loss thresholds', () {
      const fen = '7k/8/8/8/8/8/8/R3K3 w - - 0 1';

      List<SearchResult> resultsFor(int cpAfter) {
        final game = gameFromSan(['Ra2', 'Kh7'], startFen: fen, result: GameResult.ongoing);
        final positions = game.positions();
        return [
          searchResult(request: _req(positions[0].fen), cp: 0, bestMoveUci: 'a1a2', pv: ['a1a2']),
          // Black could play Kg8 instead of Kh7.
          searchResult(request: _req(positions[1].fen), cp: 0, bestMoveUci: 'h8g8', pv: ['h8g8']),
          searchResult(request: _req(positions[2].fen), cp: cpAfter, bestMoveUci: 'a2a3', pv: ['a2a3']),
        ];
      }

      MoveLabel labelFor(int cpAfter) {
        final game = gameFromSan(['Ra2', 'Kh7'], startFen: fen, result: GameResult.ongoing);
        final review = GameReviewer.buildReview(game: game, positionResults: resultsFor(cpAfter));
        return review.moves[1].label;
      }

      expect(labelFor(1), MoveLabel.great);
      expect(labelFor(40), MoveLabel.good);
      expect(labelFor(100), MoveLabel.inaccuracy);
      expect(labelFor(200), MoveLabel.mistake);
      expect(labelFor(600), MoveLabel.blunder);

      final game = gameFromSan(['Ra2', 'Kh7'], startFen: fen, result: GameResult.ongoing);
      final review = GameReviewer.buildReview(game: game, positionResults: resultsFor(100));
      final blackMove = review.moves[1];
      expect(blackMove.isEngineBest, isFalse);
      expect(blackMove.isOnlyMove, isFalse);
      expect(blackMove.winBefore, closeTo(50, 1e-6));
      expect(blackMove.winAfter, closeTo(100 - cpToWinPercent(100), 1e-6));
      expect(blackMove.winLoss, closeTo(cpToWinPercent(100) - 50, 1e-6));
      expect(blackMove.label, MoveLabel.inaccuracy);
      expect(blackMove.isSacrifice, isFalse);
      expect(blackMove.accuracy, lessThan(100));
      expect(blackMove.accuracy, greaterThanOrEqualTo(0));
      expect(review.moves[0].label, MoveLabel.best);
    });

    test('rejects mismatched result counts and missing lines', () {
      final game = gameFromSan(['e4', 'e5']);
      final positions = game.positions();
      expect(
        () => GameReviewer.buildReview(game: game, positionResults: const []),
        throwsArgumentError,
      );
      final missingLine = SearchResult(
        request: _req(positions[0].fen),
        lines: const [],
        complete: true,
      );
      expect(
        () => GameReviewer.buildReview(
          game: game,
          positionResults: [
            missingLine,
            searchResult(request: _req(positions[1].fen), bestMoveUci: 'e7e5'),
            searchResult(request: _req(positions[2].fen), bestMoveUci: 'g1f3'),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('pickCriticalPlies', () {
    test('empty game returns empty', () {
      expect(pickCriticalPlies(const []), isEmpty);
    });

    test('a game with zero swing still offers three entries ending at the final move', () {
      final game = gameFromSan(['e4', 'e5', 'Nf3', 'Nc6']);
      final positions = game.positions();
      final results = [
        for (final pos in positions)
          searchResult(request: _req(pos.fen), cp: 0, bestMoveUci: 'a2a3', pv: ['a2a3']),
      ];
      final review = GameReviewer.buildReview(game: game, positionResults: results);
      expect(review.criticalPlies, [1, 2, 3]);
    });

    test('a quiet game with a small swing still offers three turning points', () {
      final game = gameFromSan(['e4', 'e5', 'Nf3', 'Nc6']);
      final positions = game.positions();
      // White-POV eval wobbles by 10 cp on every move, so every move has a
      // small positive swing but none reaches the 6-point "strong" threshold.
      final results = [
        searchResult(request: _req(positions[0].fen), cp: 0, bestMoveUci: 'e2e4', pv: ['e2e4']),
        searchResult(request: _req(positions[1].fen), cp: 10, bestMoveUci: 'e7e5', pv: ['e7e5']),
        searchResult(request: _req(positions[2].fen), cp: 0, bestMoveUci: 'g1f3', pv: ['g1f3']),
        searchResult(request: _req(positions[3].fen), cp: 10, bestMoveUci: 'b8c6', pv: ['b8c6']),
        searchResult(request: _req(positions[4].fen), cp: 0, bestMoveUci: 'f1c4', pv: ['f1c4']),
      ];
      final review = GameReviewer.buildReview(game: game, positionResults: results);
      expect(review.criticalPlies.length, 3);
      expect(review.criticalPlies, orderedEquals([...review.criticalPlies]..sort()));
      expect(review.criticalPlies.toSet().length, 3);
    });

    test('selects at most five of the strongest swings, in game order', () {
      final game = gameFromSan(['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'd3', 'd6']);
      final positions = game.positions();
      // White-POV evaluations in centipawns after each position. Each change
      // engineered to be a large loss for the side that just moved.
      const whiteEvals = [0, -300, -300, -100, 200, -300, 300, 0, 200];
      final results = <SearchResult>[];
      for (var i = 0; i < positions.length; i++) {
        final whiteToMove = positions[i].turn == Side.white;
        final uciCp = whiteToMove ? whiteEvals[i] : -whiteEvals[i];
        results.add(searchResult(
          request: _req(positions[i].fen),
          cp: uciCp,
          bestMoveUci: 'a2a3',
          pv: ['a2a3'],
        ));
      }
      final review = GameReviewer.buildReview(game: game, positionResults: results);
      expect(review.moves.length, 8);
      expect(review.criticalPlies.length, inInclusiveRange(3, 5));
      expect(review.criticalPlies, orderedEquals([...review.criticalPlies]..sort()));
      expect(review.criticalPlies.toSet().length, review.criticalPlies.length);
      expect(
        review.criticalPlies.every((p) => p >= 0 && p < review.moves.length),
        isTrue,
      );
    });
  });

  group('GameReviewer.start', () {
    test('drives the engine with MultiPV review requests and reports progress', () async {
      final game = gameFromSan(['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#']);
      final positions = game.positions();
      final canned = _scholarResults(positions);
      // Stockfish-like terminal position: no PV lines at all.
      canned[canned.length - 1] = emptySearchResult(
        _req(positions.last.fen, multiPv: 1),
      );
      final engine = FakeChessEngine(
        responder: (request) {
          final tag = request.tag; // review:<i>
          final i = int.parse(tag.split(':').last);
          return canned[i];
        },
      );
      const config = ReviewConfig(label: 'Unit', limits: SearchLimits.movetime(25));
      final reviewer = GameReviewer(engine: engine, config: config);
      final progress = <ReviewProgress>[];
      final review = await reviewer.review(game, onProgress: progress.add);

      expect(engine.requests.length, positions.length);
      for (var i = 0; i < engine.requests.length; i++) {
        final req = engine.requests[i];
        expect(req.tag, 'review:$i');
        expect(req.priority, SearchPriority.review);
        expect(req.limits.movetimeMs, 25);
        expect(req.multiPv, i == positions.length - 1 ? 1 : 3);
        expect(req.fen, positions[i].fen);
      }
      expect(progress.length, positions.length);
      expect(progress.map((p) => p.done).toList(), List.generate(positions.length, (i) => i + 1));
      expect(progress.every((p) => p.total == positions.length), isTrue);
      expect(progress.last.fraction, 1.0);
      expect(review.moves.length, 7);
      expect(review.finalEval, const Eval(mate: 1));
      // Terminal position was normalised to a synthetic mate line.
      expect(review.linesByPly.last.single.mate, -1);
    });

    test('completes with ReviewCancelled when cancelled', () async {
      final game = gameFromSan(['e4', 'e5', 'Nf3', 'Nc6']);
      final engine = FakeChessEngine(
        pendingResults: true,
        responder: (request) => searchResult(request: request, bestMoveUci: 'a2a3'),
      );
      final reviewer = GameReviewer(engine: engine);
      final job = reviewer.start(game);
      job.cancel();
      await expectLater(job.result, throwsA(isA<ReviewCancelled>()));
    });

    test('propagates engine errors', () async {
      final game = gameFromSan(['e4', 'e5']);
      final engine = FakeChessEngine(
        responder: (request) => SearchResult(
          request: request,
          lines: const [],
          error: 'engine crashed',
          complete: false,
        ),
      );
      final job = GameReviewer(engine: engine).start(game);
      await expectLater(job.result, throwsA(isA<EngineException>()));
    });

    test('rejects a game without moves', () async {
      final game = gameFromSan([], result: GameResult.ongoing);
      final engine = FakeChessEngine(
        responder: (request) => searchResult(request: request),
      );
      final job = GameReviewer(engine: engine).start(game);
      await expectLater(job.result, throwsA(isA<GambitException>()));
    });
  });

  test('ReviewConfig presets and lookup', () {
    expect(ReviewConfig.presets.map((c) => c.label).toList(), ['Fast', 'Balanced', 'Deep']);
    expect(ReviewConfig.fast.limits.movetimeMs, 120);
    expect(ReviewConfig.balanced.limits.movetimeMs, 320);
    expect(ReviewConfig.deep.limits.movetimeMs, 750);
    expect(ReviewConfig.byName('deep'), ReviewConfig.deep);
    expect(ReviewConfig.byName('DEEP'), ReviewConfig.deep);
    expect(ReviewConfig.byName('unknown'), ReviewConfig.balanced);
    expect(ReviewConfig.balanced.multiPv, 3);
    expect(const ReviewProgress(done: 0, total: 0).fraction, 0);
  });
}
