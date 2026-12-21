import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'domain/chess/chess_game.dart';
import 'providers/providers.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/play_setup_screen.dart';
import 'ui/screens/review_detail_screen.dart';
import 'ui/screens/review_screen.dart';
import 'ui/screens/stats_screen.dart';
import 'ui/screens/training_screen.dart';
import 'ui/theme.dart';

class GambitApp extends ConsumerWidget {
  const GambitApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final themeMode = switch (settings.themeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return MaterialApp(
      title: 'Gambit',
      debugShowCheckedModeBanner: false,
      theme: GambitTheme.light(),
      darkTheme: GambitTheme.dark(),
      themeMode: themeMode,
      home: const RootShell(),
    );
  }
}

class RootShell extends ConsumerStatefulWidget {
  const RootShell({super.key});

  @override
  ConsumerState<RootShell> createState() => _RootShellState();
}

class _RootShellState extends ConsumerState<RootShell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Engine work is paused in the background; the game clock is handled by the
    // play screen's own timer.
    final engine = ref.read(engineProvider);
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        engine.pause();
      case AppLifecycleState.resumed:
        engine.resume();
        // Refresh data that could have changed while away.
        ref.invalidate(gamesProvider);
        ref.invalidate(statsProvider);
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _goTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HomeScreen(
        onOpenTab: _goTab,
        onOpenGame: (game) => _openReview(context, game),
      ),
      const PlaySetupScreen(),
      ReviewScreen(onOpenPlay: () => _goTab(1)),
      const TrainingScreen(),
      const StatsScreen(),
    ];
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      body: IndexedStack(index: _tab, children: screens),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131C19) : Colors.white,
          border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45))),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.06),
              blurRadius: 22,
              offset: const Offset(0, -6),
              spreadRadius: -6,
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _goTab,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.play_circle_outline), selectedIcon: Icon(Icons.play_circle_fill_rounded), label: 'Play'),
            NavigationDestination(icon: Icon(Icons.rate_review_outlined), selectedIcon: Icon(Icons.rate_review_rounded), label: 'Review'),
            NavigationDestination(icon: Icon(Icons.school_outlined), selectedIcon: Icon(Icons.school_rounded), label: 'Train'),
            NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart_rounded), label: 'Stats'),
          ],
        ),
      ),
    );
  }
}

void _openReview(BuildContext context, ChessGame game) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ReviewDetailScreen(gameId: game.id, initialGame: game),
  ));
}
