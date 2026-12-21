import 'package:dartchess/dartchess.dart' show Side;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/import/pgn_codec.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/stats/player_stats.dart';
import '../../providers/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../../domain/engine/raw_stockfish.dart';
import 'engine_arena_screen.dart';
import 'import_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onOpenTab, required this.onOpenGame});

  final ValueChanged<int> onOpenTab;
  final ValueChanged<ChessGame> onOpenGame;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final stats = ref.watch(statsProvider);
    final games = ref.watch(gamesProvider);
    final engineStatus = ref.watch(engineStatusProvider);
    final training = ref.watch(trainingProvider);
    final due = training.dueCount(DateTime.now());
    final streak = stats.streakAt(DateTime.now());
    final today = DateTime.now();
    final recentDays = stats.recentDays(today, days: 7);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(gamesProvider.notifier).refresh();
            await ref.read(statsProvider.notifier).refresh();
            await ref.read(trainingProvider.notifier).refresh();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Insets.page, 12, Insets.page, 28),
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    alignment: Alignment.center,
                    child: const Text('♞', style: TextStyle(fontFamily: 'GambitPieces', fontSize: 27, color: Colors.white)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Gambit', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.6)),
                        Text('Offline chess · Stockfish 19 inside', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Settings',
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Streak & greeting hero.
              AppCard(
                color: theme.colorScheme.primaryContainer.withValues(alpha: theme.brightness == Brightness.dark ? 0.35 : 0.55),
                borderColor: theme.colorScheme.primary.withValues(alpha: 0.2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _greeting(today),
                                style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${settings.playerName}, ready for a game?',
                                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.4),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(color: theme.colorScheme.surface, borderRadius: BorderRadius.circular(16)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.local_fire_department_rounded, color: streak > 0 ? const Color(0xFFE0701A) : theme.colorScheme.onSurfaceVariant, size: 24),
                              const SizedBox(width: 4),
                              Text('$streak', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                              const SizedBox(width: 3),
                              Text('day${streak == 1 ? '' : 's'}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: List.generate(recentDays.length, (i) {
                        final day = recentDays[i];
                        final isToday = i == recentDays.length - 1;
                        return Expanded(
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 250),
                                height: 26,
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                decoration: BoxDecoration(
                                  color: day.active ? theme.colorScheme.primary : theme.colorScheme.surface.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(8),
                                  border: isToday ? Border.all(color: theme.colorScheme.primary, width: 1.6) : null,
                                ),
                                child: day.active ? Icon(Icons.check_rounded, size: 16, color: theme.colorScheme.onPrimary) : null,
                              ),
                              const SizedBox(height: 4),
                              Text(_weekday(day.day), style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 10)),
                            ],
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      streak > 0
                          ? (todayActive(stats, today) ? 'Streak secured for today. Longest: ${stats.longestStreak} days.' : 'Play, solve or review one thing today to keep your streak.')
                          : 'Play a game, solve a puzzle or review a game to start a streak.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Engine status.
              _EngineStatusBar(
                status: engineStatus,
                onRetry: () => ref.read(engineStatusProvider.notifier).restart(),
              ),
              const SizedBox(height: 20),

              const SectionHeader('Quick actions', subtitle: 'Everything works offline'),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.65,
                children: [
                  _QuickAction(
                    icon: Icons.sports_esports_rounded,
                    title: 'Play a game',
                    subtitle: 'Raw Stockfish + 8 bots',
                    color: const Color(0xFF2E7D5B),
                    onTap: () => onOpenTab(1),
                  ),
                  _QuickAction(
                    icon: Icons.rate_review_rounded,
                    title: 'Review a game',
                    subtitle: 'Accuracy & best lines',
                    color: const Color(0xFF2F6FD8),
                    onTap: () => onOpenTab(2),
                  ),
                  _QuickAction(
                    icon: Icons.extension_rounded,
                    title: 'Puzzles',
                    subtitle: due > 0 ? '$due due for review' : 'Train your tactics',
                    color: const Color(0xFFD9891A),
                    onTap: () => onOpenTab(3),
                  ),
                  _QuickAction(
                    icon: Icons.file_upload_outlined,
                    title: 'Import',
                    subtitle: 'PGN, FEN, Lichess',
                    color: const Color(0xFF8E5AC8),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                borderColor: const Color(RawStockfish.accentColor).withValues(alpha: 0.35),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EngineArenaScreen())),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: const Color(RawStockfish.accentColor).withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.memory_rounded, color: Color(RawStockfish.accentColor)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Engine Arena', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                          Text('Watch Raw Stockfish battle a Gambit bot', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              SectionHeader(
                'Your progress',
                trailing: TextButton(onPressed: () => onOpenTab(4), child: const Text('All stats')),
              ),
              Row(
                children: [
                  Expanded(child: StatTile(label: 'Local rating', value: '${stats.rating}', icon: Icons.emoji_events_outlined, accent: const Color(0xFFD9A441))),
                  const SizedBox(width: 10),
                  Expanded(child: StatTile(label: 'Avg accuracy', value: stats.averageAccuracy > 0 ? '${stats.averageAccuracy.toStringAsFixed(1)}%' : '—', icon: Icons.track_changes_rounded, accent: const Color(0xFF2F6FD8))),
                  const SizedBox(width: 10),
                  Expanded(child: StatTile(label: 'Puzzles solved', value: '${stats.puzzlesSolved}', icon: Icons.extension_outlined, accent: const Color(0xFFD9891A))),
                ],
              ),
              const SizedBox(height: 20),

              SectionHeader(
                'Recent games',
                trailing: TextButton(onPressed: () => onOpenTab(2), child: const Text('See all')),
              ),
              if (games.isEmpty)
                AppCard(
                  child: EmptyState(
                    icon: Icons.history_edu_rounded,
                    title: 'No games yet',
                    message: 'Play a bot or import a PGN and it will appear here, ready to review.',
                    action: FilledButton.icon(
                      onPressed: () => onOpenTab(1),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Start your first game'),
                    ),
                  ),
                )
              else
                ...games.take(4).map((game) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _RecentGameCard(game: game, onTap: () => onOpenGame(game)),
                    )),
            ],
          ),
        ),
      ),
    );
  }

  static bool todayActive(PlayerStats stats, DateTime today) => stats.activeOn(today);

  static String _greeting(DateTime time) {
    final hour = time.hour;
    if (hour < 5) return 'Late night session';
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  static String _weekday(DateTime date) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][date.weekday - 1];
}

