import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/chess/position_utils.dart';
import '../../domain/play/play_logic.dart';
import '../../domain/engine/uci_protocol.dart';
import '../../domain/review/game_review.dart' show BoardArrow;
import '../../domain/training/puzzle.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../services/feedback_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/promotion_picker.dart';

/// Solve puzzles from your own games (and any imported ones) with spaced
/// repetition scheduling.
class PuzzleScreen extends ConsumerStatefulWidget {
  const PuzzleScreen({super.key});

  @override
  ConsumerState<PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends ConsumerState<PuzzleScreen> {
  List<Puzzle>? _queue;
  int _index = 0;
  PuzzleKind? _filter;
  bool _closing = false;

  Position? _position;
  Square? _selected;
  Set<Square> _targets = const {};
  List<BoardArrow> _arrows = const [];
  bool _solved = false;
  bool _revealed = false;
  bool _recorded = false;
  bool _hintUsed = false;
  String? _feedback;
  bool _feedbackGood = false;
  String? _error;

  int _sessionSolved = 0;
  int _sessionAttempted = 0;

  Puzzle? get _puzzle {
    final q = _queue;
    if (q == null || q.isEmpty) return null;
    return q[_index % q.length];
  }

  @override
  void dispose() {
    _closing = true;
    super.dispose();
  }

  void _ensureQueue() {
    if (_queue != null) return;
    final training = ref.read(trainingProvider);
    if (training.loading) return;
    final q = training.queue(limit: 200, kind: _filter);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _queue != null) return;
      _startSession(q);
    });
  }

  void _startSession(List<Puzzle> q) {
    setState(() {
      _queue = q;
      _index = 0;
      _loadPuzzleState(q.isEmpty ? null : q.first);
    });
  }

  void _loadPuzzleState(Puzzle? p) {
    _selected = null;
    _targets = const {};
    _arrows = const [];
    _solved = false;
    _revealed = false;
    _recorded = false;
    _hintUsed = false;
    _feedback = null;
    _feedbackGood = false;
    _error = null;
    if (p == null) {
      _position = null;
      return;
    }
    try {
      _position = Chess.fromSetup(Setup.parseFen(p.fen));
    } catch (e) {
      _position = null;
      _error = 'This puzzle position could not be loaded.';
    }
  }

  void _next() {
    final q = _queue;
    if (q == null || q.isEmpty) return;
    final training = ref.read(trainingProvider);
    // Refresh the snapshot so the next puzzle reflects SRS updates, while
    // keeping the queue order stable for the rest of the session.
    final fresh = training.queue(limit: 200, kind: _filter);
    final nextIndex = (_index + 1) % q.length;
    final current = _puzzle;
    // Prefer the next distinct puzzle from the fresh queue when possible.
    Puzzle? nextPuzzle = nextIndex < q.length ? q[nextIndex] : null;
    if (current != null && nextPuzzle?.id == current.id && fresh.length > 1) {
      nextPuzzle = fresh.firstWhere((p) => p.id != current.id, orElse: () => fresh.first);
    }
    final target = fresh.isEmpty ? q : fresh;
    var idx = nextPuzzle == null ? 0 : target.indexWhere((p) => p.id == nextPuzzle!.id);
    if (idx < 0) idx = 0;
    setState(() {
      _queue = target;
      _index = idx;
      _loadPuzzleState(target.isEmpty ? null : target[idx]);
    });
  }

  Future<void> _recordAnswer(Puzzle puzzle, bool correct) async {
    if (_recorded) return;
    _recorded = true;
    _sessionAttempted++;
    if (correct) _sessionSolved++;
    try {
      await ref.read(trainingProvider.notifier).review(puzzle, correct: correct);
      await ref.read(statsProvider.notifier).recordPuzzle(correct: correct);
    } catch (_) {
      // Training progress is best-effort; the puzzle still works offline.
    }
  }

  Future<void> _attemptMove(Square from, Square to) async {
    final puzzle = _puzzle;
    final position = _position;
    if (puzzle == null || position == null || _solved || _revealed) return;
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != puzzle.side) return;
    final targets = PlayRules.legalTargetsFrom(position, from);
    if (!targets.contains(to)) {
      unawaited(ref.read(feedbackProvider).play(SoundEvent.illegal, ref.read(settingsProvider)));
      _clearSelection();
      return;
    }
    Role? promotion;
    if (PlayRules.isPromotionMove(position, from, to)) {
      promotion = await showPromotionPicker(context, piece.color);
      if (promotion == null || !mounted) return;
    }
    final move = PlayRules.buildMove(position, from, to, promotion: promotion, autoQueen: false);
    if (move == null) {
      unawaited(ref.read(feedbackProvider).play(SoundEvent.illegal, ref.read(settingsProvider)));
      _clearSelection();
      return;
    }
    final answer = checkPuzzleMove(puzzle: puzzle, position: position, move: move);
    final settings = ref.read(settingsProvider);
    if (answer.correct) {
      final after = position.play(move);
      final arrows = <BoardArrow>[];
      if (move is NormalMove) arrows.add(BoardArrow(from: move.from, to: move.to, promotion: move.promotion, colorIndex: 0));
      setState(() {
        _position = after;
        _solved = true;
        _selected = null;
        _targets = const {};
        _arrows = arrows;
        _feedback = answer.message;
        _feedbackGood = true;
        _error = null;
      });
      final correctMove = move;
      unawaited(ref.read(feedbackProvider).play(
            soundForMove(isCapture: isCapture(position, correctMove), isCastle: isCastling(position, correctMove), isCheck: after.isCheck, isPromotion: promotion != null, isGameEnd: after.isCheckmate),
            settings,
          ));
      unawaited(_recordAnswer(puzzle, true));
      unawaited(_playReply(puzzle, after));
    } else {
      setState(() {
        _selected = null;
        _targets = const {};
        _feedback = answer.message ?? 'That is not the move. Try again.';
        _feedbackGood = false;
      });
      unawaited(ref.read(feedbackProvider).play(SoundEvent.illegal, settings));
      unawaited(_recordAnswer(puzzle, false));
    }
  }

  Future<void> _playReply(Puzzle puzzle, Position after) async {
    final reply = puzzle.replyUci;
    if (reply == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 520));
    if (!mounted || _closing || !_solved) return;
    final parsed = EngineMoves.fromEngine(after, reply);
    if (parsed == null) return;
    final replyAfter = after.play(parsed);
    final san = after.makeSan(parsed).$2;
    setState(() {
      _position = replyAfter;
      _arrows = [
        ..._arrows,
        if (parsed is NormalMove) BoardArrow(from: parsed.from, to: parsed.to, promotion: parsed.promotion, colorIndex: 1),
      ];
      _feedback = '${_feedback ?? 'Correct!'} Opponent replied $san.';
    });
    unawaited(ref.read(feedbackProvider).play(SoundEvent.move, ref.read(settingsProvider)));
  }

  void _reveal() {
    final puzzle = _puzzle;
    final position = _position;
    if (puzzle == null || position == null || _solved || _revealed) return;
    final move = puzzleSolutionMove(puzzle, position);
    setState(() {
      _revealed = true;
      _selected = null;
      _targets = const {};
      _feedback = 'Solution: ${puzzle.solutionSan}. ${puzzle.explanation}';
      _feedbackGood = false;
      _arrows = [
        if (move != null && move is NormalMove) BoardArrow(from: move.from, to: move.to, promotion: move.promotion, colorIndex: 0),
      ];
      if (move != null) _position = position.play(move);
    });
    unawaited(_recordAnswer(puzzle, false));
  }

  void _hint() {
    final puzzle = _puzzle;
    final position = _position;
    if (puzzle == null || position == null || _solved || _revealed) return;
    final move = puzzleSolutionMove(puzzle, position);
    if (move is! NormalMove) return;
    final piece = position.board.pieceAt(move.from);
    final role = piece == null ? 'piece' : piece.role.name;
    setState(() {
      _hintUsed = true;
      _feedback = 'Hint: the key move is made by your ${role == 'knight' ? 'knight' : role}.';
      _feedbackGood = false;
    });
  }

  void _retry() {
    setState(() {
      _feedback = null;
      _feedbackGood = false;
    });
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _targets = const {};
    });
  }

  void _onSquareTap(Square square) {
    final puzzle = _puzzle;
    final position = _position;
    if (puzzle == null || position == null || _solved || _revealed) return;
    if (_selected != null && _targets.contains(square)) {
      final from = _selected!;
      unawaited(_attemptMove(from, square));
      return;
    }
    final piece = position.board.pieceAt(square);
    if (piece != null && piece.color == puzzle.side) {
      if (_selected == square) {
        _clearSelection();
      } else {
        setState(() {
          _selected = square;
          _targets = ref.read(settingsProvider).showLegalMoves ? PlayRules.legalTargetsFrom(position, square) : const {};
          _arrows = const [];
        });
        unawaited(ref.read(feedbackProvider).play(SoundEvent.select, ref.read(settingsProvider)));
      }
    } else {
      _clearSelection();
    }
  }

  void _onDrop(Square from, Square to) {
    final puzzle = _puzzle;
    final position = _position;
    if (puzzle == null || position == null || _solved || _revealed) return;
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != puzzle.side) return;
    if (from == to) {
      _onSquareTap(from);
      return;
    }
    unawaited(_attemptMove(from, to));
  }

  void _changeFilter(PuzzleKind? kind) {
    setState(() {
      _filter = kind;
      _queue = null;
      _index = 0;
      _loadPuzzleState(null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final training = ref.watch(trainingProvider);
    _ensureQueue();
    final puzzle = _puzzle;
    final position = _position;
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);

    final Widget body;
    if (_queue == null || training.loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (puzzle == null || position == null) {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 12, Insets.page, 32),
        children: [
          AppCard(
            child: EmptyState(
              icon: Icons.extension_outlined,
              title: _error ?? 'No puzzles yet',
              message: 'Puzzles come from your own mistakes. Play a game, analyse it in the Review tab, then tap "Turn my mistakes into puzzles".',
              action: Column(
                children: [
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.rate_review_rounded),
                    label: const Text('Back to training hub'),
                  ),
                  const SizedBox(height: 8),
                  Text('After analysing, puzzles appear here automatically.', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ],
      );
    } else {
      final sideName = puzzle.side == Side.white ? 'White' : 'Black';
      final checkSquare = position.isCheck ? position.board.kingOf(position.turn) : null;
      body = ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: const Text('All'),
                          selected: _filter == null,
                          onSelected: (_) => _changeFilter(null),
                        ),
                      ),
                      ...PuzzleKind.values.map((k) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(k.label),
                              selected: _filter == k,
                              onSelected: (_) => _changeFilter(k),
                            ),
                          )),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Pill(label: 'Puzzle ${(_index % _queue!.length) + 1} of ${_queue!.length}', color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Pill(label: '${puzzle.side == Side.white ? 'White' : 'Black'} to move', color: const Color(0xFF2F6FD8)),
              const Spacer(),
              const Icon(Icons.check_circle_outline_rounded, size: 16, color: Color(0xFF2E8B57)),
              const SizedBox(width: 3),
              Text('$_sessionSolved/$_sessionAttempted', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 10),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AspectRatio(
                aspectRatio: 1,
                child: BoardView(
                  position: position,
                  flipped: puzzle.side == Side.black,
                  theme: boardTheme,
                  pieceSet: pieceSet,
                  selected: _selected,
                  legalTargets: _targets,
                  checkSquare: checkSquare,
                  arrows: _arrows,
                  showCoordinates: settings.showCoordinates,
                  interactive: !_solved && !_revealed,
                  onSquareTap: _onSquareTap,
                  onDrop: _onDrop,
                  semanticLabel: 'Puzzle board, $sideName to move',
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Pill(label: puzzle.kind.label, color: const Color(0xFFD9891A)),
              const SizedBox(width: 6),
              Pill(label: '${puzzle.rating} rating', color: theme.colorScheme.onSurfaceVariant),
              const Spacer(),
              if (_hintUsed) const Pill(label: 'Hint used', color: Color(0xFF7A4FD0)),
            ],
          ),
          if (puzzle.sourceGameName != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'From ${puzzle.sourceGameName}${puzzle.sourcePly != null ? ' · move ${puzzle.sourcePly! ~/ 2 + 1}' : ''}',
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            puzzle.kind == PuzzleKind.blunder
                ? 'Find the move that would have saved the game. Tap a piece, then its destination.'
                : 'Find the best move. Tap a piece, then its destination.',
            style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
          if (_feedback != null) ...[
            const SizedBox(height: 12),
            AppCard(
              borderColor: (_feedbackGood ? const Color(0xFF2E8B57) : (_revealed ? const Color(0xFF2F6FD8) : const Color(0xFFD9891A))).withValues(alpha: 0.55),
              color: (_feedbackGood ? const Color(0xFF2E8B57) : (_revealed ? const Color(0xFF2F6FD8) : const Color(0xFFD9891A))).withValues(alpha: 0.08),
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _feedbackGood ? Icons.celebration_rounded : (_revealed ? Icons.lightbulb_rounded : Icons.info_outline_rounded),
                    color: _feedbackGood ? const Color(0xFF2E8B57) : (_revealed ? const Color(0xFF2F6FD8) : const Color(0xFFD9891A)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _feedbackGood ? 'Correct!' : (_revealed ? 'Solution' : 'Not quite'),
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 2),
                        Text(_feedback!, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                        if (_solved || _revealed) ...[
                          const SizedBox(height: 4),
                          Text(puzzle.explanation, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_solved || _revealed)
            FilledButton.icon(
              onPressed: _next,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: Text(_revealed ? 'Understood, next puzzle' : 'Next puzzle'),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _hintUsed ? null : _hint,
                    icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                    label: const Text('Hint'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _reveal,
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: const Text('Show solution'),
                  ),
                ),
              ],
            ),
            if (_feedback != null && !_feedbackGood)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Clear and try again'),
                ),
              ),
          ],
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Puzzles')),
      body: body,
    );
  }
}
