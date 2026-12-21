import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../data/import/pgn_codec.dart';
import '../../data/storage/app_settings.dart';
import '../../domain/bots/bot_personality.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/chess/position_utils.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/evaluation.dart';
import '../../domain/engine/raw_stockfish.dart';
import '../../domain/engine/uci_protocol.dart';
import '../../domain/openings/eco_book.dart';
import '../../domain/play/play_config.dart';
import '../../domain/play/play_logic.dart';
import '../../domain/review/game_review.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../services/feedback_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'review_detail_screen.dart';

class PlayScreen extends ConsumerStatefulWidget {
  const PlayScreen({super.key, required this.config});

  final PlayConfig config;

  @override
  ConsumerState<PlayScreen> createState() => _PlayScreenState();
}

class _PlayScreenState extends ConsumerState<PlayScreen> {
  late final GameBuilder _builder;
  late final GameClock _clock;
  late final HintBudget _budget;
  late final Side _playerSide;
  late final BotPersonality? _bot;
  late final bool _isCustomEngine;

  Timer? _ticker;
  DateTime _lastTick = DateTime.now();
  DateTime _turnStartedAt = DateTime.now();

  bool _finished = false;
  GameResult _result = GameResult.ongoing;
  EndReason? _endReason;
  Side? _winner;
  ChessGame? _savedGame;
  bool _persisting = false;

  bool _thinking = false;
  bool _hintLoading = false;
  bool _blindfold = false;
  bool _flipped = false;
  String? _errorMessage;
  String? _hintText;

  Square? _selected;
  Set<Square> _targets = const {};
  List<BoardArrow> _arrows = const [];
  Premove? _premove;
  Eval? _liveEvalWhite;

  // Last Raw Stockfish search, shown in the engine-room strip.
  int? _engineDepth;
  int? _engineNodes;
  int? _engineNps;
  Eval? _engineEvalWhite;

  int _botGeneration = 0;
  int _evalGeneration = 0;
  SearchSession? _botSearch;
  SearchSession? _evalSearch;
  SearchSession? _hintSearch;

  Position get _position => _builder.position;

  List<String> get _sanHistory => _builder.moves.map((m) => m.san).toList(growable: false);

  String get _botName => _bot?.name ?? RawStockfish.name;

  @override
  void initState() {
    super.initState();
    _playerSide = widget.config.playerSide;
    _bot = widget.config.botId == null ? null : BotPersonality.byId(widget.config.botId!);
    _isCustomEngine = widget.config.botId == null;
    _builder = GameBuilder(startFen: widget.config.startFen);
    _clock = GameClock(timeControl: widget.config.timeControl);
    _budget = HintBudget();
    _blindfold = widget.config.blindfold;
    _flipped = _playerSide == Side.black;
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _botGeneration++;
    _evalGeneration++;
    _botSearch?.cancel();
    _evalSearch?.cancel();
    _hintSearch?.cancel();
    super.dispose();
  }

  // ── Lifecycle ───────────────────────────────────────────────────────────

  void _begin() {
    if (!mounted) return;
    final startEnd = EndgameDetector.detect(_position);
    if (startEnd != null) {
      _finalize(startEnd.reason, startEnd.result, winner: startEnd.winner, save: false);
      return;
    }
    _clock.start(_position.turn);
    _lastTick = DateTime.now();
    _turnStartedAt = DateTime.now();
    _ticker = Timer.periodic(const Duration(milliseconds: 120), (_) => _onTick());
    if (_position.turn != _playerSide) {
      unawaited(_makeBotMove());
    } else {
      unawaited(_requestEval());
    }
  }

  void _onTick() {
    if (!mounted || _finished || !_clock.isEnabled || _clock.activeSide == null) return;
    final now = DateTime.now();
    final elapsed = now.difference(_lastTick);
    _lastTick = now;
    if (elapsed.inMilliseconds <= 0) return;
    if (_clock.tick(elapsed)) {
      final flagged = _clock.activeSide!;
      ref.read(feedbackProvider).play(SoundEvent.gameEnd, ref.read(settingsProvider));
      _finalize(
        EndReason.timeout,
        flagged == Side.white ? GameResult.blackWins : GameResult.whiteWins,
        winner: flagged.opposite,
      );
    } else if (mounted) {
      setState(() {});
    }
  }

  // ── Engine: bot moves ───────────────────────────────────────────────────

