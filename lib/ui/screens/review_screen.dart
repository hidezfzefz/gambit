import 'package:dartchess/dartchess.dart' show Side;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/import/pgn_codec.dart';
import '../../domain/chess/chess_game.dart';
import '../../providers/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'import_screen.dart';
import 'review_detail_screen.dart';

/// Library of played and imported games, with entry points to review them.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key, this.onOpenPlay});

  /// Switches the root shell to the Play tab (optional).
  final VoidCallback? onOpenPlay;

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  final TextEditingController _search = TextEditingController();
  String _filter = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ChessGame> _visible(List<ChessGame> games) {
    final q = _search.text.trim().toLowerCase();
    final sorted = [...games]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted.where((g) {
      switch (_filter) {
        case 'local':
          if (g.source != 'local') return false;
        case 'imported':
          if (g.source == 'local') return false;
        case 'reviewed':
          if (!g.reviewed) return false;
        case 'unreviewed':
          if (g.reviewed) return false;
      }
      if (q.isEmpty) return true;
      final haystack = '${g.white} ${g.black} ${g.event} ${g.openingName ?? ''} ${g.openingCode ?? ''} ${g.source}'.toLowerCase();
      return haystack.contains(q);
    }).toList(growable: false);
  }

  Future<void> _delete(ChessGame game) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this game?'),
        content: Text('${game.white} vs ${game.black} and any puzzles generated from it will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(gamesProvider.notifier).deleteGame(game.id);
      ref.read(reviewCacheProvider.notifier).remove(game.id);
    }
  }

  Future<void> _sharePgn(ChessGame game) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(shareServiceProvider).sharePgn(pgn: PgnCodec.write(game), fileName: 'gambit_${game.id}.pgn');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not share the PGN: $e')));
    }
  }

  void _open(ChessGame game, {bool autoAnalyze = false}) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReviewDetailScreen(gameId: game.id, initialGame: game, autoAnalyze: autoAnalyze),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final games = ref.watch(gamesProvider);
    final visible = _visible(games);
    final reviewedCount = games.where((g) => g.reviewed).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Games & review'),
        actions: [
          IconButton(
            tooltip: 'Import games',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
            icon: const Icon(Icons.file_upload_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(gamesProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
          children: [
            if (games.isNotEmpty)
              AppCard(
                borderColor: const Color(0xFF2F6FD8).withValues(alpha: 0.3),
                padding: const EdgeInsets.all(14),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: theme.brightness == Brightness.dark
                      ? const [Color(0xFF2A4E8C), Color(0xFF1B2F55)]
                      : const [Color(0xFF3A7FE0), Color(0xFF2457B0)],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                      ),
                      child: const Icon(Icons.auto_graph_rounded, color: Colors.white, size: 21),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${games.length} game${games.length == 1 ? '' : 's'} · $reviewedCount analysed',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Open a game and tap Analyse to get accuracy, move labels, best-line arrows and puzzles from your mistakes.',
                            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.84), height: 1.3),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (games.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search players, openings or events',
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
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _filterChip('all', 'All', games.length),
                    _filterChip('local', 'Played here', games.where((g) => g.source == 'local').length),
                    _filterChip('imported', 'Imported', games.where((g) => g.source != 'local').length),
                    _filterChip('unreviewed', 'Not analysed', games.where((g) => !g.reviewed).length),
                    _filterChip('reviewed', 'Analysed', reviewedCount),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (games.isEmpty)
              AppCard(
                child: EmptyState(
                  icon: Icons.history_edu_rounded,
                  title: 'No games in your library yet',
                  message: 'Play a bot or Stockfish, then come back to analyse every move. You can also import PGN files or games from Lichess and Chess.com.',
                  action: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
                        icon: const Icon(Icons.file_upload_outlined),
                        label: const Text('Import games'),
                      ),
                      if (widget.onOpenPlay != null)
                        OutlinedButton.icon(
                          onPressed: widget.onOpenPlay,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Play a game'),
                        ),
                    ],
                  ),
                ),
              )
            else if (visible.isEmpty)
              AppCard(
                child: EmptyState(
                  icon: Icons.filter_alt_off_rounded,
                  title: 'No games match',
                  message: 'Try a different search or filter.',
                  action: TextButton(
                    onPressed: () {
                      _search.clear();
                      setState(() => _filter = 'all');
                    },
                    child: const Text('Reset filters'),
                  ),
                ),
              )
            else
              ...visible.map((game) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _GameCard(
                      game: game,
                      onTap: () => _open(game),
                      onAnalyse: () => _open(game, autoAnalyze: true),
                      onShare: () => _sharePgn(game),
                      onDelete: () => _delete(game),
                    ),
                  )),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String value, String label, int count) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text('$label${count > 0 ? ' · $count' : ''}'),
        selected: _filter == value,
        onSelected: (_) => setState(() => _filter = value),
      ),
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({
    required this.game,
    required this.onTap,
    required this.onAnalyse,
    required this.onShare,
    required this.onDelete,
  });

  final ChessGame game;
  final VoidCallback onTap;
  final VoidCallback onAnalyse;
  final VoidCallback onShare;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final playerSide = game.playerColor;
    final humanResult = playerSide == null ? null : game.result.forSide(playerSide);
    final won = humanResult == GameResult.whiteWins;
    final drew = humanResult == GameResult.draw || game.result == GameResult.draw;
    final resultLabel = playerSide == null
        ? (game.resultPgn == '*' ? 'Unfinished' : game.resultPgn)
        : (won ? 'Win' : (drew ? 'Draw' : (humanResult == GameResult.blackWins || humanResult == GameResult.whiteWins ? 'Loss' : 'Unfinished')));
    final tint = playerSide != null
        ? (won ? const Color(0xFF2E8B57) : (drew ? const Color(0xFF6D7B85) : (resultLabel == 'Unfinished' ? theme.colorScheme.onSurfaceVariant : const Color(0xFFD9343A))))
        : (game.result == GameResult.draw ? const Color(0xFF6D7B85) : theme.colorScheme.primary);
    final accuracy = playerSide == null ? game.whiteAccuracy : (playerSide == Side.white ? game.whiteAccuracy : game.blackAccuracy);
    final sourceLabel = switch (game.source) {
      'local' => game.opponentName != null ? 'vs ${game.opponentName}' : 'Local game',
      'lichess' => 'Lichess',
      'chesscom' => 'Chess.com',
      _ => 'PGN import',
    };

    return AppCard(
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(color: tint.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(14)),
              alignment: Alignment.center,
              child: Text(
                resultLabel,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w900, color: tint, fontSize: resultLabel.length > 3 ? 10 : 12),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${game.white} vs ${game.black}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      friendlyDate(game.createdAt),
                      sourceLabel,
                      if (game.openingName != null) '${game.openingCode != null ? '${game.openingCode} ' : ''}${game.openingName}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Pill(label: '${game.moves.length} plies', color: theme.colorScheme.onSurfaceVariant),
                      if (accuracy != null) Pill(label: '${accuracy.toStringAsFixed(1)}% acc', color: const Color(0xFF2D6CDF)),
                      if (game.openingCode != null) Pill(label: game.openingCode!, color: const Color(0xFF8E5AC8)),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Analyse game',
              onPressed: onAnalyse,
              icon: Icon(Icons.auto_graph_rounded, color: theme.colorScheme.primary),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (value) {
                switch (value) {
                  case 'share':
                    onShare();
                  case 'delete':
                    onDelete();
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'share', child: ListTile(leading: Icon(Icons.ios_share_rounded), title: Text('Share PGN'))),
                PopupMenuItem(value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline_rounded), title: Text('Delete game'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
