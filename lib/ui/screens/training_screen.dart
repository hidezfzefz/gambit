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
            color: theme.colorScheme.surfaceContainerLow,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  due > 0 ? '$due puzzle${due == 1 ? '' : 's'} due for review' : 'No puzzles due right now',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  'Puzzles come from mistakes in your own games and return on a review schedule. Openings, engine guesses and endgames are always available.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (stats.puzzleStreak > 0) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.local_fire_department_outlined, size: 17, color: Color(0xFFC47F1C)),
                      const SizedBox(width: 5),
                      Text('Puzzle streak: ${stats.puzzleStreak} day${stats.puzzleStreak == 1 ? '' : 's'}', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionHeader('Tactics'),
          _TrainingCard(
            icon: Icons.extension_outlined,
            title: 'Puzzles',
            subtitle: training.puzzles.isEmpty
                ? 'Turn mistakes from your games into puzzles'
                : '${training.puzzles.length} saved · $due due for review',
            badge: due > 0 ? '$due due' : null,
            onTap: () => open(const PuzzleScreen()),
          ),
          const SizedBox(height: 8),
          _TrainingCard(
            icon: Icons.psychology_alt_outlined,
            title: 'Guess the Engine Move',
            subtitle: 'Try to predict the move Stockfish would play',
            onTap: () => open(const GuessMoveScreen()),
          ),
          const SizedBox(height: 16),
          const SectionHeader('Openings & endgames'),
          _TrainingCard(
            icon: Icons.menu_book_outlined,
            title: 'Opening trainer',
            subtitle: 'Practise common chess openings move by move',
            onTap: () => open(const OpeningTrainerScreen()),
          ),
          const SizedBox(height: 8),
          _TrainingCard(
            icon: Icons.hourglass_bottom_rounded,
            title: 'Endgame drills',
            subtitle: 'Learn key endgames: king and pawn, Lucena and Philidor',
            onTap: () => open(const EndgameDrillsScreen()),
          ),
          const SizedBox(height: 16),
          const SectionHeader('Your puzzle record'),
          Row(
            children: [
              Expanded(child: StatTile(label: 'Solved', value: '${stats.puzzlesSolved}')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Attempted', value: '${stats.puzzlesAttempted}')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Best streak', value: '${stats.bestPuzzleStreak}')),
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
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(13),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: theme.colorScheme.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (badge != null) ...[
            const SizedBox(width: 8),
            Pill(label: badge!, color: theme.colorScheme.primary),
          ],
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}
