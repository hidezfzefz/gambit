import 'dart:async';
import 'dart:io';

import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/engine/stockfish_engine.dart';
import '../data/storage/app_settings.dart';
import '../data/storage/json_store.dart';
import '../data/storage/repositories.dart';
import '../domain/chess/chess_game.dart';
import '../domain/engine/engine_types.dart';
import '../domain/exhibition/arena_ledger.dart';
import '../domain/review/game_review.dart';
import '../domain/stats/player_stats.dart';
import '../domain/training/puzzle.dart';
import '../ui/services/board_exporter.dart';
import '../ui/services/feedback_service.dart';

// ── Storage & settings ────────────────────────────────────────────────────

final keyValueStoreProvider = Provider<KeyValueStore>((ref) => SharedPrefsStore());

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(keyValueStoreProvider)),
);

final jsonStoreProvider = Provider<JsonDocumentStore>((ref) => FileJsonStore());

final gameRepositoryProvider = Provider<GameRepository>(
  (ref) => GameRepository(ref.watch(jsonStoreProvider)),
);

final trainingRepositoryProvider = Provider<TrainingRepository>(
  (ref) => TrainingRepository(ref.watch(jsonStoreProvider)),
);

final statsRepositoryProvider = Provider<StatsRepository>(
  (ref) => StatsRepository(ref.watch(jsonStoreProvider)),
);

final arenaLedgerRepositoryProvider = Provider<ArenaLedgerRepository>(
  (ref) => ArenaLedgerRepository(ref.watch(jsonStoreProvider)),
);

int _deviceCpuCount() {
  try {
    return Platform.numberOfProcessors;
  } catch (_) {
    return 4;
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(SettingsController.new);

class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    Future.microtask(_load);
    return const AppSettings();
  }

  Future<void> _load() async {
    try {
      final loaded = await ref.read(settingsRepositoryProvider).load();
      if (!ref.mounted) return;
      state = loaded;
      _applyToEngine(loaded);
    } catch (_) {
      // Defaults remain in place; settings failures must not block startup.
    }
  }

  void _applyToEngine(AppSettings settings) {
    try {
      final engine = ref.read(engineProvider);
      engine.applyProfile(settings.engineProfile(cpuCount: _deviceCpuCount()));
      engine.setStrength(settings.strength);
    } catch (_) {}
  }

  /// Replaces the settings, persists them and applies engine-related changes.
  Future<void> save(AppSettings next) async {
    state = next;
    _applyToEngine(next);
    try {
      await ref.read(settingsRepositoryProvider).save(next);
    } catch (_) {
      // Keep the in-memory value for this session even if disk is unavailable.
    }
  }

  Future<void> update(AppSettings Function(AppSettings current) change) => save(change(state));

  Future<void> reset() async {
    const defaults = AppSettings();
    state = defaults;
    _applyToEngine(defaults);
    try {
      await ref.read(settingsRepositoryProvider).reset();
    } catch (_) {}
  }
}

// ── Engine lifecycle ──────────────────────────────────────────────────────

final engineProvider = Provider<ChessEngine>((ref) {
  final engine = StockfishEngineService();
  ref.onDispose(engine.dispose);
  return engine;
});

final engineStatusProvider = NotifierProvider<EngineStatusController, EngineStatus>(EngineStatusController.new);

class EngineStatusController extends Notifier<EngineStatus> {
  @override
  EngineStatus build() {
    final engine = ref.watch(engineProvider);
    final subscription = engine.statusChanges.listen((status) {
      if (ref.mounted) state = status;
    });
    ref.onDispose(subscription.cancel);
    Future.microtask(() async {
      if (engine.status == EngineStatus.stopped) {
        try {
          await engine.start();
        } catch (_) {
          // Failure is surfaced through the status stream.
        }
      }
    });
    return engine.status;
  }

  Future<void> start() async {
    try {
      await ref.read(engineProvider).start();
    } catch (_) {}
  }

  Future<void> restart() async {
    try {
      await ref.read(engineProvider).restart();
    } catch (_) {}
  }
}

// ── Library ───────────────────────────────────────────────────────────────

