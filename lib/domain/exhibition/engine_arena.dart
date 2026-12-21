import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../bots/bot_personality.dart';
import '../engine/engine_types.dart';
import '../engine/raw_stockfish.dart';

/// How long the Arena screen pauses between plies so a match is watchable.
enum ArenaPace {
  brisk(Duration(milliseconds: 90), 'Brisk'),
  normal(Duration(milliseconds: 420), 'Normal'),
  cinematic(Duration(milliseconds: 850), 'Cinematic');

  const ArenaPace(this.pause, this.label);

  final Duration pause;
  final String label;

  static const List<ArenaPace> all = values;
}

/// Immutable description of an exhibition match between [RawStockfish] and
/// one of the eight Gambit personalities.
class ExhibitionSetup {
  const ExhibitionSetup({
    this.opponentId = 'reckless-rita',
    this.rawPlaysWhite = true,
    this.rawThinkPreset = EngineThinkPreset.balanced,
    this.pace = ArenaPace.normal,
  });

  /// Which [BotPersonality] faces the raw engine.
  final String opponentId;
  final bool rawPlaysWhite;

  /// Per-move thinking budget for Raw Stockfish.
  final EngineThinkPreset rawThinkPreset;

  /// Display pacing between moves.
  final ArenaPace pace;

  BotPersonality get opponent => BotPersonality.byId(opponentId);
  Side get rawSide => rawPlaysWhite ? Side.white : Side.black;
  Side get opponentSide => rawSide.opposite;
  bool isRaw(Side side) => side == rawSide;

  String nameFor(Side side) => isRaw(side) ? RawStockfish.name : opponent.name;
  int colorFor(Side side) => isRaw(side) ? RawStockfish.accentColor : opponent.accentColor;

  ExhibitionSetup copyWith({
    String? opponentId,
    bool? rawPlaysWhite,
    EngineThinkPreset? rawThinkPreset,
    ArenaPace? pace,
  }) =>
      ExhibitionSetup(
        opponentId: opponentId ?? this.opponentId,
        rawPlaysWhite: rawPlaysWhite ?? this.rawPlaysWhite,
        rawThinkPreset: rawThinkPreset ?? this.rawThinkPreset,
        pace: pace ?? this.pace,
      );
}

/// One chosen Arena move plus the engine's reasoning metadata.
class ArenaChoice {
  const ArenaChoice({
    required this.move,
    required this.san,
    required this.fromBook,
    required this.blunderInjected,
    this.depth = 0,
    this.nodes = 0,
    this.nps,
  });

  final Move move;
  final String san;

  /// True when the personality followed the opening book.
  final bool fromBook;

  /// True when a personality deliberately sampled an inferior candidate.
  final bool blunderInjected;

  final int depth;
  final int nodes;
  final int? nps;
}

/// Pure move-selection rules for the Engine Arena, independent of widgets.
abstract final class ArenaEngine {
  /// Thinking budget for [side]'s next move.
  static int thinkTimeMs({
    required Side side,
    required ExhibitionSetup setup,
    bool batterySaver = false,
  }) {
    final int base;
    if (setup.isRaw(side)) {
      base = RawStockfish.clampThinkMs(setup.rawThinkPreset.movetimeMs);
    } else {
      base = setup.opponent.thinkTime.inMilliseconds.clamp(250, 2500);
    }
    return batterySaver ? base.clamp(RawStockfish.minThinkMs, 220) : base;
  }

  /// Raw Stockfish asks for one line (the best move); personalities ask for
  /// their usual MultiPV candidate set.
  static int multiPv({
    required Position position,
    required Side side,
    required ExhibitionSetup setup,
  }) =>
      setup.isRaw(side) ? 1 : BotEngine.multiPvFor(setup.opponent, position);

  /// Strength applied before searching: Raw Stockfish uses the user's strength
  /// setting, personalities use their own rating.
  static StrengthSetting strengthFor({
    required Side side,
    required ExhibitionSetup setup,
    required StrengthSetting rawStrength,
  }) =>
      setup.isRaw(side) ? rawStrength : setup.opponent.effectiveStrength;

  static SearchRequest request({
    required Position position,
    required Side side,
    required ExhibitionSetup setup,
    bool batterySaver = false,
  }) =>
      SearchRequest(
        fen: position.fen,
        multiPv: multiPv(position: position, side: side, setup: setup),
        limits: SearchLimits(movetimeMs: thinkTimeMs(side: side, setup: setup, batterySaver: batterySaver)),
        priority: SearchPriority.analysis,
        tag: 'arena',
      );

  /// Chooses [side]'s move from a completed [result].
  ///
  /// Raw Stockfish always returns its top move. A personality samples its
  /// MultiPV lines (including book and blunder behaviour); if that yields no
  /// legal move, the engine's best move is used as a safety net.
  static ArenaChoice? chooseMove({
    required Position position,
    required SearchResult result,
    required Side side,
    required ExhibitionSetup setup,
    List<String> openingMovesSan = const [],
    math.Random? random,
  }) {
    if (result.cancelled || result.error != null) return null;
    final elapsedMs = result.elapsed.inMilliseconds;
    final nps = elapsedMs > 0 ? (result.nodes * 1000 / elapsedMs).round() : null;

    if (!setup.isRaw(side)) {
      final botChoice = BotEngine.chooseMove(
        position: position,
        lines: result.lines,
        bot: setup.opponent,
        random: random,
        openingMovesSan: openingMovesSan,
      );
      if (botChoice != null) {
        final move = Move.parse(botChoice.moveUci);
        if (move != null && position.isLegal(move)) {
          return ArenaChoice(
            move: move,
            san: botChoice.san ?? position.makeSan(move).$2,
            fromBook: botChoice.fromBook,
            blunderInjected: botChoice.blunderInjected,
            depth: result.depth,
            nodes: result.nodes,
            nps: nps,
          );
        }
      }
    }

    final move = RawStockfish.chooseMove(position: position, result: result);
    if (move == null) return null;
    return ArenaChoice(
      move: move,
      san: position.makeSan(move).$2,
      fromBook: false,
      blunderInjected: false,
      depth: result.depth,
      nodes: result.nodes,
      nps: nps,
    );
  }
}
