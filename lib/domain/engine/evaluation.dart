import 'dart:math' as math;

/// A raw UCI score, always from the point of view of the side to move.
class UciScore {
  const UciScore({this.cp, this.mate, this.lowerbound = false, this.upperbound = false});

  final int? cp;
  final int? mate;
  final bool lowerbound;
  final bool upperbound;

  bool get isMate => mate != null;
}

/// An evaluation in centipawns from White's point of view.
///
/// Either [cp] is set (centipawns, + = good for White) or [mate] is set
/// (positive = White mates in N, negative = Black mates in N).
class Eval {
  const Eval({this.cp, this.mate});

  const Eval.cp(int value) : cp = value, mate = null;

  const Eval.mate(int moves) : cp = null, mate = moves;

  static const Eval zero = Eval(cp: 0);

  final int? cp;
  final int? mate;

  bool get isMate => mate != null;

  /// Converts a UCI score reported for [sideToMove] into a White-POV eval.
  factory Eval.fromUci(UciScore score, {required bool whiteToMove}) {
    final sign = whiteToMove ? 1 : -1;
    if (score.mate != null) return Eval(mate: score.mate! * sign);
    return Eval(cp: (score.cp ?? 0) * sign);
  }

  /// Flip the point of view (used when an eval was computed for Black).
  Eval get negated => isMate ? Eval(mate: -mate!) : Eval(cp: -(cp ?? 0));

  /// A single integer that orders evaluations. Mates dominate any cp value.
  int get orderingValue {
    if (mate != null) {
      final m = mate!;
      return m > 0 ? 100000 - m : -100000 - m;
    }
    return cp ?? 0;
  }

  /// White's expected score in percent (0..100), using the same logistic
  /// mapping Lichess uses for win-percentage graphs.
  double get winPercent {
    if (mate != null) return mate! > 0 ? 100.0 : 0.0;
    return cpToWinPercent(cp ?? 0);
  }

  /// Centipawns clamped for graph display (mates become +/- graph ceiling).
  double graphValue({double ceiling = 8.0}) {
    if (mate != null) return mate! > 0 ? ceiling : -ceiling;
    final pawns = (cp ?? 0) / 100.0;
    return pawns.clamp(-ceiling, ceiling);
  }

  /// Human-readable eval, e.g. `+1.24`, `-0.35`, `#3`, `-#2`, `0.00`.
  String format({bool signed = true}) {
    if (mate != null) {
      final m = mate!;
      return m > 0 ? '#$m' : '-#${-m}';
    }
    final c = cp ?? 0;
    final absPawns = c.abs() / 100.0;
    final text = absPawns.toStringAsFixed(2);
    if (c > 0) return signed ? '+$text' : text;
    if (c < 0) return '−$text';
    return '0.00';
  }

  @override
  bool operator ==(Object other) => other is Eval && other.cp == cp && other.mate == mate;

  @override
  int get hashCode => Object.hash(cp, mate);

  @override
  String toString() => 'Eval(${format()})';
}

/// The logistic centipawn-to-win-percentage curve used by Lichess.
///
/// 0 cp = 50%, +100 cp ≈ 59%, +300 cp ≈ 75%, +1000 cp ≈ 98%.
double cpToWinPercent(num cp) {
  final c = cp.clamp(-10000, 10000).toDouble();
  return 50 + 50 * (2 / (1 + math.exp(-0.00368208 * c)) - 1);
}

/// Accuracy of a single move from the mover's win-percentage before and after.
///
/// This is the Lichess accuracy formula: a move that does not reduce the
/// expected score is 100% accurate, and accuracy decays exponentially with the
/// win-percentage lost.
double moveAccuracy({required double winBefore, required double winAfter}) {
  final drop = winBefore - winAfter;
  final raw = 103.1668 * math.exp(-0.04354 * drop) - 3.1669;
  return raw.clamp(0.0, 100.0);
}

/// Converts a list of per-move accuracies into a game accuracy.
///
/// Uses the harmonic mean (as Lichess does) so one disastrous move weighs
/// heavily, then falls back to the arithmetic mean for empty inputs.
double aggregateAccuracy(Iterable<double> values) {
  final list = values.where((v) => v.isFinite).toList();
  if (list.isEmpty) return 0;
  var harmonicSum = 0.0;
  var arithmeticSum = 0.0;
  for (final v in list) {
    final clamped = v.clamp(0.01, 100.0);
    harmonicSum += 1 / clamped;
    arithmeticSum += clamped;
  }
  final harmonic = list.length / harmonicSum;
  final arithmetic = arithmeticSum / list.length;
  // Blend: harmonic dominates, arithmetic softens the cliff at zero.
  return (harmonic * 0.8 + arithmetic * 0.2).clamp(0.0, 100.0);
}
