import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/stats/player_stats.dart';

ChessGame game({
  GameResult result = GameResult.whiteWins,
  Side? playerColor,
  String? openingName,
  String? openingCode,
  String source = 'local',
  String id = 'g1',
}) {
  final builder = GameBuilder()..playSan('e4');
  final built = ChessGame.fromBuilder(
    id: id,
    builder: builder,
    headers: const {'White': 'Alice', 'Black': 'Bob'},
    result: result,
    createdAt: DateTime(2026, 5, 1),
    playerColor: playerColor,
    source: source,
  );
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

void main() {
  group('GameResult helpers', () {
    test('winner, pgn, label and forSide', () {
      expect(GameResult.whiteWins.isOver, isTrue);
      expect(GameResult.draw.isOver, isTrue);
      expect(GameResult.ongoing.isOver, isFalse);
      expect(GameResult.whiteWins.winner, Side.white);
      expect(GameResult.blackWins.winner, Side.black);
      expect(GameResult.draw.winner, isNull);
      expect(GameResult.ongoing.winner, isNull);
      expect(GameResult.whiteWins.pgn, '1-0');
      expect(GameResult.blackWins.pgn, '0-1');
      expect(GameResult.draw.pgn, '1/2-1/2');
      expect(GameResult.ongoing.pgn, '*');
      expect(GameResult.whiteWins.label, 'White wins');
      expect(GameResult.blackWins.label, 'Black wins');
      expect(GameResult.draw.label, 'Draw');
      expect(GameResult.ongoing.label, 'In progress');
      expect(GameResult.fromPgn('1-0'), GameResult.whiteWins);
      expect(GameResult.fromPgn('0-1'), GameResult.blackWins);
      expect(GameResult.fromPgn('1/2-1/2'), GameResult.draw);
      expect(GameResult.fromPgn('½-½'), GameResult.draw);
      expect(GameResult.fromPgn('*'), GameResult.ongoing);
      expect(GameResult.fromPgn(null), GameResult.ongoing);
      expect(GameResult.whiteWins.forSide(Side.white), GameResult.whiteWins);
      expect(GameResult.whiteWins.forSide(Side.black), GameResult.blackWins);
      expect(GameResult.draw.forSide(Side.black), GameResult.draw);
      expect(GameResult.ongoing.forSide(Side.white), GameResult.ongoing);
    });
  });

  group('PlayerStats recording', () {
    test('defaults are empty', () {
      const stats = PlayerStats();
      expect(stats.rating, 1200);
      expect(stats.peakRating, 1200);
      expect(stats.gamesPlayed, 0);
      expect(stats.winRate, 0);
      expect(stats.puzzleSuccessRate, 0);
      expect(stats.averageAccuracy, 0);
      expect(stats.recentAccuracy(), 0);
      expect(stats.topOpenings, isEmpty);
      expect(stats.streakAt(DateTime(2026, 1, 1)), 0);
      expect(stats.recentDays(DateTime(2026, 1, 1), days: 3).every((d) => !d.active), isTrue);
    });

    test('records wins, losses, draws and updates rating with K=32 then K=24', () {
      final now = DateTime(2026, 5, 10, 12);
      var stats = const PlayerStats();
      // Win vs equal opponent: +16 at K=32.
      stats = stats.recordGame(
        game: game(playerColor: Side.white),
        now: now,
        playerSide: Side.white,
        botElo: 1200,
      );
      expect(stats.rating, 1216);
      expect(stats.peakRating, 1216);
      expect(stats.gamesPlayed, 1);
      expect(stats.wins, 1);
      expect(stats.losses, 0);
      expect(stats.draws, 0);
      expect(stats.winRate, 100);
      expect(stats.ratingHistory.single.rating, 1216);
      expect(stats.ratingHistory.single.date, now);
      expect(stats.currentStreak, 1);
      expect(stats.longestStreak, 1);
      expect(stats.lastActiveDay, '2026-05-10');
      expect(stats.activeDays, ['2026-05-10']);

      // Loss vs equal (current rating) opponent: -16.
      stats = stats.recordGame(
        game: game(result: GameResult.blackWins, playerColor: Side.white),
        now: now,
        botElo: 1216,
      );
      expect(stats.rating, 1200);
      expect(stats.peakRating, 1216);
      expect(stats.gamesPlayed, 2);
      expect(stats.losses, 1);
      expect(stats.winRate, 50);

      // Draw vs equal: no change.
      stats = stats.recordGame(
        game: game(result: GameResult.draw, playerColor: Side.black),
        now: now,
        playerSide: Side.black,
        botElo: 1200,
      );
      expect(stats.rating, 1200);
      expect(stats.draws, 1);
      expect(stats.gamesPlayed, 3);
      // Same day activity does not extend the streak.
      expect(stats.currentStreak, 1);

      // K drop after 10 games: a win vs equal is +12.
      final veteran = const PlayerStats(gamesPlayed: 10, rating: 1200, peakRating: 1200);
      final afterVeteranWin = veteran.recordGame(
        game: game(playerColor: Side.white),
        now: now,
        botElo: 1200,
      );
      expect(afterVeteranWin.rating, 1212);
      // Games 10th (index 9) still uses K=32.
      final rookie = const PlayerStats(gamesPlayed: 9, rating: 1200);
      final afterRookieWin = rookie.recordGame(
        game: game(playerColor: Side.white),
        now: now,
        botElo: 1200,
      );
      expect(afterRookieWin.rating, 1216);
    });

    test('rating is computed against the bot Elo with the Elo expectation', () {
      const start = PlayerStats(rating: 1200, gamesPlayed: 20);
      final expected = 1 / (1 + math.pow(10, (1600 - 1200) / 400));
      final expectedDelta = (24 * (1 - expected)).round();
      final updated = start.recordGame(
        game: game(playerColor: Side.white),
        now: DateTime(2026, 5, 10),
        botElo: 1600,
      );
      expect(updated.rating, 1200 + expectedDelta);
      expect(updated.rating, greaterThan(1212), reason: 'underdog gains more than vs equal');

      // Without botElo the opponent is assumed to be the player's rating.
      final even = start.recordGame(
        game: game(playerColor: Side.white),
        now: DateTime(2026, 5, 10),
      );
      expect(even.rating, 1212);

      // Rating floor at 100.
      final floor = const PlayerStats(rating: 100, gamesPlayed: 20).recordGame(
        game: game(result: GameResult.blackWins, playerColor: Side.white),
        now: DateTime(2026, 5, 10),
        botElo: 100,
      );
      expect(floor.rating, 100);
    });

    test('uses the game playerColor when playerSide is omitted and ignores invalid games', () {
      final started = const PlayerStats();
      final now = DateTime(2026, 5, 10);
      // Ongoing game is ignored.
      expect(
        started.recordGame(game: game(result: GameResult.ongoing, playerColor: Side.white), now: now).gamesPlayed,
        0,
      );
      // No player colour at all.
      expect(started.recordGame(game: game(), now: now).gamesPlayed, 0);
      // Black player wins when White's result is blackWins.
      final blackWin = started.recordGame(
        game: game(result: GameResult.blackWins, playerColor: Side.black),
        now: now,
        botElo: 1200,
      );
      expect(blackWin.wins, 1);
      expect(blackWin.rating, 1216);
      // Black player loses when White wins.
      final blackLoss = started.recordGame(
        game: game(result: GameResult.whiteWins, playerColor: Side.black),
        now: now,
        botElo: 1200,
      );
      expect(blackLoss.losses, 1);
      expect(blackLoss.rating, 1184);
    });

    test('accuracy samples are stored, clamped, deduped and averaged', () {
      final now = DateTime(2026, 5, 10, 18);
      var stats = const PlayerStats();
      stats = stats.recordGame(
        game: game(playerColor: Side.white, id: 'g1'),
        now: now,
        accuracy: 150,
      );
      expect(stats.reviewedGames, 1);
      expect(stats.accuracyHistory.single.accuracy, 100);
      expect(stats.accuracyHistory.single.gameId, 'g1');
      expect(stats.averageAccuracy, 100);
      expect(stats.recentAccuracy(), 100);

      // Same game reviewed again is not double-counted.
      final again = stats.recordAccuracy(gameId: 'g1', accuracy: 10, now: now);
      expect(identical(again, stats), isTrue);

      stats = stats.recordAccuracy(gameId: 'g2', accuracy: 60, now: now.add(const Duration(days: 1)));
      expect(stats.accuracyHistory, hasLength(2));
      expect(stats.reviewedGames, 2);
      expect(stats.averageAccuracy, 80);
      expect(stats.recentAccuracy(1), 60);
      expect(stats.recentAccuracy(10), 80);

      // Negative accuracy is clamped.
      stats = stats.recordAccuracy(gameId: 'g3', accuracy: -5, now: now.add(const Duration(days: 2)));
      expect(stats.accuracyHistory.last.accuracy, 0);

      // A game recorded with accuracy already counts as reviewed and deduping
      // applies to later recordAccuracy calls for that game id.
      expect(stats.accuracyHistory.any((p) => p.gameId == 'g1'), isTrue);
      // History is capped at 200 samples (oldest dropped).
      var capped = const PlayerStats();
      for (var i = 0; i < 205; i++) {
        capped = capped.recordAccuracy(
          gameId: 'cap-$i',
          accuracy: i.toDouble(),
          now: now,
        );
      }
      expect(capped.accuracyHistory, hasLength(200));
      expect(capped.accuracyHistory.first.gameId, 'cap-5');
      expect(capped.accuracyHistory.last.gameId, 'cap-204');
    });

    test('puzzle attempts update success rate and streaks', () {
      final now = DateTime(2026, 5, 10);
      var stats = const PlayerStats();
      stats = stats.recordPuzzle(correct: true, now: now);
      expect(stats.puzzlesAttempted, 1);
      expect(stats.puzzlesSolved, 1);
      expect(stats.puzzleSuccessRate, 100);
      expect(stats.puzzleStreak, 1);
      expect(stats.bestPuzzleStreak, 1);

      stats = stats.recordPuzzle(correct: true, now: now);
      expect(stats.puzzleStreak, 2);
      expect(stats.bestPuzzleStreak, 2);

      stats = stats.recordPuzzle(correct: false, now: now);
      expect(stats.puzzleStreak, 0);
      expect(stats.bestPuzzleStreak, 2);
      expect(stats.puzzlesAttempted, 3);
      expect(stats.puzzlesSolved, 2);
      expect(stats.puzzleSuccessRate, closeTo(66.666, 0.01));

      stats = stats.recordPuzzle(correct: true, now: now);
      expect(stats.puzzleStreak, 1);
      expect(stats.bestPuzzleStreak, 2);
      expect(stats.puzzlesAttempted, 4);
      expect(stats.puzzlesSolved, 3);
    });

    test('tracks openings for local games with names and codes', () {
      final now = DateTime(2026, 5, 10);
      var stats = const PlayerStats();
      stats = stats.recordGame(
        game: game(
          playerColor: Side.white,
          openingName: 'Italian Game',
          openingCode: 'C50',
        ),
        now: now,
        playerSide: Side.white,
      );
      stats = stats.recordGame(
        game: game(
          result: GameResult.blackWins,
          playerColor: Side.black,
          openingName: 'Italian Game',
          openingCode: 'C50',
        ),
        now: now,
        playerSide: Side.black,
      );
      stats = stats.recordGame(
        game: game(
          result: GameResult.draw,
          playerColor: Side.black,
          openingName: 'Sicilian Defense',
          openingCode: 'B20',
        ),
        now: now,
        playerSide: Side.black,
      );
      // Imported games do not count towards local opening stats.
      stats = stats.recordGame(
        game: game(
          playerColor: Side.white,
          openingName: 'French Defense',
          openingCode: 'C00',
          source: 'pgn',
        ),
        now: now,
        playerSide: Side.white,
      );
      expect(stats.openingCounts, {'Italian Game': 2, 'Sicilian Defense': 1});
      expect(stats.openingPoints['Italian Game'], 2.0, reason: 'win + win as Black');
      expect(stats.openingPoints['Sicilian Defense'], 0.5);
      expect(stats.openingCodes, {'Italian Game': 'C50', 'Sicilian Defense': 'B20'});

      final top = stats.topOpenings;
      expect(top, hasLength(2));
      expect(top.first.name, 'Italian Game');
      expect(top.first.code, 'C50');
      expect(top.first.games, 2);
      expect(top.first.score, 2.0);
      expect(top.first.percentage, 100);
      expect(top.last.percentage, 50);
      expect(const OpeningStat(name: 'x', code: null, games: 0, score: 0).percentage, 0);
    });

    test('topOpenings sorts by games then name and limits to five', () {
      const stats = PlayerStats(
        openingCounts: {
          'B opening': 2,
          'A opening': 2,
          'C opening': 5,
          'D opening': 1,
          'E opening': 3,
          'F opening': 4,
        },
        openingPoints: {'C opening': 3},
        openingCodes: {'C opening': 'C00'},
      );
      final top = stats.topOpenings;
      expect(top.map((o) => o.name).toList(), [
        'C opening',
        'F opening',
        'E opening',
        'A opening',
        'B opening',
      ]);
      expect(top.first.score, 3);
      expect(top.last.score, 0);
      expect(top.last.code, isNull);
    });

    test('rating history is capped at 200 points', () {
      var stats = const PlayerStats();
      for (var i = 0; i < 205; i++) {
        stats = stats.recordGame(
          game: game(result: GameResult.draw, playerColor: Side.white, id: 'g$i'),
          now: DateTime(2026, 1, 1).add(Duration(days: i)),
          playerSide: Side.white,
        );
      }
      expect(stats.ratingHistory, hasLength(200));
      expect(stats.ratingHistory.first.date, DateTime(2026, 1, 1).add(const Duration(days: 5)));
    });
  });

  group('PlayerStats streaks and calendar', () {
    test('recordActivity maintains current and longest streaks', () {
      final day1 = DateTime(2026, 3, 1, 9);
      var stats = const PlayerStats();
      stats = stats.recordActivity(day1);
      expect(stats.currentStreak, 1);
      expect(stats.longestStreak, 1);
      expect(stats.lastActiveDay, '2026-03-01');
      expect(stats.activeDays, ['2026-03-01']);

      // Same day again is a no-op.
      final same = stats.recordActivity(DateTime(2026, 3, 1, 22));
      expect(identical(same, stats), isTrue);

      // Next day extends.
      stats = stats.recordActivity(DateTime(2026, 3, 2, 8));
      expect(stats.currentStreak, 2);
      expect(stats.longestStreak, 2);
      stats = stats.recordActivity(DateTime(2026, 3, 3, 8));
      expect(stats.currentStreak, 3);
      expect(stats.activeDays, ['2026-03-01', '2026-03-02', '2026-03-03']);

      // A gap resets the current streak but keeps the longest.
      stats = stats.recordActivity(DateTime(2026, 3, 6, 8));
      expect(stats.currentStreak, 1);
      expect(stats.longestStreak, 3);
      expect(stats.activeDays, hasLength(4));

      // Activities of any type extend the streak.
      stats = stats.recordPuzzle(correct: true, now: DateTime(2026, 3, 7, 8));
      expect(stats.currentStreak, 2);
      expect(stats.longestStreak, 3);
      stats = stats.recordAccuracy(gameId: 'gx', accuracy: 80, now: DateTime(2026, 3, 8, 8));
      expect(stats.currentStreak, 3);
      stats = stats.recordGame(
        game: game(result: GameResult.draw, playerColor: Side.white),
        now: DateTime(2026, 3, 9, 8),
      );
      expect(stats.currentStreak, 4);
      expect(stats.longestStreak, 4);
    });

    test('streakAt breaks after a missed day', () {
      final stats = const PlayerStats().recordActivity(DateTime(2026, 3, 10, 9));
      expect(stats.streakAt(DateTime(2026, 3, 10, 23)), 1);
      expect(stats.streakAt(DateTime(2026, 3, 11, 1)), 1, reason: 'yesterday still counts');
      expect(stats.streakAt(DateTime(2026, 3, 12, 1)), 0);
      expect(const PlayerStats(lastActiveDay: 'garbage').streakAt(DateTime(2026, 3, 12)), 0);
    });

    test('recentDays returns a window ending today', () {
      var stats = const PlayerStats();
      stats = stats.recordActivity(DateTime(2026, 4, 1, 10));
      stats = stats.recordActivity(DateTime(2026, 4, 3, 10));
      stats = stats.recordActivity(DateTime(2026, 4, 4, 10));
      final now = DateTime(2026, 4, 5, 15);
      final recent = stats.recentDays(now, days: 5);
      expect(recent, hasLength(5));
      expect(recent.map((d) => d.day).toList(), [
        DateTime(2026, 4, 1),
        DateTime(2026, 4, 2),
        DateTime(2026, 4, 3),
        DateTime(2026, 4, 4),
        DateTime(2026, 4, 5),
      ]);
      expect(recent.map((d) => d.active).toList(), [true, false, true, true, false]);
      expect(stats.activeOn(DateTime(2026, 4, 2, 23)), isFalse);
      expect(stats.activeOn(DateTime(2026, 4, 3, 0)), isTrue);
      expect(stats.recentDays(now), hasLength(7));
      final week = stats.recentDays(now);
      expect(week.last.day, DateTime(2026, 4, 5));
      expect(week.first.day, DateTime(2026, 3, 30));
    });

    test('activeDays is capped at 800 entries', () {
      var stats = const PlayerStats();
      final start = DateTime(2020, 1, 1);
      for (var i = 0; i < 805; i++) {
        stats = stats.recordActivity(start.add(Duration(days: i)));
      }
      expect(stats.activeDays, hasLength(800));
      expect(stats.activeDays.first, PlayerStats.dayKey(start.add(const Duration(days: 5))));
    });

    test('dayKey zero-pads local dates', () {
      expect(PlayerStats.dayKey(DateTime(2026, 1, 2, 3, 4)), '2026-01-02');
      expect(PlayerStats.dayKey(DateTime(2026, 12, 31)), '2026-12-31');
    });
  });

  group('PlayerStats JSON', () {
    test('round-trips all fields', () {
      final now = DateTime(2026, 5, 10, 12);
      var stats = const PlayerStats().recordGame(
        game: game(
          playerColor: Side.white,
          openingName: 'Italian Game',
          openingCode: 'C50',
          id: 'g1',
        ),
        now: now,
        accuracy: 87.5,
      );
      stats = stats.recordPuzzle(correct: true, now: now.add(const Duration(days: 1)));
      final json = stats.toJson();
      expect(json['v'], 1);
      final back = PlayerStats.fromJson(json);
      expect(back.rating, stats.rating);
      expect(back.peakRating, stats.peakRating);
      expect(back.gamesPlayed, stats.gamesPlayed);
      expect(back.wins, stats.wins);
      expect(back.losses, stats.losses);
      expect(back.draws, stats.draws);
      expect(back.puzzlesAttempted, stats.puzzlesAttempted);
      expect(back.puzzlesSolved, stats.puzzlesSolved);
      expect(back.puzzleStreak, stats.puzzleStreak);
      expect(back.bestPuzzleStreak, stats.bestPuzzleStreak);
      expect(back.currentStreak, stats.currentStreak);
      expect(back.longestStreak, stats.longestStreak);
      expect(back.lastActiveDay, stats.lastActiveDay);
      expect(back.activeDays, stats.activeDays);
      expect(back.reviewedGames, stats.reviewedGames);
      expect(back.ratingHistory, hasLength(1));
      expect(back.ratingHistory.single.rating, stats.rating);
      expect(back.ratingHistory.single.date.toUtc(), now.toUtc());
      expect(back.accuracyHistory, hasLength(1));
      expect(back.accuracyHistory.single.accuracy, 87.5);
      expect(back.accuracyHistory.single.gameId, 'g1');
      expect(back.openingCounts, stats.openingCounts);
      expect(back.openingPoints, stats.openingPoints);
      expect(back.openingCodes, stats.openingCodes);
    });

    test('fromJson tolerates a minimal or partial document', () {
      final empty = PlayerStats.fromJson(const {});
      expect(empty.rating, 1200);
      expect(empty.gamesPlayed, 0);
      expect(empty.activeDays, isEmpty);
      expect(empty.ratingHistory, isEmpty);
      expect(empty.accuracyHistory, isEmpty);
      expect(empty.openingCounts, isEmpty);
      expect(empty.lastActiveDay, isNull);

      final partial = PlayerStats.fromJson({
        'rating': 1500,
        'wins': 3,
        'lastActiveDay': '2026-01-01',
        'activeDays': ['2026-01-01'],
        'openingPoints': {'Italian': 2},
      });
      expect(partial.rating, 1500);
      expect(partial.wins, 3);
      expect(partial.peakRating, 1200);
      expect(partial.lastActiveDay, '2026-01-01');
      expect(partial.openingPoints, {'Italian': 2.0});
      expect(partial.openingCodes, isEmpty);
    });

    test('point JSON handles missing and malformed fields', () {
      final rp = RatingPoint(date: DateTime.utc(2026, 2, 3, 4), rating: 1350);
      final rpBack = RatingPoint.fromJson(rp.toJson());
      expect(rpBack.rating, 1350);
      expect(rpBack.date.toUtc(), DateTime.utc(2026, 2, 3, 4));
      final rpEmpty = RatingPoint.fromJson(const {});
      expect(rpEmpty.rating, 1200);
      expect(rpEmpty.date, isA<DateTime>());

      final ap = AccuracyPoint(
        date: DateTime.utc(2026, 2, 3, 4),
        accuracy: 75.5,
        gameId: 'g9',
      );
      final apBack = AccuracyPoint.fromJson(ap.toJson());
      expect(apBack.accuracy, 75.5);
      expect(apBack.gameId, 'g9');
      expect(apBack.date.toUtc(), DateTime.utc(2026, 2, 3, 4));
      final apEmpty = AccuracyPoint.fromJson(const {});
      expect(apEmpty.accuracy, 0);
      expect(apEmpty.gameId, '');
      expect(apEmpty.date, isA<DateTime>());
    });
  });
}
