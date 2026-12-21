import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';

import '../../core/errors.dart';
import '../chess/chess_game.dart';
import '../chess/position_utils.dart';
import '../engine/engine_types.dart';
import '../engine/evaluation.dart';
import '../engine/uci_protocol.dart';
import 'game_review.dart';

/// How thoroughly a game is reviewed.
class ReviewConfig {
  const ReviewConfig({required this.label, required this.limits, this.multiPv = 3});

  final String label;
  final SearchLimits limits;
  final int multiPv;

  static const ReviewConfig fast = ReviewConfig(label: 'Fast', limits: SearchLimits.movetime(120));
  static const ReviewConfig balanced = ReviewConfig(label: 'Balanced', limits: SearchLimits.movetime(320));
  static const ReviewConfig deep = ReviewConfig(label: 'Deep', limits: SearchLimits.movetime(750));

  static const List<ReviewConfig> presets = [fast, balanced, deep];

  static ReviewConfig byName(String name) => presets.firstWhere(
        (c) => c.label.toLowerCase() == name.toLowerCase(),
        orElse: () => balanced,
      );
}

class ReviewProgress {
  const ReviewProgress({required this.done, required this.total, this.ply, this.snapshot});

  final int done;
  final int total;

  /// The position currently being analysed (0-based ply index).
  final int? ply;

  /// Latest partial result for [ply], if any.
  final SearchResult? snapshot;

  double get fraction => total <= 0 ? 0 : done / total;
}

/// Thrown when a review is cancelled by the user.
class ReviewCancelled implements Exception {
  const ReviewCancelled();
  @override
  String toString() => 'ReviewCancelled';
}

class ReviewJob {
  ReviewJob({required this.result, required this.cancel});

  final Future<GameReview> result;
  final void Function() cancel;
}

/// Analyses a finished game with MultiPV 3 and classifies every move.
class GameReviewer {
  GameReviewer({required this.engine, this.config = ReviewConfig.balanced});

  final ChessEngine engine;
  final ReviewConfig config;

  ReviewJob start(ChessGame game, {void Function(ReviewProgress progress)? onProgress}) {
    var cancelled = false;
    SearchSession? active;
    final completer = Completer<GameReview>();

    Future<void> run() async {
      try {
        final positions = game.positions();
        if (positions.length <= 1) {
          throw const GambitException('There are no moves to review in this game.');
        }
        final total = positions.length;
        final results = <SearchResult>[];

        for (var i = 0; i < total; i++) {
          if (cancelled) throw const ReviewCancelled();
          final position = positions[i];
          final isFinal = i == total - 1;
          final request = SearchRequest(
            fen: position.fen,
            multiPv: isFinal ? 1 : config.multiPv,
            limits: config.limits,
            priority: SearchPriority.review,
            tag: 'review:$i',
          );
          final session = engine.search(request);
          active = session;
          final subscription = session.progress.listen((snapshot) {
            if (!cancelled) {
              onProgress?.call(ReviewProgress(done: i, total: total, ply: i, snapshot: snapshot));
            }
          });
          var result = await session.result;
          await subscription.cancel();
          active = null;
          if (cancelled) throw const ReviewCancelled();
          if (result.cancelled) throw const ReviewCancelled();
          if (result.error != null) {
            throw EngineException(result.error!, fatal: true);
          }
          result = _normaliseTerminalResult(result, position);
          results.add(result);
          onProgress?.call(ReviewProgress(done: i + 1, total: total, ply: i, snapshot: result));
        }

        if (cancelled) throw const ReviewCancelled();
        final review = buildReview(game: game, positionResults: results, configLabel: config.label);
        if (!completer.isCompleted) completer.complete(review);
      } on ReviewCancelled {
        if (!completer.isCompleted) completer.completeError(const ReviewCancelled());
      } catch (error, stack) {
        if (!completer.isCompleted) completer.completeError(error, stack);
      }
    }

    unawaited(run());
    return ReviewJob(
      result: completer.future,
      cancel: () {
        cancelled = true;
        active?.cancel();
        if (!completer.isCompleted) {
          // run() may be parked on a cancelled search; it will observe the
          // flag and complete. If nothing is active, complete immediately.
          if (active == null) completer.completeError(const ReviewCancelled());
        }
      },
    );
  }