  Future<void> _makeBotMove() async {
    if (!mounted || _finished || _thinking) return;
    final position = _position;
    if (position.turn == _playerSide) return;
    final gen = ++_botGeneration;
    final settings = ref.read(settingsProvider);
    final engine = ref.read(engineProvider);
    final bot = _bot;
    setState(() {
      _thinking = true;
      _selected = null;
      _targets = const {};
      _errorMessage = null;
    });

    try {
      engine.setStrength(bot?.effectiveStrength ?? settings.strength);
      await engine.start();
      if (!mounted || _finished || gen != _botGeneration) return;

      final multiPv = bot != null ? BotEngine.multiPvFor(bot, position) : 1;
      var thinkMs = bot?.thinkTime.inMilliseconds ?? RawStockfish.clampThinkMs(widget.config.rawThinkMs);
      if (_clock.isEnabled) {
        final remainingMs = (_clock.secondsFor(position.turn) * 1000).round();
        thinkMs = math.min(thinkMs, math.max(60, math.min(remainingMs ~/ 4, 2500)));
      }
      if (settings.batterySaver) thinkMs = math.min(thinkMs, 220);
      thinkMs = thinkMs.clamp(60, 5000);

      final session = engine.search(SearchRequest(
        fen: position.fen,
        multiPv: multiPv,
        limits: SearchLimits(movetimeMs: thinkMs),
        priority: SearchPriority.game,
        tag: 'bot',
      ));
      _botSearch = session;
      final result = await session.result;
      if (!mounted || _finished || gen != _botGeneration) return;
      if (result.error != null) {
        setState(() {
          _errorMessage = 'Stockfish stopped: ${result.error}';
          _thinking = false;
        });
        return;
      }
      if (result.cancelled) return;

      Move? move;
      if (bot == null) {
        move = RawStockfish.chooseMove(position: position, result: result);
        _engineDepth = result.depth;
        _engineNodes = result.nodes;
        final elapsedMs = result.elapsed.inMilliseconds;
        _engineNps = elapsedMs > 0 ? (result.nodes * 1000 / elapsedMs).round() : null;
        _engineEvalWhite = result.hasEval ? result.eval : null;
      } else {
        final choice = BotEngine.chooseMove(
          position: position,
          lines: result.lines,
          bot: bot,
          openingMovesSan: _sanHistory,
        );
        if (choice != null) {
          final parsed = Move.parse(choice.moveUci);
          if (parsed != null && position.isLegal(parsed)) move = parsed;
        }
      }
      if (move == null) {
        final uci = result.bestMoveUci ?? result.best?.firstMove;
        if (uci != null) move = EngineMoves.fromEngine(position, uci);
      }
      if (move == null) {
        setState(() {
          _errorMessage = 'Stockfish returned a move that is not legal in this position.';
          _thinking = false;
        });
        return;
      }
      _thinking = false;
      _applyMove(move, byBot: true);
    } on EngineException catch (e) {
      if (mounted && !_finished && gen == _botGeneration) {
        setState(() {
          _errorMessage = e.message;
          _thinking = false;
        });
      }
    } catch (e) {
      if (mounted && !_finished && gen == _botGeneration) {
        setState(() {
          _errorMessage = 'Stockfish could not move: $e';
          _thinking = false;
        });
      }
    }
  }

  Future<void> _requestEval() async {
    final settings = ref.read(settingsProvider);
    if (_finished || _blindfold || !settings.showEvalBar) return;
    final position = _position;
    final gen = ++_evalGeneration;
    try {
      final engine = ref.read(engineProvider);
      engine.setStrength(const StrengthSetting.full());
      final session = engine.search(SearchRequest(
        fen: position.fen,
        multiPv: 1,
        limits: const SearchLimits(movetimeMs: 450),
        priority: SearchPriority.evalBar,
        tag: 'eval',
      ));
      _evalSearch = session;
      final result = await session.result;
      if (!mounted || _finished || gen != _evalGeneration || result.cancelled || result.lines.isEmpty) return;
      if (_builder.position.fen != position.fen) return;
      setState(() => _liveEvalWhite = result.eval);
    } catch (_) {
      // Live evaluation is optional; ignore failures.
    }
  }