class _EngineStatusBar extends StatelessWidget {
  const _EngineStatusBar({required this.status, required this.onRetry});

  final EngineStatus status;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (String text, Color color, IconData icon, bool showRetry) = switch (status) {
      EngineStatus.ready || EngineStatus.searching => ('Stockfish 19 ready · offline', const Color(0xFF2E8B57), Icons.memory_rounded, false),
      EngineStatus.starting || EngineStatus.stopped => ('Starting Stockfish 19…', const Color(0xFFD9891A), Icons.hourglass_top_rounded, false),
      EngineStatus.failed => ('Engine could not start. Tap to retry.', const Color(0xFFD9343A), Icons.error_outline_rounded, true),
      EngineStatus.disposed => ('Engine stopped', theme.colorScheme.onSurfaceVariant, Icons.power_settings_new_rounded, false),
    };
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onTap: showRetry ? onRetry : null,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700))),
          if (showRetry) Icon(Icons.refresh_rounded, size: 18, color: theme.colorScheme.primary),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.title, required this.subtitle, required this.color, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentGameCard extends StatelessWidget {
  const _RecentGameCard({required this.game, required this.onTap});

  final ChessGame game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accuracy = game.playerColor == Side.white ? game.whiteAccuracy : game.blackAccuracy;
    final humanWon = game.playerColor != null && game.result.forSide(game.playerColor!) == GameResult.whiteWins;
    final isDraw = game.result == GameResult.draw;
    final resultLabel = humanWon ? 'Win' : (isDraw ? 'Draw' : 'Loss');
    final resultTint = humanWon ? const Color(0xFF2E8B57) : (isDraw ? const Color(0xFF7A7A7A) : const Color(0xFFD9343A));
    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: resultTint.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(13)),
            alignment: Alignment.center,
            child: Text(
              game.resultPgn == '*' ? '…' : game.resultPgn,
              style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w900, color: resultTint),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${game.white} vs ${game.black}',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    friendlyDate(game.createdAt),
                    if (game.openingName != null) game.openingName!,
                    if (accuracy != null) '${accuracy.toStringAsFixed(1)}% acc',
                  ].join(' · '),
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (game.playerColor != null)
            Pill(label: resultLabel, color: resultTint)
          else if (game.source != 'local')
            Pill(label: game.source == 'lichess' ? 'Lichess' : (game.source == 'chesscom' ? 'Chess.com' : 'PGN'), color: theme.colorScheme.primary),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

/// Small helper so the review tab can reuse game formatting.
String pgnPreview(ChessGame game, {int maxMoves = 12}) {
  final pgn = PgnCodec.write(game, includeClocks: false);
  return pgn.length > 600 ? '${pgn.substring(0, 600)}…' : pgn;
}
