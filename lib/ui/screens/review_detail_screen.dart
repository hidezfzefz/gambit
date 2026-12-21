import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/import/pgn_codec.dart';
import '../../data/storage/app_settings.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/uci_protocol.dart';
import '../../domain/review/game_review.dart';
import '../../domain/review/game_reviewer.dart';
import '../../domain/training/puzzle.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Full game review: accuracy summary, evaluation graph, critical moments,
/// move-by-move labels with best-line arrows and puzzle generation.
class ReviewDetailScreen extends ConsumerStatefulWidget {
  const ReviewDetailScreen({super.key, required this.gameId, this.initialGame, this.autoAnalyze = false});

  final String gameId;
  final ChessGame? initialGame;
  final bool autoAnalyze;

  @override
  ConsumerState<ReviewDetailScreen> createState() => _ReviewDetailScreenState();
}

class _ReviewDetailScreenState extends ConsumerState<ReviewDetailScreen> {
  ChessGame? _game;
  List<Position>? _positions;
  GameReview? _review;
  ReviewJob? _job;
  bool _running = false;
  bool _loadingGame = true;
  bool _generatingPuzzles = false;
  String _presetName = 'Balanced';
  String? _error;
  ReviewProgress? _progress;
  int _viewPly = 0;
  bool _didInit = false;

  @override
  void initState() {
    super.initState();
    _game = widget.initialGame;
    _loadingGame = _game == null;
    final cached = ref.read(reviewCacheProvider)[widget.gameId];
    if (cached != null) _review = cached;
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    if (!_didInit) {
      _didInit = true;
      _presetName = ReviewConfig.byName(ref.read(settingsProvider).reviewPreset).label;
    }
    var game = _game;
    if (game == null) {
      try {
        game = await ref.read(gameRepositoryProvider).byId(widget.gameId);
      } catch (_) {
        game = null;
      }
      if (!mounted) return;
      setState(() {
        _game = game;
        _loadingGame = false;
      });
    }
    if (game == null) return;
    if (_review == null && widget.autoAnalyze && game.moves.isNotEmpty && !_running) {
      unawaited(_startReview());
    }
  }

  @override
  void dispose() {
    _job?.cancel();
    super.dispose();
  }

  List<Position> _positionsFor(ChessGame game) => _positions ??= game.positions();

