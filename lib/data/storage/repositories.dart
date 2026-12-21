import 'dart:async';

import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/exhibition/arena_ledger.dart';
import '../../domain/training/puzzle.dart';
import '../../domain/stats/player_stats.dart';
import 'json_store.dart';

/// All locally stored games, newest first.
class GameRepository {
  GameRepository(this._store);

  final JsonDocumentStore _store;
  static const String _key = 'games';

  List<ChessGame>? _cache;

  Future<List<ChessGame>> load({bool force = false}) async {
    final cached = _cache;
    if (cached != null && !force) return cached;
    final doc = await _store.read(_key);
    final games = <ChessGame>[];
    final seen = <String>{};
    if (doc != null && doc['games'] is List) {
      for (final raw in doc['games'] as List) {
        try {
          final game = ChessGame.fromJson(Map<String, dynamic>.from(raw as Map));
          // Reject records whose moves cannot be replayed (corrupt storage).
          game.positions();
          if (seen.add(game.id)) games.add(game);
        } catch (_) {
          // Skip a single corrupt record rather than losing the library.
        }
      }
    }
    games.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _cache = List.unmodifiable(games);
    return _cache!;
  }

  Future<void> _save(List<ChessGame> games) async {
    final sorted = [...games]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _cache = List.unmodifiable(sorted);
    await _store.write(_key, {
      'v': 1,
      'games': sorted.map((g) => g.toJson()).toList(),
    });
  }

  Future<void> save(ChessGame game) async {
    final games = [...await load()];
    final index = games.indexWhere((g) => g.id == game.id);
    if (index >= 0) {
      games[index] = game;
    } else {
      games.add(game);
    }
    await _save(games);
  }

  Future<void> delete(String id) async {
    final games = [...await load()]..removeWhere((g) => g.id == id);
    await _save(games);
  }

  Future<void> clear() async {
    _cache = const [];
    await _store.delete(_key);
  }

  Future<ChessGame?> byId(String id) async {
    for (final g in await load()) {
      if (g.id == id) return g;
    }
    return null;
  }
}

/// One user's result on a single puzzle.
class PuzzleAttempt {
  const PuzzleAttempt({required this.puzzleId, required this.correct, required this.at});

  final String puzzleId;
  final bool correct;
  final DateTime at;

  Map<String, dynamic> toJson() => {
        'puzzleId': puzzleId,
        'correct': correct,
        'at': at.toUtc().toIso8601String(),
      };

