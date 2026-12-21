import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/app.dart';
import 'package:gambit/data/storage/app_settings.dart';
import 'package:gambit/data/storage/json_store.dart';
import 'package:gambit/providers/providers.dart';

import 'support/fake_engine.dart';

void main() {
  testWidgets('app boots to Home with the engine ready and all tabs available', (tester) async {
    final engine = FakeChessEngine(responder: emptySearchResult);
    final keyValue = MemoryKeyValueStore();
    final docs = MemoryJsonStore();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(keyValue),
          jsonStoreProvider.overrideWithValue(docs),
          engineProvider.overrideWithValue(engine),
        ],
        child: const GambitApp(),
      ),
    );
    // Let settings/stats/games/training microtask loads and the engine status
    // listener run without waiting on any perpetual animation.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Gambit'), findsOneWidget);
    expect(find.text('Offline chess · Stockfish 19 inside'), findsOneWidget);
    expect(find.text('Quick actions'), findsOneWidget);
    expect(find.text('Play a game'), findsOneWidget);
    expect(find.text('Review a game'), findsOneWidget);
    expect(find.text('Puzzles'), findsOneWidget);
    expect(find.text('Import'), findsOneWidget);
    // Five bottom navigation destinations.
    for (final label in ['Home', 'Play', 'Review', 'Train', 'Stats']) {
      expect(find.text(label), findsWidgets, reason: 'missing tab $label');
    }

    // Settings is reachable from Home.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Lower home sections are lazily built; scroll the home list to them.
    await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(find.text('Your progress'), findsOneWidget);
    expect(find.text('Recent games'), findsOneWidget);

    // Engine Arena is reachable from Home and shows its setup.
    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(find.text('Engine Arena'), findsOneWidget);
    await tester.tap(find.text('Engine Arena'));
    await tester.pumpAndSettle();
    expect(find.text('Raw Stockfish vs a Gambit bot'), findsOneWidget);
    expect(find.text('Challenger'), findsOneWidget);
    expect(find.text('Head-to-head'), findsOneWidget);
    expect(find.text('No Arena games yet'), findsOneWidget);
    expect(find.text('Start match'), findsOneWidget);
    expect(find.text('Run gauntlet'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Switch to Play and verify the setup screen.
    await tester.tap(find.text('Play').last);
    await tester.pumpAndSettle();
    expect(find.text('New game'), findsWidgets);
    expect(find.text('Raw Stockfish 19'), findsOneWidget);
    expect(find.text('Thinking time'), findsOneWidget);
    expect(find.text('Balanced'), findsOneWidget);

    // Switch to Review.
    await tester.tap(find.text('Review').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Review'), findsWidgets);

    // Switch to Train.
    await tester.tap(find.text('Train').last);
    await tester.pumpAndSettle();
    expect(find.text('Train'), findsWidgets);

    // Switch to Stats.
    await tester.tap(find.text('Stats').last);
    await tester.pumpAndSettle();
    expect(find.text('Your stats'), findsWidgets);
    expect(find.text('GAMBIT RATING'), findsOneWidget);
  });

  testWidgets('theme mode follows the stored setting', (tester) async {
    final engine = FakeChessEngine(responder: emptySearchResult);
    final keyValue = MemoryKeyValueStore();
    // Preload a dark theme.
    await SettingsRepository(keyValue).save(const AppSettings(themeMode: 'dark', playerName: 'Tester'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          keyValueStoreProvider.overrideWithValue(keyValue),
          jsonStoreProvider.overrideWithValue(MemoryJsonStore()),
          engineProvider.overrideWithValue(engine),
        ],
        child: const GambitApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Tester, ready for a game?'), findsOneWidget);
    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.themeMode, ThemeMode.dark);
  });
}
