import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/engine/engine_types.dart';
import 'package:gambit/domain/engine/raw_stockfish.dart';
import 'package:gambit/domain/play/play_config.dart';
import 'package:gambit/domain/chess/chess_game.dart';

PvLine pv(int index, String move, int cp, {int depth = 16}) => PvLine(
      multipv: index,
      depth: depth,
      cp: cp,
      pv: [move],
    );

SearchResult result({
  String? bestUci,
  List<PvLine> lines = const [],
  bool cancelled = false,
  String? error,
}) =>
    SearchResult(
      request: SearchRequest(fen: Chess.initial.fen, limits: const SearchLimits(movetimeMs: 100)),
      lines: lines,
      bestMoveUci: bestUci,
      cancelled: cancelled,
      error: error,
      depth: 18,
      nodes: 1500000,
      elapsed: const Duration(milliseconds: 500),
    );

void main() {
  group('RawStockfish', () {
    test('describes a pure engine opponent distinct from the eight personas', () {
      expect(RawStockfish.name, 'Raw Stockfish');
      expect(RawStockfish.fullName, 'Raw Stockfish 19');
      expect(RawStockfish.tagline, isNotEmpty);
      expect(RawStockfish.description.length, greaterThan(40));
      expect(RawStockfish.accentColor, isNot(0));
      expect(RawStockfish.defaultThinkMs, 1600);
      expect(RawStockfish.thinkPresets, hasLength(3));
    });

    test('always plays the engine best move and never samples lower lines', () {
      final position = Chess.initial;
      final search = result(
        bestUci: 'e2e4',
        lines: [
          pv(1, 'e2e4', 32),
          // A much flashier second line that a persona might sample.
          pv(2, 'f2f3', 20),
        ],
      );
      final move = RawStockfish.chooseMove(position: position, result: search);
      expect(move, isA<NormalMove>());
      expect(move!.uci, 'e2e4');
      expect(position.isLegal(move), isTrue);
      // Repeated calls are deterministic.
      expect(RawStockfish.chooseMove(position: position, result: search)!.uci, 'e2e4');
    });

    test('falls back to the first MultiPV line when bestMove is absent', () {
      final position = Chess.initial;
      final search = result(lines: [pv(1, 'd2d4', 25), pv(2, 'g1f3', 20)]);
      expect(RawStockfish.chooseMove(position: position, result: search)!.uci, 'd2d4');
    });

    test('translates engine castling into dartchess king-onto-rook UCI', () {
      final position = Chess.fromSetup(Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1'));
      final search = result(bestUci: 'e1g1', lines: [pv(1, 'e1g1', 24)]);
      final move = RawStockfish.chooseMove(position: position, result: search)!;
      expect(move.uci, 'e1h1');
      expect(position.isLegal(move), isTrue);
      expect(position.makeSan(move).$2, 'O-O');
    });

    test('preserves under-promotion from the engine best move', () {
      final position = Chess.fromSetup(Setup.parseFen('8/P7/8/8/8/8/8/K6k w - - 0 1'));
      final search = result(bestUci: 'a7a8n', lines: [pv(1, 'a7a8n', 500)]);
      final move = RawStockfish.chooseMove(position: position, result: search);
      expect(move, isA<NormalMove>());
      expect((move! as NormalMove).promotion, Role.knight);
    });

    test('returns null for cancelled, failed, empty or illegal results', () {
      final position = Chess.initial;
      expect(RawStockfish.chooseMove(position: position, result: result()), isNull);
      expect(RawStockfish.chooseMove(position: position, result: result(bestUci: 'e2e4', cancelled: true)), isNull);
      expect(RawStockfish.chooseMove(position: position, result: result(bestUci: 'e2e4', error: 'boom')), isNull);
      expect(RawStockfish.chooseMove(position: position, result: result(bestUci: 'e2e5')), isNull);
      expect(RawStockfish.chooseMove(position: position, result: result(bestUci: 'not-a-move')), isNull);
    });
  });

  group('EngineThinkPreset', () {
    test('offers three increasing thinking budgets within engine clamps', () {
      expect(EngineThinkPreset.all.map((p) => p.id).toList(), ['quick', 'balanced', 'deep']);
      expect(EngineThinkPreset.all.map((p) => p.id).toSet(), hasLength(3));
      for (final preset in EngineThinkPreset.all) {
        expect(preset.label, isNotEmpty);
        expect(preset.description, isNotEmpty);
        expect(preset.movetimeMs, inInclusiveRange(RawStockfish.minThinkMs, RawStockfish.maxThinkMs));
      }
      expect(EngineThinkPreset.quick.movetimeMs, lessThan(EngineThinkPreset.balanced.movetimeMs));
      expect(EngineThinkPreset.balanced.movetimeMs, lessThan(EngineThinkPreset.deep.movetimeMs));
      expect(EngineThinkPreset.balanced.movetimeMs, RawStockfish.defaultThinkMs);
    });

    test('lookup, nearest match and fallback behave predictably', () {
      expect(EngineThinkPreset.byId('deep'), EngineThinkPreset.deep);
      expect(EngineThinkPreset.byId('unknown'), EngineThinkPreset.balanced);
      expect(EngineThinkPreset.nearestTo(10), EngineThinkPreset.quick);
      expect(EngineThinkPreset.nearestTo(1500), EngineThinkPreset.balanced);
      expect(EngineThinkPreset.nearestTo(9999), EngineThinkPreset.deep);
    });

    test('clamps thinking time to safe bounds', () {
      expect(RawStockfish.clampThinkMs(1), RawStockfish.minThinkMs);
      expect(RawStockfish.clampThinkMs(2500), 2500);
      expect(RawStockfish.clampThinkMs(999999), RawStockfish.maxThinkMs);
    });
  });

  group('PlayConfig raw engine fields', () {
    test('defaults to raw engine with the balanced budget', () {
      const config = PlayConfig(playerSide: Side.white, timeControl: TimeControl.unlimited);
      expect(config.isCustomEngine, isTrue);
      expect(config.isRawStockfish, isTrue);
      expect(config.rawThinkMs, RawStockfish.defaultThinkMs);
    });

    test('copyWith carries and overrides the budget without changing the opponent', () {
      const config = PlayConfig(playerSide: Side.white, timeControl: TimeControl.blitz5);
      final deep = config.copyWith(rawThinkMs: EngineThinkPreset.deep.movetimeMs, playerSide: Side.black);
      expect(deep.rawThinkMs, 4000);
      expect(deep.playerSide, Side.black);
      expect(deep.isRawStockfish, isTrue);
      expect(deep.botId, isNull);
      final kept = deep.copyWith(blindfold: true);
      expect(kept.rawThinkMs, 4000);
      expect(kept.blindfold, isTrue);
    });

    test('personality games are not raw Stockfish', () {
      const config = PlayConfig(
        botId: 'zen-yuki',
        playerSide: Side.white,
        timeControl: TimeControl.unlimited,
      );
      expect(config.isCustomEngine, isFalse);
      expect(config.isRawStockfish, isFalse);
    });
  });
}
