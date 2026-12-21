import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'endgame_drills_screen.dart';
import 'guess_move_screen.dart';
import 'opening_trainer_screen.dart';
import 'puzzle_screen.dart';

/// Training hub: puzzles, engine-move guessing, openings and endgame drills.
class TrainingScreen extends ConsumerWidget {
  const TrainingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final training = ref.watch(trainingProvider);
    final stats = ref.watch(statsProvider);
    final now = DateTime.now();
    final due = training.dueCount(now);

    void open(Widget screen) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Train')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
        children: [
          _TrainingHero(
            due: due,
            streak: stats.puzzleStreak,
          ),
          const SizedBox(height: 18),
          const SectionHeader('Tactics'),
          _TrainingCard(
            icon: Icons.extension_rounded,
            color: const Color(0xFFD9891A),
            title: 'Puzzles',
            subtitle: training.puzzles.isEmpty
                ? 'Review a game and turn your mistakes into puzzles'
                : '${training.puzzles.length} in your library · ${training.dueCount(now)} due',
            badge: due > 0 ? '$due due' : null,
            onTap: () => open(const PuzzleScreen()),
          ),
          const SizedBox(height: 10),
          _TrainingCard(
            icon: Icons.psychology_alt_rounded,
            color: const Color(0xFF7A4FD0),
            title: 'Guess the Engine Move',
            subtitle: 'Pick the move Stockfish likes best',
            onTap: () => open(const GuessMoveScreen()),
          ),
          const SizedBox(height: 18),
          const SectionHeader('Openings & endgames'),
          _TrainingCard(
            icon: Icons.menu_book_rounded,
            color: const Color(0xFF2E7D5B),
            title: 'Opening trainer',
            subtitle: 'Replay ECO lines; deviations are flagged as out of book',
            onTap: () => open(const OpeningTrainerScreen()),
          ),
          const SizedBox(height: 10),
          _TrainingCard(
            icon: Icons.hourglass_bottom_rounded,
            color: const Color(0xFF2F6FD8),
            title: 'Endgame drills',
            subtitle: 'King + pawn, Lucena position and the Philidor draw',
            onTap: () => open(const EndgameDrillsScreen()),
          ),
          const SizedBox(height: 18),
          const SectionHeader('Your puzzle record'),
          Row(
            children: [
              Expanded(child: StatTile(label: 'Solved', value: '${stats.puzzlesSolved}', icon: Icons.check_circle_outline_rounded, accent: const Color(0xFF2E8B57))),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Attempted', value: '${stats.puzzlesAttempted}', icon: Icons.fact_check_outlined, accent: const Color(0xFF2F6FD8))),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Best streak', value: '${stats.bestPuzzleStreak}', icon: Icons.local_fire_department_outlined, accent: const Color(0xFFD9891A))),
            ],
          ),
        ],
      ),
    );
  }
}

/// Warm gradient hero summarising the review queue and puzzle streak.
class _TrainingHero extends StatelessWidget {
  const _TrainingHero({required this.due, required this.streak});

  final int due;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(24);
    final colors = isDark ? const [Color(0xFF9A5A14), Color(0xFF5C360D)] : const [Color(0xFFE3932E), Color(0xFFB56714)];
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFB56714).withValues(alpha: isDark ? 0.35 : 0.28),
            blurRadius: 24,
            offset: const Offset(0, 10),
            spreadRadius: -8,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -10,
            bottom: -22,
            child: Transform.rotate(
              angle: -0.12,
              child: Text(
                '♞',
                style: TextStyle(fontFamily: 'GambitPieces', fontSize: 130, color: Colors.white.withValues(alpha: 0.1), height: 1),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-0.9, -1.0),
                  radius: 1.3,
                  colors: [Colors.white.withValues(alpha: 0.18), Colors.transparent],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          due > 0 ? 'REVIEW QUEUE' : 'ALL CAUGHT UP',
                          style: theme.textTheme.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 0.9, fontSize: 10),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Text(
                        due > 0 ? '$due puzzle${due == 1 ? '' : 's'} due for review' : 'All caught up on puzzles',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.3),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Puzzles from your own blunders return on a spaced-repetition schedule. Openings, engine moves and endgames are always available.',
                        style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.88), height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                  ),
                  child: Column(
                    children: [
                      const Icon(Icons.local_fire_department_rounded, color: Colors.white, size: 20),
                      const SizedBox(height: 2),
                      Text('$streak', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900, color: Colors.white, height: 1.05)),
                      Text('streak', style: theme.textTheme.labelSmall?.copyWith(color: Colors.white.withValues(alpha: 0.82), fontSize: 10)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TrainingCard extends StatelessWidget {
  const _TrainingCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = theme.cardTheme.color ?? theme.colorScheme.surface;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      gradient: LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [color.withValues(alpha: isDark ? 0.2 : 0.1), surface],
      ),
      borderColor: color.withValues(alpha: isDark ? 0.24 : 0.16),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color, Color.lerp(color, Colors.white, 0.22)!],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 5), spreadRadius: -4),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3)),
              ],
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: 8),
            Pill(label: badge!, color: color, filled: true),
          ],
          const SizedBox(width: 6),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(Icons.arrow_forward_rounded, size: 16, color: color),
          ),
        ],
      ),
    );
  }
}
