import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/openings/eco_book.dart';
import 'package:gambit/domain/openings/opening_session.dart';

void main() {
  group('EcoBook data', () {
    test('every book line replays legally from the initial position', () {
      expect(EcoBook.all, isNotEmpty);
      expect(EcoBook.all.length, greaterThanOrEqualTo(80));
      final seen = <String>{};
      for (final line in EcoBook.all) {
        expect(RegExp(r'^[A-E]\d{2}$').hasMatch(line.code), isTrue, reason: '${line.code} ${line.name}');
        expect(line.name.trim(), isNotEmpty);
        expect(line.moves, isNotEmpty, reason: line.display);
        expect(line.moves.length, greaterThanOrEqualTo(4), reason: '${line.display} is too short');
        expect(line.firstMove, line.moves.first);
        expect(line.plies, line.moves.length);
        expect(line.display, '${line.code} · ${line.name}');

        final builder = GameBuilder();
        for (var i = 0; i < line.moves.length; i++) {
          final san = line.moves[i];
          final move = builder.playSan(san);
          expect(
            move,
            isNotNull,
            reason: 'Illegal SAN "$san" at ply ${i + 1} of ${line.code} ${line.name}: ${builder.position.fen}',
          );
        }
        // No duplicate identical move lists (codes/names may repeat).
        expect(seen.add(line.moves.join(' ')), isTrue, reason: 'Duplicate line ${line.display}');
      }
    });

    test('all opening codes are valid ECO codes and major families are included', () {
      final names = EcoBook.all.map((l) => l.name).join(' | ').toLowerCase();
      for (final family in [
        'sicilian',
        'ruy lopez',
        'french',
        'caro-kann',
        'queen\'s gambit',
        'king\'s indian',
        'nimzo-indian',
        'english',
        'grünfeld',
        'italian game',
      ]) {
        expect(names, contains(family), reason: 'missing $family');
      }
      expect(EcoBook.byName('Italian Game'), isNotNull);
      expect(EcoBook.byName('Italian Game')!.code, 'C50');
      expect(EcoBook.byName('Does Not Exist'), isNull);
    });
  });

  group('EcoBook helpers', () {
    test('normalizeSan canonicalises castles, promotions and annotations', () {
      expect(EcoBook.normalizeSan('0-0'), 'O-O');
      expect(EcoBook.normalizeSan('0-0-0+'), 'O-O-O');
      expect(EcoBook.normalizeSan('e8=Q+'), 'e8Q');
      expect(EcoBook.normalizeSan('Qh5!?'), 'Qh5');
      expect(EcoBook.normalizeSan('  Nf3  '), 'Nf3');
      expect(EcoBook.normalizeSan('Bxc6#'), 'Bxc6');
      expect(EcoBook.normalizeMoves(['0-0', 'e8=Q+!']), ['O-O', 'e8Q']);
    });

    test('isInBook accepts prefixes of book lines and rejects deviations', () {
      expect(EcoBook.isInBook(const []), isTrue);
      expect(EcoBook.isInBook(const ['e4']), isTrue);
      expect(EcoBook.isInBook(const ['e4', 'e5', 'Nf3']), isTrue);
      expect(EcoBook.isInBook(const ['e4', 'e5', 'Qh5']), isFalse);
      expect(EcoBook.isInBook(const ['e4', 'a6']), isFalse);
      expect(EcoBook.isInBook(const ['Qh5']), isFalse);
      // Check suffixes and annotations are normalised before matching.
      expect(EcoBook.isInBook(const ['e4', 'e5', 'Bc4', 'Nf6']), isTrue);
    });

    test('continuations and bookReplies expose the next moves', () {
      final afterE4 = EcoBook.continuations(const ['e4']);
      expect(afterE4, isNotEmpty);
      expect(afterE4.every((l) => l.moves.first == 'e4'), isTrue);
      final continuationsAfterE4E5 = EcoBook.continuations(const ['e4', 'e5']);
      expect(continuationsAfterE4E5, isNotEmpty);
      expect(continuationsAfterE4E5.every((l) => l.moves[1] == 'e5'), isTrue);

      final replies = EcoBook.bookReplies(const []);
      expect(replies, containsAll(['e4', 'd4', 'c4', 'Nf3']));
      expect(replies.toSet().length, replies.length, reason: 'no duplicate replies');

      final afterE4Replies = EcoBook.bookReplies(const ['e4']);
      expect(afterE4Replies, containsAll(['c5', 'e5', 'e6', 'c6', 'd5', 'Nf6']));
      expect(afterE4Replies, isNot(contains('e4')));
      expect(EcoBook.bookReplies(const ['e4', 'e5', 'Qh5']), isEmpty);
      expect(EcoBook.bookReplies(const []), contains('c4'));

      expect(EcoBook.isBookMove(const ['e4'], 'c5'), isTrue);
      expect(EcoBook.isBookMove(const ['e4'], 'a6'), isFalse);
      expect(EcoBook.isBookMove(const [], 'e4!'), isTrue);
    });

    test('match finds the deepest completed line', () {
      final italian = EcoBook.byName('Italian Game')!;
      final match = EcoBook.match(italian.moves);
      expect(match, isNotNull);
      expect(match!.line.name, 'Italian Game');
      expect(match.pliesMatched, italian.moves.length);
      expect(match.isCompleteLine, isTrue);
      expect(match.label, italian.display);

      // Adding moves after the line still reports the last known opening.
      final longer = [...italian.moves, 'h3', 'Nd4'];
      final still = EcoBook.match(longer);
      expect(still, isNotNull);
      expect(still!.line.name, 'Italian Game');
      expect(EcoBook.match(const ['e4', 'e5', 'Qh5']), isNull);
      expect(EcoBook.match(const []), isNull);

      // Deepest prefers the longest matching line when two share a prefix.
      final line = EcoBook.all.reduce((a, b) => a.plies >= b.plies ? a : b);
      expect(EcoBook.deepest(line.moves)?.moves.length, line.moves.length);
    });

    test('search filters by name and ECO code case-insensitively', () {
      final sicilians = EcoBook.search('sicilian');
      expect(sicilians, isNotEmpty);
      expect(sicilians.every((l) => l.name.toLowerCase().contains('sicilian')), isTrue);
      final b90 = EcoBook.search('B90');
      expect(b90, isNotEmpty);
      expect(b90.every((l) => l.code == 'B90'), isTrue);
      expect(EcoBook.search('b90'), b90);
      expect(EcoBook.search('  '), EcoBook.all);
      expect(EcoBook.search('zzzz'), isEmpty);
      expect(EcoBook.search('Najdorf').any((l) => l.code == 'B90'), isTrue);
    });

    test('trainingLine picks the line to train from a prefix or full line', () {
      final italian = EcoBook.byName('Italian Game')!;
      expect(EcoBook.trainingLine(italian.moves)?.display, italian.display);
      final fromPrefix = EcoBook.trainingLine(const ['e4', 'e5']);
      expect(fromPrefix, isNotNull);
      expect(fromPrefix!.moves.take(2).toList(), ['e4', 'e5']);
      expect(EcoBook.trainingLine(const ['e4', 'a6']), isNull);
    });
  });

  group('OpeningSession', () {
    test('white drill: auto-replies, flags out-of-book, retries and completes', () {
      final line = EcoBook.byName('Italian Game')!;
      final session = OpeningSession(line: line, userSide: Side.white);
      expect(session.status, OpeningDrillStatus.userTurn);
      expect(session.inBook, isTrue);
      expect(session.nextPly, 0);
      expect(session.playedSan, isEmpty);
      expect(session.totalPlies, line.moves.length);
      expect(session.totalUserMoves, line.moves.length ~/ 2);
      expect(session.solvedUserMoves, 0);
      expect(session.expectedSan, 'e4');
      expect(session.takeDirty(), isFalse);
      expect(session.isComplete, isFalse);

      // Wrong move is flagged and leaves the position untouched.
      final beforeFen = session.position.fen;
      final wrong = session.playUserSan('d4');
      expect(wrong.correct, isFalse);
      expect(wrong.status, OpeningDrillStatus.offBook);
      expect(wrong.expectedSan, 'e4');
      expect(wrong.playedSan, 'd4');
      expect(wrong.message, contains('out of book'));
      expect(session.status, OpeningDrillStatus.offBook);
      expect(session.expectedSan, isNull);
      expect(session.position.fen, beforeFen);
      expect(session.playedSan, isEmpty);
      expect(session.takeDirty(), isTrue);
      session.retry();
      expect(session.status, OpeningDrillStatus.userTurn);
      expect(session.expectedSan, 'e4');
      expect(session.takeDirty(), isFalse);

      // Illegal move is flagged differently.
      final illegal = session.playUserSan('e5');
      expect(illegal.correct, isFalse);
      expect(illegal.status, OpeningDrillStatus.offBook);
      expect(illegal.expectedSan, 'e4');
      expect(illegal.message, contains('not legal'));
      session.retry();

      // Correct move is played and the opponent replies automatically.
      final first = session.playUserSan('e4');
      expect(first.correct, isTrue);
      expect(first.playedSan, 'e4');
      expect(first.status, OpeningDrillStatus.userTurn);
      expect(first.expectedSan, 'Nf3');
      expect(session.playedSan, ['e4', 'e5']);
      expect(session.nextPly, 2);
      expect(session.solvedUserMoves, 1);
      final expectedBuilder = GameBuilder()
        ..playSan('e4')
        ..playSan('e5');
      expect(session.position.fen, expectedBuilder.position.fen);
      expect(session.inBook, isTrue);
      expect(session.takeDirty(), isTrue, reason: 'opponent auto-reply changed the board');
      expect(session.takeDirty(), isFalse);

      // Finish the rest of the line by always playing the expected SAN.
      var guard = 0;
      while (session.status != OpeningDrillStatus.completed) {
        guard++;
        expect(guard, lessThan(50));
        final expected = session.expectedSan;
        expect(expected, isNotNull);
        final feedback = session.playUserSan(expected!);
        expect(feedback.correct, isTrue, reason: 'expected $expected at ply ${session.nextPly}');
      }
      expect(session.isComplete, isTrue);
      expect(session.status, OpeningDrillStatus.completed);
      expect(session.expectedSan, isNull);
      expect(session.nextPly, line.moves.length);
      expect(session.playedSan, hasLength(line.moves.length));
      expect(session.solvedUserMoves, session.totalUserMoves);
      expect(session.inBook, isTrue);

      final afterComplete = session.playUserSan('e4');
      expect(afterComplete.correct, isFalse);
      expect(afterComplete.status, OpeningDrillStatus.completed);
      expect(afterComplete.message, contains('Line complete'));
    });

    test('black drill auto-plays White first and then expects Black replies', () {
      final line = EcoBook.byName('Italian Game')!;
      final session = OpeningSession(line: line, userSide: Side.black);
      // 1. e4 is played automatically before the user moves.
      expect(session.playedSan, ['e4']);
      expect(session.nextPly, 1);
      expect(session.status, OpeningDrillStatus.userTurn);
      expect(session.expectedSan, 'e5');
      expect(session.totalUserMoves, line.moves.length ~/ 2);
      expect(session.solvedUserMoves, 0);
      expect(session.takeDirty(), isTrue, reason: 'constructor auto-played White');
      expect(session.takeDirty(), isFalse);

      // White's second move Nf3 is auto-played after Black's e5.
      final fb = session.playUserSan('e5');
      expect(fb.correct, isTrue);
      expect(session.playedSan, ['e4', 'e5', 'Nf3']);
      expect(session.nextPly, 3);
      expect(session.expectedSan, 'Nc6');
      expect(session.solvedUserMoves, 1);
      expect(session.takeDirty(), isTrue);

      var guard = 0;
      while (session.status != OpeningDrillStatus.completed) {
        guard++;
        expect(guard, lessThan(50));
        final expected = session.expectedSan!;
        final f = session.playUserSan(expected);
        expect(f.correct, isTrue);
      }
      expect(session.isComplete, isTrue);
      expect(session.playedSan, hasLength(line.moves.length));
      expect(session.solvedUserMoves, session.totalUserMoves);
      expect(session.position.fen, isNotNull);
    });

    test('odd-length lines assign the extra White move to the correct side', () {
      final line = EcoBook.all.firstWhere((l) => l.moves.length.isOdd);
      final whiteSession = OpeningSession(line: line, userSide: Side.white);
      final blackSession = OpeningSession(line: line, userSide: Side.black);
      expect(whiteSession.totalUserMoves + blackSession.totalUserMoves, line.moves.length);
      expect(whiteSession.totalUserMoves, blackSession.totalUserMoves + 1);

      // White's last move completes the line without an opponent reply.
      var guard = 0;
      while (whiteSession.status != OpeningDrillStatus.completed) {
        guard++;
        expect(guard, lessThan(60));
        expect(whiteSession.playUserSan(whiteSession.expectedSan!).correct, isTrue);
      }
      expect(whiteSession.solvedUserMoves, whiteSession.totalUserMoves);

      // For Black, the final White move is played automatically.
      guard = 0;
      while (blackSession.status != OpeningDrillStatus.completed) {
        guard++;
        expect(guard, lessThan(60));
        final feedback = blackSession.playUserSan(blackSession.expectedSan!);
        expect(feedback.correct, isTrue);
      }
      expect(blackSession.playedSan.length, line.moves.length);
      expect(blackSession.solvedUserMoves, blackSession.totalUserMoves);
      expect(blackSession.takeDirty(), isTrue);
    });

    test('trims whitespace around SAN input', () {
      final line = EcoBook.byName('Italian Game')!;
      final session = OpeningSession(line: line, userSide: Side.white);
      final feedback1 = session.playUserSan('  e4  ');
      expect(feedback1.correct, isTrue);
      expect(session.expectedSan, 'Nf3');
    });
  });
}