final gamesProvider = NotifierProvider<GamesController, List<ChessGame>>(GamesController.new);

class GamesController extends Notifier<List<ChessGame>> {
  @override
  List<ChessGame> build() {
    Future.microtask(refresh);
    return const [];
  }

  Future<void> refresh() async {
    try {
      final games = await ref.read(gameRepositoryProvider).load(force: true);
      if (ref.mounted) state = games;
    } catch (_) {}
  }

  Future<void> saveGame(ChessGame game) async {
    final repo = ref.read(gameRepositoryProvider);
    await repo.save(game);
    if (ref.mounted) state = await repo.load();
  }

  Future<void> updateGame(ChessGame game) => saveGame(game);

  /// Saves several imported games at once and refreshes the library.
  Future<int> importGames(Iterable<ChessGame> incoming) async {
    final repo = ref.read(gameRepositoryProvider);
    var count = 0;
    for (final game in incoming) {
      await repo.save(game);
      count++;
    }
    if (count > 0 && ref.mounted) {
      await refresh();
    }
    return count;
  }

  Future<void> deleteGame(String id) async {
    final repo = ref.read(gameRepositoryProvider);
    await repo.delete(id);
    if (ref.mounted) state = await repo.load();
    try {
      await ref.read(trainingProvider.notifier).removeForGame(id);
    } catch (_) {}
  }
}

// ── Training ──────────────────────────────────────────────────────────────

class TrainingState {
  const TrainingState({this.puzzles = const [], this.cards = const {}, this.loading = true});

  final List<Puzzle> puzzles;
  final Map<String, SrsCard> cards;
  final bool loading;

  int dueCount(DateTime now) => puzzles.where((p) {
        final card = cards[p.id];
        return card == null || card.isDue(now);
      }).length;

  /// Due puzzles first (by due date), then the rest as extra practice.
  List<Puzzle> queue({DateTime? now, int limit = 20, PuzzleKind? kind}) {
    final at = now ?? DateTime.now();
    final filtered = puzzles.where((p) => kind == null || p.kind == kind).toList();
    filtered.sort((a, b) {
      final aCard = cards[a.id];
      final bCard = cards[b.id];
      final aDue = aCard == null || aCard.isDue(at);
      final bDue = bCard == null || bCard.isDue(at);
      if (aDue != bDue) return aDue ? -1 : 1;
      final aTime = aCard?.dueAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = bCard?.dueAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final byDue = aTime.compareTo(bTime);
      return byDue != 0 ? byDue : b.createdAt.compareTo(a.createdAt);
    });
    return filtered.take(limit).toList(growable: false);
  }
}

final trainingProvider = NotifierProvider<TrainingController, TrainingState>(TrainingController.new);

class TrainingController extends Notifier<TrainingState> {
  @override
  TrainingState build() {
    Future.microtask(refresh);
    return const TrainingState();
  }

  Future<void> refresh() async {
    try {
      final repo = ref.read(trainingRepositoryProvider);
      await repo.load(force: true);
      final puzzles = await repo.allPuzzles();
      final cards = await repo.cards();
      if (ref.mounted) state = TrainingState(puzzles: puzzles, cards: cards, loading: false);
    } catch (_) {
      if (ref.mounted) state = const TrainingState(loading: false);
    }
  }

  Future<int> addPuzzles(Iterable<Puzzle> puzzles) async {
    final repo = ref.read(trainingRepositoryProvider);
    final added = await repo.addPuzzles(puzzles);
    if (added > 0) await refresh();
    return added;
  }

  Future<SrsCard> review(Puzzle puzzle, {int? quality, bool? correct}) async {
    final repo = ref.read(trainingRepositoryProvider);
    final card = await repo.review(puzzle, now: DateTime.now(), quality: quality, correct: correct);
    if (ref.mounted) {
      state = TrainingState(
        puzzles: state.puzzles,
        cards: {...state.cards, puzzle.id: card},
        loading: false,
      );
    }
    return card;
  }

  Future<void> removeForGame(String gameId) async {
    final repo = ref.read(trainingRepositoryProvider);
    final removed = await repo.removeForGame(gameId);
    if (removed > 0) await refresh();
  }