  factory PuzzleAttempt.fromJson(Map<String, dynamic> json) => PuzzleAttempt(
        puzzleId: json['puzzleId'] as String? ?? '',
        correct: json['correct'] as bool? ?? false,
        at: DateTime.tryParse(json['at'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      );
}

/// Stores generated puzzles, their SRS cards and a small attempt history.
class TrainingRepository {
  TrainingRepository(this._store);

  final JsonDocumentStore _store;
  static const String _key = 'training';
  static const int _maxAttempts = 300;

  List<Puzzle>? _puzzles;
  Map<String, SrsCard>? _cards;
  List<PuzzleAttempt>? _attempts;

  Future<void> load({bool force = false}) async {
    if (_puzzles != null && !force) return;
    final doc = await _store.read(_key);
    final puzzles = <Puzzle>[];
    final cards = <String, SrsCard>{};
    final attempts = <PuzzleAttempt>[];
    if (doc != null) {
      for (final raw in (doc['puzzles'] as List? ?? const [])) {
        try {
          puzzles.add(Puzzle.fromJson(Map<String, dynamic>.from(raw as Map)));
        } catch (_) {
          // Ignore corrupt puzzle entries.
        }
      }
      final rawCards = doc['srs'];
      if (rawCards is Map) {
        rawCards.forEach((key, value) {
          try {
            if (value is Map) {
              final card = SrsCard.fromJson(Map<String, dynamic>.from(value));
              cards['$key'] = card;
            }
          } catch (_) {}
        });
      }
      for (final raw in (doc['attempts'] as List? ?? const [])) {
        try {
          attempts.add(PuzzleAttempt.fromJson(Map<String, dynamic>.from(raw as Map)));
        } catch (_) {}
      }
    }
    _puzzles = List.unmodifiable(puzzles);
    _cards = cards;
    _attempts = attempts;
  }

  Future<void> _save() async {
    await _store.write(_key, {
      'v': 1,
      'puzzles': (_puzzles ?? const <Puzzle>[]).map((p) => p.toJson()).toList(),
      'srs': {for (final e in (_cards ?? const <String, SrsCard>{}).entries) e.key: e.value.toJson()},
      'attempts': (_attempts ?? const <PuzzleAttempt>[]).map((a) => a.toJson()).toList(),
    });
  }

  Future<List<Puzzle>> allPuzzles() async {
    await load();
    return _puzzles ?? const [];
  }

  Future<Puzzle?> puzzleById(String id) async {
    for (final p in await allPuzzles()) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Adds generated puzzles, skipping ones already stored by ID. Returns how
  /// many were new.
  Future<int> addPuzzles(Iterable<Puzzle> incoming) async {
    await load();
    final puzzles = [...?_puzzles];
    final ids = puzzles.map((p) => p.id).toSet();
    var added = 0;
    for (final p in incoming) {
      if (ids.add(p.id)) {
        puzzles.add(p);
        added++;
      }
    }
    if (added == 0) return 0;
    _puzzles = List.unmodifiable(puzzles);
    await _save();
    return added;
  }

  Future<Map<String, SrsCard>> cards() async {
    await load();
    return Map.unmodifiable(_cards ?? const {});
  }

  Future<SrsCard> cardFor(Puzzle puzzle, {DateTime? now}) async {
    await load();
    return _cards![puzzle.id] ?? SrsCard(puzzleId: puzzle.id, dueAt: now ?? DateTime.now());
  }

  /// Due cards sorted by due time, then newest puzzle first. New puzzles without
  /// a card are due immediately.
  Future<List<Puzzle>> duePuzzles({DateTime? now, int limit = 20, PuzzleKind? kind}) async {
    await load();
    final at = now ?? DateTime.now();
    final cards = _cards ?? const <String, SrsCard>{};
    final due = <(Puzzle, DateTime)>[];
    for (final p in _puzzles ?? const <Puzzle>[]) {
      if (kind != null && p.kind != kind) continue;
      final card = cards[p.id];
      final dueAt = card?.dueAt ?? p.createdAt;
      if (!dueAt.isAfter(at)) due.add((p, dueAt));
    }
    due.sort((a, b) {
      final byDue = a.$2.compareTo(b.$2);
      return byDue != 0 ? byDue : b.$1.createdAt.compareTo(a.$1.createdAt);
    });
    return due.take(limit).map((e) => e.$1).toList(growable: false);
  }

  /// All puzzles in a stable review order (due first).
  Future<List<Puzzle>> practiceQueue({DateTime? now, int limit = 20, PuzzleKind? kind}) async {
    await load();
    final due = await duePuzzles(now: now, limit: limit, kind: kind);
    if (due.length >= limit) return due;
    final at = now ?? DateTime.now();
    final cards = _cards ?? const <String, SrsCard>{};
    final rest = (_puzzles ?? const <Puzzle>[])
        .where((p) => (kind == null || p.kind == kind) && !due.any((d) => d.id == p.id))
        .toList()
      ..sort((a, b) {
        final aDue = cards[a.id]?.dueAt ?? at;
        final bDue = cards[b.id]?.dueAt ?? at;
        return aDue.compareTo(bDue);
      });
    return [...due, ...rest].take(limit).toList(growable: false);
  }

  /// Applies a review with explicit SM-2 quality (0–5) and persists it.
  Future<SrsCard> review(Puzzle puzzle, {required DateTime now, int? quality, bool? correct}) async {
    await load();
    final existing = _cards![puzzle.id] ?? SrsCard(puzzleId: puzzle.id, dueAt: now);
    final updated = SrsScheduler.review(existing, now: now, quality: quality, correct: correct);
    _cards![puzzle.id] = updated;
    final attempts = [...?_attempts, PuzzleAttempt(puzzleId: puzzle.id, correct: correct ?? (quality ?? 0) >= 3, at: now)];
    if (attempts.length > _maxAttempts) attempts.removeRange(0, attempts.length - _maxAttempts);
    _attempts = attempts;
    await _save();
    return updated;
  }

  /// Removes a puzzle and its card.
  Future<void> removePuzzle(String id) async {
    await load();
    final next = [...?_puzzles]..removeWhere((p) => p.id == id);
    _puzzles = List.unmodifiable(next);
    _cards?.remove(id);
    await _save();
  }

  /// Removes all puzzles from a deleted source game.
  Future<int> removeForGame(String gameId) async {
    await load();
    final before = _puzzles?.length ?? 0;
    final removed = (_puzzles ?? const <Puzzle>[]).where((p) => p.sourceGameId == gameId).map((p) => p.id).toList();
    if (removed.isEmpty) return 0;
    final next = [...?_puzzles]..removeWhere((p) => p.sourceGameId == gameId);
    _puzzles = List.unmodifiable(next);
    for (final id in removed) {
      _cards?.remove(id);
    }
    await _save();
    return before - next.length;
  }

  Future<List<PuzzleAttempt>> attempts() async {
    await load();
    return List.unmodifiable(_attempts ?? const []);
  }
}

/// Loads/saves [PlayerStats].
class StatsRepository {
  StatsRepository(this._store);

  final JsonDocumentStore _store;
  static const String _key = 'stats';
  PlayerStats? _cache;

  Future<PlayerStats> load({bool force = false}) async {
    final cached = _cache;
    if (cached != null && !force) return cached;
    final doc = await _store.read(_key);
    PlayerStats stats;
    try {
      stats = doc == null ? const PlayerStats() : PlayerStats.fromJson(doc);
    } catch (_) {
      stats = const PlayerStats();
    }
    _cache = stats;
    return stats;
  }

  Future<void> save(PlayerStats stats) async {
    _cache = stats;
    await _store.write(_key, stats.toJson());
  }
}

/// Helper used by the history screen to filter games.
List<ChessGame> filterGames(
  List<ChessGame> games, {
  String query = '',
  String? source,
  String? result,
}) {
  final q = query.trim().toLowerCase();
  return games.where((g) {
    if (source != null && source.isNotEmpty && g.source != source) return false;
    if (result != null && result.isNotEmpty) {
      if (result == 'win' && !(g.playerColor != null && g.result.forSide(g.playerColor!) == GameResult.whiteWins)) {
        return false;
      }
      if (result == 'loss' && !(g.playerColor != null && g.result.forSide(g.playerColor!) == GameResult.blackWins)) {
        return false;
      }
      if (result == 'draw' && g.result != GameResult.draw) return false;
    }
    if (q.isEmpty) return true;
    return g.white.toLowerCase().contains(q) ||
        g.black.toLowerCase().contains(q) ||
        (g.openingName?.toLowerCase().contains(q) ?? false) ||
        (g.event.toLowerCase().contains(q));
  }).toList(growable: false);
}

/// Convenience for mapping arbitrary bot Elo: personality lookup tolerance.
int botEloFor(StrengthSetting strength) => strength.fullStrength ? StrengthSetting.maxElo : strength.clampedElo;


/// Loads/saves the Engine Arena head-to-head ledger.
class ArenaLedgerRepository {
  ArenaLedgerRepository(this._store);

  final JsonDocumentStore _store;
  static const String _key = 'arena_ledger';
  ArenaLedger? _cache;

  Future<ArenaLedger> load({bool force = false}) async {
    final cached = _cache;
    if (cached != null && !force) return cached;
    final doc = await _store.read(_key);
    ArenaLedger ledger;
    try {
      ledger = doc == null ? const ArenaLedger() : ArenaLedger.fromJson(doc);
    } catch (_) {
      ledger = const ArenaLedger();
    }
    _cache = ledger;
    return ledger;
  }

  Future<void> save(ArenaLedger ledger) async {
    _cache = ledger;
    await _store.write(_key, ledger.toJson());
  }
}