  Future<GameReview> review(ChessGame game, {void Function(ReviewProgress progress)? onProgress}) =>
      start(game, onProgress: onProgress).result;

  /// Stockfish answers a checkmate or stalemate with `bestmove (none)` and no
  /// PV lines. Turn that into a synthetic terminal eval so the last position
  /// still has a meaningful score.
  static SearchResult _normaliseTerminalResult(SearchResult result, Position position) {
    if (result.lines.isNotEmpty) return result;
    if (result.error != null) return result;
    final PvLine line;
    if (position.isCheckmate) {
      line = const PvLine(multipv: 1, depth: 0, mate: -1, pv: []);
    } else if (position.isStalemate || position.isInsufficientMaterial) {
      line = const PvLine(multipv: 1, depth: 0, cp: 0, pv: []);
    } else {
      // A quiet position with no lines is an engine failure, not a terminal one.
      return result;
    }
    return result.copyWith(lines: [line], complete: true, cancelled: false);
  }

  /// Pure review construction from per-position engine results.
  ///
  /// [positionResults] must contain one result per position in the game,
  /// starting with the position before the first move and ending with the
  /// final position.
  static GameReview buildReview({
    required ChessGame game,
    required List<SearchResult> positionResults,
    String configLabel = 'Balanced',
  }) {
    final positions = game.positions();
    if (positionResults.length != positions.length) {
      throw ArgumentError(
        'Expected ${positions.length} position results, got ${positionResults.length}.',
      );
    }
    final moves = <ReviewedMove>[];
    var maxDepth = 0;

    for (var i = 0; i < game.moves.length; i++) {
      final pos = positions[i];
      final after = positions[i + 1];
      final side = pos.turn;
      final before = positionResults[i];
      final next = positionResults[i + 1];
      if (before.lines.isEmpty) {
        throw ArgumentError('Missing engine lines for position $i.');
      }
      if (next.lines.isEmpty) {
        throw ArgumentError('Missing engine lines for position ${i + 1}.');
      }
      maxDepth = math.max(maxDepth, before.best?.depth ?? 0);

      final beforeLine = before.lines.first;
      final afterLine = next.lines.first;
      final evalBefore = Eval.fromUci(beforeLine.score, whiteToMove: side == Side.white);
      final evalAfter = Eval.fromUci(afterLine.score, whiteToMove: after.turn == Side.white);

      final winBefore = side == Side.white ? evalBefore.winPercent : 100 - evalBefore.winPercent;
      final winAfter = side == Side.white ? evalAfter.winPercent : 100 - evalAfter.winPercent;
      final winLoss = math.max(0.0, winBefore - winAfter);

      final bestEngineUci = before.bestMoveUci ?? beforeLine.firstMove;
      Move? bestMove;
      if (bestEngineUci != null) {
        bestMove = EngineMoves.fromEngine(pos, bestEngineUci);
      }
      final bestDartUci = bestMove?.uci ?? '';
      final playedUci = game.moves[i].uci;
      final playedMove = Move.parse(playedUci);
      final isBest = bestDartUci.isNotEmpty && playedUci == bestDartUci;

      final legal = legalMoves(pos);
      final onlyMove = legal.length == 1;

      final sacrificeInfo = _checkSacrifice(
        position: pos,
        played: playedMove,
        side: side,
        afterResult: next,
        afterPosition: after,
      );

      final accuracy = onlyMove ? 100.0 : moveAccuracy(winBefore: winBefore, winAfter: winAfter);

      final MoveLabel label;
      if (onlyMove) {
        label = MoveLabel.best;
      } else if (isBest && sacrificeInfo.isSacrifice && winAfter >= 50 && winBefore < 97) {
        label = MoveLabel.brilliant;
      } else if (isBest) {
        label = MoveLabel.best;
      } else if (winLoss <= 2.0) {
        label = MoveLabel.great;
      } else if (winLoss <= 5.0) {
        label = MoveLabel.good;
      } else if (winLoss <= 10.0) {
        label = MoveLabel.inaccuracy;
      } else if (winLoss <= 20.0) {
        label = MoveLabel.mistake;
      } else {
        label = MoveLabel.blunder;
      }

      moves.add(ReviewedMove(
        ply: i,
        san: game.moves[i].san,
        uci: playedUci,
        fenBefore: pos.fen,
        fenAfter: after.fen,
        side: side,
        evalBefore: evalBefore,
        evalAfter: evalAfter,
        bestMoveUci: bestDartUci,
        bestLine: List.unmodifiable(beforeLine.pv),
        linesBefore: List.unmodifiable(before.lines),
        winBefore: winBefore,
        winAfter: winAfter,
        winLoss: winLoss,
        accuracy: (onlyMove || isBest) ? 100.0 : accuracy,
        label: label,
        isSacrifice: sacrificeInfo.isSacrifice,
        isOnlyMove: onlyMove,
      ));
    }

    final whiteAccuracy = aggregateAccuracy(
      moves.where((m) => m.side == Side.white).map((m) => m.accuracy),
    );
    final blackAccuracy = aggregateAccuracy(
      moves.where((m) => m.side == Side.black).map((m) => m.accuracy),
    );

    final last = positionResults.last.lines.first;
    final finalEval = Eval.fromUci(last.score, whiteToMove: positions.last.turn == Side.white);

    return GameReview(
      gameId: game.id,
      moves: List.unmodifiable(moves),
      whiteAccuracy: whiteAccuracy,
      blackAccuracy: blackAccuracy,
      criticalPlies: pickCriticalPlies(moves),
      finalEval: finalEval,
      linesByPly: List.unmodifiable(positionResults.map((r) => List<PvLine>.unmodifiable(r.lines))),
      engineDepth: maxDepth,
      configLabel: configLabel,
    );
  }

