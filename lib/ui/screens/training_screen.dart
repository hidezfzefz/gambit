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
    final theme = Theme.of(context);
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
          AppCard(
            color: theme.colorScheme.primaryContainer.withValues(alpha: theme.brightness == Brightness.dark ? 0.28 : 0.45),
            borderColor: theme.colorScheme.primary.withValues(alpha: 0.2),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        due > 0 ? '$due puzzle${due == 1 ? '' : 's'} due for review' : 'All caught up on puzzles',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Puzzles from your own blunders return on a spaced-repetition schedule. Openings, engine moves and endgames are always available.',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  children: [
                    Text('${stats.puzzleStreak}', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, color: const Color(0xFFD9891A))),
                    Text('streak', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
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
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(15)),
            child: Icon(icon, color: color, size: 26),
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
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
