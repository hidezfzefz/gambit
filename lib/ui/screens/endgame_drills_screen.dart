import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/chess/chess_game.dart';
import '../../domain/chess/position_utils.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/uci_protocol.dart';
import '../../domain/play/play_logic.dart';
import '../../domain/review/game_review.dart' show BoardArrow;
import '../../domain/training/endgame_drills.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../services/feedback_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/promotion_picker.dart';

/// Catalogue of built-in endgame drills.
class EndgameDrillsScreen extends StatelessWidget {
  const EndgameDrillsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Endgame drills')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
        children: [
          Text(
            'Practise essential endgames against Stockfish. Each drill starts from a classic position and tracks the goal for you.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 14),
          ...EndgameDrill.allDrills.map((drill) {
            const tints = [Color(0xFF2E7D5B), Color(0xFF2F6FD8), Color(0xFFD9891A), Color(0xFF7A4FD0)];
            final tint = tints[EndgameDrill.allDrills.indexOf(drill) % tints.length];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(14),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EndgameDrillScreen(drill: drill))),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: tint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(15)),
                      alignment: Alignment.center,
                      child: Icon(
                        drill.isDrawDrill ? Icons.shield_outlined : Icons.emoji_events_outlined,
                        color: tint,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Pill(label: drill.category, color: tint),
                              const SizedBox(width: 6),
                              if (drill.isDrawDrill) const Pill(label: 'Hold the draw', color: Color(0xFF2F6FD8)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(drill.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(drill.subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

enum _DrillOutcome { playing, success, failed }

/// Play one endgame drill against the engine.
class EndgameDrillScreen extends ConsumerStatefulWidget {
  const EndgameDrillScreen({super.key, required this.drill});

  final EndgameDrill drill;

  @override
  ConsumerState<EndgameDrillScreen> createState() => _EndgameDrillScreenState();
}

class _EndgameDrillScreenState extends ConsumerState<EndgameDrillScreen> {
  late GameBuilder _builder;

  _DrillOutcome _outcome = _DrillOutcome.playing;
  String? _resultMessage;
  String? _error;
  Square? _selected;
  Set<Square> _targets = const {};
  List<BoardArrow> _hintArrows = const [];
  bool _hintLoading = false;
  bool _thinking = false;
  SearchSession? _moveSearch;
  SearchSession? _hintSearch;
  int _moveGeneration = 0;
  int _hintGeneration = 0;

  EndgameDrill get _drill => widget.drill;
  Position get _position => _builder.position;

  @override
  void initState() {
    super.initState();
    _builder = GameBuilder(startFen: _drill.fen);
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    _moveGeneration++;
    _hintGeneration++;
    _moveSearch?.cancel();
    _hintSearch?.cancel();
    super.dispose();
  }

  void _begin() {
    if (!mounted) return;
    if (_position.turn != _drill.userSide) {
      unawaited(_engineMove());
    }
  }

  void _restart() {
    _moveGeneration++;
    _hintGeneration++;
    _moveSearch?.cancel();
    _hintSearch?.cancel();
    _moveSearch = null;
    _hintSearch = null;
    setState(() {
      _builder = GameBuilder(startFen: _drill.fen);
      _outcome = _DrillOutcome.playing;
      _resultMessage = null;
      _error = null;
      _selected = null;
      _targets = const {};
      _hintArrows = const [];
      _hintLoading = false;
      _thinking = false;
    });
    if (_position.turn != _drill.userSide) {
      unawaited(_engineMove());
    }
  }

  Future<void> _engineMove() async {
    if (!mounted || _outcome != _DrillOutcome.playing) return;
    final position = _position;
    if (position.turn == _drill.userSide) return;
    final gen = ++_moveGeneration;
    final settings = ref.read(settingsProvider);
    setState(() {
      _thinking = true;
      _error = null;
      _selected = null;
      _targets = const {};
      _hintArrows = const [];
    });
    try {
      final engine = ref.read(engineProvider);
      engine.setStrength(StrengthSetting.elo(settings.batterySaver ? 1600 : 2000));
      await engine.start();
      if (!mounted || gen != _moveGeneration || _outcome != _DrillOutcome.playing) return;
      final session = engine.search(SearchRequest(
        fen: position.fen,
        multiPv: 1,
        limits: settings.batterySaver ? const SearchLimits.movetime(260) : const SearchLimits.movetime(750),
        priority: SearchPriority.game,
        tag: 'drill',
      ));
      _moveSearch = session;
      final result = await session.result;
      if (!mounted || gen != _moveGeneration || _outcome != _DrillOutcome.playing) return;
      if (result.cancelled) {
        setState(() => _thinking = false);
        return;
      }
      if (result.error != null) {
        setState(() {
          _thinking = false;
          _error = 'Stockfish could not move: ${result.error}';
        });
        return;
      }
      final uci = result.bestMoveUci ?? result.best?.firstMove;
      if (uci == null) {
        setState(() {
          _thinking = false;
          _error = 'Stockfish did not return a move.';
        });
        return;
      }
      final move = EngineMoves.fromEngine(position, uci);
      if (move == null) {
        setState(() {
          _thinking = false;
          _error = 'Stockfish returned an unexpected move.';
        });
        return;
      }
      setState(() => _thinking = false);
      _applyMove(move, byEngine: true);
    } catch (e) {
      if (mounted && gen == _moveGeneration) {
        setState(() {
          _thinking = false;
          _error = 'Stockfish is not available: $e';
        });
      }
    }
  }

  Future<void> _showHint() async {
    if (_outcome != _DrillOutcome.playing || _thinking || _position.turn != _drill.userSide) return;
    final gen = ++_hintGeneration;
    final position = _position;
    setState(() {
      _hintLoading = true;
      _hintArrows = const [];
    });
    try {
      final engine = ref.read(engineProvider);
      engine.setStrength(const StrengthSetting.full());
      await engine.start();
      if (!mounted || gen != _hintGeneration) return;
      final session = engine.search(SearchRequest(
        fen: position.fen,
        multiPv: 1,
        limits: const SearchLimits(depth: 12),
        priority: SearchPriority.hint,
        tag: 'drill-hint',
      ));
      _hintSearch = session;
      final result = await session.result;
      if (!mounted || gen != _hintGeneration) return;
      if (result.cancelled || result.lines.isEmpty) {
        setState(() => _hintLoading = false);
        return;
      }
      final moves = EngineMoves.pvMoves(position, result.lines.first.pv, max: 2);
      final arrows = <BoardArrow>[];
      for (var i = 0; i < moves.length; i++) {
        final m = moves[i];
        if (m is NormalMove) arrows.add(BoardArrow(from: m.from, to: m.to, promotion: m.promotion, colorIndex: i));
      }
      setState(() {
        _hintLoading = false;
        _hintArrows = arrows;
      });
    } catch (_) {
      if (mounted) setState(() => _hintLoading = false);
    }
  }

  /// Returns (success, message) when the drill's goal has been reached or
  /// lost; `null` while play continues.
  (bool, String)? _checkOutcome({required Position before, required Position after, required Side mover, required bool wasPromotion}) {
    if (after.isCheckmate) {
      if (mover == _drill.userSide) {
        return (true, 'Checkmate! You delivered mate and achieved the goal.');
      }
      return (false, 'Checkmate against you. Tap Reset to try the drill again.');
    }
    if (after.isStalemate) {
      if (_drill.isDrawDrill) {
        return (true, 'Stalemate — the draw is secured.');
      }
      return (false, 'Stalemate. The goal was to win, so a draw is not enough.');
    }
    if (after.isInsufficientMaterial) {
      if (_drill.isDrawDrill) return (true, 'Draw by insufficient material — goal achieved.');
      return (false, 'Draw by insufficient material.');
    }
    if (after.halfmoves >= 100) {
      if (_drill.isDrawDrill) return (true, 'Draw by the fifty-move rule — goal achieved.');
      return (false, 'Draw by the fifty-move rule. The goal was to win.');
    }
    if (EndgameDetector.isThreefold(_builder.positions)) {
      if (_drill.isDrawDrill) return (true, 'Threefold repetition — the draw is secured.');
      return (false, 'Threefold repetition. The goal was to win.');
    }

    final opponent = _drill.userSide.opposite;
    if (_drill.isDrawDrill) {
      if (mover == opponent && wasPromotion) {
        return (false, 'The pawn promoted, so the win slipped away. Reset and try again.');
      }
      if (after.board.piecesOf(opponent, Role.pawn).isEmpty) {
        return (true, 'Pawn eliminated — the rook ending is drawn. You held the draw!');
      }
      return null;
    }

    if (mover == _drill.userSide && wasPromotion) {
      return (true, 'Pawn promoted — the win is secured. Goal achieved!');
    }
    if (after.board.piecesOf(_drill.userSide, Role.pawn).isEmpty) {
      return (false, 'The pawn is gone. In this ending you must keep the pawn to win.');
    }
    return null;
  }

  void _applyMove(Move move, {required bool byEngine}) {
    if (_outcome != _DrillOutcome.playing) return;
    if (move is! NormalMove) return;
    final before = _position;
    if (!before.isLegal(move)) {
      if (!byEngine) _illegal();
      return;
    }
    final mover = before.turn;
    final piece = before.board.pieceAt(move.from);
    final wasPromotion = move.promotion != null && piece?.role == Role.pawn;
    final after = before.play(move);
    final capture = isCapture(before, move);
    final castle = isCastling(before, move);
    _builder.playMove(move);
    final settings = ref.read(settingsProvider);
    unawaited(ref.read(feedbackProvider).play(
          soundForMove(
            isCapture: capture,
            isCastle: castle,
            isCheck: after.isCheck,
            isPromotion: wasPromotion,
            isGameEnd: after.isCheckmate || after.isStalemate,
          ),
          settings,
        ));
    final verdict = _checkOutcome(before: before, after: after, mover: mover, wasPromotion: wasPromotion);
    if (verdict != null) {
      final (success, message) = verdict;
      _moveGeneration++;
      _hintGeneration++;
      _moveSearch?.cancel();
      _hintSearch?.cancel();
      setState(() {
        _outcome = success ? _DrillOutcome.success : _DrillOutcome.failed;
        _resultMessage = message;
        _thinking = false;
        _selected = null;
        _targets = const {};
        _hintArrows = const [];
      });
      if (success) {
        unawaited(Future<void>.delayed(const Duration(milliseconds: 220), () {
          if (mounted) ref.read(feedbackProvider).play(SoundEvent.notify, ref.read(settingsProvider));
        }));
      }
      return;
    }
    setState(() {
      _selected = null;
      _targets = const {};
      _hintArrows = const [];
      _error = null;
    });
    if (after.turn != _drill.userSide) {
      unawaited(_engineMove());
    }
  }

  void _illegal() {
    unawaited(ref.read(feedbackProvider).play(SoundEvent.illegal, ref.read(settingsProvider)));
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _targets = const {};
    });
  }

  void _onSquareTap(Square square) {
    if (_outcome != _DrillOutcome.playing || _thinking || _position.turn != _drill.userSide) return;
    final position = _position;
    if (_selected != null && _targets.contains(square)) {
      final from = _selected!;
      unawaited(_attemptUserMove(from, square));
      return;
    }
    final piece = position.board.pieceAt(square);
    if (piece != null && piece.color == _drill.userSide) {
      if (_selected == square) {
        _clearSelection();
      } else {
        setState(() {
          _selected = square;
          _targets = ref.read(settingsProvider).showLegalMoves ? PlayRules.legalTargetsFrom(position, square) : const {};
          _hintArrows = const [];
        });
        unawaited(ref.read(feedbackProvider).play(SoundEvent.select, ref.read(settingsProvider)));
      }
    } else {
      _clearSelection();
    }
  }

  void _onDrop(Square from, Square to) {
    if (_outcome != _DrillOutcome.playing || _thinking || _position.turn != _drill.userSide) return;
    if (from == to) {
      _onSquareTap(from);
      return;
    }
    unawaited(_attemptUserMove(from, to));
  }

  Future<void> _attemptUserMove(Square from, Square to) async {
    if (_outcome != _DrillOutcome.playing) return;
    final position = _position;
    if (position.turn != _drill.userSide) return;
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != _drill.userSide) {
      _clearSelection();
      return;
    }
    final targets = PlayRules.legalTargetsFrom(position, from);
    if (!targets.contains(to)) {
      _illegal();
      _clearSelection();
      return;
    }
    Role? promotion;
    if (PlayRules.isPromotionMove(position, from, to)) {
      if (ref.read(settingsProvider).autoPromoteToQueen) {
        promotion = Role.queen;
      } else {
        promotion = await showPromotionPicker(context, piece.color);
        if (promotion == null || !mounted) return;
      }
    }
    final move = PlayRules.buildMove(position, from, to, promotion: promotion, autoQueen: false);
    if (move == null) {
      _illegal();
      return;
    }
    _applyMove(move, byEngine: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final position = _position;
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final userTurn = position.turn == _drill.userSide;
    final mover = position.turn == Side.white ? 'White' : 'Black';
    final humanSideName = _drill.userSide == Side.white ? 'White' : 'Black';
    final engineSideName = _drill.userSide == Side.white ? 'Black' : 'White';
    final lastMove = _lastMoveSquares();
    final playing = _outcome == _DrillOutcome.playing;
    final accent = _outcome == _DrillOutcome.success
        ? const Color(0xFF2E8B57)
        : (_outcome == _DrillOutcome.failed ? const Color(0xFFD9343A) : const Color(0xFF2F6FD8));

    return Scaffold(
      appBar: AppBar(
        title: Text(_drill.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(tooltip: 'Reset drill', onPressed: _restart, icon: const Icon(Icons.restart_alt_rounded)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
        children: [
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Pill(label: _drill.category, color: accent),
                    const SizedBox(width: 6),
                    Pill(label: 'You play $humanSideName', color: accent),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.flag_outlined, size: 18, color: accent),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_drill.goal, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.35))),
                  ],
                ),
                const SizedBox(height: 8),
                ..._drill.tips.map((tip) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Container(width: 5, height: 5, decoration: BoxDecoration(color: accent, shape: BoxShape.circle)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(tip, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35))),
                        ],
                      ),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AspectRatio(
                aspectRatio: 1,
                child: BoardView(
                  position: position,
                  flipped: _drill.userSide == Side.black,
                  theme: boardTheme,
                  pieceSet: pieceSet,
                  selected: _selected,
                  legalTargets: _targets,
                  lastMove: lastMove,
                  checkSquare: position.isCheck ? position.board.kingOf(position.turn) : null,
                  arrows: _hintArrows,
                  showCoordinates: settings.showCoordinates,
                  interactive: playing && userTurn && !_thinking,
                  onSquareTap: _onSquareTap,
                  onDrop: _onDrop,
                  semanticLabel: 'Endgame drill board, $humanSideName to move against the engine',
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Pill(
                label: playing ? (userTurn ? 'Your move ($humanSideName)' : '$engineSideName · Stockfish') : (_outcome == _DrillOutcome.success ? 'Goal achieved' : 'Try again'),
                color: accent,
                filled: playing,
              ),
              const Spacer(),
              if (_thinking)
                Row(
                  children: [
                    const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8)),
                    const SizedBox(width: 6),
                    Text('Stockfish thinking…', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                )
              else
                Text('$mover to move', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 10),
          if (_outcome != _DrillOutcome.playing)
            AppCard(
              borderColor: accent.withValues(alpha: 0.55),
              color: accent.withValues(alpha: 0.08),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(_outcome == _DrillOutcome.success ? Icons.celebration_rounded : Icons.replay_circle_filled_rounded, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _outcome == _DrillOutcome.success ? 'Drill complete!' : 'Not this time',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(_resultMessage ?? '', style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: _restart,
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('Try again'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('All drills')),
                    ],
                  ),
                ],
              ),
            )
          else ...[
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  borderColor: theme.colorScheme.error.withValues(alpha: 0.5),
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, color: theme.colorScheme.error),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_error!, style: theme.textTheme.bodySmall)),
                      TextButton(
                        onPressed: userTurn ? null : _engineMove,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: userTurn && !_hintLoading ? _showHint : null,
                    icon: _hintLoading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.lightbulb_outline_rounded, size: 18),
                    label: Text(_hintLoading ? 'Thinking…' : 'Hint'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _restart,
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    label: const Text('Reset'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  ({Square from, Square to})? _lastMoveSquares() {
    final moves = _builder.moves;
    if (moves.isEmpty) return null;
    final parsed = Move.parse(moves.last.uci);
    if (parsed is! NormalMove) return null;
    return (from: parsed.from, to: parsed.to);
  }
}
