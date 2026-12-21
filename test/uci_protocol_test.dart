import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/core/errors.dart';
import 'package:gambit/domain/engine/uci_protocol.dart';

void main() {
  group('Uci.parseInfo', () {
    test('ignores unrelated lines', () {
      expect(Uci.parseInfo('readyok'), isNull);
      expect(Uci.parseInfo('bestmove e2e4'), isNull);
      expect(Uci.parseInfo(''), isNull);
    });

    test('parses a full MultiPV info line', () {
      final info = Uci.parseInfo(
        'info depth 18 seldepth 27 multipv 2 score cp -35 nodes 123456 nps 250000 hashfull 12 tbhits 3 time 432 pv d2d4 d7d5 c2c4',
      );
      expect(info, isNotNull);
      expect(info!.depth, 18);
      expect(info.seldepth, 27);
      expect(info.multipv, 2);
      expect(info.score!.cp, -35);
      expect(info.score!.mate, isNull);
      expect(info.score!.isMate, isFalse);
      expect(info.nodes, 123456);
      expect(info.nps, 250000);
      expect(info.hashfull, 12);
      expect(info.timeMs, 432);
      expect(info.pv, ['d2d4', 'd7d5', 'c2c4']);
      expect(info.isPvLine, isTrue);
    });

    test('parses mate scores, including negative mate and bounds', () {
      final mateIn = Uci.parseInfo('info depth 10 score mate 3 nodes 10 pv e2e4');
      expect(mateIn!.score!.mate, 3);
      expect(mateIn.score!.cp, isNull);
      expect(mateIn.score!.isMate, isTrue);
      final mated = Uci.parseInfo('info depth 10 score mate -7 nodes 10 pv e2e4');
      expect(mated!.score!.mate, -7);
      final bounded = Uci.parseInfo('info depth 12 score cp 120 lowerbound nodes 50 pv e2e4');
      expect(bounded!.score!.lowerbound, isTrue);
      expect(bounded.score!.upperbound, isFalse);
      final upper = Uci.parseInfo('info depth 12 score cp -20 upperbound nodes 50 pv e2e4');
      expect(upper!.score!.upperbound, isTrue);
    });

    test('parses string, currmove and refutation lines', () {
      final string = Uci.parseInfo('info string NNUE evaluation using nn-abc.nnue');
      expect(string!.string, 'NNUE evaluation using nn-abc.nnue');
      expect(string.isPvLine, isFalse);
      expect(string.score, isNull);

      final currmove = Uci.parseInfo('info depth 9 currmove g1f3 currmovenumber 4');
      expect(currmove!.currmove, 'g1f3');
      expect(currmove.currmoveNumber, 4);

      final refutation = Uci.parseInfo('info depth 14 score cp 0 refutation e2e4 e7e5 g1f3');
      expect(refutation!.refutation, ['e2e4', 'e7e5', 'g1f3']);
    });

    test('tolerates unknown keywords and missing numeric values', () {
      final info = Uci.parseInfo('info depth wibble newkeyword 42 score cp 10 pv a2a3');
      expect(info, isNotNull);
      expect(info!.depth, isNull);
      expect(info.score!.cp, 10);
      expect(info.pv, ['a2a3']);
    });
  });

  group('Uci.parseBestMove', () {
    test('parses a plain best move', () {
      final best = Uci.parseBestMove('bestmove e2e4');
      expect(best!.move, 'e2e4');
      expect(best.ponder, isNull);
    });

    test('parses a ponder move', () {
      final best = Uci.parseBestMove('bestmove e2e4 ponder e7e5');
      expect(best!.move, 'e2e4');
      expect(best.ponder, 'e7e5');
    });

    test('treats none and 0000 as no move', () {
      expect(Uci.parseBestMove('bestmove (none)')!.move, isNull);
      expect(Uci.parseBestMove('bestmove 0000 ponder e2e4')!.move, isNull);
      expect(Uci.parseBestMove('bestmove 0000 ponder e2e4')!.ponder, 'e2e4');
      expect(Uci.parseBestMove('info depth 1'), isNull);
    });
  });

  group('Uci.parseOption', () {
    test('parses a spin option', () {
      final option = Uci.parseOption('option name Hash type spin default 16 min 1 max 33554432')!;
      expect(option.name, 'Hash');
      expect(option.type, 'spin');
      expect(option.defaultValue, '16');
      expect(option.min, 1);
      expect(option.max, 33554432);
    });

    test('parses check and combo options', () {
      final check = Uci.parseOption('option name UCI_LimitStrength type check default false')!;
      expect(check.name, 'UCI_LimitStrength');
      expect(check.type, 'check');
      expect(check.defaultValue, 'false');

      final combo = Uci.parseOption('option name Style type combo default Normal var Solid var Normal var Risky')!;
      expect(combo.vars, ['Solid', 'Normal', 'Risky']);
      expect(combo.defaultValue, 'Normal');
    });

    test('parses a string option whose default has spaces', () {
      final option = Uci.parseOption('option name Debug Log File type string default stockfish log.txt')!;
      expect(option.type, 'string');
      expect(option.defaultValue, 'stockfish log.txt');
    });

    test('rejects malformed option lines', () {
      expect(Uci.parseOption('option name OnlyName'), isNull);
      expect(Uci.parseOption('uciok'), isNull);
    });
  });

  group('UciCommand', () {
    test('simple commands', () {
      expect(UciCommand.uci(), 'uci');
      expect(UciCommand.isReady(), 'isready');
      expect(UciCommand.uciNewGame(), 'ucinewgame');
      expect(UciCommand.stop(), 'stop');
      expect(UciCommand.quit(), 'quit');
    });

    test('setOption formats booleans and values', () {
      expect(UciCommand.setOption('UCI_LimitStrength', true), 'setoption name UCI_LimitStrength value true');
      expect(UciCommand.setOption('UCI_Elo', 1800), 'setoption name UCI_Elo value 1800');
      expect(UciCommand.setOption('Ponder', false), 'setoption name Ponder value false');
      expect(UciCommand.setOption('Hash', 64), 'setoption name Hash value 64');
    });

    test('setOption rejects injection and empty names', () {
      expect(() => UciCommand.setOption('Hash', '64\nquit'), throwsA(isA<EngineException>()));
      expect(() => UciCommand.setOption('Bad\nName', 1), throwsA(isA<EngineException>()));
      expect(() => UciCommand.setOption('', 1), throwsA(isA<EngineException>()));
    });

    test('position validates the FEN and normalizes it', () {
      final cmd = UciCommand.position(fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -');
      expect(cmd, 'position fen rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
    });

    test('position appends legal moves', () {
      final cmd = UciCommand.position(
        fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
        moves: ['e2e4', 'e7e5', 'g1f3'],
      );
      expect(cmd, endsWith(' moves e2e4 e7e5 g1f3'));
    });

    test('position rejects invalid FENs before they reach the engine', () {
      expect(
        () => UciCommand.position(fen: 'not a fen'),
        throwsA(isA<InvalidFenException>()),
      );
      expect(
        () => UciCommand.position(fen: '8/8/8/4k3/8/8/8/4K3 w - - 0 1\ngo infinite'),
        throwsA(isA<InvalidFenException>()),
      );
    });

    test('position rejects malformed and illegal moves', () {
      const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
      expect(() => UciCommand.position(fen: fen, moves: ['e2e5']), throwsA(isA<EngineException>()));
      expect(() => UciCommand.position(fen: fen, moves: ['e2e4\nquit']), throwsA(isA<EngineException>()));
      expect(() => UciCommand.position(fen: fen, moves: ['zzzz']), throwsA(isA<EngineException>()));
      expect(() => UciCommand.position(fen: fen, moves: ['e2e4', 'e2e4']), throwsA(isA<EngineException>()));
    });

    test('go builds supported limits', () {
      expect(UciCommand.go(depth: 12), 'go depth 12');
      expect(UciCommand.go(movetimeMs: 500), 'go movetime 500');
      expect(UciCommand.go(nodes: 100000), 'go nodes 100000');
      expect(UciCommand.go(mate: 3), 'go mate 3');
      expect(UciCommand.go(depth: 10, movetimeMs: 250), 'go depth 10 movetime 250');
      expect(UciCommand.go(infinite: true), 'go infinite');
      expect(UciCommand.goWithTime(450), 'go movetime 450');
    });

    test('go rejects missing or nonsensical limits', () {
      expect(() => UciCommand.go(), throwsA(isA<EngineException>()));
      expect(() => UciCommand.go(infinite: true, depth: 4), throwsA(isA<EngineException>()));
      expect(() => UciCommand.go(depth: 0), throwsA(isA<EngineException>()));
      expect(() => UciCommand.go(depth: 246), throwsA(isA<EngineException>()));
      expect(() => UciCommand.go(movetimeMs: 5), throwsA(isA<EngineException>()));
      expect(() => UciCommand.go(nodes: 0), throwsA(isA<EngineException>()));
      expect(() => UciCommand.go(mate: 0), throwsA(isA<EngineException>()));
    });
  });

  group('EngineMoves castling translation', () {
    const castleFen = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
    const initialFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

    test('toEngine converts dartchess king-onto-rook castling', () {
      final pos = Chess.fromSetup(Setup.parseFen(castleFen));
      final kingside = pos.parseSan('O-O')!;
      final queenside = pos.parseSan('O-O-O')!;
      expect(kingside.uci, 'e1h1');
      expect(EngineMoves.toEngine(pos, kingside), 'e1g1');
      expect(EngineMoves.toEngine(pos, queenside), 'e1c1');

      final start = Chess.fromSetup(Setup.parseFen(initialFen));
      final e4 = start.parseSan('e4')!;
      expect(EngineMoves.toEngine(start, e4), 'e2e4');
    });

    test('fromEngine converts Stockfish castling to dartchess and validates legality', () {
      final pos = Chess.fromSetup(Setup.parseFen(castleFen));
      final kingside = EngineMoves.fromEngine(pos, 'e1g1')!;
      expect(kingside.uci, 'e1h1');
      expect(pos.isLegal(kingside), isTrue);
      final queenside = EngineMoves.fromEngine(pos, 'e1c1')!;
      expect(queenside.uci, 'e1a1');
      // In this sparse position the e-pawn does not exist, so e2e4 is illegal.
      expect(EngineMoves.fromEngine(pos, 'e2e4'), isNull);

      final start = Chess.fromSetup(Setup.parseFen(initialFen));
      final regular = EngineMoves.fromEngine(start, 'e2e4')!;
      expect(regular.uci, 'e2e4');
      expect(EngineMoves.fromEngine(start, 'e1g2'), isNull, reason: 'illegal move');
      expect(EngineMoves.fromEngine(start, 'not-a-move'), isNull);
      expect(EngineMoves.fromEngine(start, 'e7e5'), isNull);
    });

    test('fromEngine round-trips toEngine for normal moves and castles', () {
      final pos = Chess.fromSetup(Setup.parseFen(castleFen));
      for (final san in ['Kf1', 'Kd1', 'O-O', 'O-O-O', 'Rh2', 'Ra2']) {
        final move = pos.parseSan(san)!;
        final engine = EngineMoves.toEngine(pos, move);
        final back = EngineMoves.fromEngine(pos, engine);
        expect(back?.uci, move.uci, reason: san);
      }
    });

    test('fromEngine handles black castling', () {
      final pos = Chess.fromSetup(Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1'));
      final kingside = EngineMoves.fromEngine(pos, 'e8g8')!;
      expect(kingside.uci, 'e8h8');
      expect(EngineMoves.fromEngine(pos, 'e8c8')!.uci, 'e8a8');
    });

    test('lineToEngine converts each castle in a line', () {
      final pos = Chess.fromSetup(Setup.parseFen(initialFen));
      final line = EngineMoves.lineToEngine(pos, ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'e1h1']);
      expect(line, ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'e1g1']);
    });

    test('pvMoves replays only the legal prefix and respects max', () {
      final pos = Chess.fromSetup(Setup.parseFen(initialFen));
      final engineLine = ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'e1g1'];
      final moves = EngineMoves.pvMoves(pos, engineLine, max: 3);
      expect(moves.map((m) => m.uci).toList(), ['e2e4', 'e7e5', 'g1f3']);

      final withCastle = EngineMoves.pvMoves(pos, engineLine);
      expect(withCastle.map((m) => m.uci).toList(), [
        'e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'e1h1',
      ]);

      // Black castling is translated too.
      final blackPos = Chess.fromSetup(Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1'));
      final blackCastles = EngineMoves.pvMoves(blackPos, ['e8g8']);
      expect(blackCastles.map((m) => m.uci).toList(), ['e8h8']);

      final stops = EngineMoves.pvMoves(pos, ['e2e4', 'e2e4', 'a2a3']);
      expect(stops.map((m) => m.uci).toList(), ['e2e4']);
    });
  });
}
