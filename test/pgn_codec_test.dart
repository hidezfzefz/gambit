import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/data/import/pgn_codec.dart';
import 'package:gambit/domain/chess/chess_game.dart';

ChessGame buildGame(
  List<String> sans, {
  String? startFen,
  GameResult result = GameResult.whiteWins,
  Map<String, String> headers = const {},
  String id = 'g1',
  DateTime? createdAt,
}) {
  final builder = GameBuilder(startFen: startFen);
  for (final san in sans) {
    expect(builder.playSan(san), isNotNull, reason: 'illegal test SAN $san');
  }
  return ChessGame.fromBuilder(
    id: id,
    builder: builder,
    headers: {'White': 'Alice', 'Black': 'Bob', ...headers},
    result: result,
    createdAt: createdAt ?? DateTime.utc(2026, 3, 4, 5, 6, 7),
  );
}

void main() {
  group('PgnCodec.parseMany', () {
    test('empty input reports an error', () {
      final result = PgnCodec.parseMany('   \n ');
      expect(result.games, isEmpty);
      expect(result.hasGames, isFalse);
      expect(result.errors, ['The PGN is empty.']);
    });

    test('parses a simple game with headers and moves', () {
      const pgn = '''
[Event "Casual Game"]
[Site "https://lichess.org/abc123"]
[Date "2024.05.06"]
[Round "3"]
[White "Magnus"]
[Black "Hikaru"]
[Result "1-0"]
[WhiteElo "2830"]
[BlackElo "2780"]
[ECO "C20"]

1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.errors, isEmpty);
      expect(result.games, hasLength(1));
      final game = result.games.single;
      expect(game.headers['White'], 'Magnus');
      expect(game.headers['Black'], 'Hikaru');
      expect(game.headers['WhiteElo'], '2830');
      expect(game.headers['Event'], 'Casual Game');
      expect(game.result, GameResult.whiteWins, reason: 'header result wins');
      expect(game.moves.map((m) => m.san).toList(), ['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#']);
      expect(game.moves.last.uci, 'h5f7');
      expect(game.startFen, Chess.initial.fen);
      expect(game.openingCode, 'C20');
      expect(game.source, 'pgn');
      expect(game.url, 'https://lichess.org/abc123');
      expect(game.positions(), hasLength(8));
      expect(game.id, startsWith('imp_'));
      // Stable ID for identical input.
      expect(PgnCodec.parseMany(pgn).games.single.id, game.id);
      // Date without time is parsed to local midnight of that day.
      expect(game.createdAt.year, 2024);
      expect(game.createdAt.month, 5);
      expect(game.createdAt.day, 6);
    });

    test('strips comments, NAGs, annotations and variations', () {
      const pgn = r'''
[White "A"]
[Black "B"]
[Result "*"]

1. e4! {Best by test} e5 $1 2. Nf3 (2. Bc4 Nf6) 2... Nc6?! 3. Bb5 {[%eval 0.3]} a6 *
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.errors, isEmpty);
      final game = result.games.single;
      expect(game.moves.map((m) => m.san).toList(), ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6']);
      expect(game.result, GameResult.ongoing);
    });

    test('parses multiple games and skips invalid ones with an error', () {
      const pgn = '''
[Event "One"]
[White "A"]
[Black "B"]
[Result "1-0"]

1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# 1-0

[Event "Broken"]
[White "C"]
[Black "D"]
[Result "*"]

1. e4 e5 2. Ke3 Nc6 *

[Event "Two"]
[White "E"]
[Black "F"]
[Result "1/2-1/2"]

1. d4 d5 2. c4 e6 1/2-1/2
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.games, hasLength(2));
      expect(result.errors, hasLength(1));
      expect(result.errors.single, startsWith('Game 2:'));
      expect(result.errors.single, contains('Illegal move'));
      expect(result.games[0].headers['Event'], 'One');
      expect(result.games[1].headers['Event'], 'Two');
      expect(result.games[1].moves.map((m) => m.san).toList(), ['d4', 'd5', 'c4', 'e6']);
      expect(result.games[1].result, GameResult.draw);
    });

    test('parseOne returns the first game or throws', () {
      final ok = PgnCodec.parseOne('[White "A"]\n[Black "B"]\n[Result "*"]\n\n1. e4 *');
      expect(ok.moves.single.san, 'e4');
      expect(
        () => PgnCodec.parseOne('1. e5 Ke3 *'),
        throwsA(isA<FormatException>()),
      );
      expect(() => PgnCodec.parseOne(''), throwsA(isA<FormatException>()));
    });

    test('supports games starting from a FEN header, including black to move', () {
      const fen = 'r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 12';
      const pgn = '''
[SetUp "1"]
[FEN "$fen"]
[White "A"]
[Black "B"]
[Result "*"]

12... O-O-O 13. O-O *
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.errors, isEmpty);
      final game = result.games.single;
      expect(game.startFen, fen);
      expect(game.moves.map((m) => m.uci).toList(), ['e8a8', 'e1h1']);
      expect(game.positions(), hasLength(3));
    });

    test('rejects an invalid FEN header without aborting other games', () {
      const pgn = '''
[SetUp "1"]
[FEN "not a real fen"]
[White "A"]
[Black "B"]
[Result "*"]

1. e4 *

[White "C"]
[Black "D"]
[Result "*"]

1. e4 e5 *
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.games, hasLength(1));
      expect(result.errors, hasLength(1));
      expect(result.errors.single, contains('Game 1'));
      expect(result.errors.single, contains('Invalid FEN header'));
    });

    test('reads clock comments into per-move clockAfter and spent time', () {
      const pgn = '''
[Event "Blitz"]
[White "A"]
[Black "B"]
[Result "*"]
[TimeControl "180+2"]

1. e4 {[%clk 0:02:58]} e5 {[%clk 0:03:01]} 2. Nf3 {[%clk 0:02:55]} *
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.errors, isEmpty);
      final game = result.games.single;
      expect(game.timeControl, isNotNull);
      expect(game.timeControl!.initialSeconds, 180);
      expect(game.timeControl!.incrementSeconds, 2);
      final m0 = game.moves[0];
      final m1 = game.moves[1];
      final m2 = game.moves[2];
      expect(m0.clockAfter, const Duration(minutes: 2, seconds: 58));
      expect(m0.spent, const Duration(seconds: 4));
      expect(m1.clockAfter, const Duration(minutes: 3, seconds: 1));
      expect(m1.spent, const Duration(seconds: 1));
      expect(m2.clockAfter, const Duration(minutes: 2, seconds: 55));
      // White's clock before move 3 is 2:58 + 2s increment = 3:00.
      expect(m2.spent, const Duration(seconds: 5));
    });

    test('derives the result from the board when the PGN says *', () {
      const pgn = '''
[White "A"]
[Black "B"]
[Result "*"]

1. e4 e5 2. Bc4 Nc6 3. Qh5 Nf6 4. Qxf7# *
''';
      final result = PgnCodec.parseMany(pgn);
      expect(result.errors, isEmpty);
      expect(result.games.single.result, GameResult.whiteWins);
    });

    test('fills in missing standard headers', () {
      final result = PgnCodec.parseMany('1. e4 e5 *');
      expect(result.errors, isEmpty);
      final game = result.games.single;
      expect(game.headers['Event'], 'Imported game');
      expect(game.headers['White'], 'White');
      expect(game.headers['Black'], 'Black');
      expect(game.headers['Result'], '*');
    });

    test('garbage input never throws', () {
      final result = PgnCodec.parseMany('%%% not pgn %%%');
      expect(result.games, isEmpty);
      expect(result.errors, isNotEmpty);
    });
  });

  group('PgnCodec.write', () {
    test('writes headers and movetext and round-trips', () {
      final game = buildGame(
        ['e4', 'e5', 'Qh5', 'Nc6', 'Bc4', 'Nf6', 'Qxf7#'],
        headers: const {
          'Event': 'Gambit blitz',
          'White': 'Alice "The Great"',
          'Black': 'Bob\\Jr',
          'WhiteElo': '1500',
          'BlackElo': '1600',
          'ECO': 'C20',
          'Opening': 'Bishop\'s Opening',
        },
        result: GameResult.whiteWins,
        createdAt: DateTime.utc(2025, 11, 9, 8, 7, 6),
      );
      game.headers['Site'] = 'Gambit (offline)';
      final pgn = PgnCodec.write(game);

      expect(pgn, contains('[Event "Gambit blitz"]'));
      expect(pgn, contains('[White "Alice \\"The Great\\""]'));
      expect(pgn, contains('[Black "Bob\\\\Jr"]'));
      expect(pgn, contains('[WhiteElo "1500"]'));
      expect(pgn, contains('[Result "1-0"]'));
      expect(pgn, contains('[ECO "C20"]'));
      expect(pgn, contains('1. e4 e5 2. Qh5 Nc6 3. Bc4 Nf6 4. Qxf7# 1-0'));
      expect(pgn, endsWith('\n'));

      final parsed = PgnCodec.parseOne(pgn);
      expect(parsed.headers['White'], 'Alice "The Great"');
      expect(parsed.headers['Black'], 'Bob\\Jr');
      expect(parsed.headers['WhiteElo'], '1500');
      expect(parsed.headers['ECO'], 'C20');
      expect(parsed.moves.map((m) => m.san).toList(), game.moves.map((m) => m.san).toList());
      expect(parsed.result, GameResult.whiteWins);
      expect(parsed.startFen, Chess.initial.fen);
    });

    test('writes clock comments and can omit them', () {
      final builder = GameBuilder();
      builder.playSan('e4', spent: const Duration(seconds: 3), clockAfter: const Duration(minutes: 2, seconds: 58));
      builder.playSan('e5', clockAfter: const Duration(minutes: 3, seconds: 1));
      final game = ChessGame.fromBuilder(
        id: 'clock',
        builder: builder,
        headers: const {'White': 'A', 'Black': 'B'},
        result: GameResult.ongoing,
        createdAt: DateTime.utc(2025, 1, 1),
        timeControl: TimeControl.blitz3_2,
      );
      final withClocks = PgnCodec.write(game);
      expect(withClocks, contains('1. e4 {[%clk 0:02:58]} e5 {[%clk 0:03:01]} *'));
      final without = PgnCodec.write(game, includeClocks: false);
      expect(without, isNot(contains('[%clk')));
      expect(without, contains('1. e4 e5 *'));
      final roundTripped = PgnCodec.parseOne(withClocks);
      expect(roundTripped.moves[0].clockAfter, const Duration(minutes: 2, seconds: 58));
      expect(roundTripped.moves[0].spent, const Duration(seconds: 4));
      expect(roundTripped.timeControl?.pgn, '180+2');
    });

    test('writes a FEN setup, including black-to-move numbering', () {
      const fen = 'r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 12';
      final game = buildGame(
        ['O-O-O', 'O-O'],
        startFen: fen,
        result: GameResult.ongoing,
      );
      final pgn = PgnCodec.write(game);
      expect(pgn, contains('[SetUp "1"]'));
      expect(pgn, contains('[FEN "$fen"]'));
      expect(pgn, contains('12... O-O-O 13. O-O *'));
      final parsed = PgnCodec.parseOne(pgn);
      expect(parsed.startFen, fen);
      expect(parsed.moves.map((m) => m.uci).toList(), ['e8a8', 'e1h1']);
    });

    test('wraps long movetext at 80 columns', () {
      final sans = <String>[];
      final builder = GameBuilder();
      // A long legal sequence of knight shuffles.
      for (var i = 0; i < 30; i++) {
        final cycle = i.isEven ? ['Nf3', 'Nf6', 'Ng1', 'Ng8'] : ['Nf3', 'Nf6', 'Ng1', 'Ng8'];
        for (final san in cycle) {
          if (builder.playSan(san) == null) break;
          sans.add(san);
        }
      }
      final game = ChessGame.fromBuilder(
        id: 'long',
        builder: builder,
        headers: const {'White': 'A', 'Black': 'B'},
        result: GameResult.draw,
        createdAt: DateTime.utc(2025, 1, 1),
      );
      final pgn = PgnCodec.write(game);
      final movetext = pgn.split('\n\n').last.trim().split('\n');
      expect(movetext.length, greaterThan(1));
      for (final line in movetext) {
        expect(line.length, lessThanOrEqualTo(80));
      }
      final parsed = PgnCodec.parseOne(pgn);
      expect(parsed.moves.length, game.moves.length);
    });
  });
}
