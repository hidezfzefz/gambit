import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../domain/bots/bot_personality.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/chess/position_utils.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/raw_stockfish.dart';
import '../../domain/exhibition/arena_ledger.dart';
import '../../domain/exhibition/engine_arena.dart';
import '../../domain/play/play_logic.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../services/feedback_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Watch Raw Stockfish take on one of the eight Gambit personalities.
///
/// Both sides are driven by the local engine through [ArenaEngine]; the raw
/// opponent uses the player's strength setting while the personality keeps its
/// own rating, book and blunder behaviour.
class EngineArenaScreen extends ConsumerStatefulWidget {
  const EngineArenaScreen({super.key});

  @override
  ConsumerState<EngineArenaScreen> createState() => _EngineArenaScreenState();
}

class _EngineArenaScreenState extends ConsumerState<EngineArenaScreen> {
  ExhibitionSetup _setup = const ExhibitionSetup();

  bool _started = false;
  bool _thinking = false;
  bool _finished = false;
  GameBuilder? _builder;
  EndState? _endState;
  String? _error;
  ArenaChoice? _lastChoice;
  Side? _lastMover;
  ({Square from, Square to})? _lastMove;

  // Gauntlet: Raw Stockfish plays every personality once, alternating colours.
  bool _gauntlet = false;
  List<ExhibitionSetup> _queue = const [];
  int _queueIndex = 0;
  List<GauntletResult> _gauntletResults = const [];
  bool _recorded = false;

  int _generation = 0;
  SearchSession? _session;

  @override
  void dispose() {
    _generation++;
    _session?.cancel();
    super.dispose();
  }

  void _beginMatch() {
    _generation++;
    _session?.cancel();
    setState(() {
      _started = true;
      _thinking = false;
      _finished = false;
      _builder = GameBuilder();
      _endState = null;
      _error = null;
      _lastChoice = null;
      _lastMover = null;
      _lastMove = null;
      _recorded = false;
    });
    unawaited(_runMatch(_generation));
  }

  void _startMatch() {
    _gauntlet = false;
    _queue = const [];
    _queueIndex = 0;
    _gauntletResults = const [];
    _beginMatch();
  }

  void _startGauntlet() {
    final fixtures = ArenaGauntlet.fixtures(base: _setup);
    _gauntlet = true;
    _queue = fixtures;
    _queueIndex = 0;
    _gauntletResults = const [];
    _setup = fixtures.first;
    _beginMatch();
  }

  void _nextGauntletMatch() {
    if (!_gauntlet || _queueIndex + 1 >= _queue.length) return;
    _queueIndex++;
    _setup = _queue[_queueIndex];
    _beginMatch();
  }

  void _stopMatch() {
    _generation++;
    _session?.cancel();
    if (!mounted) return;
    setState(() {
      _started = false;
      _thinking = false;
      _gauntlet = false;
      _queue = const [];
      _queueIndex = 0;
    });
  }

  void _changeSetup() {
    _generation++;
    _session?.cancel();
    if (!mounted) return;
    setState(() {
      _started = false;
      _thinking = false;
      _finished = false;
      _gauntlet = false;
      _queue = const [];
      _queueIndex = 0;
    });
  }

  /// Saves a finished match to the persistent ledger and the gauntlet summary.
  void _recordResult(EndState end) {
    if (_recorded) return;
    _recorded = true;
    final outcome = ArenaLedger.outcomeFor(end: end, setup: _setup);
    unawaited(ref.read(arenaLedgerProvider.notifier).record(
          opponentId: _setup.opponentId,
          outcome: outcome,
        ));
    if (_gauntlet) {
      _gauntletResults = [
        ..._gauntletResults,
        GauntletResult(opponentId: _setup.opponentId, outcome: outcome),
      ];
    }
  }