  Future<void> _requestHint() async {
    if (_finished || _hintLoading) return;
    final settings = ref.read(settingsProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (_position.turn != _playerSide || _thinking) {
      messenger.showSnackBar(const SnackBar(content: Text('Wait for your turn before asking for a hint.'), duration: Duration(seconds: 2)));
      return;
    }
    if (!_budget.hasHint) {
      messenger.showSnackBar(const SnackBar(content: Text('You have used all 3 hints for this game.'), duration: Duration(seconds: 2)));
      return;
    }
    if (_premove != null) {
      messenger.showSnackBar(const SnackBar(content: Text('Clear or play without your premove before asking for a hint.'), duration: Duration(seconds: 2)));
      return;
    }
    setState(() => _hintLoading = true);
    final position = _position;
    try {
      final engine = ref.read(engineProvider);
      engine.setStrength(const StrengthSetting.full());
      final session = engine.search(SearchRequest(
        fen: position.fen,
        multiPv: 1,
        limits: SearchLimits(depth: settings.hintDepth),
        priority: SearchPriority.hint,
        tag: 'hint',
      ));
      _hintSearch = session;
      final result = await session.result;
      if (!mounted || _finished || _builder.position.fen != position.fen || result.cancelled) return;
      if (result.error != null || result.lines.isEmpty) {
        messenger.showSnackBar(const SnackBar(content: Text('Stockfish could not produce a hint right now.')));
        return;
      }
      final moves = EngineMoves.pvMoves(position, result.lines.first.pv, max: 2);
      if (moves.isEmpty) return;
      final san = position.makeSan(moves.first).$2;
      final arrows = <BoardArrow>[];
      for (var i = 0; i < moves.length; i++) {
        final m = moves[i];
        if (m is NormalMove) arrows.add(BoardArrow(from: m.from, to: m.to, promotion: m.promotion, colorIndex: i));
      }
      _budget.consume();
      setState(() {
        _arrows = arrows;
        _hintText = 'Hint: $san${moves.length > 1 ? ' · follow the arrows' : ''}';
        _hintLoading = false;
      });
      unawaited(ref.read(feedbackProvider).play(SoundEvent.notify, settings));
      unawaited(_requestEval());
    } catch (_) {
      if (mounted) {
        setState(() => _hintLoading = false);
        messenger.showSnackBar(const SnackBar(content: Text('Stockfish is not available for hints right now.')));
      }
    }
  }

  // ── Applying moves ──────────────────────────────────────────────────────

  void _applyMove(Move move, {required bool byBot, Duration? spent}) {
    if (_finished) return;
    final before = _builder.position;
    if (!before.isLegal(move)) {
      _playIllegal();
      return;
    }
    final mover = before.turn;
    final castle = isCastling(before, move);
    final enPassant = isEnPassant(before, move);
    final capture = enPassant || (move is NormalMove && before.board.occupied.has(move.to));
    final promotion = move is NormalMove && move.promotion != null;

    final after = before.play(move);
    final history = [..._builder.positions, after];
    final end = EndgameDetector.detect(after, history: history);

    final clockRunning = _clock.isEnabled && _clock.activeSide != null;
    final clockAfter = clockRunning ? Duration(milliseconds: (_clock.secondsFor(mover) * 1000).round()) : null;
    _clock.completeMove(mover, gameOver: end != null);
    _builder.playMove(move, spent: spent, clockAfter: clockAfter);

    _selected = null;
    _targets = const {};
    _arrows = const [];
    _hintText = null;
    _thinking = false;
    _turnStartedAt = DateTime.now();

    final settings = ref.read(settingsProvider);
    final event = soundForMove(
      isCapture: capture,
      isCastle: castle,
      isCheck: after.isCheck,
      isPromotion: promotion,
      isGameEnd: end != null,
    );
    unawaited(ref.read(feedbackProvider).play(event, settings));

    if (end != null) {
      _finalize(end.reason, end.result, winner: end.winner);
      return;
    }

    final humanTurn = after.turn == _playerSide;
    final pendingPremove = _premove;
    if (humanTurn) {
      _premove = null;
    }
    setState(() {});

    if (humanTurn) {
      if (pendingPremove != null) {
        final realised = PremoveRules.realise(pendingPremove, after, _playerSide, autoQueen: settings.autoPromoteToQueen);
        if (realised != null) {
          scheduleMicrotask(() => _applyMove(realised, byBot: false, spent: Duration.zero));
        } else {
          _playIllegal();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('That premove is not legal after the opponent\'s move.'), duration: Duration(seconds: 2)),
            );
          }
          unawaited(_requestEval());
        }
      } else {
        unawaited(_requestEval());
      }
    } else {
      unawaited(_makeBotMove());
    }
  }

  void _playIllegal() {
    final settings = ref.read(settingsProvider);
    unawaited(ref.read(feedbackProvider).play(SoundEvent.illegal, settings));
  }

  void _finalize(EndReason reason, GameResult result, {Side? winner, bool save = true}) {
    if (_finished) return;
    _finished = true;
    _result = result;
    _endReason = reason;
    _winner = winner;
    _clock.pause();
    _botGeneration++;
    _evalGeneration++;
    _botSearch?.cancel();
    _evalSearch?.cancel();
    _hintSearch?.cancel();
    _premove = null;
    _selected = null;
    _targets = const {};
    _arrows = const [];
    _hintText = null;
    _thinking = false;
    _hintLoading = false;
    if (mounted) setState(() {});
    if (save && _builder.moves.isNotEmpty) {
      unawaited(_persistGame(reason, result));
    }
  }

  Future<void> _persistGame(EndReason reason, GameResult result) async {
    if (_persisting) return;
    _persisting = true;
    try {
      final settings = ref.read(settingsProvider);
      final human = settings.playerName;
      final bot = _botName;
      final white = _playerSide == Side.white ? human : bot;
      final black = _playerSide == Side.black ? human : bot;
      final opening = EcoBook.match(_sanHistory);
      final game = ChessGame.fromBuilder(
        id: _newGameId(),
        builder: _builder,
        headers: {
          'Event': 'Gambit vs $_botName',
          'White': white,
          'Black': black,
        },
        result: result,
        createdAt: DateTime.now(),
        termination: reason.pgnTermination,
        playerColor: _playerSide,
        opponentName: _botName,
        opponentBotId: _bot?.id,
        timeControl: widget.config.timeControl,
        source: widget.config.source,
      ).copyWith(
        openingCode: opening?.line.code,
        openingName: opening?.line.name,
      );
      await ref.read(gamesProvider.notifier).saveGame(game);
      if (result.isOver) {
        final botElo = _bot?.elo ?? (_isCustomEngine && settings.strengthFull ? StrengthSetting.maxElo : settings.strengthElo);
        await ref.read(statsProvider.notifier).recordGame(
              game: game,
              playerSide: _playerSide,
              botElo: botElo,
            );
      }
      if (mounted) setState(() => _savedGame = game);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Could not save the game: $e');
      }
    } finally {
      _persisting = false;
    }
  }

  String _newGameId() {
    final rand = math.Random();
    return 'g${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${rand.nextInt(1 << 20).toRadixString(36)}';
  }

  // ── Human interaction ───────────────────────────────────────────────────

  void _selectSquare(Square square) {
    final targets = ref.read(settingsProvider).showLegalMoves ? PlayRules.legalTargetsFrom(_position, square) : const <Square>{};
    setState(() {
      _selected = square;
      _targets = targets;
      _hintText = null;
      _arrows = const [];
    });
    unawaited(ref.read(feedbackProvider).play(SoundEvent.select, ref.read(settingsProvider)));
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _targets = const {};
    });
  }

  bool _isOwnPiece(Square square) {
    final piece = _position.board.pieceAt(square);
    return piece != null && piece.color == _playerSide;
  }

  void _onSquareTap(Square square) {
    if (_finished) return;
    final humanTurn = _position.turn == _playerSide;

    if (humanTurn) {
      if (_selected != null && _targets.contains(square)) {
        final from = _selected!;
        unawaited(_attemptMove(from, square));
        return;
      }
      if (_isOwnPiece(square)) {
        if (_selected == square) {
          _clearSelection();
        } else {
          _selectSquare(square);
        }
      } else {
        _clearSelection();
      }
      return;
    }

    // Opponent's turn: build a premove.
    if (_selected == null) {
      if (_isOwnPiece(square)) {
        _selectPremoveOrigin(square);
      }
      return;
    }
    final origin = _selected!;
    if (origin == square) {
      _clearSelection();
      return;
    }
    if (_isOwnPiece(square)) {
      _clearSelection();
      _selectPremoveOrigin(square);
      return;
    }
    _trySetPremove(origin, square);
  }

  void _selectPremoveOrigin(Square square) {
    setState(() {
      _selected = square;
      _targets = const {};
      _premove = null;
      _hintText = null;
    });
    unawaited(ref.read(feedbackProvider).play(SoundEvent.select, ref.read(settingsProvider)));
  }

  void _trySetPremove(Square from, Square to) {
    final settings = ref.read(settingsProvider);
    if (!PremoveRules.looksLikePremove(_position, _playerSide, from, to, autoQueen: settings.autoPromoteToQueen)) {
      _playIllegal();
      _clearSelection();
      return;
    }
    Role? promotion;
    if (PlayRules.isPromotionMove(_position, from, to)) promotion = Role.queen;
    setState(() {
      _premove = Premove(from: from, to: to, promotion: promotion);
      _selected = null;
      _targets = const {};
    });
    unawaited(ref.read(feedbackProvider).play(SoundEvent.select, settings));
  }

  void _onDrop(Square from, Square to) {
    if (_finished) return;
    if (from == to) {
      _onSquareTap(from);
      return;
    }
    if (_position.turn == _playerSide) {
      if (!_isOwnPiece(from)) return;
      final targets = PlayRules.legalTargetsFrom(_position, from);
      if (targets.contains(to)) {
        unawaited(_attemptMove(from, to));
      } else {
        _playIllegal();
        if (_isOwnPiece(to)) {
          _selectSquare(to);
        } else {
          _clearSelection();
        }
      }
    } else {
      if (_isOwnPiece(from)) _trySetPremove(from, to);
    }
  }

  Future<void> _attemptMove(Square from, Square to) async {
    final position = _position;
    if (_finished || position.turn != _playerSide) return;
    final settings = ref.read(settingsProvider);
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != _playerSide) return;

    Role? promotion;
    if (PlayRules.isPromotionMove(position, from, to)) {
      if (!PlayRules.legalTargetsFrom(position, from).contains(to)) {
        _playIllegal();
        _clearSelection();
        return;
      }
      if (settings.autoPromoteToQueen) {
        promotion = Role.queen;
      } else {
        promotion = await _pickPromotion(piece.color);
        if (promotion == null) return;
      }
    }

    final move = PlayRules.buildMove(position, from, to, promotion: promotion, autoQueen: false);
    if (move == null) {
      _playIllegal();
      _clearSelection();
      return;
    }

    if (settings.confirmMoves) {
      if (!mounted) return;
      final san = position.makeSan(move).$2;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Play this move?'),
          content: Text('$san will be played.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Play move')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    if (_finished || _position.fen != position.fen) return;
    final spent = _clock.isEnabled ? DateTime.now().difference(_turnStartedAt) : null;
    setState(() {
      _selected = null;
      _targets = const {};
      _arrows = const [];
      _hintText = null;
    });
    _applyMove(move, byBot: false, spent: spent);
  }

  Future<Role?> _pickPromotion(Side color) {
    const options = [Role.queen, Role.rook, Role.bishop, Role.knight];
    return showModalBottomSheet<Role>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final theme = Theme.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Promote to', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: options.map((role) {
                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.pop(context, role),
                      child: Container(
                        width: 68,
                        height: 92,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: theme.colorScheme.outlineVariant),
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              pieceGlyph(role),
                              style: TextStyle(
                                fontFamily: 'GambitPieces',
                                fontSize: 44,
                                height: 1.0,
                                color: color == Side.white ? const Color(0xFFFAF7EF) : const Color(0xFF27221E),
                                shadows: [
                                  Shadow(
                                    color: color == Side.white ? const Color(0xFF2A241E) : const Color(0xFFE9E1D4),
                                    blurRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(role.name[0].toUpperCase() + role.name.substring(1), style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Game actions ────────────────────────────────────────────────────────

  Future<void> _offerDraw() async {
    if (_finished) return;
    if (_position.turn != _playerSide || _thinking) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You can offer a draw on your turn.'), duration: Duration(seconds: 2)));
      return;
    }
    final position = _position;
    final botSide = _playerSide.opposite;
    final evalWhite = _liveEvalWhite ?? Eval.cp(materialBalance(position, Side.white));
    final botPov = botSide == Side.white ? evalWhite : evalWhite.negated;
    final botValue = botPov.orderingValue;
    final movesPlayed = _builder.moves.length;
    // Sportsmanlike but sensible: bots accept when they are clearly worse, or
    // in a long, dead-equal game. Stronger bots are a little more stubborn.
    final stubbornness = (_bot?.elo ?? 1800) >= 2000 ? (movesPlayed < 50 ? 60 : 0) : 0;
    final accept = botValue <= -120 + stubbornness || (movesPlayed >= 40 && botValue.abs() <= 40);
    if (accept) {
      setState(() {});
      _finalize(EndReason.drawAgreed, GameResult.draw);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$_botName accepts your draw offer.')));
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$_botName declines the draw offer and plays on.')));
      }
    }
  }

  Future<void> _resign() async {
    if (_finished) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Resign the game?'),
        content: Text('$_botName will be awarded the win.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Resign')),
        ],
      ),
    );
    if (ok != true || _finished) return;
    final winner = _playerSide.opposite;
    _finalize(EndReason.resignation, winner == Side.white ? GameResult.whiteWins : GameResult.blackWins, winner: winner);
  }

  void _takeback() {
    if (_finished) return;
    if (!_clock.timeControl.isUnlimited) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Takebacks are available in casual (no clock) games only.'), duration: Duration(seconds: 2)));
      return;
    }
    if (_builder.moves.isEmpty) return;
    _botGeneration++;
    _botSearch?.cancel();
    _evalGeneration++;
    _evalSearch?.cancel();
    _hintSearch?.cancel();
    _thinking = false;
    // Undo until it is the human's turn again (at most two plies).
    _builder.undo();
    if (_builder.moves.isNotEmpty && _builder.position.turn != _playerSide) {
      _builder.undo();
    }
    setState(() {
      _selected = null;
      _targets = const {};
      _arrows = const [];
      _hintText = null;
      _premove = null;
      _liveEvalWhite = null;
      _errorMessage = null;
    });
    _turnStartedAt = DateTime.now();
    _lastTick = DateTime.now();
    if (_builder.moves.isEmpty && _position.turn != _playerSide) {
      // Human is Black and the bot's first move was taken back; let it move again.
      _clock.start(_position.turn);
      unawaited(_makeBotMove());
    } else if (_position.turn == _playerSide) {
      _clock.resume(_playerSide);
      unawaited(_requestEval());
    } else {
      _clock.start(_position.turn);
      unawaited(_makeBotMove());
    }
  }

  Future<void> _retryEngine() async {
    if (_finished) return;
    setState(() => _errorMessage = null);
    try {
      await ref.read(engineProvider).restart();
    } catch (_) {
      // Restart failures are reported through the engine status provider.
    }
    if (!mounted || _finished) return;
    if (_position.turn != _playerSide) {
      unawaited(_makeBotMove());
    } else {
      unawaited(_requestEval());
    }
  }

  // ── Share actions ───────────────────────────────────────────────────────

  Future<void> _shareImage() async {
    final settings = ref.read(settingsProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await ref.read(boardExporterProvider).renderPng(
            fen: _position.fen,
            theme: BoardTheme.byId(settings.boardThemeId),
            pieceSet: PieceSetStyle.byId(settings.pieceSetId),
            white: _whiteName,
            black: _blackName,
            resultLabel: '${_result.label}${_endReason != null ? ' · ${_endReason!.label}' : ''}',
            flipped: _flipped,
          );
      await ref.read(shareServiceProvider).sharePng(
            bytes: bytes,
            fileName: 'gambit_${_savedGame?.id ?? 'position'}.png',
            text: '$_whiteName vs $_blackName · ${_result.label} · Gambit',
          );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not share the image: $e')));
    }
  }

  Future<void> _shareGif() async {
    final game = _savedGame;
    if (game == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The game is still being saved. Try again in a moment.')));
      return;
    }
    final settings = ref.read(settingsProvider);
    final messenger = ScaffoldMessenger.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(children: [SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)), SizedBox(width: 14), Expanded(child: Text('Rendering game GIF…'))]),
      ),
    );
    try {
      final bytes = await ref.read(boardExporterProvider).renderGif(
            game: game,
            theme: BoardTheme.byId(settings.boardThemeId),
            pieceSet: PieceSetStyle.byId(settings.pieceSetId),
            flipped: _flipped,
          );
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      await ref.read(shareServiceProvider).shareGif(
            bytes: bytes,
            fileName: 'gambit_${game.id}.gif',
            text: '$_whiteName vs $_blackName · ${_result.label} · Gambit',
          );
    } catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      messenger.showSnackBar(SnackBar(content: Text('Could not create the GIF: $e')));
    }
  }

  Future<void> _sharePgn() async {
    final game = _savedGame;
    if (game == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The game is still being saved. Try again in a moment.')));
      return;
    }
    try {
      await ref.read(shareServiceProvider).sharePgn(pgn: PgnCodec.write(game), fileName: 'gambit_${game.id}.pgn');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not share the PGN: $e')));
    }
  }

  void _openReview() {
    final game = _savedGame;
    if (game == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The game is still being saved. Try again in a moment.')));
      return;
    }
    final settings = ref.read(settingsProvider);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReviewDetailScreen(gameId: game.id, initialGame: game, autoAnalyze: settings.autoAnalyze),
    ));
  }

  void _rematch() {
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => PlayScreen(
        config: PlayConfig(
          botId: widget.config.botId,
          playerSide: widget.config.playerSide,
          timeControl: widget.config.timeControl,
          startFen: widget.config.startFen,
          blindfold: widget.config.blindfold,
          source: widget.config.source,
        ),
      ),
    ));
  }

  // ── Derived display ─────────────────────────────────────────────────────

  String get _whiteName => _playerSide == Side.white ? ref.read(settingsProvider).playerName : _botName;
  String get _blackName => _playerSide == Side.black ? ref.read(settingsProvider).playerName : _botName;

  String get _statusText {
    if (_finished) return '${_result.label}${_endReason != null ? ' · ${_endReason!.label}' : ''}';
    if (_errorMessage != null) return 'Engine problem';
    if (_thinking) return '$_botName is thinking…';
    if (_premove != null) return 'Premove set — waiting for $_botName';
    if (_position.isCheck) return 'Check — your move';
    return 'Your move';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final position = _position;
    final lastMove = _builder.moves.isEmpty ? null : _parseLastMove();
    final checkSquare = position.isCheck ? position.board.kingOf(position.turn) : null;
    final topSide = _flipped ? Side.white : Side.black;
    final bottomSide = topSide.opposite;
    final eval = _liveEvalWhite;
    final canUseControls = !_finished;
    final isDark = theme.brightness == Brightness.dark;
    final material = _materialBalance(position);
    String? leadFor(Side side) {
      if (material == 0) return null;
      if (side == Side.white && material > 0) return '+$material';
      if (side == Side.black && material < 0) return '+${-material}';
      return null;
    }

    return PopScope(
      canPop: _finished || _builder.moves.isEmpty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Leave this game?'),
            content: const Text('The game will be saved as aborted and will not affect your rating.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep playing')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave game')),
            ],
          ),
        );
        if (leave == true && mounted) {
          _finalize(EndReason.aborted, GameResult.ongoing);
          if (mounted) navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('You vs $_botName', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
          actions: [
            IconButton(
              tooltip: _flipped ? 'Flip board' : 'Flip board',
              onPressed: () => setState(() => _flipped = !_flipped),
              icon: const Icon(Icons.flip_rounded),
            ),
            IconButton(
              tooltip: _blindfold ? 'Show pieces' : 'Blindfold',
              onPressed: () => setState(() => _blindfold = !_blindfold),
              icon: Icon(_blindfold ? Icons.visibility_off_rounded : Icons.visibility_rounded),
            ),
            if (canUseControls)
              IconButton(tooltip: 'Resign', onPressed: _resign, icon: const Icon(Icons.flag_outlined))
            else
              const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  children: [
                    _PlayerStrip(
                      side: topSide,
                      name: topSide == _playerSide ? '${settings.playerName} (you)' : _botName,
                      color: topSide == _playerSide ? theme.colorScheme.primary : Color(_bot?.accentColor ?? 0xFF5E6B7A),
                      active: !_finished && position.turn == topSide,
                      clockText: _clock.isEnabled ? _clock.format(topSide) : 'Casual',
                      lowTime: _clock.isEnabled && _clock.secondsFor(topSide) < 20,
                      isBot: topSide != _playerSide,
                      thinking: _thinking && position.turn == topSide,
                      materialText: leadFor(topSide),
                    ),
                    const SizedBox(height: 8),
                    if (settings.showEvalBar && !_blindfold && !_finished && eval != null) ...[
                      EvalBar(evalWhite: eval),
                      const SizedBox(height: 8),
                    ],
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(19),
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                        border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.13),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                            spreadRadius: -6,
                          ),
                        ],
                      ),
                      child: BoardView(
                        position: position,
                        flipped: _flipped,
                        theme: boardTheme,
                        pieceSet: pieceSet,
                        selected: _selected,
                        legalTargets: _targets,
                        lastMove: lastMove,
                        checkSquare: checkSquare,
                        arrows: _arrows,
                        premove: _premove?.squares,
                        blindfold: _blindfold,
                        showCoordinates: settings.showCoordinates,
                        interactive: !_finished,
                        borderRadius: 16,
                        onSquareTap: _onSquareTap,
                        onDrop: _onDrop,
                        semanticLabel: 'Game board, ${position.turn == Side.white ? 'White' : 'Black'} to move',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _PlayerStrip(
                      side: bottomSide,
                      name: bottomSide == _playerSide ? '${settings.playerName} (you)' : _botName,
                      color: bottomSide == _playerSide ? theme.colorScheme.primary : Color(_bot?.accentColor ?? 0xFF5E6B7A),
                      active: !_finished && position.turn == bottomSide,
                      clockText: _clock.isEnabled ? _clock.format(bottomSide) : 'Casual',
                      lowTime: _clock.isEnabled && _clock.secondsFor(bottomSide) < 20,
                      isBot: bottomSide != _playerSide,
                      thinking: _thinking && position.turn == bottomSide,
                      materialText: leadFor(bottomSide),
                    ),
                    const SizedBox(height: 10),
                    if (!_finished)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_thinking) ...[
                            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              _statusText,
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    if (_hintText != null && !_finished)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(_hintText!, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700)),
                      ),
                    if (_errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: AppCard(
                          borderColor: theme.colorScheme.error.withValues(alpha: 0.5),
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Icon(Icons.error_outline_rounded, color: theme.colorScheme.error),
                              const SizedBox(width: 10),
                              Expanded(child: Text(_errorMessage!, style: theme.textTheme.bodySmall)),
                              TextButton(onPressed: _retryEngine, child: const Text('Retry')),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    if (_bot == null && _engineDepth != null && !_finished) ...[
                      const SizedBox(height: 2),
                      _EngineRoomStrip(
                        depth: _engineDepth!,
                        nodes: _engineNodes ?? 0,
                        nps: _engineNps,
                        evalWhite: settings.showEvalBar && !_blindfold ? _engineEvalWhite : null,
                      ),
                      const SizedBox(height: 12),
                    ] else
                      const SizedBox(height: 12),

                    if (!_finished)
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _ActionButton(
                            icon: Icons.lightbulb_outline_rounded,
                            label: _hintLoading ? 'Hint…' : 'Hint (${_budget.remaining})',
                            onTap: _budget.hasHint && !_hintLoading ? _requestHint : null,
                            highlighted: _budget.hasHint && !_hintLoading && position.turn == _playerSide && !_thinking,
                          ),
                          _ActionButton(
                            icon: Icons.undo_rounded,
                            label: 'Takeback',
                            onTap: _clock.timeControl.isUnlimited && _builder.moves.isNotEmpty ? _takeback : null,
                          ),
                          _ActionButton(
                            icon: Icons.handshake_outlined,
                            label: 'Draw',
                            onTap: position.turn == _playerSide && !_thinking ? _offerDraw : null,
                          ),
                        ],
                      ),

                    if (_finished) _buildResultPanel(theme, settings),

                    if (_premove != null && !_finished)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.bolt_rounded, size: 16, color: Color(0xFFD9891A)),
                            const SizedBox(width: 4),
                            Text(
                              'Premove ${_squareName(_premove!.from)}${_premove!.to.name}',
                              style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            TextButton(onPressed: () => setState(() => _premove = null), child: const Text('Cancel')),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _squareName(Square square) => '${String.fromCharCode(0x61 + square.file.value)}${square.rank.value + 1}→';

  ({Square from, Square to})? _parseLastMove() {
    final raw = _builder.moves.last.uci;
    final parsed = Move.parse(raw);
    if (parsed is! NormalMove) return null;
    return (from: parsed.from, to: parsed.to);
  }

  /// Material balance in pawns from White's point of view.
  static int _materialBalance(Position position) {
    const values = <Role, int>{
      Role.pawn: 1,
      Role.knight: 3,
      Role.bishop: 3,
      Role.rook: 5,
      Role.queen: 9,
      Role.king: 0,
    };
    var balance = 0;
    for (var i = 0; i < 64; i++) {
      final piece = position.board.pieceAt(Square(i));
      if (piece == null) continue;
      final value = values[piece.role] ?? 0;
      balance += piece.color == Side.white ? value : -value;
    }
    return balance;
  }

  Widget _buildResultPanel(ThemeData theme, AppSettings settings) {
    final game = _savedGame;
    final canReview = _builder.moves.isNotEmpty;
    final playerWon = _winner == _playerSide;
    final isDraw = _result == GameResult.draw;
    final headline = _result == GameResult.ongoing ? 'Game ended' : (isDraw ? 'Draw' : (playerWon ? 'You win!' : '$_botName wins'));
    final outcomeIcon = _result == GameResult.ongoing
        ? Icons.flag_rounded
        : (isDraw
            ? Icons.balance_rounded
            : (playerWon ? Icons.emoji_events_rounded : Icons.handshake_outlined));
    final isDark = theme.brightness == Brightness.dark;
    final List<Color> colors;
    if (_result == GameResult.ongoing) {
      colors = isDark ? const [Color(0xFF3E4C56), Color(0xFF28333B)] : const [Color(0xFF5E6E7A), Color(0xFF3E4C56)];
    } else if (isDraw) {
      colors = isDark ? const [Color(0xFF42566A), Color(0xFF2A3A4A)] : const [Color(0xFF5B738A), Color(0xFF3C5266)];
    } else if (playerWon) {
      colors = isDark ? const [Color(0xFF1D7B5B), Color(0xFF0F4536)] : const [Color(0xFF1F8A65), Color(0xFF12523F)];
    } else {
      colors = isDark ? const [Color(0xFF8A3A36), Color(0xFF4E2220)] : const [Color(0xFFB0473F), Color(0xFF7A2F2A)];
    }
    final muted = Colors.white.withValues(alpha: 0.82);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        boxShadow: [
          BoxShadow(color: colors.last.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 10), spreadRadius: -8),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -16,
            top: -26,
            child: Text(
              '♞',
              style: TextStyle(fontFamily: 'GambitPieces', fontSize: 150, color: Colors.white.withValues(alpha: 0.07), height: 1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                      ),
                      alignment: Alignment.center,
                      child: Icon(outcomeIcon, size: 25, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(headline, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.4)),
                          const SizedBox(height: 2),
                          Text(
                            '${_result.pgn} · ${_endReason?.label ?? ''}${_builder.moves.isEmpty ? '' : ' · ${_builder.moves.length} plies'}',
                            style: theme.textTheme.bodySmall?.copyWith(color: muted),
                          ),
                        ],
                      ),
                    ),
                    if (_savedGame == null && _persisting)
                      const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                  ],
                ),
                if (canReview) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: game == null ? null : _openReview,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: colors.last,
                      disabledBackgroundColor: Colors.white.withValues(alpha: 0.4),
                      disabledForegroundColor: colors.last.withValues(alpha: 0.6),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.auto_graph_rounded),
                    label: const Text('Review this game'),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _rematch,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.45)),
                          backgroundColor: Colors.white.withValues(alpha: 0.08),
                        ),
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('Rematch'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.of(context).maybePop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.45)),
                          backgroundColor: Colors.white.withValues(alpha: 0.08),
                        ),
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Done'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _ShareChip(icon: Icons.image_outlined, label: 'Share image', onPressed: _shareImage),
                    _ShareChip(icon: Icons.gif_box_outlined, label: 'Share GIF', onPressed: game == null ? null : _shareGif),
                    _ShareChip(icon: Icons.description_outlined, label: 'Share PGN', onPressed: game == null ? null : _sharePgn),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareChip extends StatelessWidget {
  const _ShareChip({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(99);
    final fg = Colors.white.withValues(alpha: enabled ? 0.95 : 0.45);
    return Material(
      color: Colors.white.withValues(alpha: enabled ? 0.14 : 0.06),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: Colors.white.withValues(alpha: enabled ? 0.26 : 0.12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        splashColor: Colors.white.withValues(alpha: 0.16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(label, style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerStrip extends StatelessWidget {
  const _PlayerStrip({
    required this.side,
    required this.name,
    required this.color,
    required this.active,
    required this.clockText,
    required this.lowTime,
    required this.isBot,
    required this.thinking,
    this.materialText,
  });

  final Side side;
  final String name;
  final Color color;
  final bool active;
  final String clockText;
  final bool lowTime;
  final bool isBot;
  final bool thinking;
  final String? materialText;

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
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: side == Side.white ? const Color(0xFFF5F1E8) : const Color(0xFF26221E),
              shape: BoxShape.circle,
              border: Border.all(color: active ? color.withValues(alpha: 0.7) : theme.colorScheme.outlineVariant, width: active ? 1.6 : 1),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 6, offset: const Offset(0, 2)),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              side == Side.white ? '♔' : '♚',
              style: TextStyle(
                fontFamily: 'GambitPieces',
                fontSize: 21,
                color: side == Side.white ? const Color(0xFF26221E) : const Color(0xFFF5F1E8),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                ),
                if (isBot) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.smart_toy_outlined, size: 14, color: theme.colorScheme.onSurfaceVariant),
                ],
                if (thinking) ...[
                  const SizedBox(width: 8),
                  const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8)),
                ],
              ],
            ),
          ),
          if (materialText != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                materialText!,
                style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w900, color: color),
              ),
            ),
            const SizedBox(width: 6),
          ],
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: lowTime
                  ? const Color(0xFFD9343A).withValues(alpha: active ? 1 : 0.14)
                  : (active ? color.withValues(alpha: 0.16) : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65)),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              clockText,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w900,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: lowTime ? (active ? Colors.white : const Color(0xFFD9343A)) : (active ? color : theme.colorScheme.onSurface),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.label, required this.onTap, this.highlighted = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        side: BorderSide(color: highlighted ? theme.colorScheme.primary : theme.colorScheme.outlineVariant),
        backgroundColor: highlighted ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35) : null,
        foregroundColor: enabled ? null : theme.colorScheme.onSurface.withValues(alpha: 0.35),
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
    );
  }
}


