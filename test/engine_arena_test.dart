import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/bots/bot_personality.dart';
import 'package:gambit/domain/engine/engine_types.dart';
import 'package:gambit/domain/engine/raw_stockfish.dart';
import 'package:gambit/domain/exhibition/engine_arena.dart';

PvLine pv(int index, String move, int cp, {int depth = 16}) => PvLine(
      multipv: index,
      depth: depth,
      cp: cp,
      pv: [move],
    );

List<PvLine> openingLines() => [
      pv(1, 'e2e4', 30),
      pv(2, 'd2d4', 25),
      pv(3, 'g1f3', 20),
      pv(4, 'c2c4', 10),
    ];

SearchResult searchResult({
  List<PvLine>? lines,
  String? bestUci,
  bool cancelled = false,
  String? error,
  int nodes = 2000000,
  Duration elapsed = const Duration(milliseconds: 500),
}) =>
    SearchResult(
      request: SearchRequest(fen: Chess.initial.fen, limits: const SearchLimits(movetimeMs: 1600)),
      lines: lines ?? openingLines(),
      bestMoveUci: bestUci,
      cancelled: cancelled,
      error: error,
      depth: 17,
      nodes: nodes,
      elapsed: elapsed,
    );

void main() {
  tearDown(() => BotEngine.bookLookup = null);

  group('ExhibitionSetup', () {
    test('defaults to Reckless Rita facing Raw Stockfish as White', () {
      const setup = ExhibitionSetup();
      expect(setup.opponent.id, 'reckless-rita');
      expect(setup.rawPlaysWhite, isTrue);
      expect(setup.rawSide, Side.white);
      expect(setup.opponentSide, Side.black);
      expect(setup.rawThinkPreset, EngineThinkPreset.balanced);
      expect(setup.pace, ArenaPace.normal);
      expect(setup.isRaw(Side.white), isTrue);
      expect(setup.isRaw(Side.black), isFalse);
      expect(setup.nameFor(Side.white), RawStockfish.name);
      expect(setup.nameFor(Side.black), 'Reckless Rita');
      expect(setup.colorFor(Side.white), RawStockfish.accentColor);
      expect(setup.colorFor(Side.black), setup.opponent.accentColor);
    });

    test('copyWith swaps colours, opponent, budget and pace', () {
      const setup = ExhibitionSetup();
      final swapped = setup.copyWith(
        opponentId: 'zen-yuki',
        rawPlaysWhite: false,
        rawThinkPreset: EngineThinkPreset.deep,
        pace: ArenaPace.brisk,
      );
      expect(swapped.opponent.name, 'Zen Yuki');
      expect(swapped.rawSide, Side.black);
      expect(swapped.opponentSide, Side.white);
      expect(swapped.nameFor(Side.white), 'Zen Yuki');
      expect(swapped.nameFor(Side.black), RawStockfish.name);
      expect(swapped.rawThinkPreset, EngineThinkPreset.deep);
      expect(swapped.pace, ArenaPace.brisk);

      // Omitted fields are preserved.
      final kept = swapped.copyWith(pace: ArenaPace.cinematic);
      expect(kept.opponentId, 'zen-yuki');
      expect(kept.rawPlaysWhite, isFalse);
      expect(kept.rawThinkPreset, EngineThinkPreset.deep);
      expect(kept.pace, ArenaPace.cinematic);

      // Unknown opponent ids fall back to the first personality.
      expect(setup.copyWith(opponentId: 'missing').opponent.id, BotPersonality.all.first.id);
    });
  });

  group('ArenaPace', () {
    test('orders paces from brisk to cinematic', () {
      expect(ArenaPace.all, [ArenaPace.brisk, ArenaPace.normal, ArenaPace.cinematic]);
      expect(ArenaPace.brisk.pause, lessThan(ArenaPace.normal.pause));
      expect(ArenaPace.normal.pause, lessThan(ArenaPace.cinematic.pause));
      for (final pace in ArenaPace.all) {
        expect(pace.label, isNotEmpty);
      }
    });
  });

  group('ArenaEngine budgets and requests', () {
    test('Raw Stockfish uses its preset; personalities use their own pace', () {
      const raw = ExhibitionSetup(opponentId: 'reckless-rita', rawThinkPreset: EngineThinkPreset.quick);
      expect(ArenaEngine.thinkTimeMs(side: raw.rawSide, setup: raw), 600);

      const balanced = ExhibitionSetup(rawThinkPreset: EngineThinkPreset.balanced);
      expect(ArenaEngine.thinkTimeMs(side: balanced.rawSide, setup: balanced), 1600);

      const deep = ExhibitionSetup(rawThinkPreset: EngineThinkPreset.deep);
      expect(ArenaEngine.thinkTimeMs(side: deep.rawSide, setup: deep), 4000);

      // Reckless Rita thinks 450 ms; Zen Yuki 2000 ms.
      expect(ArenaEngine.thinkTimeMs(side: balanced.opponentSide, setup: balanced), 450);
      const zen = ExhibitionSetup(opponentId: 'zen-yuki');
      expect(ArenaEngine.thinkTimeMs(side: zen.opponentSide, setup: zen), 2000);
    });

    test('battery saver caps every side at 220 ms', () {
      const deep = ExhibitionSetup(opponentId: 'zen-yuki', rawThinkPreset: EngineThinkPreset.deep);
      expect(ArenaEngine.thinkTimeMs(side: deep.rawSide, setup: deep, batterySaver: true), 220);
      expect(ArenaEngine.thinkTimeMs(side: deep.opponentSide, setup: deep, batterySaver: true), 220);
    });

    test('extreme preset values are clamped to engine-safe bounds', () {
      const huge = EngineThinkPreset(id: 'huge', label: 'Huge', description: 'x', movetimeMs: 999999);
      const tiny = EngineThinkPreset(id: 'tiny', label: 'Tiny', description: 'x', movetimeMs: 1);
      const hugeSetup = ExhibitionSetup(rawThinkPreset: huge);
      const tinySetup = ExhibitionSetup(rawThinkPreset: tiny);
      expect(ArenaEngine.thinkTimeMs(side: hugeSetup.rawSide, setup: hugeSetup), RawStockfish.maxThinkMs);
      expect(ArenaEngine.thinkTimeMs(side: tinySetup.rawSide, setup: tinySetup), RawStockfish.minThinkMs);
    });

    test('raw searches MultiPV 1; personalities use their candidate count', () {
      final position = Chess.initial;
      const reckless = ExhibitionSetup(opponentId: 'reckless-rita');
      expect(ArenaEngine.multiPv(position: position, side: reckless.rawSide, setup: reckless), 1);
      expect(ArenaEngine.multiPv(position: position, side: reckless.opponentSide, setup: reckless), 4);

      const zen = ExhibitionSetup(opponentId: 'zen-yuki');
      expect(ArenaEngine.multiPv(position: position, side: zen.opponentSide, setup: zen), 1);

      // Near the end only a couple of legal moves exist, so MultiPV is capped.
      final sparse = Chess.fromSetup(Setup.parseFen('7k/8/8/8/8/8/5q2/7K w - - 0 1'));
      expect(ArenaEngine.multiPv(position: sparse, side: reckless.opponentSide, setup: reckless), lessThanOrEqualTo(2));
    });

    test('strength follows the user slider for raw and the rating for bots', () {
      const setup = ExhibitionSetup(opponentId: 'reckless-rita');
      const rawStrength = StrengthSetting.elo(2450);
      expect(ArenaEngine.strengthFor(side: setup.rawSide, setup: setup, rawStrength: rawStrength).elo, 2450);
      final botStrength = ArenaEngine.strengthFor(side: setup.opponentSide, setup: setup, rawStrength: rawStrength);
      expect(botStrength.elo, 1400);
      expect(botStrength.fullStrength, isFalse);

      const zen = ExhibitionSetup(opponentId: 'zen-yuki');
      final zenStrength = ArenaEngine.strengthFor(side: zen.opponentSide, setup: zen, rawStrength: rawStrength);
      expect(zenStrength.fullStrength, isTrue);
    });

    test('request carries the arena FEN, MultiPV, budget and tag', () {
      const setup = ExhibitionSetup(rawThinkPreset: EngineThinkPreset.quick);
      final position = Chess.initial;
      final request = ArenaEngine.request(position: position, side: setup.rawSide, setup: setup);
      expect(request.fen, position.fen);
      expect(request.multiPv, 1);
      expect(request.limits.movetimeMs, 600);
      expect(request.priority, SearchPriority.analysis);
      expect(request.tag, 'arena');
      expect(request.whiteToMove, isTrue);

      final personality = ArenaEngine.request(position: position, side: setup.opponentSide, setup: setup);
      expect(personality.multiPv, 4);
      expect(personality.limits.movetimeMs, 450);
      expect(personality.whiteToMove, isTrue);
    });
  });

  group('ArenaEngine.chooseMove', () {
    test('Raw Stockfish plays its best move and never follows the book', () {
      BotEngine.bookLookup = (_) => ['e4'];
      const setup = ExhibitionSetup(rawPlaysWhite: true);
      final position = Chess.initial;
      final choice = ArenaEngine.chooseMove(
        position: position,
        result: searchResult(
          bestUci: 'd2d4',
          lines: [pv(1, 'd2d4', 28), pv(2, 'e2e4', 20)],
        ),
        side: setup.rawSide,
        setup: setup,
        random: math.Random(1),
      )!;
      expect(choice.move.uci, 'd2d4');
      expect(choice.san, 'd4');
      expect(choice.fromBook, isFalse);
      expect(choice.blunderInjected, isFalse);
      expect(choice.depth, 17);
      expect(choice.nodes, 2000000);
      expect(choice.nps, 4000000);
    });

    test('personality follows the supplied book replies when available', () {
      BotEngine.bookLookup = (_) => ['e4'];
      const setup = ExhibitionSetup(opponentId: 'reckless-rita', rawPlaysWhite: true);
      final position = Chess.initial;
      ArenaChoice? bookChoice;
      for (var seed = 0; seed < 30 && bookChoice == null; seed++) {
        final choice = ArenaEngine.chooseMove(
          position: position,
          result: searchResult(bestUci: 'd2d4', lines: [pv(1, 'd2d4', 28)]),
          side: setup.opponentSide,
          setup: setup,
          random: math.Random(seed),
        );
        if (choice != null && choice.fromBook) bookChoice = choice;
      }
      expect(bookChoice, isNotNull);
      expect(bookChoice!.move.uci, 'e2e4');
      expect(bookChoice.san, 'e4');
      expect(bookChoice.blunderInjected, isFalse);

      // Raw Stockfish in the same position still ignores the book.
      final rawChoice = ArenaEngine.chooseMove(
        position: position,
        result: searchResult(bestUci: 'd2d4', lines: [pv(1, 'd2d4', 28)]),
        side: setup.rawSide,
        setup: setup,
      )!;
      expect(rawChoice.move.uci, 'd2d4');
      expect(rawChoice.fromBook, isFalse);
    });

    test('personality samples only legal MultiPV candidates and is seed-stable', () {
      const setup = ExhibitionSetup(opponentId: 'gambit-gus', rawPlaysWhite: false);
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final allowed = {'e2e4', 'd2d4', 'g1f3', 'c2c4'};
      for (var seed = 0; seed < 25; seed++) {
        final choice = ArenaEngine.chooseMove(
          position: position,
          result: searchResult(bestUci: 'e2e4'),
          side: setup.opponentSide,
          setup: setup,
          random: math.Random(seed),
        )!;
        expect(allowed, contains(choice.move.uci));
        expect(position.isLegal(choice.move), isTrue);
        expect(choice.san, isNotEmpty);
        final repeated = ArenaEngine.chooseMove(
          position: position,
          result: searchResult(bestUci: 'e2e4'),
          side: setup.opponentSide,
          setup: setup,
          random: math.Random(seed),
        )!;
        expect(repeated.move.uci, choice.move.uci);
      }
    });

    test('personality blunder injection is reported in the choice', () {
      // Gambit Gus has a 14% blunder chance and 3 candidate lines.
      const setup = ExhibitionSetup(opponentId: 'gambit-gus');
      final position = Chess.initial;
      var sawBlunder = false;
      for (var seed = 0; seed < 200 && !sawBlunder; seed++) {
        final choice = ArenaEngine.chooseMove(
          position: position,
          result: searchResult(bestUci: 'e2e4'),
          side: setup.opponentSide,
          setup: setup,
          random: math.Random(seed),
        )!;
        if (choice.blunderInjected) {
          sawBlunder = true;
          expect(choice.move.uci, isNot('e2e4'));
        }
      }
      expect(sawBlunder, isTrue);
    });

    test('personality output converts engine castling notation', () {
      BotEngine.bookLookup = null;
      const setup = ExhibitionSetup(opponentId: 'zen-yuki');
      final position = Chess.fromSetup(Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1'));
      final result = SearchResult(
        request: SearchRequest(fen: position.fen, limits: const SearchLimits(movetimeMs: 100)),
        lines: [pv(1, 'e1g1', 24)],
        bestMoveUci: 'e1g1',
      );
      // White is the opponent when raw plays Black.
      final choice = ArenaEngine.chooseMove(
        position: position,
        result: result,
        side: setup.opponentSide,
        setup: setup.copyWith(rawPlaysWhite: false),
      )!;
      expect(choice.move.uci, 'e1h1');
      expect(choice.san, 'O-O');
      expect(position.isLegal(choice.move), isTrue);
    });

    test('falls back to the engine best move when personality data is empty', () {
      BotEngine.bookLookup = null;
      const setup = ExhibitionSetup(opponentId: 'careful-carla');
      final position = Chess.initial;
      final result = SearchResult(
        request: SearchRequest(fen: position.fen, limits: const SearchLimits(movetimeMs: 100)),
        lines: const [],
        bestMoveUci: 'e2e4',
      );
      final choice = ArenaEngine.chooseMove(
        position: position,
        result: result,
        side: setup.opponentSide,
        setup: setup,
      )!;
      expect(choice.move.uci, 'e2e4');
      expect(choice.fromBook, isFalse);
      expect(choice.blunderInjected, isFalse);
      expect(choice.nps, isNull, reason: 'zero elapsed time has no measurable speed');
    });

    test('cancelled, failed or empty searches yield no move', () {
      const setup = ExhibitionSetup();
      final position = Chess.initial;
      expect(
        ArenaEngine.chooseMove(position: position, result: searchResult(cancelled: true, bestUci: 'e2e4'), side: setup.rawSide, setup: setup),
        isNull,
      );
      expect(
        ArenaEngine.chooseMove(position: position, result: searchResult(error: 'engine died', bestUci: 'e2e4'), side: setup.rawSide, setup: setup),
        isNull,
      );
      expect(
        ArenaEngine.chooseMove(position: position, result: searchResult(lines: const [], bestUci: null), side: setup.rawSide, setup: setup),
        isNull,
      );
    });
  });
}
