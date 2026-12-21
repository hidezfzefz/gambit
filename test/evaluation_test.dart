import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/domain/engine/evaluation.dart';

void main() {
  group('Eval', () {
    test('fromUci flips for Black to move', () {
      const score = UciScore(cp: 40);
      expect(Eval.fromUci(score, whiteToMove: true), const Eval(cp: 40));
      expect(Eval.fromUci(score, whiteToMove: false), const Eval(cp: -40));
      expect(Eval.fromUci(const UciScore(mate: 3), whiteToMove: true), const Eval(mate: 3));
      expect(Eval.fromUci(const UciScore(mate: 3), whiteToMove: false), const Eval(mate: -3));
      expect(Eval.fromUci(const UciScore(), whiteToMove: true), Eval.zero);
    });

    test('negated flips cp and mate', () {
      expect(const Eval(cp: 120).negated, const Eval(cp: -120));
      expect(const Eval(mate: 2).negated, const Eval(mate: -2));
    });

    test('orderingValue makes mates dominate any centipawn score', () {
      expect(const Eval(cp: 500).orderingValue, 500);
      expect(const Eval(mate: 1).orderingValue, greaterThan(90000));
      expect(const Eval(mate: -1).orderingValue, lessThan(-90000));
      expect(const Eval(mate: 1).orderingValue, greaterThan(const Eval(mate: 5).orderingValue));
      // Being mated later is better than being mated sooner.
      expect(const Eval(mate: -5).orderingValue, greaterThan(const Eval(mate: -1).orderingValue));
      expect(const Eval(mate: -1).orderingValue, lessThan(-90000));
      expect(const Eval(mate: 3).orderingValue, greaterThan(const Eval(cp: 10000).orderingValue));
    });

    test('winPercent is 50 at equality, monotonic, and 0/100 for mates', () {
      expect(const Eval(cp: 0).winPercent, closeTo(50, 1e-9));
      expect(const Eval(cp: 100).winPercent, greaterThan(55));
      expect(const Eval(cp: 100).winPercent, lessThan(65));
      expect(const Eval(cp: -100).winPercent, closeTo(100 - const Eval(cp: 100).winPercent, 1e-9));
      expect(const Eval(cp: 300).winPercent, closeTo(75.1, 0.2));
      expect(const Eval(mate: 2).winPercent, 100);
      expect(const Eval(mate: -2).winPercent, 0);
    });

    test('graphValue clamps to the ceiling and maps mate to the edge', () {
      expect(const Eval(cp: 150).graphValue(), closeTo(1.5, 1e-9));
      expect(const Eval(cp: 2000).graphValue(), 8.0);
      expect(const Eval(cp: -2000).graphValue(ceiling: 5), -5.0);
      expect(const Eval(mate: 2).graphValue(), 8.0);
      expect(const Eval(mate: -2).graphValue(), -8.0);
      expect(const Eval(mate: 1).graphValue(ceiling: 6), 6.0);
    });

    test('format', () {
      expect(const Eval(cp: 124).format(), '+1.24');
      expect(const Eval(cp: -35).format(), '−0.35');
      expect(const Eval(cp: 0).format(), '0.00');
      expect(const Eval(cp: -35).format(signed: false), '−0.35');
      expect(const Eval(mate: 3).format(), '#3');
      expect(const Eval(mate: -2).format(), '-#2');
    });

    test('equality and toString', () {
      expect(const Eval(cp: 10), const Eval(cp: 10));
      expect(const Eval(cp: 10), isNot(const Eval(cp: 11)));
      expect(const Eval(cp: 10).hashCode, const Eval(cp: 10).hashCode);
      expect(const Eval(cp: 10).toString(), 'Eval(+0.10)');
    });
  });

  group('cpToWinPercent', () {
    test('follows the Lichess logistic curve', () {
      expect(cpToWinPercent(0), 50);
      expect(cpToWinPercent(1000), closeTo(97.54, 0.05));
      expect(cpToWinPercent(-1000), closeTo(2.46, 0.05));
      expect(cpToWinPercent(50), closeTo(100 / (1 + math.exp(-0.00368208 * 50)), 0.01));
    });

    test('is symmetric and clamped for huge values', () {
      for (final cp in [10, 100, 400, 1200]) {
        expect(cpToWinPercent(cp) + cpToWinPercent(-cp), closeTo(100, 1e-9));
      }
      expect(cpToWinPercent(1e9), closeTo(cpToWinPercent(10000), 1e-9));
      expect(cpToWinPercent(-1e9), closeTo(cpToWinPercent(-10000), 1e-9));
    });
  });

  group('moveAccuracy', () {
    test('a move that loses nothing is ~100% accurate', () {
      expect(moveAccuracy(winBefore: 55, winAfter: 55), closeTo(100, 1e-3));
      // Gaining win percentage is still capped at 100.
      expect(moveAccuracy(winBefore: 40, winAfter: 60), 100);
    });

    test('decreases as more win percentage is lost', () {
      final small = moveAccuracy(winBefore: 50, winAfter: 45);
      final medium = moveAccuracy(winBefore: 50, winAfter: 35);
      final large = moveAccuracy(winBefore: 50, winAfter: 10);
      expect(small, lessThan(100));
      expect(medium, lessThan(small));
      expect(large, lessThan(medium));
      expect(large, greaterThanOrEqualTo(0));
    });

    test('maps the documented Lichess curve for a 10-point drop', () {
      // 103.1668 * exp(-0.4354) - 3.1669 ≈ 63.8
      expect(moveAccuracy(winBefore: 60, winAfter: 50), closeTo(63.85, 0.5));
    });
  });

  group('aggregateAccuracy', () {
    test('empty input is zero', () {
      expect(aggregateAccuracy(const []), 0);
      expect(aggregateAccuracy([double.nan, double.infinity]), 0);
    });

    test('single value passes through', () {
      expect(aggregateAccuracy([80]), closeTo(80, 1e-9));
      expect(aggregateAccuracy([100]), 100);
    });

    test('harmonic blend punishes one bad move more than a mean would', () {
      final agg = aggregateAccuracy([100, 100, 20]);
      final arithmetic = (100 + 100 + 20) / 3;
      expect(agg, lessThan(arithmetic));
      expect(agg, greaterThan(20));
    });

    test('stays within 0..100', () {
      final agg = aggregateAccuracy([0, 0, 100]);
      expect(agg, inInclusiveRange(0, 100));
    });
  });
}
