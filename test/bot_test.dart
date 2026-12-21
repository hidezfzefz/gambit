import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/bots/bot_personality.dart';
import 'package:gambit/domain/chess/position_utils.dart';
import 'package:gambit/domain/engine/engine_types.dart';

PvLine pvLine(int index, String move, int cp, {int depth = 12}) => PvLine(
      multipv: index,
      depth: depth,
      cp: cp,
      pv: [move],
    );

List<PvLine> initialLines() => [
      pvLine(1, 'e2e4', 30),
      pvLine(2, 'd2d4', 25),
      pvLine(3, 'g1f3', 20),
      pvLine(4, 'c2c4', 10),
    ];

const _customBot = BotPersonality(
  id: 'unit-test-bot',
  name: 'Unit Test Bot',
  tagline: 'test',
  description: 'test bot',
  elo: 1500,
  accentColor: 0xFF123456,
  candidateLines: 3,
  temperature: 50,
  blunderChance: 1.0,
  thinkTime: Duration(milliseconds: 10),
  prefersBook: false,
);

void main() {
  tearDown(() => BotEngine.bookLookup = null);

  group('BotPersonality', () {
    test('ships exactly eight distinct personalities with valid configuration', () {
      expect(BotPersonality.all, hasLength(8));
      expect(
        BotPersonality.all.map((b) => b.name).toList(),
        containsAll([
          'Reckless Rita',
          'Wall Walter',
          'Gambit Gus',
          'Careful Carla',
          'Trickster Tia',
          'Patient Pavel',
          'Blitz Bruno',
          'Zen Yuki',
        ]),
      );
      expect(BotPersonality.all.map((b) => b.id).toSet(), hasLength(8));
      for (final bot in BotPersonality.all) {
        expect(bot.id, isNotEmpty);
        expect(bot.name, isNotEmpty);
        expect(bot.tagline, isNotEmpty);
        expect(bot.description.length, greaterThan(20));
        expect(bot.elo, inInclusiveRange(StrengthSetting.minElo, StrengthSetting.maxElo));
        expect(bot.accentColor, isNot(0));
        expect(bot.candidateLines, inInclusiveRange(1, 8));
        expect(bot.temperature, greaterThan(0));
        expect(bot.blunderChance, inInclusiveRange(0, 1));
        expect(bot.thinkTime, greaterThan(Duration.zero));
        expect(bot.engineStrength.elo, inInclusiveRange(StrengthSetting.minElo, StrengthSetting.maxElo));
        expect(bot.toJson(), {'id': bot.id, 'name': bot.name, 'elo': bot.elo});
      }
      expect(BotPersonality.byId('zen-yuki').name, 'Zen Yuki');
      expect(BotPersonality.byId('missing').id, BotPersonality.all.first.id);
      final zen = BotPersonality.byId('zen-yuki');
      expect(zen.strength, const StrengthSetting.full());
      expect(zen.effectiveStrength.fullStrength, isTrue);
      expect(zen.blunderChance, 0);
      expect(BotPersonality.byId('reckless-rita').effectiveStrength.fullStrength, isFalse);
    });
  });

  group('BotEngine.multiPvFor', () {
    test('uses candidateLines capped by the number of legal moves', () {
      final start = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      for (final bot in BotPersonality.all) {
        expect(BotEngine.multiPvFor(bot, start), bot.candidateLines.clamp(1, 20));
      }
      // Exactly two legal moves: White king on a1 with the Black king on c3.
      final two = Chess.fromSetup(Setup.parseFen('8/8/8/8/8/2k5/8/K7 w - - 0 1'));
      expect(legalMoves(two).length, 2);
      expect(BotEngine.multiPvFor(BotPersonality.byId('zen-yuki'), two), 1);
      expect(BotEngine.multiPvFor(BotPersonality.byId('reckless-rita'), two), lessThanOrEqualTo(2));
      // Forced move: only Kxb2.
      final forced = Chess.fromSetup(Setup.parseFen('8/8/8/8/8/5k2/1q6/K7 w - - 0 1'));
      expect(legalMoves(forced).length, 1);
      expect(BotEngine.multiPvFor(BotPersonality.byId('careful-carla'), forced), 1);
    });
  });

  group('BotEngine.chooseMove', () {
    test('every personality returns a legal deterministic dartchess move', () {
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      for (final bot in BotPersonality.all) {
        for (final seed in [0, 1, 2, 7, 42, 99]) {
          final choice = BotEngine.chooseMoveSeeded(
            position: position,
            lines: initialLines(),
            bot: bot,
            seed: seed,
          );
          expect(choice, isNotNull, reason: '${bot.name} seed $seed');
          final move = Move.parse(choice!.moveUci);
          expect(move, isNotNull, reason: '${bot.name} produced ${choice.moveUci}');
          expect(position.isLegal(move!), isTrue, reason: '${bot.name} chose illegal ${choice.moveUci}');
          expect(choice.san, isNotNull);
          expect(choice.san!.isNotEmpty, isTrue);
          expect(choice.multipvIndex, inInclusiveRange(1, 4));
          expect(choice.scoreCp, isNotNull);
          expect(choice.fromBook, isFalse);
          if (choice.blunderInjected) {
            expect(choice.moveUci, isNot('e2e4'));
          }
          final expectedSan = position.makeSan(move).$2;
          expect(choice.san, expectedSan);

          // Same seed => identical choice.
          final again = BotEngine.chooseMoveSeeded(
            position: position,
            lines: initialLines(),
            bot: bot,
            seed: seed,
          );
          expect(again!.moveUci, choice.moveUci);
          expect(again.multipvIndex, choice.multipvIndex);
          expect(again.scoreCp, choice.scoreCp);
          expect(again.blunderInjected, choice.blunderInjected);
        }
      }
    });

    test('single-candidate personality always takes the best move', () {
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final zen = BotPersonality.byId('zen-yuki');
      final oneLine = [initialLines().first];
      for (var seed = 0; seed < 20; seed++) {
        final choice = BotEngine.chooseMove(
          position: position,
          lines: oneLine,
          bot: zen,
          random: math.Random(seed),
        )!;
        expect(choice.moveUci, 'e2e4');
        expect(choice.san, 'e4');
        expect(choice.multipvIndex, 1);
        expect(choice.scoreCp, 30);
      }
    });

    test('translates engine castling into dartchess king-onto-rook UCI', () {
      final position = Chess.fromSetup(Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1'));
      final lines = [pvLine(1, 'e1g1', 20)];
      final zen = BotPersonality.byId('zen-yuki');
      final choice = BotEngine.chooseMove(position: position, lines: lines, bot: zen)!;
      expect(choice.moveUci, 'e1h1');
      expect(choice.san, 'O-O');
      final move = Move.parse(choice.moveUci)!;
      expect(position.isLegal(move), isTrue);
    });

    test('a 100% blunder bot picks an inferior candidate', () {
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final lines = [
        pvLine(1, 'e2e4', 100),
        pvLine(2, 'd2d4', 20),
        pvLine(3, 'g1f3', -50),
      ];
      for (var seed = 0; seed < 10; seed++) {
        final choice = BotEngine.chooseMove(
          position: position,
          lines: lines,
          bot: _customBot,
          random: math.Random(seed),
        )!;
        expect(choice.blunderInjected, isTrue);
        expect(choice.moveUci, isNot('e2e4'));
        expect(choice.multipvIndex, inInclusiveRange(2, 3));
        expect(choice.scoreCp, lessThan(100));
        expect(position.isLegal(Move.parse(choice.moveUci)!), isTrue);
      }
    });

    test('never injects a blunder when the bot is already lost', () {
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final lines = [
        pvLine(1, 'e2e4', -500),
        pvLine(2, 'd2d4', -650),
        pvLine(3, 'g1f3', -700),
      ];
      for (var seed = 0; seed < 5; seed++) {
        final choice = BotEngine.chooseMove(
          position: position,
          lines: lines,
          bot: _customBot,
          random: math.Random(seed),
        )!;
        expect(choice.blunderInjected, isFalse);
        expect(choice.moveUci, isIn(['e2e4', 'd2d4', 'g1f3']));
      }
    });

    test('ignores illegal, duplicate and malformed PV moves', () {
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final lines = [
        pvLine(1, 'e2e5', 100), // illegal
        pvLine(2, 'zzzz', 90), // malformed
        pvLine(3, 'e2e4', 30),
        pvLine(4, 'e2e4', 25), // duplicate
      ];
      final choice = BotEngine.chooseMove(position: position, lines: lines, bot: _customBot)!;
      // Only one legal unique candidate remains, despite the 100% blunder rate.
      expect(choice.moveUci, 'e2e4');
      expect(choice.san, 'e4');
      expect(choice.blunderInjected, isFalse);
      expect(choice.multipvIndex, 3);

      expect(BotEngine.chooseMove(position: position, lines: const [], bot: _customBot), isNull);
      expect(
        BotEngine.chooseMove(
          position: position,
          lines: [pvLine(1, 'e2e5', 10)],
          bot: _customBot,
        ),
        isNull,
      );
    });

    test('uses the opening book lookup for bookish bots and respects book length', () {
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final seenHistories = <List<String>>[];
      BotEngine.bookLookup = (moves) {
        seenHistories.add(List<String>.from(moves));
        return ['e4', 'd4'];
      };

      final rita = BotPersonality.byId('reckless-rita');
      // Find a seed where the 85% follow-book roll succeeds.
      BotChoice? booked;
      for (var seed = 0; seed < 30 && booked == null; seed++) {
        final choice = BotEngine.chooseMove(
          position: position,
          lines: initialLines(),
          bot: rita,
          random: math.Random(seed),
        )!;
        if (choice.fromBook) booked = choice;
      }
      expect(booked, isNotNull);
      expect(booked!.moveUci, anyOf('e2e4', 'd2d4'));
      expect(booked.multipvIndex, 0);
      expect(booked.blunderInjected, isFalse);
      expect(booked.san, anyOf('e4', 'd4'));
      expect(position.isLegal(Move.parse(booked.moveUci)!), isTrue);
      expect(seenHistories, isNotEmpty);
      expect(seenHistories.first, isEmpty);

      // Reckless Rita stops using book after 2 opening plies.
      for (var seed = 0; seed < 10; seed++) {
        final choice = BotEngine.chooseMove(
          position: position,
          lines: initialLines(),
          bot: rita,
          random: math.Random(seed),
          openingMovesSan: const ['e4', 'e5'],
        )!;
        expect(choice.fromBook, isFalse);
      }

      // A lookup returning only illegal moves falls back to engine candidates.
      BotEngine.bookLookup = (moves) => ['Qh5'];
      final fallback = BotEngine.chooseMove(
        position: Chess.fromSetup(Setup.parseFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1')),
        lines: [pvLine(1, 'e1g1', 20)],
        bot: BotPersonality.byId('gambit-gus'),
        random: math.Random(0),
      )!;
      expect(fallback.moveUci, 'e1h1');
      expect(fallback.fromBook, isFalse);

      // Book lookup receives the SAN history and is not called when book is off.
      BotEngine.bookLookup = (moves) {
        seenHistories.add(List<String>.from(moves));
        return ['e5'];
      };
      final afterE4 = BotEngine.chooseMove(
        position: position,
        lines: initialLines(),
        bot: BotPersonality.byId('gambit-gus'),
        random: math.Random(1),
        openingMovesSan: const ['e4'],
      )!;
      // e5 is not a legal White move in the starting position, so it must be
      // rejected and the engine choice used.
      expect(afterE4.fromBook, isFalse);
      expect(seenHistories.last, ['e4']);
    });

    test('prefersBook=false skips the book callback entirely', () {
      var called = false;
      BotEngine.bookLookup = (moves) {
        called = true;
        return ['e4'];
      };
      final position = Chess.fromSetup(Setup.parseFen(Chess.initial.fen));
      final choice = BotEngine.chooseMove(
        position: position,
        lines: initialLines(),
        bot: _customBot,
        random: math.Random(3),
      )!;
      expect(called, isFalse);
      expect(choice.fromBook, isFalse);
    });
  });
}
