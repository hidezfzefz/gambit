import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../chess/position_utils.dart';
import '../engine/engine_types.dart';
import '../engine/evaluation.dart';
import '../engine/uci_protocol.dart';

/// A computer opponent with a distinctive playing style.
///
/// Personalities are implemented by drawing from Stockfish MultiPV candidates
/// with a temperature-weighted distribution and, for the weaker characters, a
/// small chance of choosing a deliberately inferior candidate. This keeps the
/// bot's nominal Elo meaningful while producing the human-like errors and
/// stylistic quirks that make each opponent feel different.
class BotPersonality {
  const BotPersonality({
    required this.id,
    required this.name,
    required this.tagline,
    required this.description,
    required this.elo,
    required this.accentColor,
    required this.candidateLines,
    required this.temperature,
    required this.blunderChance,
    required this.thinkTime,
    this.strength,
    this.prefersBook = true,
    this.prefersOpenPositions = false,
    this.prefersChecks = false,
  });

  final String id;
  final String name;
  final String tagline;
  final String description;

  /// Nominal playing strength shown in the UI and used for local rating maths.
  final int elo;

  /// ARGB accent colour for the bot's avatar.
  final int accentColor;

  /// How many MultiPV lines the bot considers (2–4 gives natural variety).
  final int candidateLines;

  /// Softmax temperature in centipawns. Low = almost always best move.
  final double temperature;

  /// Chance of an intentional inaccuracy/blunder when at least two candidates
  /// exist. The injected error always comes from the MultiPV candidate list so
  /// the move is still legal and plausible.
  final double blunderChance;

  /// Typical thinking time (bot also respects the game clock).
  final Duration thinkTime;

  /// Stockfish `UCI_Elo` target. `null` means full strength.
  final StrengthSetting? strength;

  /// Whether the bot follows the built-in opening book in the opening.
  final bool prefersBook;

  /// Gambit Gus likes open, tactical positions and avoids closed ones.
  final bool prefersOpenPositions;

  /// Trickster Tia gives a small bonus to checking moves.
  final bool prefersChecks;

  StrengthSetting get engineStrength => strength ?? StrengthSetting.elo(elo.clamp(StrengthSetting.minElo, StrengthSetting.maxElo));

  /// Strength setting applied before this bot's searches.
  StrengthSetting get effectiveStrength {
    if (strength != null) return strength!;
    if (elo >= StrengthSetting.maxElo) return const StrengthSetting.full();
    return StrengthSetting.elo(elo.clamp(StrengthSetting.minElo, StrengthSetting.maxElo));
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'elo': elo,
      };