/// Compact telemetry from the last Raw Stockfish search.
class _EngineRoomStrip extends StatelessWidget {
  const _EngineRoomStrip({
    required this.depth,
    required this.nodes,
    required this.nps,
    required this.evalWhite,
  });

  final int depth;
  final int nodes;
  final int? nps;
  final Eval? evalWhite;

  static String _compact(int value) {
    if (value >= 1000000000) return '${(value / 1000000000).toStringAsFixed(1)}B';
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}k';
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = const Color(RawStockfish.accentColor);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.cardTheme.color ?? theme.colorScheme.surface;
    final accent = isDark ? const Color(0xFF6BB8D6) : color;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      borderColor: accent.withValues(alpha: 0.4),
      shadow: false,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent.withValues(alpha: isDark ? 0.24 : 0.13), surface],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.memory_rounded, size: 15, color: accent),
              ),
              const SizedBox(width: 7),
              Text('Engine room · Raw Stockfish', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800, color: accent)),
              const Spacer(),
              if (evalWhite != null)
                Pill(label: evalWhite!.format(), color: accent),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _Metric(label: 'Depth', value: '$depth'),
              _Metric(label: 'Nodes', value: _compact(nodes)),
              if (nps != null) _Metric(label: 'Speed', value: '${_compact(nps!)}/s'),
              const _Metric(label: 'Mode', value: 'Top move'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w900,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 10)),
        ],
      ),
    );
  }
}