  Future<void> _runMatch(int gen) async {
    while (mounted && gen == _generation && !_finished) {
      final builder = _builder;
      if (builder == null) return;
      final position = builder.position;
      final startEnd = EndgameDetector.detect(position, history: builder.positions);
      if (startEnd != null) {
        _finish(startEnd);
        return;
      }

      final side = position.turn;
      final setup = _setup;
      final settings = ref.read(settingsProvider);
      final engine = ref.read(engineProvider);
      setState(() {
        _thinking = true;
        _error = null;
      });

      try {
        engine.setStrength(ArenaEngine.strengthFor(
          side: side,
          setup: setup,
          rawStrength: settings.strength,
        ));
        await engine.start();
        if (!mounted || gen != _generation || _finished) return;

        final session = engine.search(ArenaEngine.request(
          position: position,
          side: side,
          setup: setup,
          batterySaver: settings.batterySaver,
        ));
        _session = session;
        final result = await session.result;
        if (!mounted || gen != _generation || _finished) return;
        if (result.cancelled) return;
        if (result.error != null) {
          setState(() {
            _thinking = false;
            _error = 'Stockfish stopped: ${result.error}';
          });
          return;
        }

        final choice = ArenaEngine.chooseMove(
          position: position,
          result: result,
          side: side,
          setup: setup,
          openingMovesSan: builder.moves.map((m) => m.san).toList(growable: false),
        );
        if (choice == null) {
          setState(() {
            _thinking = false;
            _error = 'Stockfish returned no legal move for ${setup.nameFor(side)}.';
          });
          return;
        }

        // Let the move land at a watchable pace.
        await Future<void>.delayed(setup.pace.pause);
        if (!mounted || gen != _generation || _finished) return;
        _applyChoice(choice, side);
      } on EngineException catch (e) {
        if (mounted && gen == _generation && !_finished) {
          setState(() {
            _thinking = false;
            _error = e.message;
          });
        }
        return;
      } catch (e) {
        if (mounted && gen == _generation && !_finished) {
          setState(() {
            _thinking = false;
            _error = 'The arena stopped unexpectedly: $e';
          });
        }
        return;
      }
    }
  }

  void _applyChoice(ArenaChoice choice, Side side) {
    final builder = _builder;
    if (builder == null) return;
    final before = builder.position;
    if (before.turn != side || !before.isLegal(choice.move)) {
      setState(() {
        _thinking = false;
        _error = 'Skipped an illegal arena move.';
      });
      return;
    }

    final capture = isCapture(before, choice.move);
    final castle = isCastling(before, choice.move);
    final promotion = choice.move is NormalMove && (choice.move as NormalMove).promotion != null;
    builder.playMove(choice.move);
    final after = builder.position;
    final end = EndgameDetector.detect(after, history: builder.positions);
    final settings = ref.read(settingsProvider);
    unawaited(ref.read(feedbackProvider).play(
          soundForMove(
            isCapture: capture,
            isCastle: castle,
            isCheck: after.isCheck,
            isPromotion: promotion,
            isGameEnd: end != null,
          ),
          settings,
        ));

    final move = choice.move;
    if (end != null) _recordResult(end);
    setState(() {
      _thinking = false;
      _lastChoice = choice;
      _lastMover = side;
      _lastMove = move is NormalMove ? (from: move.from, to: move.to) : null;
      if (end != null) {
        _finished = true;
        _endState = end;
      }
    });
  }

  void _finish(EndState end) {
    if (!mounted) return;
    _recordResult(end);
    setState(() {
      _thinking = false;
      _finished = true;
      _endState = end;
    });
  }