  /// The eight built-in personalities.
  static const List<BotPersonality> all = [
    BotPersonality(
      id: 'reckless-rita',
      name: 'Reckless Rita',
      tagline: 'Attack first. Regret later.',
      description:
          'Rita loves open lines, sacrifices and king hunts. She wanders out of book early and '
          'occasionally hangs a piece in her enthusiasm, so punish her calmly.',
      elo: 1400,
      accentColor: 0xFFE4572E,
      candidateLines: 4,
      temperature: 150,
      blunderChance: 0.22,
      thinkTime: Duration(milliseconds: 450),
      prefersOpenPositions: true,
      prefersChecks: true,
    ),
    BotPersonality(
      id: 'wall-walter',
      name: 'Wall Walter',
      tagline: 'Nothing gets through.',
      description:
          'A stubborn defender who builds a fortress and waits for you to overreach. Walter '
          'rarely blunders but can be too passive when a sharp continuation is needed.',
      elo: 1650,
      accentColor: 0xFF6C8EAD,
      candidateLines: 2,
      temperature: 45,
      blunderChance: 0.025,
      thinkTime: Duration(milliseconds: 900),
    ),
    BotPersonality(
      id: 'gambit-gus',
      name: 'Gambit Gus',
      tagline: 'A pawn is a small price for glory.',
      description:
          'A romantic attacker who follows the book for a few moves, then happily gives material '
          'for activity. Sharp, open positions bring out his best and worst.',
      elo: 1550,
      accentColor: 0xFF9B5DE5,
      candidateLines: 3,
      temperature: 120,
      blunderChance: 0.14,
      thinkTime: Duration(milliseconds: 650),
      prefersOpenPositions: true,
      prefersChecks: true,
    ),
    BotPersonality(
      id: 'careful-carla',
      name: 'Careful Carla',
      tagline: 'Measure twice, move once.',
      description:
          'Carla is a solid positional player who avoids risk and squeezes small advantages. '
          'If you leave a weakness, she will find it eventually.',
      elo: 2050,
      accentColor: 0xFF2D7D46,
      candidateLines: 2,
      temperature: 30,
      blunderChance: 0.008,
      thinkTime: Duration(milliseconds: 1500),
    ),
    BotPersonality(
      id: 'trickster-tia',
      name: 'Trickster Tia',
      tagline: 'It is never just a pawn.',
      description:
          'Tia thrives on complications, traps and checks. She is dangerous when pieces are '
          'hanging and a little less reliable in quiet endgames.',
      elo: 1900,
      accentColor: 0xFFD9891A,
      candidateLines: 3,
      temperature: 85,
      blunderChance: 0.055,
      thinkTime: Duration(milliseconds: 1100),
      prefersChecks: true,
    ),
    BotPersonality(
      id: 'patient-pavel',
      name: 'Patient Pavel',
      tagline: 'The endgame is where I live.',
      description:
          'Pavel steers for long games and technical endgames. He will trade queens, improve '
          'every piece and make you prove your technique.',
      elo: 1780,
      accentColor: 0xFF3F7CAC,
      candidateLines: 3,
      temperature: 55,
      blunderChance: 0.035,
      thinkTime: Duration(milliseconds: 1000),
    ),
    BotPersonality(
      id: 'blitz-bruno',
      name: 'Blitz Bruno',
      tagline: 'Your clock is already low.',
      description:
          'A fast, practical calculator who plays strong moves quickly and pounces on slow '
          'reactions. Best faced with a clock running.',
      elo: 2300,
      accentColor: 0xFFC43D5B,
      candidateLines: 2,
      temperature: 60,
      blunderChance: 0.035,
      thinkTime: Duration(milliseconds: 300),
      prefersOpenPositions: true,
    ),
    BotPersonality(
      id: 'zen-yuki',
      name: 'Zen Yuki',
      tagline: 'Every move is the whole game.',
      description:
          'Yuki is the house Grandmaster: full Stockfish strength, almost always the top choice, '
          'and utterly unflappable. A benchmark, not a mercy.',
      elo: 2800,
      accentColor: 0xFF5E6B7A,
      candidateLines: 1,
      temperature: 15,
      blunderChance: 0,
      thinkTime: Duration(milliseconds: 2000),
      strength: StrengthSetting.full(),
    ),
  ];

  static BotPersonality byId(String id) => all.firstWhere(
        (b) => b.id == id,
        orElse: () => all.first,
      );
}

/// A bot's selected move and why it was played.
class BotChoice {
  const BotChoice({
    required this.moveUci,
    required this.multipvIndex,
    required this.fromBook,
    required this.blunderInjected,
    this.scoreCp,
    this.san,
  });

  /// Legal `dartchess` UCI move (castling king-onto-rook).
  final String moveUci;

  /// 1-based MultiPV rank chosen.
  final int multipvIndex;
  final bool fromBook;
  final bool blunderInjected;
  final int? scoreCp;
  final String? san;
}

/// Chooses bot moves from MultiPV candidates.
abstract final class BotEngine {
  /// How many MultiPV lines to request for [bot] in [position].
  static int multiPvFor(BotPersonality bot, Position position) {
    final legal = legalMoves(position).length;
    if (legal <= 1) return 1;
    return bot.candidateLines.clamp(1, math.min(8, legal));
  }