  /// Detects whether the played move gave up at least a minor piece's worth of
  /// material within the engine's expected continuation. A queen trade is not
  /// a sacrifice; a queen for a pawn and a king walk is.
  static ({bool isSacrifice, int materialGiven}) _checkSacrifice({
    required Position position,
    required Move? played,
    required Side side,
    required SearchResult afterResult,
    required Position afterPosition,
  }) {
    if (played is! NormalMove) return (isSacrifice: false, materialGiven: 0);
    final afterPlayed = position.play(played);
    final before = materialFor(position, side);

    // Material immediately after the played move (captures on the move count).
    var materialAfter = materialFor(afterPlayed, side);
    var current = afterPlayed;

    // Follow the opponent's best reply, if the engine gave one.
    final replyText = afterResult.bestMoveUci ?? (afterResult.lines.isNotEmpty ? afterResult.lines.first.firstMove : null);
    Move? reply;
    if (replyText != null && afterPosition.turn != side) {
      reply = EngineMoves.fromEngine(afterPlayed, replyText);
    }
    if (reply != null) {
      try {
        current = afterPlayed.play(reply);
        materialAfter = materialFor(current, side);
      } catch (_) {
        // Fall through with the one-ply material count.
      }
    }

    final given = before - materialAfter;
    // Require that the opponent's reply was a capture or the material is
    // already gone; otherwise a quiet move that hangs a piece isn't a sacrifice.
    final opponentCaptured = reply != null && isCapture(afterPlayed, reply);
    final sacrifice = given >= 180 && (opponentCaptured || given >= 300);
    return (isSacrifice: sacrifice, materialGiven: given);
  }
}
