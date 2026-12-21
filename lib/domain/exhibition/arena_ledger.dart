import '../bots/bot_personality.dart';
import '../play/play_logic.dart';
import 'engine_arena.dart';

/// Result of one Engine Arena match from Raw Stockfish's point of view.
enum ArenaOutcome {
  rawWin,
  botWin,
  draw;

  String get label => switch (this) {
        ArenaOutcome.rawWin => 'Raw Stockfish win',
        ArenaOutcome.botWin => 'Bot win',
        ArenaOutcome.draw => 'Draw',
      };

  String get shortLabel => switch (this) {
        ArenaOutcome.rawWin => 'Win',
        ArenaOutcome.botWin => 'Loss',
        ArenaOutcome.draw => 'Draw',
      };
}

/// Running head-to-head record for Raw Stockfish against one personality.
class ArenaRecord {
  const ArenaRecord({this.rawWins = 0, this.botWins = 0, this.draws = 0});

  final int rawWins;
  final int botWins;
  final int draws;

  int get games => rawWins + botWins + draws;

  /// Raw Stockfish's score as a fraction of games played (win = 1, draw = ½).
  double get scoreRate => games == 0 ? 0 : (rawWins + draws * 0.5) / games;

  ArenaRecord record(ArenaOutcome outcome) => switch (outcome) {
        ArenaOutcome.rawWin => ArenaRecord(rawWins: rawWins + 1, botWins: botWins, draws: draws),
        ArenaOutcome.botWin => ArenaRecord(rawWins: rawWins, botWins: botWins + 1, draws: draws),
        ArenaOutcome.draw => ArenaRecord(rawWins: rawWins, botWins: botWins, draws: draws + 1),
      };

  /// Compact `W–D–L` from Raw Stockfish's perspective.
  String get label => '$rawWins–$draws–$botWins';

  Map<String, dynamic> toJson() => {
        'rawWins': rawWins,
        'botWins': botWins,
        'draws': draws,
      };

  factory ArenaRecord.fromJson(Map<String, dynamic> json) {
    int read(String key) {
      final value = json[key];
      if (value is int) return value < 0 ? 0 : value;
      if (value is num) {
        final rounded = value.toInt();
        return rounded < 0 ? 0 : rounded;
      }
      return 0;
    }

    return ArenaRecord(
      rawWins: read('rawWins'),
      botWins: read('botWins'),
      draws: read('draws'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ArenaRecord && other.rawWins == rawWins && other.botWins == botWins && other.draws == draws;

  @override
  int get hashCode => Object.hash(rawWins, botWins, draws);

  @override
  String toString() => 'ArenaRecord($label)';
}

/// Persistent Engine Arena ledger: one [ArenaRecord] per personality id.
class ArenaLedger {
  const ArenaLedger({this.records = const {}});

  final Map<String, ArenaRecord> records;

  ArenaRecord recordFor(String opponentId) => records[opponentId] ?? const ArenaRecord();

  ArenaLedger withResult(String opponentId, ArenaOutcome outcome) {
    final next = Map<String, ArenaRecord>.of(records);
    next[opponentId] = recordFor(opponentId).record(outcome);
    return ArenaLedger(records: Map.unmodifiable(next));
  }

  int get rawWins => _sum((r) => r.rawWins);
  int get botWins => _sum((r) => r.botWins);
  int get draws => _sum((r) => r.draws);
  int get totalGames => rawWins + botWins + draws;
  bool get isEmpty => totalGames == 0;

  int _sum(int Function(ArenaRecord record) pick) {
    var total = 0;
    for (final record in records.values) {
      total += pick(record);
    }
    return total;
  }

  /// Result of [end] from Raw Stockfish's perspective.
  static ArenaOutcome outcomeFor({
    required EndState end,
    required ExhibitionSetup setup,
  }) {
    final winner = end.winner;
    if (winner == null) return ArenaOutcome.draw;
    return setup.isRaw(winner) ? ArenaOutcome.rawWin : ArenaOutcome.botWin;
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'records': {
          for (final entry in records.entries)
            if (entry.value.games > 0) entry.key: entry.value.toJson(),
        },
      };

  /// Tolerant reader: malformed entries are dropped rather than failing the
  /// whole ledger.
  factory ArenaLedger.fromJson(Map<String, dynamic> json) {
    final out = <String, ArenaRecord>{};
    final raw = json['records'];
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is! Map) return;
        try {
          final record = ArenaRecord.fromJson(Map<String, dynamic>.from(value));
          if (record.games > 0) out['$key'] = record;
        } catch (_) {
          // Skip unreadable entries.
        }
      });
    }
    return ArenaLedger(records: Map.unmodifiable(out));
  }

  @override
  bool operator ==(Object other) {
    if (other is! ArenaLedger) return false;
    if (other.records.length != records.length) return false;
    for (final entry in records.entries) {
      if (other.records[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
        records.entries.map((e) => Object.hash(e.key, e.value)),
      );
}

/// One game in an Arena Gauntlet.
class GauntletResult {
  const GauntletResult({required this.opponentId, required this.outcome});

  final String opponentId;
  final ArenaOutcome outcome;
}

/// Aggregated view of the matches played so far in one gauntlet run.
class GauntletSummary {
  const GauntletSummary(this.results);

  final List<GauntletResult> results;

  int get matches => results.length;
  bool get complete => matches == BotPersonality.all.length;
  int get rawWins => results.where((r) => r.outcome == ArenaOutcome.rawWin).length;
  int get botWins => results.where((r) => r.outcome == ArenaOutcome.botWin).length;
  int get draws => results.where((r) => r.outcome == ArenaOutcome.draw).length;

  ArenaOutcome? outcomeFor(String opponentId) {
    for (final result in results) {
      if (result.opponentId == opponentId) return result.outcome;
    }
    return null;
  }
}

/// Schedules the Engine Arena gauntlet: Raw Stockfish plays every personality
/// once, alternating colours each match.
abstract final class ArenaGauntlet {
  static List<ExhibitionSetup> fixtures({ExhibitionSetup base = const ExhibitionSetup()}) => [
        for (var i = 0; i < BotPersonality.all.length; i++)
          base.copyWith(
            opponentId: BotPersonality.all[i].id,
            rawPlaysWhite: i.isEven,
          ),
      ];
}
