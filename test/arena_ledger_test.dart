import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/data/storage/json_store.dart';
import 'package:gambit/data/storage/repositories.dart';
import 'package:gambit/domain/bots/bot_personality.dart';
import 'package:gambit/domain/chess/chess_game.dart';
import 'package:gambit/domain/engine/raw_stockfish.dart';
import 'package:gambit/domain/exhibition/arena_ledger.dart';
import 'package:gambit/domain/exhibition/engine_arena.dart';
import 'package:gambit/domain/play/play_logic.dart';

void main() {
  group('ArenaOutcome', () {
    test('has readable full and short labels', () {
      expect(ArenaOutcome.rawWin.label, 'Raw Stockfish win');
      expect(ArenaOutcome.botWin.label, 'Bot win');
      expect(ArenaOutcome.draw.label, 'Draw');
      expect(ArenaOutcome.rawWin.shortLabel, 'Win');
      expect(ArenaOutcome.botWin.shortLabel, 'Loss');
      expect(ArenaOutcome.draw.shortLabel, 'Draw');
    });
  });

  group('ArenaRecord', () {
    test('empty record has no games and zero score rate', () {
      const record = ArenaRecord();
      expect(record.games, 0);
      expect(record.scoreRate, 0);
      expect(record.label, '0–0–0');
    });

    test('recording outcomes accumulates wins, draws and losses', () {
      var record = const ArenaRecord();
      record = record.record(ArenaOutcome.rawWin).record(ArenaOutcome.rawWin);
      record = record.record(ArenaOutcome.draw).record(ArenaOutcome.botWin);
      expect(record.rawWins, 2);
      expect(record.draws, 1);
      expect(record.botWins, 1);
      expect(record.games, 4);
      expect(record.label, '2–1–1');
      expect(record.scoreRate, closeTo(0.625, 1e-9));
    });

    test('JSON round-trips and tolerates missing or invalid values', () {
      const record = ArenaRecord(rawWins: 3, botWins: 1, draws: 2);
      expect(ArenaRecord.fromJson(record.toJson()), record);
      expect(record.hashCode, ArenaRecord.fromJson(record.toJson()).hashCode);
      expect(record.toJson(), {'rawWins': 3, 'botWins': 1, 'draws': 2});

      expect(
        ArenaRecord.fromJson({'rawWins': -4, 'botWins': 2.9, 'draws': 'oops'}),
        const ArenaRecord(rawWins: 0, botWins: 2, draws: 0),
      );
      expect(ArenaRecord.fromJson(const {}), const ArenaRecord());
      expect(const ArenaRecord(rawWins: 1), isNot(const ArenaRecord(draws: 1)));
    });
  });

  group('ArenaLedger', () {
    test('starts empty and accumulates per-opponent records', () {
      const ledger = ArenaLedger();
      expect(ledger.isEmpty, isTrue);
      expect(ledger.totalGames, 0);
      expect(ledger.recordFor('zen-yuki'), const ArenaRecord());

      final next = ledger
          .withResult('zen-yuki', ArenaOutcome.rawWin)
          .withResult('zen-yuki', ArenaOutcome.draw)
          .withResult('reckless-rita', ArenaOutcome.botWin);
      expect(ledger.isEmpty, isTrue, reason: 'original ledger is immutable');
      expect(next.recordFor('zen-yuki').label, '1–1–0');
      expect(next.recordFor('reckless-rita').label, '0–0–1');
      expect(next.recordFor('wall-walter'), const ArenaRecord());
      expect(next.rawWins, 1);
      expect(next.draws, 1);
      expect(next.botWins, 1);
      expect(next.totalGames, 3);
    });

    test('classifies match endings from Raw Stockfish perspective', () {
      const rawWhite = ExhibitionSetup(rawPlaysWhite: true);
      const rawBlack = ExhibitionSetup(rawPlaysWhite: false);
      const whiteWin = EndState(result: GameResult.whiteWins, reason: EndReason.checkmate, winner: Side.white);
      const blackWin = EndState(result: GameResult.blackWins, reason: EndReason.checkmate, winner: Side.black);
      const draw = EndState(result: GameResult.draw, reason: EndReason.stalemate);

      expect(ArenaLedger.outcomeFor(end: whiteWin, setup: rawWhite), ArenaOutcome.rawWin);
      expect(ArenaLedger.outcomeFor(end: blackWin, setup: rawWhite), ArenaOutcome.botWin);
      expect(ArenaLedger.outcomeFor(end: whiteWin, setup: rawBlack), ArenaOutcome.botWin);
      expect(ArenaLedger.outcomeFor(end: blackWin, setup: rawBlack), ArenaOutcome.rawWin);
      expect(ArenaLedger.outcomeFor(end: draw, setup: rawWhite), ArenaOutcome.draw);
      expect(ArenaLedger.outcomeFor(end: draw, setup: rawBlack), ArenaOutcome.draw);
    });

    test('JSON round-trips, omits empty records and drops malformed entries', () {
      final ledger = const ArenaLedger()
          .withResult('zen-yuki', ArenaOutcome.rawWin)
          .withResult('zen-yuki', ArenaOutcome.botWin)
          .withResult('gambit-gus', ArenaOutcome.draw);
      final json = ledger.toJson();
      expect(json['v'], 1);
      expect((json['records'] as Map).keys.toSet(), {'zen-yuki', 'gambit-gus'});
      expect(ArenaLedger.fromJson(json), ledger);
      expect(ArenaLedger.fromJson(json).hashCode, ledger.hashCode);

      final messy = ArenaLedger.fromJson({
        'records': {
          'zen-yuki': {'rawWins': 2, 'draws': 1},
          'broken': 'not-a-map',
          'zero': {'rawWins': 0, 'botWins': 0, 'draws': 0},
          'partial': {'rawWins': 1, 'botWins': 7, 'draws': 2},
        },
      });
      expect(messy.records.keys.toSet(), {'zen-yuki', 'partial'});
      expect(messy.recordFor('zen-yuki'), const ArenaRecord(rawWins: 2, draws: 1));
      expect(messy.recordFor('partial').label, '1–2–7');
      expect(messy.totalGames, 13);
      expect(ArenaLedger.fromJson({'records': 'nope'}), const ArenaLedger());
      expect(const ArenaLedger().toJson()['records'], isEmpty);
    });

    test('equality compares record contents rather than map identity', () {
      final a = const ArenaLedger().withResult('zen-yuki', ArenaOutcome.rawWin);
      final b = const ArenaLedger().withResult('zen-yuki', ArenaOutcome.rawWin);
      final c = const ArenaLedger().withResult('zen-yuki', ArenaOutcome.draw);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('ArenaGauntlet', () {
    test('schedules all eight personalities once with alternating colours', () {
      const base = ExhibitionSetup(
        opponentId: 'zen-yuki',
        rawPlaysWhite: false,
        rawThinkPreset: EngineThinkPreset.deep,
        pace: ArenaPace.brisk,
      );
      final fixtures = ArenaGauntlet.fixtures(base: base);
      expect(fixtures, hasLength(8));
      expect(
        fixtures.map((f) => f.opponentId).toList(),
        BotPersonality.all.map((b) => b.id).toList(),
      );
      for (var i = 0; i < fixtures.length; i++) {
        expect(fixtures[i].rawPlaysWhite, i.isEven, reason: 'fixture $i colours');
        expect(fixtures[i].rawThinkPreset, EngineThinkPreset.deep);
        expect(fixtures[i].pace, ArenaPace.brisk);
      }
      expect(fixtures.first.rawSide, Side.white);
      expect(fixtures[1].rawSide, Side.black);
    });

    test('default fixtures use the default exhibition settings', () {
      final fixtures = ArenaGauntlet.fixtures();
      expect(fixtures, hasLength(8));
      expect(fixtures.first.opponentId, 'reckless-rita');
      expect(fixtures.first.rawThinkPreset, EngineThinkPreset.balanced);
      expect(fixtures.first.pace, ArenaPace.normal);
      expect(fixtures.every((f) => f.rawThinkPreset == EngineThinkPreset.balanced), isTrue);
    });
  });

  group('GauntletSummary', () {
    test('aggregates wins, draws and losses across the fixtures', () {
      final results = [
        for (final bot in BotPersonality.all)
          GauntletResult(
            opponentId: bot.id,
            outcome: switch (bot.id) {
              'trickster-tia' => ArenaOutcome.botWin,
              'careful-carla' || 'blitz-bruno' => ArenaOutcome.draw,
              _ => ArenaOutcome.rawWin,
            },
          ),
      ];
      final summary = GauntletSummary(results);
      expect(summary.matches, 8);
      expect(summary.complete, isTrue);
      expect(summary.rawWins, 5);
      expect(summary.draws, 2);
      expect(summary.botWins, 1);
      expect(summary.outcomeFor('zen-yuki'), ArenaOutcome.rawWin);
      expect(summary.outcomeFor('trickster-tia'), ArenaOutcome.botWin);

      const partial = GauntletSummary([
        GauntletResult(opponentId: 'zen-yuki', outcome: ArenaOutcome.botWin),
      ]);
      expect(partial.complete, isFalse);
      expect(partial.outcomeFor('zen-yuki'), ArenaOutcome.botWin);
      expect(partial.outcomeFor('reckless-rita'), isNull);
      expect(partial.botWins, 1);
      expect(partial.rawWins, 0);
    });
  });

  group('ArenaLedgerRepository', () {
    test('loads an empty ledger when nothing is stored', () async {
      final repo = ArenaLedgerRepository(MemoryJsonStore());
      expect(await repo.load(), const ArenaLedger());
    });

    test('saves and reloads records with caching and force reload', () async {
      final store = MemoryJsonStore();
      final repo = ArenaLedgerRepository(store);
      final ledger = const ArenaLedger()
          .withResult('zen-yuki', ArenaOutcome.rawWin)
          .withResult('zen-yuki', ArenaOutcome.draw);
      await repo.save(ledger);
      expect(store.writes, 1);

      final cached = await repo.load();
      expect(identical(cached, ledger), isTrue);
      final fresh = ArenaLedgerRepository(store);
      expect(await fresh.load(), ledger);
      expect(await repo.load(force: true), ledger);
    });

    test('falls back to an empty ledger for corrupt documents', () async {
      final store = MemoryJsonStore();
      await store.write('arena_ledger', {
        'records': {
          'zen-yuki': {'rawWins': 2, 'botWins': 1, 'draws': 0},
          'junk': [1, 2, 3],
        },
      });
      final repo = ArenaLedgerRepository(store);
      final loaded = await repo.load();
      expect(loaded.recordFor('zen-yuki').label, '2–0–1');
      expect(loaded.records.keys, ['zen-yuki']);

      final corrupt = OnTheFlyJsonStore({'arena_ledger': 'not-a-map'});
      final fallback = ArenaLedgerRepository(corrupt);
      expect(await fallback.load(), const ArenaLedger());
    });
  });
}

/// Minimal store that returns a non-map document to exercise error handling.
class OnTheFlyJsonStore implements JsonDocumentStore {
  OnTheFlyJsonStore(this.docs);

  final Map<String, dynamic> docs;
  int writes = 0;

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    final value = docs[key];
    return value is Map<String, dynamic> ? value : null;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) async {
    writes++;
    docs[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    docs.remove(key);
  }
}
