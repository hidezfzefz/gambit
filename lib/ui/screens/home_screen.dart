import 'package:dartchess/dartchess.dart' show Position, Side;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/import/pgn_codec.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/raw_stockfish.dart';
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
            padding: const EdgeInsets.fromLTRB(Insets.page, 12, Insets.page, 28),
            children: [
              // ── Masthead ──────────────────────────────────────────────
              Row(
                children: [
                  const LogoMark(size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gambit',
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.7),
                        ),
                        Text(
                          'Offline chess · Stockfish 19 inside',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Settings',
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    style: IconButton.styleFrom(
                      backgroundColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
                      foregroundColor: theme.colorScheme.onSurface,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    icon: const Icon(Icons.settings_outlined, size: 21),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ── Streak & greeting hero ───────────────────────────────
              Reveal(
                child: _HeroCard(
                  greeting: _greeting(today),
                  playerName: settings.playerName,
                  streak: streak,
                  longestStreak: stats.longestStreak,
                  recentDays: recentDays,
                  todayActive: todayActive(stats, today),
                ),
              ),
              const SizedBox(height: 12),

              // ── Engine status ────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 40),
                child: _EngineStatusBar(
                  status: engineStatus,
                  onRetry: () => ref.read(engineStatusProvider.notifier).restart(),
                ),
              ),
              const SizedBox(height: 18),

              // ── Quick actions ────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 80),
                child: Column(
                  children: [
                    const SectionHeader('Quick actions', subtitle: 'Everything works offline'),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.62,
                      children: [
                        _QuickAction(
                          icon: Icons.sports_esports_rounded,
                          title: 'Play a game',
                          subtitle: 'Stockfish + 8 bots',
                          color: const Color(0xFF2E7D5B),
                          onTap: () => onOpenTab(1),
                        ),
                        _QuickAction(
                          icon: Icons.rate_review_rounded,
                          title: 'Review a game',
                          subtitle: 'Accuracy & arrows',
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
                    _ArenaBanner(
                      ledger: ledger,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EngineArenaScreen())),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // ── Progress ─────────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 120),
                child: Column(
                  children: [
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
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // ── Recent games ─────────────────────────────────────────
              Reveal(
                delay: const Duration(milliseconds: 160),
                child: Column(
                  children: [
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
                          action: GradientButton(
                            label: 'Start your first game',
                            icon: Icons.play_arrow_rounded,
                            onPressed: () => onOpenTab(1),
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
                    if (games.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Tip: try Raw Stockfish in the Play tab.',
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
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

  static String _greeting(DateTime time) {
    final hour = time.hour;
    if (hour < 5) return 'Late night session';
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  static String _weekday(DateTime date) => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][date.weekday - 1];
}

/// Gradient greeting card with the weekly activity strip and a faint
/// chessboard / knight watermark.
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.greeting,
    required this.playerName,
    required this.streak,
    required this.longestStreak,
    required this.recentDays,
    required this.todayActive,
  });

  final String greeting;
  final String playerName;
  final int streak;
  final int longestStreak;
  final List<({DateTime day, bool active})> recentDays;
  final bool todayActive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(24);
    final colors = isDark ? const [Color(0xFF15503F), Color(0xFF0D2C2A)] : const [Color(0xFF1D7E60), Color(0xFF124C3D)];
    const gold = Color(0xFFF4C768);
    final muted = Colors.white.withValues(alpha: 0.78);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF114A3C).withValues(alpha: isDark ? 0.45 : 0.3),
            blurRadius: 26,
            offset: const Offset(0, 12),
            spreadRadius: -10,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _HeroPatternPainter())),
          Positioned(
            right: -14,
            top: -20,
            child: Transform.rotate(
              angle: 0.14,
              child: Text(
                '♞',
                style: TextStyle(fontFamily: 'GambitPieces', fontSize: 148, color: Colors.white.withValues(alpha: 0.075), height: 1),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            greeting,
                            style: theme.textTheme.labelLarge?.copyWith(color: muted, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$playerName, ready for a game?',
                            style: theme.textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: -0.4, height: 1.15),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.local_fire_department_rounded, color: streak > 0 ? gold : Colors.white70, size: 23),
                          const SizedBox(width: 4),
                          Text('$streak', style: theme.textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w900, height: 1)),
                          const SizedBox(width: 3),
                          Text('day${streak == 1 ? '' : 's'}', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: List.generate(recentDays.length, (i) {
                    final day = recentDays[i];
                    final isToday = i == recentDays.length - 1;
                    return Expanded(
                      child: Column(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOut,
                            height: 30,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            decoration: BoxDecoration(
                              color: day.active ? gold : Colors.white.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(9),
                              border: isToday ? Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.6) : null,
                            ),
                            child: day.active
                                ? const Icon(Icons.check_rounded, size: 17, color: Color(0xFF143F33))
                                : null,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            HomeScreen._weekday(day.day),
                            style: theme.textTheme.labelSmall?.copyWith(color: isToday ? Colors.white : muted, fontSize: 10, fontWeight: isToday ? FontWeight.w800 : FontWeight.w600),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 12),
                Text(
                  streak > 0
                      ? (todayActive ? 'Streak secured for today. Longest: $longestStreak days.' : 'Play, solve or review one thing today to keep your streak.')
                      : 'Play a game, solve a puzzle or review a game to start a streak.',
                  style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.86), height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Soft light bloom from the top-left.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.9, -1.05),
          radius: 1.35,
          colors: [Colors.white.withValues(alpha: 0.16), Colors.transparent],
        ).createShader(Offset.zero & size),
    );
    // Faint checkerboard tucked into the bottom-right corner.
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.045);
    const cell = 24.0;
    const cols = 6;
    const rows = 6;
    final startX = size.width - cols * cell + 14;
    final startY = size.height - 2.4 * cell;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if ((r + c).isEven) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTWH(startX + c * cell, startY + r * cell, cell, cell), const Radius.circular(3)),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
    final isDark = theme.brightness == Brightness.dark;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      onTap: showRetry ? onRetry : null,
      shadow: false,
      gradient: LinearGradient(
        colors: [color.withValues(alpha: isDark ? 0.18 : 0.1), theme.cardTheme.color ?? theme.colorScheme.surface],
      ),
      borderColor: color.withValues(alpha: 0.25),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700))),
          if (showRetry)
            Icon(Icons.refresh_rounded, size: 19, color: color)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6, spreadRadius: 1)],
              ),
            ),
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
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.cardTheme.color ?? theme.colorScheme.surface;
    return AppCard(
      padding: const EdgeInsets.all(10),
      onTap: onTap,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color.withValues(alpha: isDark ? 0.22 : 0.12), surface],
      ),
      borderColor: color.withValues(alpha: isDark ? 0.26 : 0.18),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color, Color.lerp(color, Colors.white, 0.24)!],
              ),
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.32), blurRadius: 10, offset: const Offset(0, 4), spreadRadius: -3),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, fontSize: 13.5, letterSpacing: -0.1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 10.5),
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

