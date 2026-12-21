import 'dart:async';

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/chess/position_utils.dart';
import '../../domain/openings/eco_book.dart';import '../../domain/openings/opening_session.dart';
import '../../domain/play/play_logic.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../services/feedback_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/promotion_picker.dart';

/// Built-in ECO opening trainer: replay a book line from memory and get
/// flagged as out of book when you deviate.
class OpeningTrainerScreen extends ConsumerStatefulWidget {
  const OpeningTrainerScreen({super.key});

  @override
  ConsumerState<OpeningTrainerScreen> createState() => _OpeningTrainerScreenState();
}

class _OpeningTrainerScreenState extends ConsumerState<OpeningTrainerScreen> {
  final TextEditingController _search = TextEditingController();
  Side _userSide = Side.white;
  EcoLine? _line;
  OpeningSession? _session;
  Square? _selected;
  Set<Square> _targets = const {};
  bool _showHint = false;
  OpeningFeedback? _feedback;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _startLine(EcoLine line) {
    setState(() {
      _line = line;
      _session = OpeningSession(line: line, userSide: _userSide);
      _selected = null;
      _targets = const {};
      _showHint = false;
      _feedback = null;
    });
  }

  void _leaveDrill() {
    setState(() {
      _line = null;
      _session = null;
      _selected = null;
      _targets = const {};
      _showHint = false;
      _feedback = null;
    });
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _targets = const {};
    });
  }

  void _onSquareTap(Square square) {
    final session = _session;
    if (session == null || session.status != OpeningDrillStatus.userTurn) return;
    final position = session.position;
    if (_selected != null && _targets.contains(square)) {
      final from = _selected!;
      unawaited(_attemptMove(from, square));
      return;
    }
    final piece = position.board.pieceAt(square);
    if (piece != null && piece.color == position.turn) {
      if (_selected == square) {
        _clearSelection();
      } else {
        setState(() {
          _selected = square;
          _targets = ref.read(settingsProvider).showLegalMoves ? PlayRules.legalTargetsFrom(position, square) : const {};
        });
        unawaited(ref.read(feedbackProvider).play(SoundEvent.select, ref.read(settingsProvider)));
      }
    } else {
      _clearSelection();
    }
  }

  void _onDrop(Square from, Square to) {
    final session = _session;
    if (session == null || session.status != OpeningDrillStatus.userTurn) return;
    if (from == to) {
      _onSquareTap(from);
      return;
    }
    unawaited(_attemptMove(from, to));
  }

  Future<void> _attemptMove(Square from, Square to) async {
    final session = _session;
    if (session == null || session.status != OpeningDrillStatus.userTurn) return;
    final position = session.position;
    final piece = position.board.pieceAt(from);
    if (piece == null || piece.color != position.turn) {
      _clearSelection();
      return;
    }
    final targets = PlayRules.legalTargetsFrom(position, from);
    if (targets.isEmpty) return;
    // Only allow legal moves from the board; illegal taps are simply ignored
    // (the trainer flags legal but non-book moves as out of book).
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
    if (move == null) return;
    // Play the SAN through the session.
    final san = position.makeSan(move).$2;
    final beforeCount = session.playedSan.length;
    final feedback = session.playUserSan(san);
    final settings = ref.read(settingsProvider);
    setState(() {
      _selected = null;
      _targets = const {};
      _feedback = feedback;
      _showHint = false;
    });
    if (feedback.correct) {
      final afterPosition = session.position;
      unawaited(ref.read(feedbackProvider).play(
            soundForMove(
              isCapture: isCapture(position, move),
              isCastle: isCastling(position, move),
              isCheck: afterPosition.isCheck,
              isPromotion: promotion != null,
              isGameEnd: session.isComplete,
            ),
            settings,
          ));
      if (session.playedSan.length > beforeCount + 1) {
        // An opponent book reply was played automatically.
        unawaited(Future<void>.delayed(const Duration(milliseconds: 180), () {
          if (mounted) ref.read(feedbackProvider).play(SoundEvent.move, settings);
        }));
      }
    } else {
      unawaited(ref.read(feedbackProvider).play(SoundEvent.illegal, settings));
    }
  }

  ({Square from, Square to})? _lastMoveFor(OpeningSession session) {
    var pos = Chess.initial as Position;
    NormalMove? last;
    for (final san in session.playedSan) {
      final m = pos.parseSan(san);
      if (m == null) break;
      if (m is NormalMove) last = m;
      pos = pos.play(m);
    }
    return last == null ? null : (from: last.from, to: last.to);
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        leading: session != null ? IconButton(tooltip: 'Back to lines', onPressed: _leaveDrill, icon: const Icon(Icons.arrow_back_rounded)) : null,
        title: Text(session == null ? 'Opening trainer' : (_line?.code ?? 'Line')),
      ),
      body: session == null ? _buildPicker(context) : _buildDrill(context, session),
    );
  }

  Widget _buildPicker(BuildContext context) {
    final theme = Theme.of(context);
    final query = _search.text.trim();
    final lines = query.isEmpty ? EcoBook.all : EcoBook.search(query);

    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
      children: [
        Text(
          'Replay a classic line move by move. The opponent plays book replies automatically; any legal move outside the line is flagged as out of book.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('Train as', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            Expanded(
              child: SegmentedButton<Side>(
                segments: const [
                  ButtonSegment(value: Side.white, label: Text('White'), icon: Icon(Icons.circle, color: Colors.white)),
                  ButtonSegment(value: Side.black, label: Text('Black'), icon: Icon(Icons.circle, color: Colors.black)),
                ],
                selected: {_userSide},
                onSelectionChanged: (s) => setState(() => _userSide = s.first),
                showSelectedIcon: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search ${EcoBook.all.length} lines by name or ECO code (e.g. C50, Sicilian)',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        const SizedBox(height: 14),
        if (lines.isEmpty)
          AppCard(
            child: EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No lines match "$query"',
              message: 'Try a different opening name or ECO code.',
            ),
          )
        else ...[
          Text(
            'Curated book · ${lines.length} line${lines.length == 1 ? '' : 's'}',
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          ...lines.map((line) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () => _startLine(line),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                        child: Text(line.code, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w900, color: theme.colorScheme.primary)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text(
                              line.moves.join(' '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontFamily: 'monospace', height: 1.3),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('${line.moves.length} plies', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
                    ],
                  ),
                ),
              )),
        ],
      ],
    );
  }

  Widget _buildDrill(BuildContext context, OpeningSession session) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final line = session.line;
    final position = session.position;
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final userTurn = session.status == OpeningDrillStatus.userTurn;
    final offBook = session.status == OpeningDrillStatus.offBook;
    final complete = session.isComplete;
    final lastMove = _lastMoveFor(session);
    final expected = session.expectedSan;
    final userMovesTotal = session.totalUserMoves;
    final progress = userMovesTotal == 0 ? 0.0 : session.solvedUserMoves / userMovesTotal;
    final userColorName = _userSide == Side.white ? 'White' : 'Black';

    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
      children: [
        AppCard(
          color: theme.colorScheme.primaryContainer.withValues(alpha: theme.brightness == Brightness.dark ? 0.26 : 0.4),
          borderColor: theme.colorScheme.primary.withValues(alpha: 0.2),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Pill(label: line.code, color: theme.colorScheme.primary, filled: true),
                  const SizedBox(width: 8),
                  Expanded(child: Text(line.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900))),
                  Pill(label: 'Train as $userColorName', color: theme.colorScheme.primary),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                line.moves.map((m) => EcoBook.normalizeSan(m)).join(' '),
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontFamily: 'monospace', height: 1.35),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(value: progress.clamp(0.0, 1.0), minHeight: 7),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${session.solvedUserMoves}/$userMovesTotal moves',
                    style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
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
                flipped: _userSide == Side.black,
                theme: boardTheme,
                pieceSet: pieceSet,
                selected: _selected,
                legalTargets: _targets,
                lastMove: lastMove,
                checkSquare: position.isCheck ? position.board.kingOf(position.turn) : null,
                showCoordinates: settings.showCoordinates,
                interactive: userTurn && !complete,
                onSquareTap: _onSquareTap,
                onDrop: _onDrop,
                semanticLabel: 'Opening drill board, $userColorName to play',
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Pill(
              label: complete ? 'Line complete' : (offBook ? 'Out of book' : (userTurn ? 'Your move' : 'Opponent move')),
              color: complete ? const Color(0xFF2E8B57) : (offBook ? const Color(0xFFD9343A) : theme.colorScheme.primary),
              filled: true,
            ),
            const SizedBox(width: 8),
            Pill(
              label: session.inBook ? 'In book' : 'Off book',
              color: session.inBook ? const Color(0xFF2E8B57) : const Color(0xFFD9343A),
              icon: session.inBook ? Icons.bookmark_rounded : Icons.report_problem_outlined,
            ),
            const Spacer(),
            Text('Ply ${session.nextPly}/${session.totalPlies}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 10),

        if (offBook)
          AppCard(
            borderColor: const Color(0xFFD9343A).withValues(alpha: 0.6),
            color: const Color(0xFFD9343A).withValues(alpha: 0.07),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.report_problem_rounded, color: Color(0xFFD9343A)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _feedback?.message ?? '${_feedback?.playedSan ?? 'That move'} is out of book. The book move is ${_feedback?.expectedSan ?? expected ?? ''}.',
                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        session.retry();
                        setState(() => _feedback = null);
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry from here'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: _leaveDrill,
                      child: const Text('Choose another line'),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (complete)
          AppCard(
            borderColor: const Color(0xFF2E8B57).withValues(alpha: 0.55),
            color: const Color(0xFF2E8B57).withValues(alpha: 0.08),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.celebration_rounded, color: Color(0xFF2E8B57)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Line complete — ${line.code} ${line.name}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'You played all $userMovesTotal book moves for $userColorName without leaving the book.',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: () => _startLine(line),
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: const Text('Replay this line'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(onPressed: _leaveDrill, child: const Text('Another line')),
                  ],
                ),
              ],
            ),
          )
        else
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(userTurn ? Icons.touch_app_rounded : Icons.hourglass_top_rounded, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        userTurn
                            ? 'Your move: find ${line.name}\'s next book move for $userColorName.'
                            : 'Waiting for the book reply…',
                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                if (userTurn && _feedback?.correct == true && (_feedback?.message?.isNotEmpty ?? false)) ...[
                  const SizedBox(height: 6),
                  Text(_feedback!.message!, style: theme.textTheme.bodySmall?.copyWith(color: const Color(0xFF2E8B57), fontWeight: FontWeight.w700)),
                ],
                if (_showHint && expected != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: const Color(0xFFD9891A).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lightbulb_outline_rounded, size: 16, color: Color(0xFFD9891A)),
                        const SizedBox(width: 6),
                        Text('Book move: $expected', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: userTurn ? () => setState(() => _showHint = true) : null,
                      icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                      label: const Text('Show book move'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _startLine(line),
                      icon: const Icon(Icons.restart_alt_rounded, size: 18),
                      label: const Text('Restart'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (session.playedSan.isNotEmpty) ...[
          const SectionHeader('Moves so far'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate(session.playedSan.length, (i) {
                final isUser = (i.isEven ? Side.white : Side.black) == _userSide;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: isUser ? theme.colorScheme.primaryContainer.withValues(alpha: 0.6) : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    '${i.isEven ? '${i ~/ 2 + 1}.' : '${i ~/ 2 + 1}…'} ${session.playedSan[i]}',
                    style: theme.textTheme.labelMedium?.copyWith(fontWeight: isUser ? FontWeight.w800 : FontWeight.w500),
                  ),
                );
              }),
            ),
          ),
        ],
      ],
    );
  }
}