  /// Picks a move deterministically from the supplied [random] source.
  ///
  /// [lines] are MultiPV lines in engine UCI from the current position's point
  /// of view. [openingMovesSan] is the SAN history of the game so far, used to
  /// let book-following bots play theory. Returns `null` only if no line
  /// contains a legal move.
  static BotChoice? chooseMove({
    required Position position,
    required List<PvLine> lines,
    required BotPersonality bot,
    math.Random? random,
    List<String> openingMovesSan = const [],
  }) {
    final rng = random ?? math.Random();
    final candidates = _legalCandidates(position, lines);

    // 1. Opening book for bookish bots during the opening.
    final bookChoice = _bookChoice(
      position: position,
      bot: bot,
      rng: rng,
      openingMovesSan: openingMovesSan,
    );
    if (bookChoice != null) return bookChoice;

    if (candidates.isEmpty) return null;
    if (candidates.length == 1) {
      final only = candidates.first;
      return BotChoice(
        moveUci: only.uci,
        multipvIndex: only.multipv,
        fromBook: false,
        blunderInjected: false,
        scoreCp: only.moverScoreCp,
        san: only.san,
      );
    }

    // 2. Blunder injection: deliberately pick an inferior candidate. The
    // probability is scaled down when the player has no clock to punish it and
    // never fires if the position is already lost for the bot (no reason to
    // make a bad position worse in a way that feels unfair).
    final bestScore = candidates.first.moverScoreCp;
    final losing = bestScore < -450;
    if (!losing && rng.nextDouble() < bot.blunderChance) {
      final worse = _worseCandidates(candidates);
      if (worse.isNotEmpty) {
        final pick = _weightedPick(
          worse,
          bot: bot,
          position: position,
          rng: rng,
          // Higher temperature makes the bot more likely to pick a random
          // inferior move rather than the second best.
          scoreForWeight: (c) => -c.moverScoreCp / 80.0 + (c.index - 1) * 0.35,
        );
        return BotChoice(
          moveUci: pick.uci,
          multipvIndex: pick.multipv,
          fromBook: false,
          blunderInjected: true,
          scoreCp: pick.moverScoreCp,
          san: pick.san,
        );
      }
    }

    // 3. Normal temperature-weighted sampling over the candidate list.
    final picked = _weightedPick(
      candidates,
      bot: bot,
      position: position,
      rng: rng,
      scoreForWeight: (c) {
        var score = c.moverScoreCp.toDouble();
        if (bot.prefersChecks && givesCheck(position, c.move)) score += bot.temperature * 0.6;
        if (bot.prefersOpenPositions) score += _opennessBonus(position, c.move);
        return (score - bestScore) / math.max(1.0, bot.temperature);
      },
    );
    return BotChoice(
      moveUci: picked.uci,
      multipvIndex: picked.multipv,
      fromBook: false,
      blunderInjected: false,
      scoreCp: picked.moverScoreCp,
      san: picked.san,
    );
  }

  static BotChoice? _bookChoice({
    required Position position,
    required BotPersonality bot,
    required math.Random rng,
    required List<String> openingMovesSan,
  }) {
    if (!bot.prefersBook) return null;
    // Book ends early for the weaker/more chaotic characters.
    final bookPlies = switch (bot.id) {
      'reckless-rita' => 2,
      'gambit-gus' => 8,
      'trickster-tia' => 6,
      _ => 12,
    };
    if (openingMovesSan.length >= bookPlies) return null;
    // Don't follow book when the opponent has already left it.
    // (EcoBook is imported lazily below via helper to avoid a cycle.)
    final replies = _bookReplies(openingMovesSan);
    if (replies.isEmpty) return null;
    final parsed = <(String, Move)>[];
    for (final san in replies) {
      final m = position.parseSan(san);
      if (m != null && position.isLegal(m)) parsed.add((san, m));
    }
    if (parsed.isEmpty) return null;
    // Not every bot blindly follows every book move.
    final followChance = bot.id == 'gambit-gus' ? 0.95 : 0.85;
    if (rng.nextDouble() > followChance) return null;
    final (san, move) = parsed[rng.nextInt(parsed.length)];
    return BotChoice(
      moveUci: move.uci,
      multipvIndex: 0,
      fromBook: true,
      blunderInjected: false,
      san: san,
    );
  }

  static List<String> _bookReplies(List<String> sanMoves) {
    // Deferred import handled through a static hook so the bot domain stays
    // free of a compile-time dependency cycle in tests.
    return _bookLookup?.call(sanMoves) ?? const [];
  }

  /// Set by the openings layer at app start (and in tests that exercise book
  /// following). Keeping it injectable avoids a circular import.
  static List<String> Function(List<String> sanMoves)? _bookLookup;

  static set bookLookup(List<String> Function(List<String> sanMoves)? lookup) => _bookLookup = lookup;

  static List<_Candidate> _legalCandidates(Position position, List<PvLine> lines) {
    final out = <_Candidate>[];
    final seen = <String>{};
    for (final line in lines) {
      final first = line.firstMove;
      if (first == null) continue;
      final move = EngineMoves.fromEngine(position, first);
      if (move == null || !position.isLegal(move)) continue;
      final uci = move.uci;
      if (!seen.add(uci)) continue;
      final san = position.makeSan(move).$2;
      // Score from the mover's point of view.
      final evalWhite = line.evalWhite(position.turn == Side.white);
      final moverCp = evalWhite.cpOrMateValue(side: position.turn);
      out.add(_Candidate(
        index: out.length + 1,
        multipv: line.multipv,
        move: move,
        uci: uci,
        san: san,
        moverScoreCp: moverCp,
      ));
    }
    out.sort((a, b) => b.moverScoreCp.compareTo(a.moverScoreCp));
    return out;
  }

