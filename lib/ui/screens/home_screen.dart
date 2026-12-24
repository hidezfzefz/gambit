import 'package:dartchess/dartchess.dart' show Position, Side;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/import/pgn_codec.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/exhibition/arena_ledger.dart';
import '../../domain/stats/player_stats.dart';
import '../../providers/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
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
    final ledger = ref.watch(arenaLedgerProvider);
    final due = training.dueCount(DateTime.now());
    final streak = stats.streakAt(DateTime.now());
    final today = DateTime.now();
    final recentDays = stats.recentDays(today, days: 7);
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(gamesProvider.notifier).refresh();
            await ref.read(statsProvider.notifier).refresh();
            await ref.read(trainingProvider.notifier).refresh();
            await ref.read(arenaLedgerProvider.notifier).refresh();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(Insets.page, 10, Insets.page, 28),
            children: [
              // ── Masthead ──────────────────────────────────────────────
              Row(
                children: [
                  const LogoMark(size: 38),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gambit',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          'Offline chess · Stockfish 19 inside',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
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
              const SizedBox(height: 14),

              // ── Greeting ──────────────────────────────────────────────
              Text(
                '${settings.playerName}, ready for a game?',
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                'Play offline against Stockfish or a friendly bot. No account needed.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),

              // ── Weekly activity ───────────────────────────────────────
              Reveal(
                child: _WeekCard(
                  streak: streak,
                  longestStreak: stats.longestStreak,
                  recentDays: recentDays,
                  todayActive: todayActive(stats, today),
                ),
              ),
              const SizedBox(height: 10),

              // ── Engine status ─────────────────────────────────────────
              _EngineStatusRow(
                status: engineStatus,
                onRetry: () => ref.read(engineStatusProvider.notifier).restart(),
              ),
              const SizedBox(height: 14),

              // ── Quick actions ─────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 30),
                child: Column(
                  children: [
                    const SectionHeader('Quick actions', subtitle: 'Everything works offline'),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.95,
                      children: [
                        _QuickAction(
                          icon: Icons.play_circle_outline_rounded,
                          title: 'Play a game',
                          subtitle: 'Bot or engine',
                          onTap: () => onOpenTab(1),
                        ),
                        _QuickAction(
                          icon: Icons.fact_check_outlined,
                          title: 'Review a game',
                          subtitle: 'See your mistakes',
                          onTap: () => onOpenTab(2),
                        ),
                        _QuickAction(
                          icon: Icons.extension_outlined,
                          title: 'Puzzles',
                          subtitle: due > 0 ? '$due due for review' : 'Solve tactics',
                          onTap: () => onOpenTab(3),
                        ),
                        _QuickAction(
                          icon: Icons.file_upload_outlined,
                          title: 'Import',
                          subtitle: 'PGN, FEN & links',
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _ArenaBanner(
                      ledger: ledger,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EngineArenaScreen())),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── First-time guide ──────────────────────────────────────
              if (games.isEmpty)
                const Reveal(
                  delay: Duration(milliseconds: 60),
                  child: _GettingStartedCard(),
                ),
              if (games.isEmpty) const SizedBox(height: 14),

              // ── Progress ──────────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 90),
                child: Column(
                  children: [
                    SectionHeader(
                      'Your progress',
                      trailing: TextButton(onPressed: () => onOpenTab(4), child: const Text('All stats')),
                    ),
                    Row(
                      children: [
                        Expanded(child: StatTile(label: 'Local rating', value: '${stats.rating}')),
                        const SizedBox(width: 10),
                        Expanded(
                          child: StatTile(
                            label: 'Avg accuracy',
                            value: stats.averageAccuracy > 0 ? '${stats.averageAccuracy.toStringAsFixed(1)}%' : '—',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: StatTile(label: 'Puzzles solved', value: '${stats.puzzlesSolved}')),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── Recent games ──────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 120),
                child: Column(
                  children: [
                    SectionHeader(
                      'Recent games',
                      trailing: TextButton(onPressed: () => onOpenTab(2), child: const Text('See all')),
                    ),
                    if (games.isEmpty)
                      AppCard(
                        child: EmptyState(
                          icon: Icons.grid_on_rounded,
                          title: 'No games yet',
                          message: 'Play a game or import a PGN and it will show up here, ready to review.',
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
                            child: _RecentGameCard(
                              game: game,
                              boardTheme: boardTheme,
                              pieceSet: pieceSet,
                              onTap: () => onOpenGame(game),
                            ),
                          )),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static bool todayActive(PlayerStats stats, DateTime today) => stats.activeOn(today);
}

/// Plain weekly activity card: streak count and seven day markers.
class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.streak,
    required this.longestStreak,
    required this.recentDays,
    required this.todayActive,
  });

  final int streak;
  final int longestStreak;
  final List<({DateTime day, bool active})> recentDays;
  final bool todayActive;

  static String _weekday(DateTime date) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][date.weekday - 1];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_fire_department_outlined, size: 19, color: streak > 0 ? const Color(0xFFC47F1C) : theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 5),
              Text(
                streak > 0 ? '$streak-day streak' : 'No active streak',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (longestStreak > 0)
                Text('Longest $longestStreak', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: List.generate(recentDays.length, (i) {
              final day = recentDays[i];
              final isToday = i == recentDays.length - 1;
              return Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 26,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: day.active ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(7),
                        border: isToday ? Border.all(color: theme.colorScheme.primary, width: 1.4) : null,
                      ),
                      alignment: Alignment.center,
                      child: day.active
                          ? Icon(Icons.check_rounded, size: 15, color: theme.colorScheme.onPrimary)
                          : null,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _weekday(day.day),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: isToday ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant,
                        fontWeight: isToday ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
          const SizedBox(height: 8),
          Text(
            streak > 0
                ? (todayActive ? 'Today counts. Play, solve a puzzle or review a game to keep it going.' : 'Play, solve a puzzle or review a game today to keep your streak.')
                : 'Play a game, solve a puzzle or review a game to start a streak.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _EngineStatusRow extends StatelessWidget {
  const _EngineStatusRow({required this.status, required this.onRetry});

  final EngineStatus status;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (String text, Color color, bool showRetry) = switch (status) {
      EngineStatus.ready || EngineStatus.searching => ('Stockfish 19 ready · offline', const Color(0xFF2E8B57), false),
      EngineStatus.starting || EngineStatus.stopped => ('Starting Stockfish 19…', const Color(0xFFC47F1C), false),
      EngineStatus.failed => ('Engine could not start. Tap to retry.', theme.colorScheme.error, true),
      EngineStatus.disposed => ('Engine stopped', theme.colorScheme.onSurfaceVariant, false),
    };
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
          if (showRetry) Icon(Icons.refresh_rounded, size: 18, color: color),
        ],
      ),
    );
    if (!showRetry) return row;
    return InkWell(onTap: onRetry, borderRadius: BorderRadius.circular(8), child: row);
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(11),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: theme.colorScheme.primary, size: 21),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Plain first-time guide: play, review, then train.
class _GettingStartedCard extends StatelessWidget {
  const _GettingStartedCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget step(String number, String text) => Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: theme.colorScheme.primaryContainer, shape: BoxShape.circle),
                child: Text(number, style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.onPrimaryContainer)),
              ),
              const SizedBox(width: 9),
              Expanded(child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35))),
            ],
          ),
        );
    return AppCard(
      color: theme.colorScheme.surfaceContainerLow,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('New here? Three easy steps', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          step('1', 'Play a game against a bot — Reckless Rita is a friendly first opponent.'),
          step('2', 'Open Review to see your accuracy and the moves that mattered.'),
          step('3', 'Train with puzzles made from your own mistakes.'),
        ],
      ),
    );
  }
}

