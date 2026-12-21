import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../chess/chess_game.dart';
import '../engine/raw_stockfish.dart';

/// Immutable description of a game about to be played.
class PlayConfig {
  const PlayConfig({
    required this.playerSide,
    required this.timeControl,
    this.botId,
    this.startFen,
    this.blindfold = false,
    this.source = 'local',
    this.title,
    this.rawThinkMs = RawStockfish.defaultThinkMs,
  });

  /// `null` means "Custom Stockfish" at the user's strength setting. Otherwise
  /// a [BotPersonality.id].
  final String? botId;
  final Side playerSide;
  final TimeControl timeControl;

  /// Custom starting position; `null` means the standard initial position.
  final String? startFen;
  final bool blindfold;
  final String source;
  final String? title;

  /// Per-move thinking budget for the raw Stockfish opponent.
  ///
  /// Ignored when [botId] names a personality: each character has its own
  /// [BotPersonality.thinkTime]. Always clamped by the engine layer.
  final int rawThinkMs;

  bool get isCustomEngine => botId == null;

  /// True when the opponent is the bare engine rather than a personality.
  bool get isRawStockfish => botId == null;

  String get startFenOrDefault => startFen ?? Chess.initial.fen;

  PlayConfig copyWith({
    Side? playerSide,
    TimeControl? timeControl,
    bool? blindfold,
    int? rawThinkMs,
  }) =>
      PlayConfig(
        botId: botId,
        playerSide: playerSide ?? this.playerSide,
        timeControl: timeControl ?? this.timeControl,
        startFen: startFen,
        blindfold: blindfold ?? this.blindfold,
        source: source,
        title: title,
        rawThinkMs: rawThinkMs ?? this.rawThinkMs,
      );
}

abstract final class PlayConfigResolver {
  static const List<String> colorChoices = ['white', 'black', 'random'];

  /// Resolves the setup screen's colour choice to a concrete side.
  static Side resolveSide(String choice, {math.Random? random}) {
    switch (choice) {
      case 'black':
        return Side.black;
      case 'random':
        return (random ?? math.Random()).nextBool() ? Side.white : Side.black;
      default:
        return Side.white;
    }
  }
}