  static List<_Candidate> _worseCandidates(List<_Candidate> candidates) {
    // Skip the best move. Prefer moves that are plausible errors (within
    // 50–400 cp of best) rather than instant resign-level moves, unless the
    // position is already bad.
    final rest = candidates.sublist(1);
    final best = candidates.first.moverScoreCp;
    final plausible = rest.where((c) => best - c.moverScoreCp <= 450).toList();
    return plausible.isEmpty ? rest : plausible;
  }

  static _Candidate _weightedPick(
    List<_Candidate> candidates, {
    required BotPersonality bot,
    required Position position,
    required math.Random rng,
    required double Function(_Candidate c) scoreForWeight,
  }) {
    // Softmax with a temperature floor so weights stay numerically stable.
    final weights = <double>[];
    var total = 0.0;
    var maxScore = double.negativeInfinity;
    for (final c in candidates) {
      final s = scoreForWeight(c);
      if (s > maxScore) maxScore = s;
    }
    for (final c in candidates) {
      final s = scoreForWeight(c);
      // Clamp exponent to avoid overflow with extreme values.
      final exponent = ((s - maxScore) / 2.2).clamp(-20.0, 0.0);
      final w = math.exp(exponent);
      weights.add(w);
      total += w;
    }
    var roll = rng.nextDouble() * total;
    for (var i = 0; i < candidates.length; i++) {
      roll -= weights[i];
      if (roll <= 0) return candidates[i];
    }
    return candidates.last;
  }

  /// Rough bonus for moves that open lines / develop pieces, used by the
  /// romantic attackers so their MultiPV sampling leans towards activity.
  static double _opennessBonus(Position position, Move move) {
    if (move is! NormalMove) return 0;
    var bonus = 0.0;
    final piece = position.board.pieceAt(move.from);
    if (piece == null) return 0;
    switch (piece.role) {
      case Role.pawn:
        // Central pawn pushes open the position.
        final file = move.to.file;
        if (file >= 2 && file <= 5) bonus += 28;
        // Flank pawn storms (g4/h4/f4) fit the reckless style.
        if (move.to.rank >= 3 && position.turn == Side.white || move.to.rank <= 4 && position.turn == Side.black) {
          if (move.to.file == 6 || move.to.file == 7 || move.to.file == 5) bonus += 10;
        }
      case Role.knight:
      case Role.bishop:
        if (move.from.rank == 0 || move.from.rank == 7) bonus += 22;
      case Role.queen:
        if (isCapture(position, move)) bonus += 35;
      case Role.king:
        if (isCastling(position, move)) bonus += 20;
      default:
        break;
    }
    if (isCapture(position, move)) bonus += 15;
    return bonus;
  }

  /// Small helper used by tests: CPU-side display of what the bot would pick
  /// with a given seed.
  static BotChoice? chooseMoveSeeded({
    required Position position,
    required List<PvLine> lines,
    required BotPersonality bot,
    required int seed,
    List<String> openingMovesSan = const [],
  }) =>
      chooseMove(
        position: position,
        lines: lines,
        bot: bot,
        random: math.Random(seed),
        openingMovesSan: openingMovesSan,
      );
}

class _Candidate {
  _Candidate({
    required this.index,
    required this.multipv,
    required this.move,
    required this.uci,
    required this.san,
    required this.moverScoreCp,
  });

  final int index;
  final int multipv;
  final Move move;
  final String uci;
  final String san;
  final int moverScoreCp;
}

extension on Eval {
  /// Numeric value from [side]'s point of view; mates map to a large but
  /// ordered number so softmax compares them sensibly.
  int cpOrMateValue({required Side side}) {
    final cp = this.cp;
    if (cp != null) return side == Side.white ? cp : -cp;
    final mate = this.mate;
    if (mate != null) {
      // Positive mate for white if mateIn > 0 (white delivers), else black.
      final unsigned = 10000 - (20 - mate.abs()).clamp(0, 20) * 50;
      final whiteSign = mate > 0 ? 1 : -1;
      final whiteValue = unsigned * whiteSign;
      return side == Side.white ? whiteValue : -whiteValue;
    }
    return 0;
  }
}
