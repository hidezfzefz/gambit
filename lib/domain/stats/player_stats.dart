import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../chess/chess_game.dart';

/// A point on the local rating graph.
class RatingPoint {
  const RatingPoint({required this.date, required this.rating});

  final DateTime date;
  final int rating;

  Map<String, dynamic> toJson() => {'date': date.toUtc().toIso8601String(), 'rating': rating};

  factory RatingPoint.fromJson(Map<String, dynamic> json) => RatingPoint(
        date: DateTime.tryParse(json['date'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        rating: (json['rating'] as num?)?.toInt() ?? 1200,
      );
}

/// One reviewed game's accuracy for the trend chart.
class AccuracyPoint {
  const AccuracyPoint({required this.date, required this.accuracy, required this.gameId});

  final DateTime date;
  final double accuracy;
  final String gameId;

  Map<String, dynamic> toJson() => {
        'date': date.toUtc().toIso8601String(),
        'accuracy': accuracy,
        'gameId': gameId,
      };

  factory AccuracyPoint.fromJson(Map<String, dynamic> json) => AccuracyPoint(
        date: DateTime.tryParse(json['date'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        accuracy: (json['accuracy'] as num?)?.toDouble() ?? 0,
        gameId: json['gameId'] as String? ?? '',
      );
}

/// Aggregated opening usage for the stats screen.
class OpeningStat {
  const OpeningStat({required this.name, required this.code, required this.games, required this.score});

  final String name;
  final String? code;
  final int games;

  /// Points scored by the player (win = 1, draw = 0.5) across [games].
  final double score;

  double get percentage => games == 0 ? 0 : (score / games * 100);
}

/// Local player profile and long-term statistics.
///
/// Everything is computed offline from games played on this device. The Elo
/// number is a local estimate: bot games use the bot's nominal rating, K = 32
/// for the first 10 rated games and 24 afterwards, starting from 1200.
class PlayerStats {
  const PlayerStats({
    this.rating = 1200,
    this.peakRating = 1200,
    this.gamesPlayed = 0,
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.puzzlesAttempted = 0,
    this.puzzlesSolved = 0,
    this.puzzleStreak = 0,
    this.bestPuzzleStreak = 0,
    this.currentStreak = 0,
    this.longestStreak = 0,
    this.lastActiveDay,
    this.activeDays = const [],
    this.reviewedGames = 0,
    this.ratingHistory = const [],
    this.accuracyHistory = const [],
    this.openingCounts = const {},
    this.openingPoints = const {},
    this.openingCodes = const {},
  });

  final int rating;
  final int peakRating;
  final int gamesPlayed;
  final int wins;
  final int losses;
  final int draws;

  final int puzzlesAttempted;
  final int puzzlesSolved;
  final int puzzleStreak;
  final int bestPuzzleStreak;

  /// Consecutive days with at least one game, puzzle or review.
  final int currentStreak;
  final int longestStreak;

  /// Local date key (`yyyy-mm-dd`) of the last active day.
  final String? lastActiveDay;

  /// All active day keys, oldest first (capped at 800).
  final List<String> activeDays;
  final int reviewedGames;
  final List<RatingPoint> ratingHistory;
  final List<AccuracyPoint> accuracyHistory;

  /// Opening name -> games played.
  final Map<String, int> openingCounts;

  /// Opening name -> points scored (win 1, draw 0.5).
  final Map<String, double> openingPoints;

  /// Opening name -> ECO code.
  final Map<String, String> openingCodes;

  double get winRate => gamesPlayed == 0 ? 0 : wins / gamesPlayed * 100;

  double get puzzleSuccessRate => puzzlesAttempted == 0 ? 0 : puzzlesSolved / puzzlesAttempted * 100;

  double get averageAccuracy {
    if (accuracyHistory.isEmpty) return 0;
    return accuracyHistory.map((p) => p.accuracy).reduce((a, b) => a + b) / accuracyHistory.length;
  }

  /// The most recent accuracy average over up to [count] games.
  double recentAccuracy([int count = 10]) {
    if (accuracyHistory.isEmpty) return 0;
    final recent = accuracyHistory.length > count ? accuracyHistory.sublist(accuracyHistory.length - count) : accuracyHistory;
    return recent.map((p) => p.accuracy).reduce((a, b) => a + b) / recent.length;
  }

  /// Opening usage sorted by number of games (descending).
  List<OpeningStat> get topOpenings {
    final entries = openingCounts.entries.toList()
      ..sort((a, b) {
        final byGames = b.value.compareTo(a.value);
        return byGames != 0 ? byGames : a.key.compareTo(b.key);
      });
    return entries
        .take(5)
        .map((e) => OpeningStat(
              name: e.key,
              code: openingCodes[e.key],
              games: e.value,
              score: openingPoints[e.key] ?? 0,
            ))
        .toList(growable: false);
  }

  static String dayKey(DateTime time) {
    final local = time.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  static DateTime _dayOnly(DateTime time) {
    final local = time.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  static int _daysBetween(DateTime a, DateTime b) => _dayOnly(b).difference(_dayOnly(a)).inDays;

  PlayerStats copyWith({
    int? rating,
    int? peakRating,
    int? gamesPlayed,
    int? wins,
    int? losses,
    int? draws,
    int? puzzlesAttempted,
    int? puzzlesSolved,
    int? puzzleStreak,
    int? bestPuzzleStreak,
    int? currentStreak,
    int? longestStreak,
    String? lastActiveDay,
    List<String>? activeDays,
    int? reviewedGames,
    List<RatingPoint>? ratingHistory,
    List<AccuracyPoint>? accuracyHistory,
    Map<String, int>? openingCounts,
    Map<String, double>? openingPoints,
    Map<String, String>? openingCodes,
  }) =>
      PlayerStats(
        rating: rating ?? this.rating,
        peakRating: peakRating ?? this.peakRating,
        gamesPlayed: gamesPlayed ?? this.gamesPlayed,
        wins: wins ?? this.wins,
        losses: losses ?? this.losses,
        draws: draws ?? this.draws,
        puzzlesAttempted: puzzlesAttempted ?? this.puzzlesAttempted,
        puzzlesSolved: puzzlesSolved ?? this.puzzlesSolved,
        puzzleStreak: puzzleStreak ?? this.puzzleStreak,
        bestPuzzleStreak: bestPuzzleStreak ?? this.bestPuzzleStreak,
        currentStreak: currentStreak ?? this.currentStreak,
        longestStreak: longestStreak ?? this.longestStreak,
        lastActiveDay: lastActiveDay ?? this.lastActiveDay,
        activeDays: activeDays ?? this.activeDays,
        reviewedGames: reviewedGames ?? this.reviewedGames,
        ratingHistory: ratingHistory ?? this.ratingHistory,
        accuracyHistory: accuracyHistory ?? this.accuracyHistory,
        openingCounts: openingCounts ?? this.openingCounts,
        openingPoints: openingPoints ?? this.openingPoints,
        openingCodes: openingCodes ?? this.openingCodes,
      );

  /// Marks activity on [now]'s local day and updates streaks.
  PlayerStats recordActivity(DateTime now) {
    final key = dayKey(now);
    if (lastActiveDay == key) return this;
    var streak = 1;
    if (lastActiveDay != null) {
      final last = DateTime.tryParse(lastActiveDay!);
      if (last != null && _daysBetween(last, now) == 1) {
        streak = currentStreak + 1;
      }
    }
    final days = [...activeDays];
    if (!days.contains(key)) days.add(key);
    if (days.length > 800) days.removeRange(0, days.length - 800);
    return copyWith(
      currentStreak: streak,
      longestStreak: math.max(longestStreak, streak),
      lastActiveDay: key,
      activeDays: List.unmodifiable(days),
    );
  }

  /// Returns the streak value "as of" [now]: a streak breaks once a full day
  /// has passed with no activity.
  int streakAt(DateTime now) {
    if (lastActiveDay == null) return 0;
    final last = DateTime.tryParse(lastActiveDay!);
    if (last == null) return 0;
    final diff = _daysBetween(last, now);
    if (diff <= 1) return currentStreak;
    return 0;
  }

  /// Whether the user was active on [day] (local date).
  bool activeOn(DateTime day) => activeDays.contains(dayKey(day));

  /// The last [days] days, oldest first, with activity flags for the streak
  /// calendar / weekly bar chart.
  List<({DateTime day, bool active})> recentDays(DateTime now, {int days = 7}) {
    final today = _dayOnly(now);
    return List.generate(days, (i) {
      final d = today.subtract(Duration(days: days - 1 - i));
      return (day: d, active: activeOn(d));
    });
  }

  /// Records a finished bot game. Games without [playerSide] or with an
  /// ongoing result are ignored. Returns the updated stats.
  PlayerStats recordGame({
    required ChessGame game,
    required DateTime now,
    Side? playerSide,
    int? botElo,
    double? accuracy,
  }) {
    final side = playerSide ?? game.playerColor;
    if (side == null || !game.result.isOver) return this;

    final resultForPlayer = game.result.forSide(side);
    final score = switch (resultForPlayer) {
      GameResult.whiteWins => 1.0,
      GameResult.draw => 0.5,
      _ => 0.0,
    };
    final opponentElo = botElo ?? rating;
    final expected = 1.0 / (1.0 + math.pow(10, (opponentElo - rating) / 400));
    final k = gamesPlayed < 10 ? 32 : 24;
    final delta = (k * (score - expected)).round();
    final newRating = math.max(100, rating + delta);

    final rHistory = [...ratingHistory, RatingPoint(date: now, rating: newRating)];
    if (rHistory.length > 200) rHistory.removeRange(0, rHistory.length - 200);
    final aHistory = [...accuracyHistory];
    if (accuracy != null) {
      aHistory.add(AccuracyPoint(date: now, accuracy: accuracy.clamp(0, 100), gameId: game.id));
      if (aHistory.length > 200) aHistory.removeRange(0, aHistory.length - 200);
    }

    final counts = Map<String, int>.from(openingCounts);
    final points = Map<String, double>.from(openingPoints);
    final codes = Map<String, String>.from(openingCodes);
    if (game.openingName != null && game.openingName!.isNotEmpty && game.source == 'local') {
      final name = game.openingName!;
      counts[name] = (counts[name] ?? 0) + 1;
      points[name] = (points[name] ?? 0) + score;
      if (game.openingCode != null) codes[name] = game.openingCode!;
    }

    final base = copyWith(
      rating: newRating,
      peakRating: math.max(peakRating, newRating),
      gamesPlayed: gamesPlayed + 1,
      wins: wins + (resultForPlayer == GameResult.whiteWins ? 1 : 0),
      losses: losses + (resultForPlayer == GameResult.blackWins ? 1 : 0),
      draws: draws + (resultForPlayer == GameResult.draw ? 1 : 0),
      ratingHistory: List.unmodifiable(rHistory),
      accuracyHistory: List.unmodifiable(aHistory),
      openingCounts: Map.unmodifiable(counts),
      openingPoints: Map.unmodifiable(points),
      openingCodes: Map.unmodifiable(codes),
      reviewedGames: reviewedGames + (accuracy != null ? 1 : 0),
    );
    return base.recordActivity(now);
  }

  /// Adds an accuracy sample for a game reviewed later (after it finished).
  PlayerStats recordAccuracy({required String gameId, required double accuracy, required DateTime now}) {
    // Avoid double-counting the same game.
    if (accuracyHistory.any((p) => p.gameId == gameId)) return this;
    final list = [...accuracyHistory, AccuracyPoint(date: now, accuracy: accuracy.clamp(0, 100), gameId: gameId)];
    if (list.length > 200) list.removeRange(0, list.length - 200);
    return copyWith(
      accuracyHistory: List.unmodifiable(list),
      reviewedGames: reviewedGames + 1,
    ).recordActivity(now);
  }

  PlayerStats recordPuzzle({required bool correct, required DateTime now}) {
    final solved = puzzlesSolved + (correct ? 1 : 0);
    final streak = correct ? puzzleStreak + 1 : 0;
    return copyWith(
      puzzlesAttempted: puzzlesAttempted + 1,
      puzzlesSolved: solved,
      puzzleStreak: streak,
      bestPuzzleStreak: math.max(bestPuzzleStreak, streak),
    ).recordActivity(now);
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'rating': rating,
        'peakRating': peakRating,
        'gamesPlayed': gamesPlayed,
        'wins': wins,
        'losses': losses,
        'draws': draws,
        'puzzlesAttempted': puzzlesAttempted,
        'puzzlesSolved': puzzlesSolved,
        'puzzleStreak': puzzleStreak,
        'bestPuzzleStreak': bestPuzzleStreak,
        'currentStreak': currentStreak,
        'longestStreak': longestStreak,
        if (lastActiveDay != null) 'lastActiveDay': lastActiveDay,
        'activeDays': activeDays,
        'reviewedGames': reviewedGames,
        'ratingHistory': ratingHistory.map((p) => p.toJson()).toList(),
        'accuracyHistory': accuracyHistory.map((p) => p.toJson()).toList(),
        'openingCounts': openingCounts,
        'openingPoints': openingPoints,
        'openingCodes': openingCodes,
      };

  factory PlayerStats.fromJson(Map<String, dynamic> json) {
    Map<String, String> stringMap(Object? value) {
      final out = <String, String>{};
      (value as Map?)?.forEach((k, v) => out['$k'] = '$v');
      return out;
    }

    return PlayerStats(
      rating: (json['rating'] as num?)?.toInt() ?? 1200,
      peakRating: (json['peakRating'] as num?)?.toInt() ?? 1200,
      gamesPlayed: (json['gamesPlayed'] as num?)?.toInt() ?? 0,
      wins: (json['wins'] as num?)?.toInt() ?? 0,
      losses: (json['losses'] as num?)?.toInt() ?? 0,
      draws: (json['draws'] as num?)?.toInt() ?? 0,
      puzzlesAttempted: (json['puzzlesAttempted'] as num?)?.toInt() ?? 0,
      puzzlesSolved: (json['puzzlesSolved'] as num?)?.toInt() ?? 0,
      puzzleStreak: (json['puzzleStreak'] as num?)?.toInt() ?? 0,
      bestPuzzleStreak: (json['bestPuzzleStreak'] as num?)?.toInt() ?? 0,
      currentStreak: (json['currentStreak'] as num?)?.toInt() ?? 0,
      longestStreak: (json['longestStreak'] as num?)?.toInt() ?? 0,
      lastActiveDay: json['lastActiveDay'] as String?,
      activeDays: List.unmodifiable((json['activeDays'] as List? ?? const []).map((e) => '$e')),
      reviewedGames: (json['reviewedGames'] as num?)?.toInt() ?? 0,
      ratingHistory: List.unmodifiable((json['ratingHistory'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => RatingPoint.fromJson(Map<String, dynamic>.from(e)))),
      accuracyHistory: List.unmodifiable((json['accuracyHistory'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => AccuracyPoint.fromJson(Map<String, dynamic>.from(e)))),
      openingCounts: Map.unmodifiable({
        for (final e in (json['openingCounts'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt(),
      }),
      openingPoints: Map.unmodifiable({
        for (final e in (json['openingPoints'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toDouble(),
      }),
      openingCodes: Map.unmodifiable(stringMap(json['openingCodes'])),
    );
  }
}