  Future<void> _startReview() async {
    final game = _game;
    if (game == null || _running) return;
    if (game.moves.isEmpty) {
      setState(() => _error = 'This game has no moves to review.');
      return;
    }
    setState(() {
      _running = true;
      _error = null;
      _progress = null;
    });
    try {
      final engine = ref.read(engineProvider);
      engine.setStrength(const StrengthSetting.full());
      // If the engine is busy with a lower priority search that cannot be
      // preempted by the reviewer, wait briefly for it to become usable.
      if (engine.status == EngineStatus.stopped) {
        await engine.start();
      }
      if (!mounted) return;
      final config = ReviewConfig.byName(_presetName);
      final reviewer = GameReviewer(engine: engine, config: config);
      final job = reviewer.start(game, onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      _job = job;
      final review = await job.result;
      if (!mounted) return;
      _job = null;
      setState(() {
        _review = review;
        _running = false;
        _viewPly = 0;
        _error = null;
      });
      ref.read(reviewCacheProvider.notifier).put(review);
      await _persistReview(game, review);
    } on ReviewCancelled {
      if (mounted) {
        setState(() {
          _running = false;
          _job = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _job = null;
          _error = 'Review failed: $e';
        });
      }
    }
  }

  Future<void> _persistReview(ChessGame game, GameReview review) async {
    try {
      await ref.read(gamesProvider.notifier).updateGame(
            game.copyWith(whiteAccuracy: review.whiteAccuracy, blackAccuracy: review.blackAccuracy),
          );
      final side = game.playerColor;
      final accuracy = side == null
          ? (review.whiteAccuracy + review.blackAccuracy) / 2
          : review.accuracyFor(side);
      await ref.read(statsProvider.notifier).recordAccuracy(gameId: game.id, accuracy: accuracy);
    } catch (_) {
      // The review is still usable in memory even if saving fails.
    }
  }

  void _cancelReview() {
    _job?.cancel();
  }

  Future<void> _generatePuzzles() async {
    final game = _game;
    final review = _review;
    if (game == null || review == null || _generatingPuzzles) return;
    setState(() => _generatingPuzzles = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final puzzles = PuzzleGenerator.fromReview(
        game: game,
        review: review,
        playerSide: game.playerColor,
      );
      if (puzzles.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('No clear mistakes to turn into puzzles in this game.')));
        return;
      }
      final added = await ref.read(trainingProvider.notifier).addPuzzles(puzzles);
      messenger.showSnackBar(SnackBar(
        content: Text(added == 0 ? 'Those puzzles are already in your library.' : 'Added $added puzzle${added == 1 ? '' : 's'} to Training.'),
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not create puzzles: $e')));
    } finally {
      if (mounted) setState(() => _generatingPuzzles = false);
    }
  }

  Future<void> _sharePgn() async {
    final game = _game;
    if (game == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(shareServiceProvider).sharePgn(pgn: PgnCodec.write(game), fileName: 'gambit_${game.id}.pgn');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not share the PGN: $e')));
    }
  }

  void _selectPosition(int ply) {
    final maxPly = _game?.moves.length ?? 0;
    setState(() => _viewPly = ply.clamp(0, maxPly));
  }

  void _selectMove(int moveIndex) {
    final maxPly = _game?.moves.length ?? 0;
    if (moveIndex < 0 || moveIndex >= maxPly) return;
    setState(() => _viewPly = moveIndex);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final game = _game;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Game review'),
        actions: [
          if (game != null)
            IconButton(tooltip: 'Share PGN', onPressed: _sharePgn, icon: const Icon(Icons.ios_share_rounded)),
        ],
      ),
      body: _loadingGame
          ? const Center(child: CircularProgressIndicator())
          : game == null
              ? const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Game not found',
                  message: 'This game is no longer in your library.',
                )
              : _buildBody(context, theme, game, settings),
    );
  }

  Widget _buildBody(BuildContext context, ThemeData theme, ChessGame game, AppSettings settings) {
    List<Position>? positions;
    try {
      positions = _positionsFor(game);
    } catch (e) {
      return EmptyState(
        icon: Icons.broken_image_outlined,
        title: 'This game record is damaged',
        message: '$e',
      );
    }
    final maxPly = game.moves.length;
    final ply = _viewPly.clamp(0, maxPly);
    final review = _review;
    final position = positions[ply];
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);

    ({Square from, Square to})? lastMove;
    if (ply > 0) {
      final parsed = Move.parse(game.moves[ply - 1].uci);
      if (parsed is NormalMove) lastMove = (from: parsed.from, to: parsed.to);
    }

    var arrows = review == null ? const <BoardArrow>[] : review.bestLineArrows(ply, position: position, maxArrows: 2);
    if (review != null && ply < maxPly) {
      final played = Move.parse(game.moves[ply].uci);
      if (played is NormalMove) {
        arrows = [...arrows, BoardArrow(from: played.from, to: played.to, colorIndex: 2)];
      }
    }
    final checkSquare = position.isCheck ? position.board.kingOf(position.turn) : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AspectRatio(
              aspectRatio: 1,
              child: BoardView(
                position: position,
                flipped: game.playerColor == Side.black,
                theme: boardTheme,
                pieceSet: pieceSet,
                lastMove: lastMove,
                checkSquare: checkSquare,
                arrows: arrows,
                showCoordinates: settings.showCoordinates,
                interactive: false,
                semanticLabel: 'Review board, position ${ply + 1} of ${maxPly + 1}',
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _buildNavRow(theme, game, ply, maxPly, review),
        const SizedBox(height: 12),

        if (_running) _buildProgressCard(theme),
        if (_error != null && !_running)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              borderColor: theme.colorScheme.error.withValues(alpha: 0.5),
              child: Row(
                children: [
                  Icon(Icons.error_outline_rounded, color: theme.colorScheme.error),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!, style: theme.textTheme.bodySmall)),
                ],
              ),
            ),
          ),
        if (review == null && !_running) _buildAnalysisPrompt(theme, game),
        if (review != null) ...[
          _buildAccuracyCard(theme, review, game),
          const SizedBox(height: 12),
          if (review.criticalMoments.isNotEmpty) ...[
            const SectionHeader('Critical moments', subtitle: 'The turning points of the game'),
            _buildCriticalCarousel(theme, review, positions),
            const SizedBox(height: 14),
          ],
          const SectionHeader('Evaluation', subtitle: 'White\'s winning chances across the game · tap to jump'),
          AppCard(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
            child: Column(
              children: [
                EvalGraph(
                  winPercents: _winPercents(review, positions),
                  selectedIndex: ply,
                  criticalIndexes: review.criticalPlies.toSet(),
                  onTapIndex: _selectPosition,
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('White', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Text('Move ${math.min(ply, maxPly)} of $maxPly', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    Text('Black', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _buildCurrentMoveCard(theme, game, review, ply, maxPly),
          const SizedBox(height: 14),
          const SectionHeader('Moves', subtitle: 'Tap a move to see the best line'),
          _buildMoveList(theme, game, review),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _generatingPuzzles ? null : _generatePuzzles,
            icon: _generatingPuzzles
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.extension_rounded),
            label: const Text('Turn my mistakes into puzzles'),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: _running ? null : _startReview,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text('Re-analyse with ${_presetName.toLowerCase()} settings'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildNavRow(ThemeData theme, ChessGame game, int ply, int maxPly, GameReview? review) {
    String label;
    if (ply == 0) {
      label = 'Starting position';
    } else {
      final m = game.moves[ply - 1];
      label = '${m.moveNumberLabel.replaceAll('...', '…')} ${m.san}';
    }
    final reviewed = review?.moveAt(ply);
    return Row(
      children: [
        IconButton.filledTonal(
          onPressed: ply > 0 ? () => _selectPosition(ply - 1) : null,
          icon: const Icon(Icons.skip_previous_rounded),
          tooltip: 'Previous position',
        ),
        Expanded(
          child: Column(
            children: [
              Text(label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
              if (reviewed != null)
                Text(
                  '${reviewed.label.title} · ${reviewed.label.glyph}',
                  style: theme.textTheme.labelSmall?.copyWith(color: labelColor(reviewed.label), fontWeight: FontWeight.w800),
                )
              else
                Text(
                  ply == maxPly ? 'Final position' : 'Position ${ply + 1} of ${maxPly + 1}',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        IconButton.filledTonal(
          onPressed: ply < maxPly ? () => _selectPosition(ply + 1) : null,
          icon: const Icon(Icons.skip_next_rounded),
          tooltip: 'Next position',
        ),
      ],
    );
  }

  Widget _buildProgressCard(ThemeData theme) {
    final p = _progress;
    final done = p?.done ?? 0;
    final total = p?.total ?? 0;
    final snapshot = p?.snapshot;
    final depth = snapshot?.depth ?? 0;
    final nodes = snapshot?.nodes ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    total == 0 ? 'Preparing Stockfish 19…' : 'Analysing position ${math.min(done + 1, total)} of $total',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton(onPressed: _cancelReview, child: const Text('Cancel')),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: total == 0 ? null : (done / total).clamp(0.0, 1.0),
                minHeight: 7,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              depth > 0 ? 'Depth $depth · ${nodes > 1000 ? '${(nodes / 1000).toStringAsFixed(1)}k' : nodes} nodes' : 'MultiPV 3 · $_presetName',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalysisPrompt(ThemeData theme, ChessGame game) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.auto_graph_rounded, color: theme.colorScheme.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Analyse this game', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        'Stockfish 19 checks every move with MultiPV 3 offline.',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'Fast', label: Text('Fast')),
                ButtonSegment(value: 'Balanced', label: Text('Balanced')),
                ButtonSegment(value: 'Deep', label: Text('Deep')),
              ],
              selected: {_presetName},
              onSelectionChanged: (s) => setState(() => _presetName = s.first),
              showSelectedIcon: false,
            ),
            const SizedBox(height: 8),
            Text(
              switch (_presetName) {
                'Fast' => 'About 0.12s per position — great for quick feedback.',
                'Deep' => 'About 0.75s per position — most accurate, slower on long games.',
                _ => 'About 0.32s per position — a good balance of speed and accuracy.',
              },
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _startReview,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text('Analyse ${game.moves.length} move${game.moves.length == 1 ? '' : 's'}'),
            ),
          ],
        ),
      ),
    );
  }

  List<double> _winPercents(GameReview review, List<Position> positions) {
    final out = <double>[];
    for (var i = 0; i < review.linesByPly.length && i < positions.length; i++) {
      final lines = review.linesByPly[i];
      if (lines.isEmpty) {
        out.add(out.isEmpty ? 50 : out.last);
        continue;
      }
      out.add(lines.first.evalWhite(positions[i].turn == Side.white).winPercent);
    }
    return out;
  }

  Widget _buildAccuracyCard(ThemeData theme, GameReview review, ChessGame game) {
    final playerSide = game.playerColor;
    Widget sideBlock(Side side) {
      final acc = review.accuracyFor(side);
      final isPlayer = playerSide == side;
      final counts = review.labelCounts(side);
      final mistakes = (counts[MoveLabel.blunder] ?? 0) + (counts[MoveLabel.mistake] ?? 0);
      final great = (counts[MoveLabel.brilliant] ?? 0) + (counts[MoveLabel.great] ?? 0);
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isPlayer ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isPlayer ? theme.colorScheme.primary.withValues(alpha: 0.45) : theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(side == Side.white ? Icons.circle : Icons.circle_outlined, size: 14, color: theme.colorScheme.onSurface),
                  const SizedBox(width: 6),
                  Text(
                    '${side == Side.white ? 'White' : 'Black'}${isPlayer ? ' · you' : ''}',
                    style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${acc.toStringAsFixed(1)}%',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5, color: acc >= 85 ? const Color(0xFF2E8B57) : (acc >= 70 ? theme.colorScheme.onSurface : const Color(0xFFD9891A))),
              ),
              Text('accuracy', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Pill(label: '${counts[MoveLabel.brilliant] ?? 0} brilliant', color: labelColor(MoveLabel.brilliant)),
                  Pill(label: '$great great+', color: labelColor(MoveLabel.great)),
                  Pill(label: '$mistakes mistakes+', color: mistakes == 0 ? const Color(0xFF2E8B57) : labelColor(MoveLabel.mistake)),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: sideBlock(Side.white)),
              const SizedBox(width: 10),
              Expanded(child: sideBlock(Side.black)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.memory_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '${review.configLabel} review · depth ${review.engineDepth} · MultiPV 3 · ${review.moves.length} plies',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCriticalCarousel(ThemeData theme, GameReview review, List<Position> positions) {
    final moments = review.criticalMoments;
    return SizedBox(
      height: 122,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: moments.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final m = moments[i];
          final selected = _viewPly == m.ply;
          final color = labelColor(m.label);
          final played = m.evalAfterMoverPov;
          final best = m.evalBeforeMoverPov;
          return SizedBox(
            width: 228,
            child: AppCard(
              padding: const EdgeInsets.all(12),
              onTap: () => _selectMove(m.ply),
              borderColor: selected ? color : null,
              color: selected ? color.withValues(alpha: 0.08) : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Pill(label: '${m.moveNumberLabel.replaceAll('...', '…')} ${m.san}', color: color, filled: true),
                      const Spacer(),
                      Text(m.label.glyph, style: theme.textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w900)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    m.label.title,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: color),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    m.isEngineBest
                        ? 'Engine\'s choice — ${best.format()}'
                        : 'Best was ${m.bestMoveUci.isEmpty ? '—' : _moveSan(positions[m.ply], m.bestMoveUci)} · played gave up ${m.winLoss.toStringAsFixed(0)}%',
                    style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.25),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Text('Eval ${best.format()} → ${played.format()}', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text('${m.accuracy.toStringAsFixed(0)}%', style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _moveSan(Position position, String uci) {
    final move = EngineMoves.fromEngine(position, uci) ?? Move.parse(uci);
    if (move == null || !position.isLegal(move)) return uci;
    return position.makeSan(move).$2;
  }

  Widget _buildCurrentMoveCard(ThemeData theme, ChessGame game, GameReview review, int ply, int maxPly) {
    if (ply >= maxPly) {
      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Final position', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              '${game.result.label} · ${review.finalEval.format()} evaluation.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }
    final m = review.moveAt(ply)!;
    final color = labelColor(m.label);
    final played = m.evalAfterMoverPov;
    final best = m.evalBeforeMoverPov;
    final positions = _positionsFor(game);
    final bestSan = m.bestMoveUci.isEmpty ? '—' : _moveSan(positions[ply], m.bestMoveUci);
    return AppCard(
      borderColor: color.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(m.label.glyph, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: m.label.glyph.length > 1 ? 14 : 19)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m.moveNumberLabel.replaceAll('...', '…')} ${m.san} · ${m.label.title}',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900, color: color),
                    ),
                    Text(
                      'Accuracy ${m.accuracy.toStringAsFixed(0)}% · eval $best → $played · ${m.side == Side.white ? 'White' : 'Black'} to move',
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Pill(label: '${m.winLoss.toStringAsFixed(0)}% lost', color: m.winLoss < 2 ? const Color(0xFF2E8B57) : color),
            ],
          ),
          const SizedBox(height: 10),
          Text(m.label.explanation, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.lightbulb_outline_rounded, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  m.isEngineBest ? 'You found the engine\'s top move ($bestSan).' : 'Engine preferred $bestSan. Arrows on the board show the best line.',
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMoveList(ThemeData theme, ChessGame game, GameReview review) {
    final moves = review.moves;
    final children = <Widget>[];
    for (var i = 0; i < moves.length; i += 2) {
      final white = moves[i];
      final black = i + 1 < moves.length ? moves[i + 1] : null;
      children.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Text('${(i ~/ 2) + 1}.', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w700)),
            ),
            Expanded(child: _moveTile(theme, white, i)),
            const SizedBox(width: 6),
            Expanded(
              child: black == null ? const SizedBox.shrink() : _moveTile(theme, black, i + 1),
            ),
          ],
        ),
      ));
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      child: Column(children: children),
    );
  }

  Widget _moveTile(ThemeData theme, ReviewedMove move, int index) {
    final selected = _viewPly == index;
    final color = labelColor(move.label);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _selectMove(index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withValues(alpha: 0.13) : null,
          borderRadius: BorderRadius.circular(10),
          border: selected ? Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.6)) : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                move.san,
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: move.label.isMistakeLike ? FontWeight.w800 : FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
              child: Text(
                move.label.glyph,
                style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: move.label.glyph.length > 1 ? 9 : 12, height: 1.1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
