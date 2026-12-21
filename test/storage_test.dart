import 'dart:io' as io;

import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/core/errors.dart';
import 'package:gambit/data/storage/app_settings.dart';
import 'package:gambit/data/storage/json_store.dart';
import 'package:gambit/data/storage/repositories.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/engine/engine_types.dart';
import 'package:gambit/domain/training/puzzle.dart';

ChessGame makeGame({
  required String id,
  required DateTime createdAt,
  GameResult result = GameResult.whiteWins,
  Side? playerColor,
  String source = 'local',
  String? openingName,
  String? openingCode,
  String white = 'Alice',
  String black = 'Bob',
}) {
  final builder = GameBuilder()..playSan('e4');
  final built = ChessGame.fromBuilder(
    id: id,
    builder: builder,
    headers: {'White': white, 'Black': black, 'Event': 'Test Event'},
    result: result,
    createdAt: createdAt,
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

Puzzle makePuzzle(
  String id, {
  PuzzleKind kind = PuzzleKind.blunder,
  DateTime? createdAt,
  String? sourceGameId,
  String fen = '7k/8/8/8/8/8/8/R3K3 w - - 0 1',
}) =>
    Puzzle(
      id: id,
      kind: kind,
      fen: fen,
      solutionUci: 'a1a8',
      solutionSan: 'Ra8+',
      side: Side.white,
      explanation: 'Back rank.',
      createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
      sourceGameId: sourceGameId,
    );

void main() {
  group('MemoryJsonStore', () {
    test('stores, reads and deletes JSON documents', () async {
      final store = MemoryJsonStore();
      expect(await store.read('missing'), isNull);
      await store.write('a', {'x': 1, 'nested': {'ok': true}});
      expect(store.writes, 1);
      expect(await store.read('a'), {'x': 1, 'nested': {'ok': true}});
      await store.write('a', {'x': 2});
      expect(store.writes, 2);
      expect((await store.read('a'))!['x'], 2);
      await store.delete('a');
      expect(await store.read('a'), isNull);
      await store.delete('never-existed');
    });

    test('corrupt raw document reads as missing', () async {
      final store = MemoryJsonStore();
      store.corrupt('bad', '{not json');
      expect(await store.read('bad'), isNull);
    });
  });

  group('FileJsonStore', () {
    late io.Directory temp;

    setUp(() async {
      temp = await io.Directory.systemTemp.createTemp('gambit-store-test-');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    FileJsonStore newStore() => FileJsonStore(directoryProvider: () async => temp);

    test('writes, reads, overwrites and deletes under documents/gambit', () async {
      final store = newStore();
      expect(await store.read('games'), isNull);
      await store.write('games', {'v': 1, 'items': [1, 2, 3]});
      final file = io.File('${temp.path}/gambit/games.json');
      expect(await file.exists(), isTrue);
      expect(await io.File('${file.path}.tmp').exists(), isFalse);
      final loaded = await store.read('games');
      expect(loaded, {'v': 1, 'items': [1, 2, 3]});

      await store.write('games', {'v': 1, 'items': []});
      expect((await store.read('games'))!['items'], isEmpty);

      // A new store instance sees the same file (and a custom suffix works).
      final suffixed = FileJsonStore(directoryProvider: () async => temp, suffix: '.bak');
      expect(await suffixed.read('games'), isNull);
      await suffixed.write('games', {'backup': true});
      expect(await io.File('${temp.path}/gambit/games.bak').exists(), isTrue);
      expect(await store.read('games'), {'v': 1, 'items': []});
      expect(await suffixed.read('games'), {'backup': true});

      await store.delete('games');
      expect(await store.read('games'), isNull);
      expect(await file.exists(), isFalse);
      await store.delete('games');
    });

    test('quarantines corrupt JSON and non-object JSON', () async {
      final store = newStore();
      await store.write('settings', {'ok': true});
      final file = io.File('${temp.path}/gambit/settings.json');

      await file.writeAsString('{ definitely not json');
      expect(await store.read('settings'), isNull);
      expect(await file.exists(), isFalse, reason: 'corrupt file moved aside');
      final quarantined = io.Directory('${temp.path}/gambit')
          .listSync()
          .whereType<io.File>()
          .where((f) => f.path.contains('settings.json.corrupt.'))
          .toList();
      expect(quarantined, hasLength(1));
      expect(await quarantined.single.readAsString(), '{ definitely not json');

      // A JSON array is not a valid document either.
      await file.writeAsString('[1, 2, 3]');
      expect(await store.read('settings'), isNull);
      expect(await file.exists(), isFalse);
      final quarantined2 = io.Directory('${temp.path}/gambit')
          .listSync()
          .whereType<io.File>()
          .where((f) => f.path.contains('settings.json.corrupt.'))
          .toList();
      expect(quarantined2, hasLength(2));

      // Empty files are treated as missing without quarantining.
      await file.writeAsString('   ');
      expect(await store.read('settings'), isNull);
      expect(await file.exists(), isTrue);
    });

    test('rejects unsafe keys', () async {
      final store = newStore();
      for (final key in ['', '../escape', 'a/b', 'has space', 'x' * 65, 'ümlaut']) {
        await expectLater(store.read(key), throwsA(isA<StorageException>()), reason: 'read "$key"');
        await expectLater(store.write(key, {'a': 1}), throwsA(isA<StorageException>()), reason: 'write "$key"');
      }
    });

    test('accepts safe keys with dashes, underscores and digits', () async {
      final store = newStore();
      await store.write('abc_DEF-123', {'ok': true});
      expect(await store.read('abc_DEF-123'), {'ok': true});
      await store.write('x' * 64, {'len': 64});
      expect(await store.read('x' * 64), {'len': 64});
    });
  });

  group('AppSettings', () {
    test('defaults match the documented defaults', () {
      const s = AppSettings();
      expect(s.themeMode, 'system');
      expect(s.boardThemeId, 'walnut');
      expect(s.pieceSetId, 'classic');
      expect(s.soundPackId, 'wood');
      expect(s.soundEnabled, isTrue);
      expect(s.hapticsEnabled, isTrue);
      expect(s.showCoordinates, isTrue);
      expect(s.showLegalMoves, isTrue);
      expect(s.showEvalBar, isTrue);
      expect(s.animatePieces, isTrue);
      expect(s.blindfold, isFalse);
      expect(s.confirmMoves, isFalse);
      expect(s.autoAnalyze, isTrue);
      expect(s.showThreatHints, isTrue);
      expect(s.batterySaver, isFalse);
      expect(s.playerName, 'Player');
      expect(s.strengthFull, isFalse);
      expect(s.strengthElo, 1600);
      expect(s.threadsOverride, 0);
      expect(s.hashOverrideMb, 0);
      expect(s.reviewPreset, 'Balanced');
      expect(s.defaultTimeControl, '600+0');
      expect(s.hintDepth, 14);
      expect(s.autoPromoteToQueen, isFalse);
      expect(s.strength, const StrengthSetting.elo(1600));
      expect(s.strength.fullStrength, isFalse);
      expect(s.defaultTimeControlValue, const TimeControl(initialSeconds: 600));
    });

    test('JSON round-trip preserves every field', () {
      const s = AppSettings(
        themeMode: 'dark',
        boardThemeId: 'midnight',
        pieceSetId: 'letters',
        soundPackId: 'arcade',
        soundEnabled: false,
        hapticsEnabled: false,
        showCoordinates: false,
        showLegalMoves: false,
        showEvalBar: false,
        animatePieces: false,
        blindfold: true,
        confirmMoves: true,
        autoAnalyze: false,
        showThreatHints: false,
        batterySaver: true,
        playerName: 'Magnus',
        strengthFull: true,
        strengthElo: 2500,
        threadsOverride: 4,
        hashOverrideMb: 256,
        reviewPreset: 'Deep',
        defaultTimeControl: '180+2',
        lichessUsername: 'alice',
        chesscomUsername: 'bob',
        hintDepth: 18,
        autoPromoteToQueen: true,
      );
      final json = s.toJson();
      expect(json['v'], 1);
      final back = AppSettings.fromJson(json);
      expect(back.themeMode, 'dark');
      expect(back.boardThemeId, 'midnight');
      expect(back.pieceSetId, 'letters');
      expect(back.soundPackId, 'arcade');
      expect(back.soundEnabled, isFalse);
      expect(back.hapticsEnabled, isFalse);
      expect(back.showCoordinates, isFalse);
      expect(back.showLegalMoves, isFalse);
      expect(back.showEvalBar, isFalse);
      expect(back.animatePieces, isFalse);
      expect(back.blindfold, isTrue);
      expect(back.confirmMoves, isTrue);
      expect(back.autoAnalyze, isFalse);
      expect(back.showThreatHints, isFalse);
      expect(back.batterySaver, isTrue);
      expect(back.playerName, 'Magnus');
      expect(back.strengthFull, isTrue);
      expect(back.strengthElo, 2500);
      expect(back.threadsOverride, 4);
      expect(back.hashOverrideMb, 256);
      expect(back.reviewPreset, 'Deep');
      expect(back.defaultTimeControl, '180+2');
      expect(back.lichessUsername, 'alice');
      expect(back.chesscomUsername, 'bob');
      expect(back.hintDepth, 18);
      expect(back.autoPromoteToQueen, isTrue);
      expect(back.strength, const StrengthSetting.full());
      expect(back.defaultTimeControlValue, TimeControl.blitz3_2);
    });

    test('fromJson clamps numeric fields and falls back on bad values', () {
      final s = AppSettings.fromJson(const {
        'themeMode': 'neon',
        'strengthElo': 99999,
        'threadsOverride': 99,
        'hashOverrideMb': -5,
        'hintDepth': 1,
        'playerName': '   ',
        'soundEnabled': 'yes',
        'boardThemeId': 123,
      });
      expect(s.themeMode, 'system');
      expect(s.strengthElo, StrengthSetting.maxElo);
      expect(s.threadsOverride, EngineProfile.maxThreads);
      expect(s.hashOverrideMb, 0);
      expect(s.hintDepth, 6);
      expect(s.playerName, 'Player');
      expect(s.soundEnabled, isTrue);
      expect(s.boardThemeId, 'walnut');

      expect(AppSettings.fromJson(const {'strengthElo': 0}).strengthElo, StrengthSetting.minElo);
      expect(AppSettings.fromJson(const {'hintDepth': 999}).hintDepth, 24);
      expect(AppSettings.fromJson(const {'hashOverrideMb': 99999}).hashOverrideMb, EngineProfile.maxHashMb);
      expect(AppSettings.fromJson(const {'themeMode': 'light'}).themeMode, 'light');
      expect(AppSettings.fromJson(const {'themeMode': 'dark'}).themeMode, 'dark');
      expect(AppSettings.fromJson(const {}).themeMode, 'system');
    });

    test('strength clamps and labels', () {
      const full = AppSettings(strengthFull: true, strengthElo: 1320);
      expect(full.strength.fullStrength, isTrue);
      expect(full.strength.elo, StrengthSetting.maxElo);
      const low = AppSettings(strengthElo: 200);
      expect(low.strength.elo, StrengthSetting.minElo);
      expect(low.strength.fullStrength, isFalse);
      expect(low.strength.label, '1320 Elo');
      const high = AppSettings(strengthElo: 9999);
      expect(high.strength.elo, StrengthSetting.maxElo);
      expect(high.strength.clampedElo, StrengthSetting.maxElo);
    });

    test('default time control falls back to rapid when unparseable', () {
      expect(const AppSettings(defaultTimeControl: 'garbage').defaultTimeControlValue, TimeControl.rapid10);
      expect(const AppSettings(defaultTimeControl: '-').defaultTimeControlValue, TimeControl.rapid10);
      expect(
        const AppSettings(defaultTimeControl: '180+2').defaultTimeControlValue,
        TimeControl.blitz3_2,
      );
    });

    test('engineProfile derives threads and hash from CPU count and overrides', () {
      final defaultProfile = const AppSettings().engineProfile();
      expect(defaultProfile.threads, 2);
      expect(defaultProfile.hashMb, 64);
      expect(defaultProfile.batterySaver, isFalse);
      expect(const AppSettings().engineProfile(cpuCount: 1).threads, 1);
      expect(const AppSettings().engineProfile(cpuCount: 1).hashMb, 32);
      expect(const AppSettings().engineProfile(cpuCount: 2).threads, 1);
      expect(const AppSettings().engineProfile(cpuCount: 2).hashMb, 32);
      expect(const AppSettings().engineProfile(cpuCount: 4).threads, 2);
      expect(const AppSettings().engineProfile(cpuCount: 4).hashMb, 64);
      expect(const AppSettings().engineProfile(cpuCount: 6).threads, 3);
      expect(const AppSettings().engineProfile(cpuCount: 6).hashMb, 96);
      expect(const AppSettings().engineProfile(cpuCount: 8).threads, 4);
      expect(const AppSettings().engineProfile(cpuCount: 8).hashMb, 128);
      expect(const AppSettings().engineProfile(cpuCount: 64).threads, 4);
      expect(const AppSettings().engineProfile(cpuCount: 64).hashMb, 128);

      const saver = AppSettings(batterySaver: true);
      final saverProfile = saver.engineProfile(cpuCount: 8);
      expect(saverProfile.threads, 1);
      expect(saverProfile.hashMb, 16);
      expect(saverProfile.batterySaver, isTrue);

      const custom = AppSettings(threadsOverride: 6, hashOverrideMb: 512);
      final customProfile = custom.engineProfile(cpuCount: 8);
      expect(customProfile.threads, 6);
      expect(customProfile.hashMb, 512);
      expect(customProfile.batterySaver, isFalse);
      // Battery saver still respects explicit overrides.
      final customSaver = custom.copyWith(batterySaver: true).engineProfile(cpuCount: 8);
      expect(customSaver.threads, 6);
      expect(customSaver.hashMb, 512);
      expect(customSaver.batterySaver, isTrue);
      const extreme = AppSettings(threadsOverride: 99, hashOverrideMb: 5000);
      final clamped = extreme.engineProfile(cpuCount: 8);
      expect(clamped.threads, EngineProfile.maxThreads);
      expect(clamped.hashMb, EngineProfile.maxHashMb);
      const tiny = AppSettings(threadsOverride: 1, hashOverrideMb: 1);
      final tinyProfile = tiny.engineProfile(cpuCount: 8);
      expect(tinyProfile.threads, 1);
      expect(tinyProfile.hashMb, EngineProfile.minHashMb);
    });

    test('copyWith updates selected fields and keeps the rest', () {
      const base = AppSettings(playerName: 'Alice', boardThemeId: 'ocean');
      final next = base.copyWith(boardThemeId: 'rosewood', blindfold: true, strengthElo: 2000);
      expect(next.playerName, 'Alice');
      expect(next.boardThemeId, 'rosewood');
      expect(next.blindfold, isTrue);
      expect(next.strengthElo, 2000);
      expect(base.boardThemeId, 'ocean');
      expect(base.blindfold, isFalse);
    });
  });

  group('SettingsRepository', () {
    test('loads defaults, saves, caches, reloads with force and resets', () async {
      final store = MemoryKeyValueStore();
      final repo = SettingsRepository(store);
      final defaults = await repo.load();
      expect(defaults.strengthElo, 1600);
      expect(store.values, isEmpty);
      // Cached after first load.
      expect(identical(await repo.load(), defaults), isTrue);

      final updated = defaults.copyWith(playerName: 'Nora', boardThemeId: 'slate', blindfold: true);
      await repo.save(updated);
      expect(store.values.keys, hasLength(1));
      expect(identical(await repo.load(), updated), isTrue);
      final forced = await repo.load(force: true);
      expect(forced.playerName, 'Nora');
      expect(forced.boardThemeId, 'slate');
      expect(forced.blindfold, isTrue);

      // A fresh repository decodes the stored JSON.
      final fresh = SettingsRepository(store);
      final loaded = await fresh.load();
      expect(loaded.playerName, 'Nora');
      expect(loaded.boardThemeId, 'slate');
      expect(loaded.blindfold, isTrue);

      await repo.reset();
      expect(store.values, isEmpty);
      final reset = await repo.load();
      expect(reset.playerName, 'Player');
      expect(reset.boardThemeId, 'walnut');
    });

    test('falls back to defaults on corrupt stored JSON', () async {
      final store = MemoryKeyValueStore();
      store.values['gambit.settings.v1'] = '{broken';
      final repo = SettingsRepository(store);
      final loaded = await repo.load();
      expect(loaded.playerName, 'Player');
      expect(loaded.strengthElo, 1600);

      store.values['gambit.settings.v1'] = '[1,2]';
      final loaded2 = await repo.load(force: true);
      expect(loaded2.playerName, 'Player');

      store.values['gambit.settings.v1'] = '';
      final loaded3 = await repo.load(force: true);
      expect(loaded3.boardThemeId, 'walnut');

      // Saving afterwards repairs the stored value.
      await repo.save(loaded3.copyWith(playerName: 'Fixed'));
      final repaired = await SettingsRepository(store).load();
      expect(repaired.playerName, 'Fixed');
    });
  });

  group('GameRepository', () {
    test('saves, updates, sorts newest first and deletes games', () async {
      final store = MemoryJsonStore();
      final repo = GameRepository(store);
      expect(await repo.load(), isEmpty);

      final g1 = makeGame(id: 'g1', createdAt: DateTime.utc(2026, 1, 1));
      final g2 = makeGame(id: 'g2', createdAt: DateTime.utc(2026, 1, 3), result: GameResult.draw);
      final g3 = makeGame(id: 'g3', createdAt: DateTime.utc(2026, 1, 2), result: GameResult.blackWins);
      await repo.save(g1);
      await repo.save(g2);
      await repo.save(g3);
      final loaded = await repo.load();
      expect(loaded.map((g) => g.id).toList(), ['g2', 'g3', 'g1']);
      expect((await repo.byId('g2'))!.result, GameResult.draw);
      expect(await repo.byId('nope'), isNull);

      // Saving the same id replaces it rather than duplicating.
      final g1Updated = makeGame(
        id: 'g1',
        createdAt: DateTime.utc(2026, 1, 4),
        result: GameResult.draw,
        white: 'Updated',
      );
      await repo.save(g1Updated);
      final afterUpdate = await repo.load();
      expect(afterUpdate, hasLength(3));
      expect(afterUpdate.first.id, 'g1');
      expect(afterUpdate.first.white, 'Updated');
      expect(afterUpdate.first.result, GameResult.draw);

      // A fresh repository loads persisted JSON.
      final fresh = GameRepository(store);
      expect((await fresh.load()).map((g) => g.id).toList(), ['g1', 'g2', 'g3']);

      await repo.delete('g3');
      expect((await repo.load()).map((g) => g.id).toList(), ['g1', 'g2']);
      await repo.delete('missing');
      expect(await repo.load(), hasLength(2));

      await repo.clear();
      expect(await repo.load(), isEmpty);
      expect(await store.read('games'), isNull);
    });

    test('skips corrupt records, dedupes ids and tolerates corrupt documents', () async {
      final store = MemoryJsonStore();
      final good = makeGame(id: 'good', createdAt: DateTime.utc(2026, 1, 1));
      final newer = makeGame(id: 'good2', createdAt: DateTime.utc(2026, 1, 5));
      await store.write('games', {
        'v': 1,
        'games': [
          good.toJson(),
          good.toJson(),
          newer.toJson(),
          42,
          {
            'id': 'bad-move',
            'moves': [
              {
                'san': 'e5',
                'uci': 'e2e5',
                'fenBefore': Chess.initial.fen,
                'fenAfter': Chess.initial.fen,
              },
            ],
          },
        ],
      });
      final repo = GameRepository(store);
      final loaded = await repo.load();
      expect(loaded.map((g) => g.id).toList(), ['good2', 'good']);
      // Cached until forced.
      await store.write('games', {'v': 1, 'games': []});
      expect(await repo.load(), hasLength(2));
      expect(await repo.load(force: true), isEmpty);

      // Non-list games field and invalid JSON.
      await store.write('games', {'games': 'nope'});
      expect(await repo.load(force: true), isEmpty);
      store.corrupt('games', 'not-json');
      expect(await repo.load(force: true), isEmpty);
    });
  });

  group('TrainingRepository', () {
    final now = DateTime.utc(2026, 6, 1, 12);

    test('adds puzzles idempotently and looks them up', () async {
      final store = MemoryJsonStore();
      final repo = TrainingRepository(store);
      expect(await repo.allPuzzles(), isEmpty);
      expect(await repo.puzzleById('p1'), isNull);

      final p1 = makePuzzle('p1', createdAt: DateTime.utc(2026, 5, 1));
      final p2 = makePuzzle('p2', kind: PuzzleKind.tactic, createdAt: DateTime.utc(2026, 5, 2));
      expect(await repo.addPuzzles([p1, p2, p1]), 2);
      expect(await repo.addPuzzles([p2]), 0);
      expect((await repo.allPuzzles()).map((p) => p.id).toList(), ['p1', 'p2']);
      expect((await repo.puzzleById('p2'))!.kind, PuzzleKind.tactic);
      expect(await repo.cards(), isEmpty);

      final fresh = TrainingRepository(store);
      expect((await fresh.allPuzzles()).map((p) => p.id).toList(), ['p1', 'p2']);
    });

    test('due puzzles respect created time, SRS cards, filters, sorting and limits', () async {
      final store = MemoryJsonStore();
      final repo = TrainingRepository(store);
      final old = makePuzzle('old', createdAt: now.subtract(const Duration(days: 3)));
      final mid = makePuzzle('mid', kind: PuzzleKind.tactic, createdAt: now.subtract(const Duration(days: 2)));
      final fresh = makePuzzle('fresh', createdAt: now.add(const Duration(hours: 2)));
      final sameTime = makePuzzle('sameTime', createdAt: now.subtract(const Duration(days: 3)));
      await repo.addPuzzles([old, mid, fresh, sameTime]);

      final due = await repo.duePuzzles(now: now);
      expect(due.map((p) => p.id).toSet(), {'old', 'mid', 'sameTime'});
      // Oldest due time comes first; mid was created a day later.
      expect(due.last.id, 'mid');
      expect(due.take(2).map((p) => p.id), ['old', 'sameTime']);
      expect(due.any((p) => p.id == 'fresh'), isFalse);
      expect((await repo.duePuzzles(now: now, limit: 1)).single.id, 'old');
      expect(
        (await repo.duePuzzles(now: now, kind: PuzzleKind.tactic)).map((p) => p.id).toList(),
        ['mid'],
      );
      expect(await repo.duePuzzles(now: now, kind: PuzzleKind.opening), isEmpty);

      // New puzzle has no card yet; cardFor returns a synthetic due-now card.
      final synthetic = await repo.cardFor(old, now: now);
      expect(synthetic.puzzleId, 'old');
      expect(synthetic.dueAt, now);
      expect(synthetic.repetitions, 0);

      // Once reviewed correctly, the puzzle is no longer due.
      final card = await repo.review(old, now: now, correct: true);
      expect(card.intervalDays, 1);
      expect(card.repetitions, 1);
      expect((await repo.review(old, now: now, quality: 5)).ease, greaterThan(2.5));
      expect(
        (await repo.duePuzzles(now: now.add(const Duration(hours: 1)))).map((p) => p.id).toSet(),
        {'mid', 'sameTime'},
      );
      // After the second review's 3-day interval elapses it is due again.
      expect(
        (await repo.duePuzzles(now: now.add(const Duration(days: 1)))).map((p) => p.id).toSet(),
        {'mid', 'sameTime', 'fresh'},
      );
      expect(
        (await repo.duePuzzles(now: now.add(const Duration(days: 4)))).map((p) => p.id).toSet(),
        {'old', 'mid', 'sameTime', 'fresh'},
      );
      expect(await repo.cards(), hasLength(1));
      expect((await repo.cards())['old']!.repetitions, 2);
    });

    test('practiceQueue puts due puzzles first then fills with future ones', () async {
      final store = MemoryJsonStore();
      final repo = TrainingRepository(store);
      final due = makePuzzle('due', createdAt: now.subtract(const Duration(days: 1)));
      final future = makePuzzle('future', createdAt: now.add(const Duration(days: 2)));
      final future2 = makePuzzle('future2', kind: PuzzleKind.tactic, createdAt: now.add(const Duration(days: 1)));
      await repo.addPuzzles([future, due, future2]);

      final queue = await repo.practiceQueue(now: now);
      expect(queue.map((p) => p.id).toList(), ['due', 'future', 'future2']);
      expect((await repo.practiceQueue(now: now, limit: 1)).single.id, 'due');
      expect(
        (await repo.practiceQueue(now: now, kind: PuzzleKind.tactic)).map((p) => p.id).toList(),
        ['future2'],
      );
      expect((await repo.practiceQueue(now: now, limit: 2)).map((p) => p.id).toList(), ['due', 'future']);
    });

    test('review records attempts, supports quality, caps history and removes puzzles', () async {
      final store = MemoryJsonStore();
      final repo = TrainingRepository(store);
      final p1 = makePuzzle('p1', sourceGameId: 'game-a');
      final p2 = makePuzzle('p2', sourceGameId: 'game-a');
      final p3 = makePuzzle('p3', sourceGameId: 'game-b');
      await repo.addPuzzles([p1, p2, p3]);
      expect(await repo.attempts(), isEmpty);

      final failed = await repo.review(p1, now: now, correct: false);
      expect(failed.intervalDays, 1);
      expect(failed.lastQuality, 1);
      final eased = await repo.review(p1, now: now, quality: 5);
      expect(eased.lastQuality, 5);
      expect(eased.ease, greaterThan(failed.ease));
      await repo.review(p2, now: now, quality: 4);
      final attempts = await repo.attempts();
      expect(attempts.map((a) => a.puzzleId).toList(), ['p1', 'p1', 'p2']);
      expect(attempts.map((a) => a.correct).toList(), [false, true, true]);
      expect(attempts.first.at, now);

      // removeForGame deletes matching puzzles and their cards.
      expect(await repo.removeForGame('game-a'), 2);
      expect(await repo.removeForGame('game-a'), 0);
      expect((await repo.allPuzzles()).map((p) => p.id).toList(), ['p3']);
      expect(await repo.cards(), isEmpty);
      expect((await repo.attempts()).map((a) => a.puzzleId).toList(), ['p1', 'p1', 'p2'],
          reason: 'attempt history is kept');

      await repo.removePuzzle('p3');
      expect(await repo.allPuzzles(), isEmpty);

      // Persistence round-trip.
      await repo.addPuzzles([makePuzzle('p4')]);
      await repo.review(makePuzzle('p4'), now: now, correct: true);
      final reloaded = TrainingRepository(store);
      expect((await reloaded.allPuzzles()).map((p) => p.id).toList(), ['p4']);
      expect((await reloaded.cards())['p4']!.repetitions, 1);
      expect((await reloaded.attempts()).last.puzzleId, 'p4');
    });

    test('attempt history is capped at 300 entries', () async {
      final store = MemoryJsonStore();
      final repo = TrainingRepository(store);
      final p = makePuzzle('p1');
      await repo.addPuzzles([p]);
      for (var i = 0; i < 305; i++) {
        await repo.review(p, now: now.add(Duration(minutes: i)), correct: i.isEven);
      }
      final attempts = await repo.attempts();
      expect(attempts, hasLength(300));
      expect(attempts.first.at, now.add(const Duration(minutes: 5)));
      expect(attempts.last.at, now.add(const Duration(minutes: 304)));
    });

    test('PuzzleAttempt JSON round-trip and bad docs', () async {
      final a = PuzzleAttempt(puzzleId: 'p1', correct: true, at: now);
      final back = PuzzleAttempt.fromJson(a.toJson());
      expect(back.puzzleId, 'p1');
      expect(back.correct, isTrue);
      expect(back.at.toUtc(), now);
      final empty = PuzzleAttempt.fromJson(const {});
      expect(empty.puzzleId, '');
      expect(empty.correct, isFalse);
      expect(empty.at, isA<DateTime>());

      final store = MemoryJsonStore();
      store.corrupt('training', 'not json');
      final repo = TrainingRepository(store);
      expect(await repo.allPuzzles(), isEmpty);
      expect(await repo.cards(), isEmpty);
      expect(await repo.attempts(), isEmpty);
      await store.write('training', {
        'puzzles': [42, makePuzzle('ok').toJson()],
        'srs': {'ok': 'bad', 'ignored': makePuzzle('x').toJson()},
        'attempts': [17],
      });
      final repo2 = TrainingRepository(store);
      expect((await repo2.allPuzzles()).map((p) => p.id).toList(), ['ok']);
      expect(await repo2.cards(), isEmpty);
      expect(await repo2.attempts(), isEmpty);
    });
  });

  group('StatsRepository', () {
    test('loads defaults, saves, caches and reloads with force', () async {
      final store = MemoryJsonStore();
      final repo = StatsRepository(store);
      final initial = await repo.load();
      expect(initial.rating, 1200);
      expect(identical(await repo.load(), initial), isTrue);

      final updated = initial.recordPuzzle(correct: true, now: DateTime.utc(2026, 3, 1));
      await repo.save(updated);
      expect(identical(await repo.load(), updated), isTrue);
      final forced = await repo.load(force: true);
      expect(forced.puzzlesAttempted, 1);
      expect(forced.puzzlesSolved, 1);

      final fresh = StatsRepository(store);
      final loaded = await fresh.load();
      expect(loaded.puzzlesAttempted, 1);
      expect(loaded.puzzlesSolved, 1);

      // Corrupt JSON falls back to defaults.
      store.corrupt('stats', '{oops');
      final corrupt = await fresh.load(force: true);
      expect(corrupt.rating, 1200);
      expect(corrupt.gamesPlayed, 0);
    });
  });

  group('filterGames', () {
    final games = [
      makeGame(id: '1', createdAt: DateTime.utc(2026, 1, 1), playerColor: Side.white, openingName: 'Italian Game'),
      makeGame(
        id: '2',
        createdAt: DateTime.utc(2026, 1, 2),
        result: GameResult.blackWins,
        playerColor: Side.white,
        source: 'pgn',
        white: 'Magnus',
      ),
      makeGame(
        id: '3',
        createdAt: DateTime.utc(2026, 1, 3),
        result: GameResult.draw,
        playerColor: Side.black,
        openingName: 'Sicilian Defense',
      ),
      makeGame(id: '4', createdAt: DateTime.utc(2026, 1, 4), result: GameResult.whiteWins, playerColor: Side.black),
    ];

    test('filters by query across players, opening and event', () {
      expect(filterGames(games).map((g) => g.id).toList(), ['1', '2', '3', '4']);
      expect(filterGames(games, query: '  magnus ').map((g) => g.id).toList(), ['2']);
      expect(filterGames(games, query: 'BOB').map((g) => g.id).toList(), ['1', '2', '3', '4']);
      expect(filterGames(games, query: 'italian').map((g) => g.id).toList(), ['1']);
      expect(filterGames(games, query: 'sicilian').map((g) => g.id).toList(), ['3']);
      expect(filterGames(games, query: 'test event').map((g) => g.id).toList(), ['1', '2', '3', '4']);
      expect(filterGames(games, query: 'nothing'), isEmpty);
    });

    test('filters by source and result from the player perspective', () {
      expect(filterGames(games, source: 'pgn').map((g) => g.id).toList(), ['2']);
      expect(filterGames(games, source: '').map((g) => g.id).toList(), ['1', '2', '3', '4']);
      expect(filterGames(games, result: 'win').map((g) => g.id).toList(), ['1']);
      expect(filterGames(games, result: 'loss').map((g) => g.id).toList(), ['2', '4']);
      expect(filterGames(games, result: 'draw').map((g) => g.id).toList(), ['3']);
      expect(filterGames(games, result: 'win', query: 'italian').map((g) => g.id).toList(), ['1']);
      expect(filterGames(games, source: 'online', result: 'draw'), isEmpty);
    });

    test('botEloFor maps bot strengths', () {
      expect(botEloFor(const StrengthSetting.full()), StrengthSetting.maxElo);
      expect(botEloFor(const StrengthSetting.elo(1500)), 1500);
      expect(botEloFor(const StrengthSetting.elo(10)), StrengthSetting.minElo);
    });
  });
}
