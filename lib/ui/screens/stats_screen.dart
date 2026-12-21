import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/stats/player_stats.dart';
import '../../providers/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Progress dashboard: rating and accuracy trends, results, activity streak,
/// openings you play most and puzzle record.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  static const _win = Color(0xFF2E8B57);
  static const _loss = Color(0xFFD9343A);
  static const _draw = Color(0xFF6B7A8A);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stats = ref.watch(statsProvider);
    final now = DateTime.now();
    final recent = stats.recentDays(now, days: 7);
    final activeToday = stats.activeOn(now);
    final hasHistory = stats.ratingHistory.isNotEmpty;
    final hasAccuracy = stats.accuracyHistory.isNotEmpty;
    final openings = stats.topOpenings;
    final decided = stats.wins + stats.losses + stats.draws;

    return Scaffold(
      appBar: AppBar(title: const Text('Your stats')),
      body: RefreshIndicator(
        onRefresh: () => ref.read(statsProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
          children: [
            // ── Rating ────────────────────────────────────────────────
            AppCard(
              borderColor: theme.colorScheme.primary.withValues(alpha: 0.35),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: theme.brightness == Brightness.dark
                    ? const [Color(0xFF1B6C54), Color(0xFF0E3B31)]
                    : const [Color(0xFF1F8A66), Color(0xFF145140)],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'GAMBIT RATING',
                              style: theme.textTheme.labelSmall?.copyWith(
                                letterSpacing: 1.3,
                                fontWeight: FontWeight.w800,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${stats.rating}',
                              style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w900, height: 1.0, color: Colors.white, letterSpacing: -1),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Peak ${stats.peakRating} · ${stats.gamesPlayed} game${stats.gamesPlayed == 1 ? '' : 's'} played',
                              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.78)),
                            ),
                          ],
                        ),
                      ),
                      _StreakBadge(streak: stats.currentStreak, onDark: true),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (hasHistory && stats.ratingHistory.length > 1) ...[
                    SparkLine(
                      values: stats.ratingHistory.map((p) => p.rating.toDouble()).toList(),
                      height: 56,
                      color: const Color(0xFFF4C768),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text('${stats.ratingHistory.first.rating}', style: theme.textTheme.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.7))),
                        const Spacer(),
                        _RatingDelta(history: stats.ratingHistory, onDark: true),
                        const Spacer(),
                        Text('${stats.ratingHistory.last.rating}', style: theme.textTheme.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.7))),
                      ],
                    ),
                  ] else
                    Text(
                      'Play and finish games to start building your rating trend.',
                      style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.78)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Results ───────────────────────────────────────────────
            const SectionHeader('Results'),
            AppCard(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: StatTile(label: 'Wins', value: '${stats.wins}', icon: Icons.emoji_events_outlined, accent: _win)),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'Draws', value: '${stats.draws}', icon: Icons.handshake_outlined, accent: _draw)),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'Losses', value: '${stats.losses}', icon: Icons.trending_down_rounded, accent: _loss)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (decided > 0) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: SizedBox(
                        height: 10,
                        child: Row(
                          children: [
                            if (stats.wins > 0) Expanded(flex: stats.wins, child: Container(color: _win)),
                            if (stats.draws > 0) Expanded(flex: stats.draws, child: Container(color: _draw)),
                            if (stats.losses > 0) Expanded(flex: stats.losses, child: Container(color: _loss)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text('Win rate ${stats.winRate.toStringAsFixed(0)}%', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                        const Spacer(),
                        Text('${stats.gamesPlayed} game${stats.gamesPlayed == 1 ? '' : 's'} · ${stats.reviewedGames} reviewed', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ] else
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('No finished games yet.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Accuracy ──────────────────────────────────────────────
            const SectionHeader('Accuracy trend'),
            AppCard(
              child: hasAccuracy
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              stats.averageAccuracy > 0 ? '${stats.averageAccuracy.toStringAsFixed(1)}%' : '—',
                              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text('game average', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                            ),
                            const Spacer(),
                            Text(
                              'Last ${stats.accuracyHistory.length > 10 ? 10 : stats.accuracyHistory.length}: ${stats.recentAccuracy(10).toStringAsFixed(1)}%',
                              style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SparkLine(
                          values: stats.accuracyHistory.map((p) => p.accuracy).toList(),
                          height: 58,
                          color: _win,
                          minValue: 0,
                          maxValue: 100,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text('0%', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                            const Spacer(),
                            Text('Each point is a reviewed game', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                            const Spacer(),
                            Text('100%', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Icon(Icons.insights_rounded, color: theme.colorScheme.onSurfaceVariant, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Analyse a game in the Review tab. Its accuracy will show up here and shape this trend.',
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 14),

            // ── Activity ──────────────────────────────────────────────
            const SectionHeader('Daily activity'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _MiniStat(label: 'Current streak', value: '${stats.currentStreak} day${stats.currentStreak == 1 ? '' : 's'}', color: const Color(0xFFD9891A)),
                      const SizedBox(width: 16),
                      _MiniStat(label: 'Longest streak', value: '${stats.longestStreak} day${stats.longestStreak == 1 ? '' : 's'}', color: const Color(0xFF2F6FD8)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      for (var i = 0; i < recent.length; i++) ...[
                        Expanded(
                          child: _DayDot(
                            label: _weekday(recent[i].day),
                            active: recent[i].active,
                            isToday: i == recent.length - 1,
                          ),
                        ),
                        if (i != recent.length - 1) const SizedBox(width: 6),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    activeToday
                        ? 'You trained today — the streak is alive. Play, review or solve a puzzle to keep it going.'
                        : 'No activity yet today. Solve a puzzle or review a game to extend your streak.',
                    style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Openings ──────────────────────────────────────────────
            const SectionHeader('Most-played openings'),
            AppCard(
              child: openings.isEmpty
                  ? Row(
                      children: [
                        Icon(Icons.menu_book_outlined, color: theme.colorScheme.onSurfaceVariant, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Play a few games and the openings you reach most will be listed here.',
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < openings.length && i < 6; i++) ...[
                          _OpeningRow(stat: openings[i], accent: _openingColor(i)),
                          if (i != openings.length - 1 && i < 5) const SizedBox(height: 10),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 14),

            // ── Puzzles ───────────────────────────────────────────────
            const SectionHeader('Puzzle record'),
            AppCard(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: StatTile(label: 'Attempted', value: '${stats.puzzlesAttempted}', icon: Icons.fact_check_outlined, accent: const Color(0xFF2F6FD8))),
                      const SizedBox(width: 8),
                      Expanded(child: StatTile(label: 'Solved', value: '${stats.puzzlesSolved}', icon: Icons.check_circle_outline_rounded, accent: _win)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatTile(
                          label: 'Success',
                          value: stats.puzzlesAttempted == 0 ? '—' : '${stats.puzzleSuccessRate.toStringAsFixed(0)}%',
                          icon: Icons.percent_rounded,
                          accent: const Color(0xFF7A4FD0),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.local_fire_department_rounded, size: 18, color: Color(0xFFD9891A)),
                      const SizedBox(width: 6),
                      Text('Puzzle streak ${stats.puzzleStreak}', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                      const Spacer(),
                      Text('Best ${stats.bestPuzzleStreak}', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Stats are stored on this device only. Nothing is uploaded.',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  static String _weekday(DateTime day) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[day.weekday - 1];
  }

  static Color _openingColor(int i) {
    const colors = [Color(0xFF2E7D5B), Color(0xFF2F6FD8), Color(0xFFD9891A), Color(0xFF7A4FD0), Color(0xFFC2557A), Color(0xFF3A8A9A)];
    return colors[i % colors.length];
  }
}

class _RatingDelta extends StatelessWidget {
  const _RatingDelta({required this.history, this.onDark = false});

  final List<RatingPoint> history;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (history.length < 2) return const SizedBox.shrink();
    final delta = history.last.rating - history.first.rating;
    final color = onDark
        ? const Color(0xFFF4C768)
        : (delta > 0
            ? const Color(0xFF2E8B57)
            : (delta < 0 ? const Color(0xFFD9343A) : theme.colorScheme.onSurfaceVariant));
    final label = delta > 0 ? '+$delta' : '$delta';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (delta != 0)
          Icon(delta > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 14, color: color),
        const SizedBox(width: 2),
        Text(
          '$label since first game',
          style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class _StreakBadge extends StatelessWidget {
  const _StreakBadge({required this.streak, this.onDark = false});

  final int streak;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = onDark
        ? const Color(0xFFF4C768)
        : (streak > 0 ? const Color(0xFFD9891A) : theme.colorScheme.onSurfaceVariant);
    final units = streak == 1 ? 'day' : 'days';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.14) : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: onDark ? Colors.white.withValues(alpha: 0.22) : color.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_fire_department_rounded, color: color, size: 22),
          const SizedBox(height: 2),
          Text('$streak', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900, color: onDark ? Colors.white : color, height: 1.0)),
          Text(
            '$units streak',
            style: theme.textTheme.labelSmall?.copyWith(color: onDark ? Colors.white.withValues(alpha: 0.75) : theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Row(
        children: [
          Container(width: 4, height: 30, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9))),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                Text(value, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({required this.label, required this.active, required this.isToday});

  final String label;
  final bool active;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active ? const Color(0xFF2E8B57) : theme.colorScheme.outlineVariant.withValues(alpha: 0.6);
    return Column(
      children: [
        Container(
          height: 34,
          decoration: BoxDecoration(
            color: active ? color.withValues(alpha: 0.16) : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: isToday ? theme.colorScheme.primary : color.withValues(alpha: active ? 0.6 : 0.5), width: isToday ? 2 : 1),
          ),
          alignment: Alignment.center,
          child: Icon(active ? Icons.check_rounded : Icons.remove_rounded, size: 17, color: active ? color : theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: isToday ? FontWeight.w900 : FontWeight.w500,
            color: isToday ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _OpeningRow extends StatelessWidget {
  const _OpeningRow({required this.stat, required this.accent});

  final OpeningStat stat;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = stat.percentage.clamp(0.0, 100.0);
    final scoreLabel = '${stat.score.toStringAsFixed(stat.score == stat.score.roundToDouble() ? 0 : 1)}/${stat.games}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (stat.code != null && stat.code!.isNotEmpty) ...[
              Pill(label: stat.code!, color: accent),
              const SizedBox(width: 7),
            ],
            Expanded(
              child: Text(
                stat.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${stat.games} game${stat.games == 1 ? '' : 's'} · $scoreLabel · ${pct.toStringAsFixed(0)}%',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(value: pct / 100, minHeight: 6, backgroundColor: accent.withValues(alpha: 0.12), color: accent),
        ),
      ],
    );
  }
}
