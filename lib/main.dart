import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'domain/bots/bot_personality.dart';
import 'domain/openings/eco_book.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Bots follow the built-in opening book while it lasts, then switch to
  // their personality-driven MultiPV sampling.
  BotEngine.bookLookup = EcoBook.bookReplies;
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  runApp(const ProviderScope(child: GambitApp()));
}
