# Gambit

Offline chess for Android and iOS: play native **Stockfish 19-powered** bots, review
your games with an engine-backed move report, and train with puzzles, guess-the-move
and opening drills — no account, no ads, no telemetry.

Built with Flutter (SDK 3.50.3 / Dart 3.14.3), Riverpod, `dartchess` for rules and
`multistockfish` for the native engine.

## Features

### Play
- **Raw Stockfish 19** — the bare engine as a first-class opponent. It always plays the
  top move (MultiPV 1), never follows the opening book and never injects blunders.
  Choose its thinking budget (**Quick** 0.6 s, **Balanced** 1.6 s, **Deep** 4 s); during
  the game, tap **Engine details** to see the depth, nodes, search speed and (when the
  eval bar is enabled) the evaluation of its latest search.
- Eight bots with distinct personalities (Reckless Rita, Wall Walter, …), each sampling
  the engine's MultiPV candidates with weighted randomness and occasional deliberate
  blunders — so they do not play like a cold engine.
- Strength slider from **1320 to 3190 Elo** (`UCI_LimitStrength` + `UCI_Elo`) plus
  **Full strength**. Raw Stockfish uses your slider and thinking budget; bots pick a
  rating band and thinking time by personality.
- Clocks and increments (preset time controls or custom), premoves, castling, en passant,
  under-promotion, threefold repetition, fifty-move rule, insufficient material,
  stalemate and checkmate detection.
- Casual takebacks, resign, draw offers/claims, move confirmation, three hints per game,
  blindfold mode, board flip, sound packs and haptics.
- Games are saved automatically and feed rating, streaks, accuracy and opening stats.

### Engine Arena
- Watch **Raw Stockfish take on any of the eight personalities** in a live exhibition
  match driven entirely by the local engine.
- Pick the challenger, which colour Raw Stockfish plays, its thinking budget, and the
  watch pace (Brisk / Normal / Cinematic).
- Raw Stockfish uses your strength setting while the bot keeps its own rating, book and
  blunder style. Each move reports its provenance (Top move / Book move / Deliberate
  blunder) plus depth, nodes and search speed, so you can see the personality and the
  raw engine diverge move by move.