  Future<void> _confirmResetLedger() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset head-to-head?'),
        content: const Text('This clears every saved Engine Arena result between Raw Stockfish and the eight bots.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(arenaLedgerProvider.notifier).reset();
    }
  }

  String _resultText() {
    final end = _endState;
    if (end == null) return '';
    final reason = end.reason.label.toLowerCase();
    if (end.winner == null) return 'Draw by $reason';
    return '${_setup.nameFor(end.winner!)} wins by $reason';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Engine Arena'),
        actions: [
          if (_started)
            IconButton(
              tooltip: 'Stop match',
              onPressed: _stopMatch,
              icon: const Icon(Icons.stop_circle_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _started ? _buildMatch(context, theme) : _buildSetup(context, theme),
            ),
          ),
        ),
      ),
    );
  }

  // ── Setup ──────────────────────────────────────────────────────────────

  Widget _buildSetup(BuildContext context, ThemeData theme) {
    final settings = ref.watch(settingsProvider);
    final ledger = ref.watch(arenaLedgerProvider);
    final strengthLabel = settings.strengthFull ? 'Full strength' : '${settings.strengthElo} Elo';
    final bot = _setup.opponent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: theme.brightness == Brightness.dark
                  ? const [Color(0xFF334C5C), Color(0xFF1E2C37)]
                  : const [Color(0xFF3F6074), Color(0xFF243946)],
            ),
            boxShadow: [
              BoxShadow(color: const Color(0xFF243946).withValues(alpha: 0.3), blurRadius: 22, offset: const Offset(0, 10), spreadRadius: -8),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -14,
                top: -18,
                child: Transform.rotate(
                  angle: 0.14,
                  child: Text(
                    '♞',
                    style: TextStyle(fontFamily: 'GambitPieces', fontSize: 120, color: Colors.white.withValues(alpha: 0.08), height: 1),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                      ),
                      child: const Icon(Icons.memory_rounded, color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Raw Stockfish vs a Gambit bot',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Watch the bare engine take on a personality. Raw Stockfish always plays the top move '
                            'at $strengthLabel; the bot brings its own style, book and the occasional human error.',
                            style: theme.textTheme.bodySmall?.copyWith(height: 1.35, color: Colors.white.withValues(alpha: 0.84)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        const SectionHeader('Challenger', subtitle: 'Who gets the board against the raw engine?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final candidate in BotPersonality.all)
              ChoiceChip(
                label: Text(candidate.name),
                avatar: CircleAvatar(
                  backgroundColor: Color(candidate.accentColor),
                  child: Text(
                    candidate.name.characters.first,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                  ),
                ),
                selected: _setup.opponentId == candidate.id,
                showCheckmark: false,
                onSelected: (_) => setState(() => _setup = _setup.copyWith(opponentId: candidate.id)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        AppCard(
          borderColor: Color(bot.accentColor).withValues(alpha: 0.3),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(bot.accentColor).withValues(alpha: theme.brightness == Brightness.dark ? 0.22 : 0.11),
              theme.cardTheme.color ?? theme.colorScheme.surface,
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Color(bot.accentColor).withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(color: Color(bot.accentColor).withValues(alpha: 0.4)),
                ),
                alignment: Alignment.center,
                child: Text(
                  bot.name.characters.first,
                  style: theme.textTheme.titleLarge?.copyWith(color: Color(bot.accentColor), fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(bot.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                        Pill(label: bot.elo >= StrengthSetting.maxElo ? 'Full strength' : '${bot.elo} Elo', color: Color(bot.accentColor)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('“${bot.tagline}”', style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic, color: theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Text(bot.description, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Pill(label: 'Raw Stockfish: ${_setup.rawPlaysWhite ? 'White' : 'Black'}', color: const Color(RawStockfish.accentColor)),
                        Pill(label: 'Your setting: $strengthLabel', color: const Color(RawStockfish.accentColor)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        SectionHeader(
          'Head-to-head',
          subtitle: 'Raw Stockfish vs each bot — wins · draws · losses',
          trailing: ledger.isEmpty ? null : TextButton(onPressed: _confirmResetLedger, child: const Text('Reset')),
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            children: [
              for (var i = 0; i < BotPersonality.all.length; i++) ...[
                if (i > 0) Divider(height: 1, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4)),
                Builder(builder: (context) {
                  final candidate = BotPersonality.all[i];
                  final record = ledger.recordFor(candidate.id);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Color(candidate.accentColor).withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            candidate.name.characters.first,
                            style: TextStyle(color: Color(candidate.accentColor), fontWeight: FontWeight.w900, fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(candidate.name, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
                        ),
                        Text(
                          record.games == 0 ? '—' : '${record.label}  ·  ${record.games} g',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: record.games == 0 ? FontWeight.w500 : FontWeight.w800,
                            color: record.games == 0 ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              Divider(height: 1, color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Text('Total', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const Spacer(),
                    Text(
                      ledger.isEmpty ? 'No Arena games yet' : '${ledger.rawWins}W · ${ledger.draws}D · ${ledger.botWins}L',
                      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        const SectionHeader('Match settings'),
        Text('Raw Stockfish plays', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('White'), icon: Icon(Icons.circle, color: Colors.white)),
            ButtonSegment(value: false, label: Text('Black'), icon: Icon(Icons.circle, color: Colors.black)),
          ],
          selected: {_setup.rawPlaysWhite},
          onSelectionChanged: (selection) => setState(() => _setup = _setup.copyWith(rawPlaysWhite: selection.first)),
          showSelectedIcon: false,
        ),
        const SizedBox(height: 16),
        Text('Raw Stockfish thinking time', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<EngineThinkPreset>(
          segments: [
            for (final preset in RawStockfish.thinkPresets)
              ButtonSegment(value: preset, label: Text(preset.label)),
          ],
          selected: {_setup.rawThinkPreset},
          onSelectionChanged: (selection) => setState(() => _setup = _setup.copyWith(rawThinkPreset: selection.first)),
          showSelectedIcon: false,
        ),
        const SizedBox(height: 6),
        Text(_setup.rawThinkPreset.description, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 16),
        Text('Watch pace', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        SegmentedButton<ArenaPace>(
          segments: [
            for (final pace in ArenaPace.all)
              ButtonSegment(value: pace, label: Text(pace.label)),
          ],
          selected: {_setup.pace},
          onSelectionChanged: (selection) => setState(() => _setup = _setup.copyWith(pace: selection.first)),
          showSelectedIcon: false,
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: GradientButton(
                onPressed: _startMatch,
                icon: Icons.play_arrow_rounded,
                label: 'Start match',
                height: 48,
                colors: const [Color(0xFF4A7188), Color(0xFF2C4658)],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _startGauntlet,
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.emoji_events_outlined),
                label: const Text('Run gauntlet'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'A gauntlet plays all eight bots once, alternating colours. Every finished match is added to the head-to-head table above.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  // ── Match ──────────────────────────────────────────────────────────────

  Widget _buildMatch(BuildContext context, ThemeData theme) {
    final settings = ref.watch(settingsProvider);
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final builder = _builder!;
    final position = builder.position;
    final setup = _setup;

    // Keep Raw Stockfish at the bottom of the board.
    final flipped = setup.rawSide == Side.black;
    final topSide = flipped ? Side.white : Side.black;
    final bottomSide = topSide.opposite;
    final checkSquare = position.isCheck ? position.board.kingOf(position.turn) : null;
    final rawStrength = settings.strengthFull ? 'Full' : '${settings.strengthElo} Elo';

    String ratingFor(Side side) {
      if (setup.isRaw(side)) return rawStrength;
      final bot = setup.opponent;
      return bot.elo >= StrengthSetting.maxElo ? 'Full' : '${bot.elo} Elo';
    }

    return Column(
      children: [
        if (_gauntlet) ...[
          Row(
            children: [
              Pill(
                label: 'Gauntlet · Match ${_queueIndex + 1} of ${_queue.length}',
                color: const Color(RawStockfish.accentColor),
              ),
              const Spacer(),
              Text(
                'Raw Stockfish ${setup.rawPlaysWhite ? 'White' : 'Black'}',
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        _ArenaPlayerBar(
          side: topSide,
          name: setup.nameFor(topSide),
          color: Color(setup.colorFor(topSide)),
          isRaw: setup.isRaw(topSide),
          rating: ratingFor(topSide),
          active: !_finished && position.turn == topSide,
          thinking: _thinking && position.turn == topSide,
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
            border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: theme.brightness == Brightness.dark ? 0.32 : 0.13),
                blurRadius: 18,
                offset: const Offset(0, 8),
                spreadRadius: -6,
              ),
            ],
          ),
          child: BoardView(
            position: position,
            flipped: flipped,
            theme: boardTheme,
            pieceSet: pieceSet,
            lastMove: _lastMove,
            checkSquare: checkSquare,
            showCoordinates: settings.showCoordinates,
            interactive: false,
            borderRadius: 16,
            semanticLabel: 'Engine Arena board, ${position.turn == Side.white ? 'White' : 'Black'} to move',
          ),
        ),
        const SizedBox(height: 8),
        _ArenaPlayerBar(
          side: bottomSide,
          name: setup.nameFor(bottomSide),
          color: Color(setup.colorFor(bottomSide)),
          isRaw: setup.isRaw(bottomSide),
          rating: ratingFor(bottomSide),
          active: !_finished && position.turn == bottomSide,
          thinking: _thinking && position.turn == bottomSide,
        ),
        const SizedBox(height: 10),
        Text(
          _finished ? _resultText() : (_thinking ? '${setup.nameFor(position.turn)} is thinking…' : '${setup.nameFor(position.turn)} to move'),
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
          textAlign: TextAlign.center,
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          AppCard(
            borderColor: theme.colorScheme.error.withValues(alpha: 0.5),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, color: theme.colorScheme.error),
                const SizedBox(width: 10),
                Expanded(child: Text(_error!, style: theme.textTheme.bodySmall)),
                TextButton(onPressed: _startMatch, child: const Text('Try again')),
              ],
            ),
          ),
        ],
        if (_lastChoice != null && _lastMover != null) ...[
          const SizedBox(height: 10),
          _ArenaMoveCard(
            choice: _lastChoice!,
            mover: _lastMover!,
            moverName: setup.nameFor(_lastMover!),
            isRaw: setup.isRaw(_lastMover!),
          ),
        ],
        if (builder.moves.isNotEmpty) ...[
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.format_list_numbered_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Text('Moves', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const Spacer(),
                    Text('${builder.moves.length} plies', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < builder.moves.length; i++)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          '${i ~/ 2 + 1}${i.isEven ? '.' : '…'} ${builder.moves[i].san}',
                          style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (_finished) ...[
          if (_gauntlet) ...[
            if (_queueIndex + 1 < _queue.length) ...[
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _nextGauntletMatch,
                      icon: const Icon(Icons.skip_next_rounded),
                      label: const Text('Next match'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _changeSetup,
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('End gauntlet'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Next: ${BotPersonality.byId(_queue[_queueIndex + 1].opponentId).name} · Raw Stockfish plays ${_queue[_queueIndex + 1].rawPlaysWhite ? 'White' : 'Black'}',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ] else ...[
              _GauntletSummaryCard(results: _gauntletResults),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _startGauntlet,
                      icon: const Icon(Icons.replay_rounded),
                      label: const Text('Run gauntlet again'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _changeSetup,
                      icon: const Icon(Icons.tune_rounded),
                      label: const Text('Change match'),
                    ),
                  ),
                ],
              ),
            ],
          ] else
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _startMatch,
                    icon: const Icon(Icons.replay_rounded),
                    label: const Text('Rematch'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _changeSetup,
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Change match'),
                  ),
                ),
              ],
            ),
        ] else
          OutlinedButton.icon(
            onPressed: _stopMatch,
            icon: const Icon(Icons.stop_circle_outlined),
            label: const Text('Stop match'),
          ),
      ],
    );
  }
}

class _ArenaPlayerBar extends StatelessWidget {
  const _ArenaPlayerBar({
    required this.side,
    required this.name,
    required this.color,
    required this.isRaw,
    required this.rating,
    required this.active,
    required this.thinking,
  });

  final Side side;
  final String name;
  final Color color;
  final bool isRaw;
  final String rating;
  final bool active;
  final bool thinking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.cardTheme.color ?? theme.colorScheme.surface;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: active ? null : surface,
        gradient: active
            ? LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [color.withValues(alpha: isDark ? 0.28 : 0.18), color.withValues(alpha: isDark ? 0.1 : 0.06)],
              )
            : null,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: active ? color.withValues(alpha: 0.6) : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          width: active ? 1.4 : 1,
        ),
        boxShadow: active
            ? [
                BoxShadow(color: color.withValues(alpha: isDark ? 0.25 : 0.16), blurRadius: 14, offset: const Offset(0, 5), spreadRadius: -6),
              ]
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: active ? 0.5 : 0.2)),
            ),
            alignment: Alignment.center,
            child: Icon(isRaw ? Icons.memory_rounded : Icons.smart_toy_outlined, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  side == Side.white ? 'White' : 'Black',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (thinking) ...[
                  const SizedBox(width: 8),
                  const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8)),
                ],
              ],
            ),
          ),
          Pill(label: rating, color: color),
        ],
      ),
    );
  }
}

class _ArenaMoveCard extends StatelessWidget {
  const _ArenaMoveCard({
    required this.choice,
    required this.mover,
    required this.moverName,
    required this.isRaw,
  });

  final ArenaChoice choice;
  final Side mover;
  final String moverName;
  final bool isRaw;

  static String _compact(int value) {
    if (value >= 1000000000) return '${(value / 1000000000).toStringAsFixed(1)}B';
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isRaw ? const Color(RawStockfish.accentColor) : const Color(0xFF2E7D5B);
    final tags = <String>[
      if (isRaw) 'Top move',
      if (choice.fromBook) 'Book move',
      if (choice.blunderInjected) 'Deliberate blunder',
    ];
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      borderColor: color.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(isRaw ? Icons.memory_rounded : Icons.smart_toy_outlined, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$moverName played ${choice.san}',
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final tag in tags) Pill(label: tag, color: color),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              _Stat(label: 'Depth', value: choice.depth > 0 ? '${choice.depth}' : '—'),
              _Stat(label: 'Nodes', value: choice.nodes > 0 ? _compact(choice.nodes) : '—'),
              _Stat(label: 'Speed', value: choice.nps != null ? '${_compact(choice.nps!)}/s' : '—'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
          Text(label, style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}


/// Scoreboard shown when all eight gauntlet matches are complete.
class _GauntletSummaryCard extends StatelessWidget {
  const _GauntletSummaryCard({required this.results});

  final List<GauntletResult> results;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = GauntletSummary(results);
    const rawColor = Color(RawStockfish.accentColor);
    return AppCard(
      borderColor: rawColor.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded, color: rawColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(summary.complete ? 'Gauntlet complete' : 'Gauntlet in progress', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
              Pill(
                label: '${summary.rawWins}W · ${summary.draws}D · ${summary.botWins}L',
                color: rawColor,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Raw Stockfish vs the eight Gambit personalities',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          for (final bot in BotPersonality.all)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(color: Color(bot.accentColor).withValues(alpha: 0.18), shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: Text(bot.name.characters.first, style: TextStyle(color: Color(bot.accentColor), fontWeight: FontWeight.w900, fontSize: 11)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(bot.name, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600))),
                  _OutcomePill(outcome: summary.outcomeFor(bot.id)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _OutcomePill extends StatelessWidget {
  const _OutcomePill({required this.outcome});

  final ArenaOutcome? outcome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (outcome) {
      ArenaOutcome.rawWin => const Color(0xFF2E8B57),
      ArenaOutcome.botWin => const Color(0xFFD9343A),
      ArenaOutcome.draw => const Color(0xFFD9891A),
      null => theme.colorScheme.onSurfaceVariant,
    };
    return Pill(label: outcome?.shortLabel ?? '—', color: color);
  }
}