class _ArenaBanner extends StatelessWidget {
  const _ArenaBanner({required this.ledger, required this.onTap});

  final ArenaLedger ledger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final raw = const Color(RawStockfish.accentColor);
    final isDark = theme.brightness == Brightness.dark;
    final record = ledger.isEmpty ? null : '${ledger.rawWins}W · ${ledger.draws}D · ${ledger.botWins}L';
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      borderColor: raw.withValues(alpha: 0.45),
      radius: 20,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark ? const [Color(0xFF334C5C), Color(0xFF1E2C37)] : const [Color(0xFF3F6074), Color(0xFF243946)],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            child: const Icon(Icons.memory_rounded, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Engine Arena', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 2),
                Text(
                  'Watch Raw Stockfish battle a Gambit bot',
                  style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.82)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(record == null ? Icons.play_arrow_rounded : Icons.emoji_events_outlined, size: 16, color: Colors.white),
                const SizedBox(width: 4),
                Text(
                  record ?? 'Watch',
                  style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, color: Colors.white.withValues(alpha: 0.8)),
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
    final resultTint = humanWon ? const Color(0xFF2E8B57) : (isDraw ? const Color(0xFF7A7A7A) : const Color(0xFFD9343A));
    final finalPosition = _finalPosition();
    return AppCard(
      padding: const EdgeInsets.all(11),
      onTap: onTap,
      shadow: false,
      child: Row(
        children: [
          if (finalPosition != null)
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7)),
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
              width: 48,
              height: 48,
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
          const SizedBox(width: 6),
          if (game.playerColor != null)
            Pill(label: resultLabel, color: resultTint)
          else if (game.source != 'local')
            Pill(
              label: game.source == 'lichess' ? 'Lichess' : (game.source == 'chesscom' ? 'Chess.com' : 'PGN'),
              color: theme.colorScheme.primary,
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