class _ArenaBanner extends StatelessWidget {
  const _ArenaBanner({required this.ledger, required this.onTap});

  final ArenaLedger ledger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final record = ledger.isEmpty ? null : '${ledger.rawWins}W · ${ledger.draws}D · ${ledger.botWins}L';
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.memory_rounded, color: theme.colorScheme.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Engine Arena', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                Text(
                  record == null ? 'Watch Stockfish play the Gambit bots' : 'Record: $record',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _RecentGameCard extends StatelessWidget {
  const _RecentGameCard({required this.game, required this.boardTheme, required this.pieceSet, required this.onTap});

  final ChessGame game;
  final BoardTheme boardTheme;
  final PieceSetStyle pieceSet;
  final VoidCallback onTap;

  Position? _finalPosition() {
    try {
      final positions = game.positions();
      return positions.isEmpty ? null : positions.last;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accuracy = game.playerColor == Side.white ? game.whiteAccuracy : game.blackAccuracy;
    final humanWon = game.playerColor != null && game.result.forSide(game.playerColor!) == GameResult.whiteWins;
    final isDraw = game.result == GameResult.draw;
    final resultLabel = humanWon ? 'Win' : (isDraw ? 'Draw' : 'Loss');
    final resultTint = humanWon ? const Color(0xFF2E8B57) : (isDraw ? const Color(0xFF6B7A8A) : const Color(0xFFC9584F));
    final finalPosition = _finalPosition();
    return AppCard(
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      child: Row(
        children: [
          if (finalPosition != null)
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: MiniBoard(
                position: finalPosition,
                theme: boardTheme,
                pieceSet: pieceSet,
                showCoordinates: false,
              ),
            )
          else
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
              child: Text(game.resultPgn == '*' ? '—' : game.resultPgn, style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${game.white} vs ${game.black}',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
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
          const SizedBox(width: 6),
          if (game.playerColor != null)
            Pill(label: resultLabel, color: resultTint)
          else if (game.source != 'local')
            Pill(
              label: game.source == 'lichess' ? 'Lichess' : (game.source == 'chesscom' ? 'Chess.com' : 'PGN'),
            ),
          const SizedBox(width: 2),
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