  Future<void> removePuzzle(String id) async {
    final repo = ref.read(trainingRepositoryProvider);
    await repo.removePuzzle(id);
    await refresh();
  }
}

// ── Stats ─────────────────────────────────────────────────────────────────

final statsProvider = NotifierProvider<StatsController, PlayerStats>(StatsController.new);

class StatsController extends Notifier<PlayerStats> {
  @override
  PlayerStats build() {
    Future.microtask(refresh);
    return const PlayerStats();
  }

  Future<void> refresh() async {
    try {
      final stats = await ref.read(statsRepositoryProvider).load(force: true);
      if (ref.mounted) state = stats;
    } catch (_) {}
  }

  Future<void> _commit(PlayerStats next) async {
    try {
      await ref.read(statsRepositoryProvider).save(next);
    } catch (_) {}
    if (ref.mounted) state = next;
  }

  /// Records a finished game. Safe to call more than once only if the caller
  /// guards against double-recording (the play screen finalises exactly once).
  Future<void> recordGame({
    required ChessGame game,
    Side? playerSide,
    int? botElo,
    double? accuracy,
  }) async {
    final repo = ref.read(statsRepositoryProvider);
    final current = await repo.load();
    final next = current.recordGame(
      game: game,
      now: DateTime.now(),
      playerSide: playerSide,
      botElo: botElo,
      accuracy: accuracy,
    );
    await _commit(next);
  }

  Future<void> recordAccuracy({required String gameId, required double accuracy}) async {
    final repo = ref.read(statsRepositoryProvider);
    final current = await repo.load();
    final next = current.recordAccuracy(gameId: gameId, accuracy: accuracy, now: DateTime.now());
    await _commit(next);
  }

  Future<void> recordPuzzle({required bool correct}) async {
    final repo = ref.read(statsRepositoryProvider);
    final current = await repo.load();
    final next = current.recordPuzzle(correct: correct, now: DateTime.now());
    await _commit(next);
  }

  Future<void> reset() async {
    await _commit(const PlayerStats());
  }
}

// ── Engine Arena ledger ───────────────────────────────────────────────────

final arenaLedgerProvider = NotifierProvider<ArenaLeaderController, ArenaLedger>(ArenaLeaderController.new);

class ArenaLeaderController extends Notifier<ArenaLedger> {
  @override
  ArenaLedger build() {
    Future.microtask(refresh);
    return const ArenaLedger();
  }

  Future<void> refresh() async {
    try {
      final ledger = await ref.read(arenaLedgerRepositoryProvider).load(force: true);
      if (ref.mounted) state = ledger;
    } catch (_) {}
  }

  /// Adds one completed Arena match to the ledger and persists it.
  Future<void> record({required String opponentId, required ArenaOutcome outcome}) async {
    final next = state.withResult(opponentId, outcome);
    if (ref.mounted) state = next;
    try {
      await ref.read(arenaLedgerRepositoryProvider).save(next);
    } catch (_) {
      // Keep the in-memory ledger for this session even if disk is unavailable.
    }
  }

  Future<void> reset() async {
    if (ref.mounted) state = const ArenaLedger();
    try {
      await ref.read(arenaLedgerRepositoryProvider).save(const ArenaLedger());
    } catch (_) {}
  }
}

// ── Review cache ──────────────────────────────────────────────────────────

final reviewCacheProvider = NotifierProvider<ReviewCacheController, Map<String, GameReview>>(ReviewCacheController.new);

class ReviewCacheController extends Notifier<Map<String, GameReview>> {
  @override
  Map<String, GameReview> build() => const {};

  void put(GameReview review) {
    state = {...state, review.gameId: review};
  }

  void remove(String gameId) {
    if (!state.containsKey(gameId)) return;
    state = {...state}..remove(gameId);
  }
}

// ── Services ──────────────────────────────────────────────────────────────

final feedbackProvider = Provider<FeedbackService>((ref) {
  final service = FeedbackService();
  ref.onDispose(service.dispose);
  return service;
});

final boardExporterProvider = Provider<BoardImageExporter>((ref) => const BoardImageExporter());
final shareServiceProvider = Provider<ShareService>((ref) => const ShareService());
