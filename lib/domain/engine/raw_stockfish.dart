import 'package:dartchess/dartchess.dart';

import 'engine_types.dart';
import 'uci_protocol.dart';

/// The bare-engine opponent: no persona, no opening book, no randomness.
///
/// Unlike the eight [BotPersonality] characters, Raw Stockfish always plays the
/// engine's top move. Its strength comes only from the `UCI_LimitStrength` /
/// `UCI_Elo` setting, which makes it the honest yardstick for the player's
/// progress.
abstract final class RawStockfish {
  static const String name = 'Raw Stockfish';
  static const String fullName = 'Raw Stockfish 19';
  static const String tagline = 'No persona. No book. No mercy.';
  static const String description =
      'The bare Stockfish 19 binary. Every move is the engine\'s first choice at the strength '
      'you set — no opening book, no sampled alternatives, no deliberate blunders. Use it as '
      'a sparring partner when you want a clean, repeatable benchmark.';

  /// Identity colour used for avatars and name plates.
  static const int accentColor = 0xFF3D5A6C;

  static const int minThinkMs = 60;
  static const int maxThinkMs = 5000;
  static const int defaultThinkMs = 1600;

  /// Selectable thinking budgets shown in the setup screen.
  static const List<EngineThinkPreset> thinkPresets = EngineThinkPreset.all;

  static int clampThinkMs(int millis) => millis.clamp(minThinkMs, maxThinkMs);

  /// The engine's best legal move, or `null` when the search did not produce one.
  ///
  /// This intentionally ignores every line after the first: a raw engine does
  /// not sample, bluff or follow a book.
  static Move? chooseMove({
    required Position position,
    required SearchResult result,
  }) {
    if (result.cancelled || result.error != null) return null;
    final uci = result.bestMoveUci ?? result.best?.firstMove;
    if (uci == null) return null;
    final move = EngineMoves.fromEngine(position, uci);
    if (move == null || !position.isLegal(move)) return null;
    return move;
  }
}

/// A named per-move thinking budget for Raw Stockfish.
class EngineThinkPreset {
  const EngineThinkPreset({
    required this.id,
    required this.label,
    required this.description,
    required this.movetimeMs,
  });

  final String id;
  final String label;
  final String description;
  final int movetimeMs;

  static const EngineThinkPreset quick = EngineThinkPreset(
    id: 'quick',
    label: 'Quick',
    description: '0.6 s · instant replies',
    movetimeMs: 600,
  );

  static const EngineThinkPreset balanced = EngineThinkPreset(
    id: 'balanced',
    label: 'Balanced',
    description: '1.6 s · club strength',
    movetimeMs: RawStockfish.defaultThinkMs,
  );

  static const EngineThinkPreset deep = EngineThinkPreset(
    id: 'deep',
    label: 'Deep',
    description: '4 s · maximum thought',
    movetimeMs: 4000,
  );

  static const List<EngineThinkPreset> all = [quick, balanced, deep];

  static EngineThinkPreset byId(String id) =>
      all.firstWhere((preset) => preset.id == id, orElse: () => balanced);

  /// The preset closest to [millis], used when restoring a game.
  static EngineThinkPreset nearestTo(int millis) {
    var best = all.first;
    var bestDistance = (best.movetimeMs - millis).abs();
    for (final preset in all.skip(1)) {
      final distance = (preset.movetimeMs - millis).abs();
      if (distance < bestDistance) {
        best = preset;
        bestDistance = distance;
      }
    }
    return best;
  }
}
