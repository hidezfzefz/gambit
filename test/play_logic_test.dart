import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/chess/position_utils.dart';
import 'package:gambit/domain/play/play_config.dart';
import 'package:gambit/domain/play/play_logic.dart';

Position pos(String fen) => Chess.fromSetup(Setup.parseFen(fen));

void main() {
  group('GameClock', () {
    test('unlimited time controls never tick or flag', () {
      final clock = GameClock(timeControl: TimeControl.unlimited);
      expect(clock.isEnabled, isFalse);
      clock.start(Side.white);
      expect(clock.activeSide, isNull);
      expect(clock.tick(const Duration(hours: 1)), isFalse);
      expect(clock.flagged, isFalse);
      clock.completeMove(Side.white);
      expect(clock.activeSide, isNull);
      expect(clock.format(Side.white), '0:00');
    });

    test('ticks the active side, adds increment and hands over the clock', () {
      final clock = GameClock(timeControl: TimeControl.blitz3_2);
      expect(clock.isEnabled, isTrue);
      expect(clock.white, 180);
      expect(clock.black, 180);
      expect(clock.secondsFor(Side.white), 180);
      expect(clock.secondsFor(Side.black), 180);

      clock.start(Side.white);
      expect(clock.activeSide, Side.white);
      expect(clock.tick(const Duration(seconds: 10)), isFalse);
      expect(clock.white, closeTo(170, 1e-9));
      expect(clock.black, 180);

      clock.completeMove(Side.white);
      expect(clock.white, closeTo(172, 1e-9), reason: 'increment added after the move');
      expect(clock.activeSide, Side.black);

      expect(clock.tick(const Duration(seconds: 3)), isFalse);
      expect(clock.black, closeTo(177, 1e-9));
      clock.completeMove(Side.black);
      expect(clock.black, closeTo(179, 1e-9));
      expect(clock.activeSide, Side.white);
    });

    test('pause stops ticking and gameOver stops the clock', () {
      final clock = GameClock(timeControl: TimeControl.blitz5);
      clock.start(Side.black);
      clock.pause();
      expect(clock.activeSide, isNull);
      expect(clock.tick(const Duration(seconds: 30)), isFalse);
      expect(clock.black, 300);

      clock.resume(Side.black);
      expect(clock.activeSide, Side.black);
      expect(clock.tick(const Duration(seconds: 30)), isFalse);
      expect(clock.black, 270);

      clock.completeMove(Side.black, gameOver: true);
      expect(clock.activeSide, isNull);
      expect(clock.black, 270);
    });

    test('flags at zero, clamps time and ignores further input', () {
      final clock = GameClock(timeControl: TimeControl.blitz5);
      clock.start(Side.white);
      expect(clock.tick(const Duration(seconds: 400)), isTrue);
      expect(clock.flagged, isTrue);
      expect(clock.white, 0);
      expect(clock.tick(const Duration(seconds: 5)), isTrue);
      expect(clock.white, 0);

      clock.pause();
      clock.resume(Side.white);
      expect(clock.activeSide, isNull, reason: 'flagged clock cannot resume');
    });

    test('tick without an active side does nothing', () {
      final clock = GameClock(timeControl: TimeControl.blitz5);
      expect(clock.tick(const Duration(seconds: 10)), isFalse);
      expect(clock.white, 300);
      expect(clock.black, 300);
    });

    test('formatting supports tenths under twenty seconds only with increment', () {
      final withInc = GameClock(timeControl: TimeControl.blitz3_2);
      withInc.white = 170;
      expect(withInc.format(Side.white), '2:50');
      withInc.white = 19.967;
      expect(withInc.format(Side.white), '0:19.9');
      withInc.white = 5.15;
      expect(withInc.format(Side.white), '0:05.1');
      withInc.white = 0;
      expect(withInc.format(Side.white), '0:00.0');
      withInc.white = -5;
      expect(withInc.format(Side.white), '0:00.0');
      withInc.white = 600;
      expect(withInc.format(Side.white), '10:00');

      final noInc = GameClock(timeControl: TimeControl.blitz5);
      noInc.white = 12.9;
      expect(noInc.format(Side.white), '0:12');
      expect(noInc.format(Side.black), '5:00');
    });

    test('initial time overrides are respected', () {
      final clock = GameClock(
        timeControl: TimeControl.blitz5,
        whiteSeconds: 42,
        blackSeconds: 0.5,
      );
      expect(clock.white, 42);
      expect(clock.black, 0.5);
    });
  });

  group('TimeControl', () {
    test('labels, PGN strings and parsing', () {
      expect(TimeControl.unlimited.label, 'Casual · no clock');
      expect(TimeControl.unlimited.pgn, '-');
      expect(TimeControl.blitz3_2.label, '3 min + 2s');
      expect(TimeControl.blitz3_2.pgn, '180+2');
      expect(TimeControl.blitz5.label, '5 min');
      expect(TimeControl.rapid15_10.label, '15 min + 10s');
      expect(const TimeControl(initialSeconds: 90).label, '1:30');
      expect(TimeControl.parsePgn('180+2'), const TimeControl(initialSeconds: 180, incrementSeconds: 2));
      expect(TimeControl.parsePgn('300'), const TimeControl(initialSeconds: 300));
      expect(TimeControl.parsePgn('-'), isNull);
      expect(TimeControl.parsePgn(null), isNull);
      expect(TimeControl.parsePgn('abc'), isNull);
      expect(
        const TimeControl(initialSeconds: 180, incrementSeconds: 2),
        TimeControl.blitz3_2,
      );
      expect(TimeControl.blitz3_2.hashCode, const TimeControl(initialSeconds: 180, incrementSeconds: 2).hashCode);
    });
  });

  group('PlayRules', () {
    test('legalTargetsFrom returns only the side to move pieces', () {
      final start = Chess.initial;
      expect(PlayRules.legalTargetsFrom(start, Square.e2), {Square.e3, Square.e4});
      expect(PlayRules.legalTargetsFrom(start, Square.g1), {Square.f3, Square.h3});
      expect(PlayRules.legalTargetsFrom(start, Square.e7), isEmpty);
      expect(PlayRules.legalTargetsFrom(start, Square.e4), isEmpty);
      expect(PlayRules.hasPieceOfTurn(start, Square.e2), isTrue);
      expect(PlayRules.hasPieceOfTurn(start, Square.e7), isFalse);
      expect(PlayRules.hasPieceOfTurn(start, Square.e4), isFalse);
    });

    test('isPromotionMove detects reaching the last rank', () {
      final p = pos('4k3/P7/8/8/8/8/p7/4K3 w - - 0 1');
      expect(PlayRules.isPromotionMove(p, Square.a7, Square.a8), isTrue);
      expect(PlayRules.isPromotionMove(p, Square.a7, Square.b8), isTrue);
      expect(PlayRules.isPromotionMove(p, Square.e1, Square.e2), isFalse);
      expect(PlayRules.isPromotionMove(p, Square.a8, Square.a7), isFalse);
      // Black pawn on a2 promoting on a1 (not black's turn, but geometry).
      final pBlack = pos('4k3/P7/8/8/8/8/p7/4K3 b - - 0 1');
      expect(PlayRules.isPromotionMove(pBlack, Square.a2, Square.a1), isTrue);
      expect(PlayRules.isPromotionMove(pBlack, Square.a2, Square.b1), isTrue);
    });

    test('buildMove validates turns, geometry and promotions', () {
      final start = Chess.initial;
      final e4 = PlayRules.buildMove(start, Square.e2, Square.e4);
      expect(e4, isNotNull);
      expect(e4, const NormalMove(from: Square.e2, to: Square.e4));
      expect(start.isLegal(e4!), isTrue);
      expect(PlayRules.buildMove(start, Square.e2, Square.e5), isNull);
      expect(PlayRules.buildMove(start, Square.e7, Square.e5), isNull, reason: 'wrong turn');
      expect(PlayRules.buildMove(start, Square.e4, Square.e5), isNull, reason: 'empty square');

      final promoPos = pos('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
      final autoQ = PlayRules.buildMove(promoPos, Square.a7, Square.a8);
      expect(autoQ, isNotNull);
      expect((autoQ! as NormalMove).promotion, Role.queen);
      final knight = PlayRules.buildMove(promoPos, Square.a7, Square.a8, promotion: Role.knight);
      expect((knight! as NormalMove).promotion, Role.knight);
      expect(PlayRules.buildMove(promoPos, Square.a7, Square.a8, autoQueen: false), isNull);
      final explicit = PlayRules.buildMove(
        promoPos,
        Square.a7,
        Square.a8,
        promotion: Role.rook,
        autoQueen: false,
      );
      expect((explicit! as NormalMove).promotion, Role.rook);
    });

    test('buildMove supports castling via king-onto-rook targets', () {
      final p = pos('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
      // dartchess encodes castling as the king moving onto its own rook.
      final kingTargets = PlayRules.legalTargetsFrom(p, Square.e1);
      expect(kingTargets, containsAll([Square.d1, Square.f1, Square.h1, Square.a1]));
      final short = PlayRules.buildMove(p, Square.e1, Square.h1);
      expect(short, isNotNull);
      expect(p.isLegal(short!), isTrue);
      expect(isCastling(p, short), isTrue);
      expect(p.makeSan(short).$2, 'O-O');
      final long = PlayRules.buildMove(p, Square.e1, Square.a1);
      expect(long, isNotNull);
      expect(isCastling(p, long!), isTrue);
      expect(p.makeSan(long).$2, 'O-O-O');
    });
  });

  group('PremoveRules', () {
    test('looksLikePremove does geometric sanity checks for the human side', () {
      final start = Chess.initial;
      // White pawns.
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.e4), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.e3), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.d3), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.e5), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.f4), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.e2), isFalse);
      // White knights, king, friendly targets and opponent pieces.
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.g1, Square.f3), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.g1, Square.g3), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e1, Square.g1), isFalse,
          reason: 'friendly knight blocks the square');
      final castlePos = pos('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
      expect(PremoveRules.looksLikePremove(castlePos, Side.white, Square.e1, Square.g1), isTrue);
      expect(PremoveRules.looksLikePremove(castlePos, Side.white, Square.e1, Square.h1), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e1, Square.e3), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e1, Square.d1), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e2, Square.e7), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.e7, Square.e5), isFalse);
      // Rook/bishop/queen pass the simple geometry gate.
      expect(PremoveRules.looksLikePremove(start, Side.white, Square.a1, Square.a7), isTrue);

      // Black pawns advance down the board.
      expect(PremoveRules.looksLikePremove(start, Side.black, Square.e7, Square.e5), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.black, Square.e7, Square.e6), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.black, Square.e7, Square.d6), isTrue);
      expect(PremoveRules.looksLikePremove(start, Side.black, Square.e7, Square.e4), isFalse);
      expect(PremoveRules.looksLikePremove(start, Side.black, Square.e2, Square.e4), isFalse);

      // Occupied targets and blocked pawn pushes.
      final blocked = pos('4k3/8/8/8/8/4P3/4P3/4K3 w - - 0 1');
      expect(PremoveRules.looksLikePremove(blocked, Side.white, Square.e2, Square.e3), isFalse);
      expect(PremoveRules.looksLikePremove(blocked, Side.white, Square.e2, Square.e4), isTrue);
    });

    test('realise requires the human turn and full legality', () {
      final start = Chess.initial;
      final e4 = PremoveRules.realise(
        const Premove(from: Square.e2, to: Square.e4),
        start,
        Side.white,
      );
      expect(e4, isNotNull);
      expect(e4!.uci, 'e2e4');
      expect(
        PremoveRules.realise(const Premove(from: Square.e2, to: Square.e4), start, Side.black),
        isNull,
        reason: 'not the human turn',
      );
      expect(
        PremoveRules.realise(const Premove(from: Square.e7, to: Square.e5), start, Side.white),
        isNull,
      );
      expect(
        PremoveRules.realise(const Premove(from: Square.e2, to: Square.e5), start, Side.white),
        isNull,
        reason: 'illegal in the new position',
      );

      // After White's move, a black premove is realised in the new position.
      final afterE4 = start.play(start.parseSan('e4')!);
      final e5 = PremoveRules.realise(
        const Premove(from: Square.e7, to: Square.e5),
        afterE4,
        Side.black,
      );
      expect(e5, isNotNull);
      expect(e5!.uci, 'e7e5');

      // Castling premove works when legal.
      final castlePos = pos('r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1');
      final castle = PremoveRules.realise(
        const Premove(from: Square.e8, to: Square.h8),
        castlePos,
        Side.black,
      );
      expect(castle, isNotNull);
      expect(isCastling(castlePos, castle!), isTrue);
      expect(castlePos.makeSan(castle).$2, 'O-O');
    });

    test('realise promotes premoves with the chosen piece or auto-queen', () {
      final promoPos = pos('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
      final auto = PremoveRules.realise(
        const Premove(from: Square.a7, to: Square.a8),
        promoPos,
        Side.white,
      );
      expect((auto! as NormalMove).promotion, Role.queen);
      final knight = PremoveRules.realise(
        const Premove(from: Square.a7, to: Square.a8, promotion: Role.knight),
        promoPos,
        Side.white,
      );
      expect((knight! as NormalMove).promotion, Role.knight);
      expect(
        PremoveRules.realise(
          const Premove(from: Square.a7, to: Square.a8),
          promoPos,
          Side.white,
          autoQueen: false,
        ),
        isNull,
      );
    });

    test('Premove JSON round-trip', () {
      const p = Premove(from: Square.e2, to: Square.e4, promotion: Role.queen);
      expect(p.squares, (from: Square.e2, to: Square.e4));
      final json = p.toJson();
      expect(json, {'from': Square.e2.value, 'to': Square.e4.value, 'promotion': 'queen'});
      final back = Premove.fromJson(json);
      expect(back.from, Square.e2);
      expect(back.to, Square.e4);
      expect(back.promotion, Role.queen);

      const plain = Premove(from: Square.g1, to: Square.f3);
      expect(plain.toJson(), {'from': Square.g1.value, 'to': Square.f3.value});
      final plainBack = Premove.fromJson(plain.toJson());
      expect(plainBack.promotion, isNull);
      final unknown = Premove.fromJson({'from': 0, 'to': 1, 'promotion': 'dragon'});
      expect(unknown.promotion, Role.queen);
    });
  });

  group('EndgameDetector', () {
    test('detects checkmate and reports the winner', () {
      final mate = pos('7k/6Q1/6K1/8/8/8/8/8 b - - 0 1');
      expect(mate.isCheckmate, isTrue);
      final end = EndgameDetector.detect(mate);
      expect(end, isNotNull);
      expect(end!.result, GameResult.whiteWins);
      expect(end.reason, EndReason.checkmate);
      expect(end.winner, Side.white);

      final mateBlack = pos('7k/6Q1/6K1/8/8/8/8/8 b - - 0 1');
      expect(mateBlack.turn, Side.black);
      final blackWins = pos('8/8/8/8/8/5k2/6q1/7K w - - 0 1');
      expect(blackWins.isCheckmate, isTrue);
      final endBlack = EndgameDetector.detect(blackWins)!;
      expect(endBlack.result, GameResult.blackWins);
      expect(endBlack.winner, Side.black);
    });

    test('detects stalemate as a draw', () {
      final stale = pos('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
      expect(stale.isCheckmate, isFalse);
      expect(stale.isStalemate, isTrue);
      final end = EndgameDetector.detect(stale)!;
      expect(end.result, GameResult.draw);
      expect(end.reason, EndReason.stalemate);
      expect(end.winner, isNull);
    });

    test('detects insufficient material', () {
      final kvk = pos('4k3/8/8/8/8/8/8/4K3 w - - 0 1');
      expect(kvk.isInsufficientMaterial, isTrue);
      final end = EndgameDetector.detect(kvk)!;
      expect(end.result, GameResult.draw);
      expect(end.reason, EndReason.insufficientMaterial);

      final kbk = pos('4k3/8/8/8/8/8/8/4KB2 w - - 0 1');
      expect(EndgameDetector.detect(kbk)!.reason, EndReason.insufficientMaterial);

      final krk = pos('4k3/8/8/8/8/8/8/4KR2 w - - 0 1');
      expect(EndgameDetector.detect(krk), isNull);
    });

    test('detects the fifty-move rule from halfmove clock', () {
      final almost = pos('4k3/8/8/8/8/8/R7/4K3 w - - 99 80');
      expect(EndgameDetector.detect(almost), isNull);
      final fifty = pos('4k3/8/8/8/8/8/R7/4K3 w - - 100 80');
      final end = EndgameDetector.detect(fifty)!;
      expect(end.result, GameResult.draw);
      expect(end.reason, EndReason.fiftyMove);
    });

    test('detects threefold repetition from position history', () {
      final builder = GameBuilder();
      final history = <Position>[builder.position];
      // Two full knight cycles return to the initial position three times.
      for (final san in ['Nf3', 'Nf6', 'Ng1', 'Ng8', 'Nf3', 'Nf6', 'Ng1', 'Ng8']) {
        expect(builder.playSan(san), isNotNull);
        history.add(builder.position);
      }
      expect(history.length, 9);
      expect(EndgameDetector.isThreefold(history.take(5).toList()), isFalse);
      expect(EndgameDetector.isThreefold(history), isTrue);
      final end = EndgameDetector.detect(history.last, history: history)!;
      expect(end.result, GameResult.draw);
      expect(end.reason, EndReason.threefold);
      // Without history the position alone cannot prove repetition.
      expect(EndgameDetector.detect(history.last), isNull);
      expect(EndgameDetector.isThreefold([history.first]), isFalse);
      expect(
        EndgameDetector.repetitionKey(history.first),
        EndgameDetector.repetitionKey(history.last),
      );
      expect(EndgameDetector.repetitionKey(history.first).split(' '), hasLength(4));
    });

    test('reports no ending for an ongoing position', () {
      expect(EndgameDetector.detect(Chess.initial), isNull);
    });
  });

  group('results, hints and sound helpers', () {
    test('EndReason labels and PGN termination strings', () {
      expect(EndReason.checkmate.label, 'Checkmate');
      expect(EndReason.stalemate.label, 'Stalemate');
      expect(EndReason.insufficientMaterial.label, 'Insufficient material');
      expect(EndReason.fiftyMove.label, 'Fifty-move rule');
      expect(EndReason.threefold.label, 'Threefold repetition');
      expect(EndReason.timeout.label, 'Time forfeit');
      expect(EndReason.resignation.label, 'Resignation');
      expect(EndReason.drawAgreed.label, 'Draw agreed');
      expect(EndReason.engineFailure.label, 'Engine failure');
      expect(EndReason.aborted.label, 'Game aborted');
      expect(EndReason.timeout.pgnTermination, 'time forfeit');
      expect(EndReason.aborted.pgnTermination, 'abandoned');
      expect(EndReason.engineFailure.pgnTermination, 'abandoned');
      expect(EndReason.checkmate.pgnTermination, 'normal');
      expect(EndReason.resignation.pgnTermination, 'normal');
    });

    test('HintBudget hands out exactly maxHints hints and resets', () {
      final budget = HintBudget();
      expect(budget.maxHints, 3);
      expect(budget.remaining, 3);
      expect(budget.hasHint, isTrue);
      expect(budget.consume(), isTrue);
      expect(budget.consume(), isTrue);
      expect(budget.consume(), isTrue);
      expect(budget.remaining, 0);
      expect(budget.hasHint, isFalse);
      expect(budget.consume(), isFalse);
      expect(budget.remaining, 0);
      budget.reset();
      expect(budget.remaining, 3);
      expect(budget.consume(), isTrue);

      final two = HintBudget(maxHints: 2);
      expect(two.remaining, 2);
      expect(two.consume(), isTrue);
      expect(two.consume(), isTrue);
      expect(two.consume(), isFalse);
    });

    test('moveIsCastle and moveIsEnPassant delegate to position helpers', () {
      final castlePos = pos('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
      final castle = castlePos.parseSan('O-O')!;
      expect(moveIsCastle(castlePos, castle), isTrue);
      expect(moveIsEnPassant(castlePos, castle), isFalse);

      final epPos = pos('4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1');
      final ep = epPos.parseSan('exd6')!;
      expect(moveIsEnPassant(epPos, ep), isTrue);
      expect(moveIsCastle(epPos, ep), isFalse);

      final start = Chess.initial;
      final e4 = start.parseSan('e4')!;
      expect(moveIsCastle(start, e4), isFalse);
      expect(moveIsEnPassant(start, e4), isFalse);
    });
  });

  group('PlayConfig and resolver', () {
    test('PlayConfig helpers', () {
      const custom = PlayConfig(
        playerSide: Side.white,
        timeControl: TimeControl.blitz3_2,
      );
      expect(custom.isCustomEngine, isTrue);
      expect(custom.startFenOrDefault, Chess.initial.fen);
      expect(custom.blindfold, isFalse);
      expect(custom.source, 'local');
      expect(custom.title, isNull);

      final bot = custom.copyWith(playerSide: Side.black, blindfold: true);
      expect(bot.botId, isNull);
      expect(bot.playerSide, Side.black);
      expect(bot.blindfold, isTrue);
      expect(bot.timeControl, TimeControl.blitz3_2);

      const withBot = PlayConfig(
        playerSide: Side.black,
        timeControl: TimeControl.rapid10,
        botId: 'reckless-rita',
        startFen: '4k3/8/8/8/8/8/8/4K3 w - - 0 1',
        source: 'bot',
        title: 'Rita',
      );
      expect(withBot.isCustomEngine, isFalse);
      expect(withBot.startFenOrDefault, '4k3/8/8/8/8/8/8/4K3 w - - 0 1');
      expect(withBot.copyWith().botId, 'reckless-rita');
      expect(withBot.copyWith().startFen, withBot.startFen);
    });

    test('PlayConfigResolver resolves colour choices', () {
      expect(PlayConfigResolver.colorChoices, ['white', 'black', 'random']);
      expect(PlayConfigResolver.resolveSide('white'), Side.white);
      expect(PlayConfigResolver.resolveSide('black'), Side.black);
      expect(PlayConfigResolver.resolveSide('something-else'), Side.white);
      final r1 = math.Random(7);
      final r2 = math.Random(7);
      for (var i = 0; i < 10; i++) {
        expect(
          PlayConfigResolver.resolveSide('random', random: r1),
          PlayConfigResolver.resolveSide('random', random: r2),
        );
      }
      final sides = <Side>{};
      final r3 = math.Random(1);
      for (var i = 0; i < 30; i++) {
        sides.add(PlayConfigResolver.resolveSide('random', random: r3));
      }
      expect(sides, {Side.white, Side.black});
      expect(PlayConfigResolver.resolveSide('random'), anyOf(Side.white, Side.black));
    });
  });
}