- **Head-to-head ledger** — every finished Arena match is persisted locally per bot
  (wins · draws · losses from Raw Stockfish's perspective), with an overall total and a
  reset action; the setup screen shows the running score against all eight bots.
- **Gauntlet mode** — send Raw Stockfish through all eight personalities in one run
  (alternating colours each match). Between games you can advance to the next fixture,
  and a final scoreboard summarizes the run; every match still updates the ledger.
- Reachable from the **Engine Arena** card on Home.

### Review
- Engine review runs in the background with progress and cancellation.
- Eval bar, win-probability graph, per-move accuracy, and labels
  **Brilliant / Great / Best / Good / Inaccuracy / Mistake / Blunder**.
- Tap any move to see the engine's principal variation drawn as arrows on the board.
- A **Critical moments** carousel surfaces 3–5 turning points from the game.

### Train
- **Puzzles** generated from your own reviewed blunders and mistakes, queued with a
  spaced-repetition scheduler (ease, interval, lapses) and persisted locally.
- **Guess the Engine Move** — pick the move the engine ranks best among top candidates.
- **Opening trainer** — play through ECO opening lines from either side, with moves
  flagged as book or out-of-book.
- **Endgame drills** — king-and-pawn opposition/key squares, Lucena and Philidor,
  played live against the engine.
- Daily training streak and due-puzzle count on Home.

### Import, export and quality of life
- Import games by **Lichess or Chess.com username** (public APIs), PGN paste, or PGN file.
- FEN editor with validation; invalid or illegal FENs are rejected before they ever
  reach the engine.
- Export PGN, share a PNG of the current position (with eval bar, player names, result),
  or render and share an animated GIF of the game.
- Six board themes, four piece sets, three sound packs (wood, glass, arcade), dark/light/
  system theme, daily streak, rating and accuracy trends, and most-played openings.

### Interface
- Calm emerald-on-paper Material 3 look in light and dark mode: flat cards with hairline
  borders, a warm off-white background, a clear type hierarchy and quiet colour accents,
  with no gradients, glows, watermarks or decorative badges on the main screens.
- Beginner-friendly flow: Home greets the player, shows whether Stockfish 19 is ready,
  offers four quick actions and a "New here? Three easy steps" guide. Play setup defaults
  to Raw Stockfish 19, labels bots by feel (Beginner, Casual, Intermediate, Advanced,
  Expert), keeps the primary **Start game** button pinned to the bottom of the screen,
  and tucks custom FEN and blindfold under **More options**.
- During a game the board stays centre stage; engine telemetry is folded behind an
  **Engine details** toggle. The result panel leads with **Review this game**, then
  Rematch and Done, with share actions kept quiet underneath.
- Chess-specific polish: a framed board, plain player strips with material advantage, a
  flat evaluation bar and smoothed evaluation graph in review, critique cards written in
  plain language, board thumbnails in recent games and readable feedback cards in
  training and drills.
- Fade-through page transitions and light/dark parity. Every main screen was checked at
  390 × 844 by rendering golden previews during development (the temporary preview
  harness is not part of the shipped app or test suite).

## Architecture

```
lib/
  core/        errors, FEN validation
  domain/      pure Dart: chess game model, engine types & UCI protocol parsing,
               evaluation/win%, review & reviewer, bots & Raw Stockfish opponent,
               ECO book, opening session, Engine Arena rules & gauntlet/ledger,
               puzzles & SRS, endgame drills, play clocks/rules/premoves, player stats
  data/        engine isolate bridge (multistockfish), PGN codec, online import,
               GIF encoder, JSON repositories & SharedPreferences settings
  providers/   Riverpod providers and controllers wiring domain + data to the UI
  ui/          theme, board painter/widgets, screens, feedback (audio/haptics),
               board image exporter
```

- **Clean layering**: `domain` has no Flutter imports and is unit-tested in isolation;
  `data` implements persistence/engine/import/export; `ui` is presentation only.
- **Engine**: `StockfishEngineService` is a main-isolate facade over a dedicated worker
  isolate. Every request validates its FEN, is queued by priority, and can be preempted.
  Pending options are flushed before each search, a watchdog and crash detector restart
  the worker with exponential backoff (max 3 restarts per 2 minutes), low-priority
  analysis is cancelled when the app is backgrounded, and `quit` is always sent on
  dispose. Threads/Hash are auto-tuned from the device's CPU count and memory;
  battery-saver mode trims threads, depths and move times.
- **Persistence**: settings via `shared_preferences`; games, training cards, stats and
  attempts as JSON documents in the app documents directory using atomic writes with
  corrupt-file quarantine. In-memory doubles are used by tests.

## Getting started

```bash
export PATH=/path/to/flutter/bin:$PATH
flutter pub get
flutter run            # Android or iOS device/emulator
flutter test           # full unit + widget test suite
flutter analyze        # static analysis
```

The first Android/iOS build downloads the native Stockfish binary bundled by
`multistockfish`; after installation the app requires no network connection except
when you explicitly use the Lichess/Chess.com import feature.

## Verification and honest limits

What was actually verified in this environment (Linux host):

- `flutter analyze lib test` — **no issues**.
- `flutter test` — **265 tests passing**, covering FEN validation, UCI parsing, engine
  evaluation math, game review, PGN import/export, the ECO book, bots, Raw Stockfish
  move selection and thinking presets, Engine Arena pairing/chances, gauntlet scheduling,
  the head-to-head ledger and its repository, puzzle/SRS logic, clocks/rules/premoves
  and stats, storage repositories, online import parsing, GIF encoding, plus widget
  smoke tests of the app shell, Engine Arena entry and theme.
- `flutter build apk --release` — **succeeded** locally on Linux: `app-release.apk`
  (75.6 MB universal APK; `arm64-v8a`, `armeabi-v7a` and `x86_64`, each bundling
  `libmultistockfish_chess.so`, `libmultistockfish_light.so` and
  `libmultistockfish_variant.so`), APK signature and badging verified with
  `apksigner`/`aapt2`. The same workflow is automated in
  `.github/workflows/android-apk.yml` (GitHub Actions → artifact `gambit-android-apk`).
- **Releases**: each release publishes the Android APK for direct sideloading —
  [v1.0.0](https://github.com/hidezfzefz/gambit/releases/tag/v1.0.0) was the first,
  [v1.1.0](https://github.com/hidezfzefz/gambit/releases/tag/v1.1.0) added Raw Stockfish
  opponent mode, thinking presets, engine-room telemetry and Engine Arena, and
  [v1.2.0](https://github.com/hidezfzefz/gambit/releases/tag/v1.2.0) added the persistent
  Arena head-to-head ledger and the eight-bot Gauntlet,
  [v1.3.0](https://github.com/hidezfzefz/gambit/releases/tag/v1.3.0) refreshed the theme,
  type scale, board framing and result panel, and
  [v1.4.0](https://github.com/hidezfzefz/gambit/releases/tag/v1.4.0) replaces the
  gradient-heavy look with a calmer flat emerald-on-paper interface and a
  beginner-friendly Home, Play setup and in-game layout, and
  [v1.4.1](https://github.com/hidezfzefz/gambit/releases/tag/v1.4.1) repackages the APK
  with compressed native libraries extracted at install time (universal 35.3 MB instead
  of 76 MB) and adds small per-ABI arm64 / armeabi-v7a APKs for easier sideloading.

Limitations to be aware of:

- **Review is heuristic**, not a full deep Stockfish analysis: win% uses a logistic
  evaluation mapping, accuracy and labels are threshold-based on shallow/medium-depth
  MultiPV 3 searches, and "Brilliant" is a sacrifice heuristic. Critical moments are the
  strongest win% swings, always returned as 3–5 plies when the game allows.
- **ECO opening book is a curated subset** (~100 main lines across many ECO codes),
  not the full ECO database. Every line is replay-validated by tests.
- **Online import is the only networked feature**; use of Lichess/Chess.com public
  endpoints depends on those services being reachable and changing their APIs is out of
  our control. All import errors are surfaced as readable messages.
- **Release APK is signed with the Android debug key** (the template release config),
  so it installs for sideloading/testing but is not suitable for Play Store
  distribution without a real release keystore. Native libraries are compressed in the
  APK (`useLegacyPackaging = true`) and extracted at install time; per-ABI split APKs
  keep the same versionCode as the universal APK so future releases upgrade cleanly.
- **Not runtime-verified on a device**: the native Stockfish binary inside
  `multistockfish`, audio playback, haptics, share sheets and the engine's behavior
  under real Android/iOS backgrounding were implemented, analyzed and compiled into
  the APK but not exercised on hardware/emulator here. Tests use `FakeChessEngine`
  for the engine boundary.
- **Raw Stockfish honesty**: "raw" means the engine's top move at your `UCI_Elo` setting
  (or full strength), with no Gambit book or sampling layer. Its strength is still
  bounded by the thinking budget you choose and by Stockfish's `UCI_Elo` model.
- **Engine Arena** matches are not saved to your library and do not affect your rating;
  they are a spectating/learning tool. Both sides share the single engine isolate and
  run sequentially. Arena results live in their own local ledger (`arena_ledger` JSON
  document) and are separate from game history.
- **iOS was not built** — building iOS requires macOS/Xcode, which this Linux
  environment does not provide.
- Piece sets are **four rendering styles of the same bundled Noto Sans Symbols 2
  glyph font** (Classic, Outline, Flat and Letters), not four separate illustrated
  piece-art sets. Sound packs are synthesised WAV assets bundled under `assets/sounds/`.
