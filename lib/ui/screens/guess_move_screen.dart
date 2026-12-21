import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/chess/position_utils.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/uci_protocol.dart';
import '../../domain/openings/eco_book.dart';
import '../../domain/review/game_review.dart' show BoardArrow;
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../services/feedback_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

class _GuessPosition {
  const _GuessPosition({required this.fen, required this.label});

  final String fen;
  final String label;
}

/// Guess the Engine Move: pick the move Stockfish 19 rates highest.
class GuessMoveScreen extends ConsumerStatefulWidget {
  const GuessMoveScreen({super.key});

  @override
  ConsumerState<GuessMoveScreen> createState() => _GuessMoveScreenState();
}

class _GuessMoveScreenState extends ConsumerState<GuessMoveScreen> {
  final math.Random _rng = math.Random();
  List<_GuessPosition>? _pool;

  _GuessPosition? _current;
  Position? _position;
  List<PvLine> _lines = const [];
  List<Move> _options = const [];
  int? _chosenIndex;
  bool _loading = true;
  String? _error;
  SearchSession? _session;
  int _generation = 0;

  int _correct = 0;
  int _total = 0;
  String? _feedback;
  bool _wasCorrect = false;
  List<BoardArrow> _arrows = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _buildPool();
      unawaited(_nextPuzzle());
    });
  }

  @override
  void dispose() {
    _generation++;
    _session?.cancel();
    super.dispose();
  }

  void _buildPool() {
    final out = <_GuessPosition>[];
    final seen = <String>{};

    void addPosition(Position pos, String label) {
      if (pos.isGameOver) return;
      final legal = legalMoves(pos).length;
      if (legal < 5) return;
      // Require a reasonably rich position (not just a bare-king ending).
      final pieces = pos.board.occupied.size;
      if (pieces < 6) return;
      if (!seen.add(pos.fen)) return;
      out.add(_GuessPosition(fen: pos.fen, label: label));
    }

    // 1. Recent games in the library.
    final games = ref.read(gamesProvider);
    for (final game in games.take(40)) {
      List<Position> positions;
      try {
        positions = game.positions();
      } catch (_) {
        continue;
      }
      if (positions.length < 12) continue;
      final lastMid = math.min(positions.length - 2, 36);
      for (var n = 0; n < 3; n++) {
        final ply = 8 + _rng.nextInt(math.max(1, lastMid - 7));
        if (ply >= positions.length - 1) continue;
        addPosition(
          positions[ply],
          'From ${game.white} vs ${game.black} · move ${ply ~/ 2 + 1}',
        );
      }
    }

    // 2. Opening lines from the built-in book (quiet opening/middlegame
    // positions with plenty of reasonable candidate moves).
    final lines = [...EcoBook.all];
    for (final line in lines) {
      var pos = Chess.initial as Position;
      final sans = <String>[];
      final maxPlies = math.min(line.moves.length - 1, 10);
      if (maxPlies < 4) continue;
      final target = 4 + _rng.nextInt(maxPlies - 3);
      var ok = true;
      for (var i = 0; i < target; i++) {
        final san = line.moves[i];
        final move = pos.parseSan(san);
        if (move == null || !pos.isLegal(move)) {
          ok = false;
          break;
        }
        pos = pos.play(move);
        sans.add(san);
      }
      if (!ok || pos.isGameOver) continue;
      addPosition(pos, '${line.code} · ${line.name} · after ${target ~/ 2} moves');
    }

    _pool = out;
  }

  Future<void> _nextPuzzle() async {
    final gen = ++_generation;
    _session?.cancel();
    _session = null;
    final pool = _pool;
    if (pool == null || pool.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'No suitable positions are available yet. Play or import a few games, then try again.';
      });
      return;
    }
    // Try a few candidates if the engine has no usable MultiPV output.
    for (var attempt = 0; attempt < 4; attempt++) {
      if (!mounted || gen != _generation) return;
      final candidate = pool[_rng.nextInt(pool.length)];
      final currentFen = _current?.fen;
      final spec = pool.length > 1 && candidate.fen == currentFen ? pool[(pool.indexOf(candidate) + 1) % pool.length] : candidate;
      Position position;
      try {
        position = Chess.fromSetup(Setup.parseFen(spec.fen));
      } catch (_) {
        continue;
      }
      setState(() {
        _loading = true;
        _error = null;
        _current = spec;
        _position = position;
        _lines = const [];
        _options = const [];
        _chosenIndex = null;
        _feedback = null;
        _wasCorrect = false;
        _arrows = const [];
      });
      try {
        final settings = ref.read(settingsProvider);
        final engine = ref.read(engineProvider);
        engine.setStrength(const StrengthSetting.full());
        await engine.start();
        if (!mounted || gen != _generation) return;
        final depth = settings.batterySaver ? 8 : settings.hintDepth.clamp(10, 18);
        final session = engine.search(SearchRequest(
          fen: position.fen,
          multiPv: 4,
          limits: settings.batterySaver ? const SearchLimits.movetime(260) : SearchLimits(depth: depth),
          priority: SearchPriority.analysis,
          tag: 'guess',
        ));
        _session = session;
        final result = await session.result;
        if (!mounted || gen != _generation) return;
        if (result.cancelled) {
          setState(() {
            _loading = false;
            _error = 'Analysis was interrupted before Stockfish finished.';
          });
          return;
        }
        final lines = result.lines;
        final options = <Move>[];
        final used = <String>{};
        for (final line in lines) {
          final uci = line.firstMove;
          if (uci == null) continue;
          final move = EngineMoves.fromEngine(position, uci);
          if (move == null || !used.add(move.uci)) continue;
          options.add(move);
          if (options.length >= 4) break;
        }
        if (options.length < 2) continue;
        options.shuffle(_rng);
        setState(() {
          _loading = false;
          _lines = lines;
          _options = List.unmodifiable(options);
          _error = null;
        });
        return;
      } catch (e) {
        if (!mounted || gen != _generation) return;
        setState(() {
          _loading = false;
          _error = 'Stockfish could not analyse this position: $e';
        });
        return;
      }
    }
    if (mounted && gen == _generation) {
      setState(() {
        _loading = false;
        _error = 'Could not find a position with enough engine candidates. Try again.';
      });
    }
  }

  String _sanFor(Position position, Move move) {
    try {
      return position.makeSan(move).$2;
    } catch (_) {
      return move.uci;
    }
  }

  int? _rankOf(Position position, Move move) {
    for (var i = 0; i < _lines.length; i++) {
      final uci = _lines[i].firstMove;
      if (uci == null) continue;
      final m = EngineMoves.fromEngine(position, uci);
      if (m != null && m.uci == move.uci) return i;
    }
    return null;
  }

  void _choose(int index) {
    final position = _position;
    if (position == null || _loading || _chosenIndex != null) return;
    final chosen = _options[index];
    final rank = _rankOf(position, chosen);
    final correct = rank == 0;
    final lines = _lines;
    final arrows = <BoardArrow>[];
    if (lines.isNotEmpty) {
      final pv = EngineMoves.pvMoves(position, lines.first.pv, max: 3);
      for (var i = 0; i < pv.length; i++) {
        final m = pv[i];
        if (m is NormalMove) arrows.add(BoardArrow(from: m.from, to: m.to, promotion: m.promotion, colorIndex: i == 0 ? 0 : 1));
      }
    }
    if (!correct && chosen is NormalMove) {
      arrows.add(BoardArrow(from: chosen.from, to: chosen.to, promotion: chosen.promotion, colorIndex: 2));
    }
    setState(() {
      _chosenIndex = index;
      _wasCorrect = correct;
      _total++;
      if (correct) _correct++;
      _arrows = arrows;
      final best = _options.isNotEmpty && lines.isNotEmpty ? _sanFor(position, EngineMoves.fromEngine(position, lines.first.firstMove ?? '') ?? chosen) : '—';
      _feedback = correct
          ? 'Spot on! ${_sanFor(position, chosen)} is Stockfish\'s top choice.'
          : 'Good try — ${_sanFor(position, chosen)} ranked #${(rank ?? 0) + 1}${rank == null ? ' (outside the engine\'s top lines)' : ''}. Stockfish preferred $best.';
    });
    final settings = ref.read(settingsProvider);
    unawaited(ref.read(feedbackProvider).play(correct ? SoundEvent.castle : SoundEvent.illegal, settings));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final position = _position;
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Guess the Engine Move'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Pill(label: 'Score $_correct/$_total', color: theme.colorScheme.primary, filled: true),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
        children: [
          Text(
            'Which move would Stockfish 19 play here? Only the engine\'s first choice counts.',
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          if (position != null) ...[
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: BoardView(
                    position: position,
                    flipped: position.turn == Side.black,
                    theme: boardTheme,
                    pieceSet: pieceSet,
                    arrows: _arrows,
                    checkSquare: position.isCheck ? position.board.kingOf(position.turn) : null,
                    showCoordinates: settings.showCoordinates,
                    interactive: false,
                    semanticLabel: 'Position to guess the engine move',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Pill(label: position.turn == Side.white ? 'White to move' : 'Black to move', color: position.turn == Side.white ? const Color(0xFF5B6B7A) : const Color(0xFF2F6FD8)),
                const SizedBox(width: 6),
                if (_current != null)
                  Expanded(
                    child: Text(
                      _current!.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (_loading)
            AppCard(
              child: Row(
                children: [
                  const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Asking Stockfish for its top four moves…', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                ],
              ),
            )
          else if (_error != null)
            AppCard(
              borderColor: theme.colorScheme.error.withValues(alpha: 0.5),
              child: Column(
                children: [
                  Text(_error!, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 10),
                  FilledButton.icon(onPressed: _nextPuzzle, icon: const Icon(Icons.refresh_rounded), label: const Text('Try another position')),
                ],
              ),
            )
          else if (position != null) ...[
            ...List.generate(_options.length, (i) {
              final move = _options[i];
              final chosen = _chosenIndex == i;
              final rank = _rankOf(position, move);
              final isBest = rank == 0;
              final reveal = _chosenIndex != null;
              final color = !reveal
                  ? theme.colorScheme.primary
                  : (isBest ? const Color(0xFF2E8B57) : (chosen ? const Color(0xFFD9343A) : theme.colorScheme.outline));
              final line = rank != null && rank < _lines.length ? _lines[rank] : null;
              final eval = line?.evalWhite(position.turn == Side.white);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: reveal ? null : () => _choose(i),
                  borderColor: reveal ? color.withValues(alpha: 0.6) : null,
                  color: reveal && (chosen || isBest) ? color.withValues(alpha: 0.08) : null,
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
                        alignment: Alignment.center,
                        child: Text(
                          String.fromCharCode(0x41 + i),
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900, color: color),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _sanFor(position, move),
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (reveal && isBest) const Pill(label: 'Engine choice', color: Color(0xFF2E8B57), filled: true),
                      if (reveal && chosen && !isBest) const Pill(label: 'Your pick', color: Color(0xFFD9343A), filled: true),
                      if (reveal && eval != null) ...[
                        const SizedBox(width: 8),
                        Text(eval.format(), style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
                      ],
                    ],
                  ),
                ),
              );
            }),
            if (_chosenIndex != null) ...[
              const SizedBox(height: 4),
              AppCard(
                borderColor: (_wasCorrect ? const Color(0xFF2E8B57) : const Color(0xFFD9891A)).withValues(alpha: 0.5),
                color: (_wasCorrect ? const Color(0xFF2E8B57) : const Color(0xFFD9891A)).withValues(alpha: 0.08),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(_wasCorrect ? Icons.celebration_rounded : Icons.psychology_alt_rounded, color: _wasCorrect ? const Color(0xFF2E8B57) : const Color(0xFFD9891A)),
                        const SizedBox(width: 8),
                        Text(_wasCorrect ? 'You matched Stockfish!' : 'Not the top choice', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(_feedback ?? '', style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                    if (_lines.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Engine eval: ${_lines.first.evalWhite(position.turn == Side.white).format()} (from White\'s perspective) · depth ${_lines.first.depth} · MultiPV 4',
                        style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _nextPuzzle,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Next position'),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Tap the move you think Stockfish prefers.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                    TextButton(onPressed: _nextPuzzle, child: const Text('Skip')),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
