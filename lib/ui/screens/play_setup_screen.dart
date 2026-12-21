import 'dart:async';
import 'dart:math' as math;

import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/fen_validator.dart';
import '../../domain/bots/bot_personality.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';
import '../../domain/engine/raw_stockfish.dart';
import '../../domain/play/play_config.dart';
import '../../providers/providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'play_screen.dart';

class PlaySetupScreen extends ConsumerStatefulWidget {
  const PlaySetupScreen({super.key, this.initialFen});

  /// Pre-fills the starting position (used by the FEN editor in Import).
  final String? initialFen;

  @override
  ConsumerState<PlaySetupScreen> createState() => _PlaySetupScreenState();
}

class _PlaySetupScreenState extends ConsumerState<PlaySetupScreen> {
  String? _botId;
  String _colorChoice = 'white';
  late TimeControl _timeControl;
  String? _startFen;
  late bool _blindfold;
  EngineThinkPreset _thinkPreset = EngineThinkPreset.balanced;
  bool _initialised = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialised) {
      final settings = ref.read(settingsProvider);
      _timeControl = settings.defaultTimeControlValue;
      _startFen = widget.initialFen;
      _blindfold = settings.blindfold;
      _initialised = true;
    }
  }

  BotPersonality? get _bot => _botId == null ? null : BotPersonality.byId(_botId!);

  Future<void> _startGame() async {
    final side = PlayConfigResolver.resolveSide(_colorChoice, random: math.Random());
    final cfg = PlayConfig(
      botId: _botId,
      playerSide: side,
      timeControl: _timeControl,
      startFen: _startFen,
      blindfold: _blindfold,
      rawThinkMs: _thinkPreset.movetimeMs,
    );
    await ref.read(settingsProvider.notifier).update((s) => s.copyWith(defaultTimeControl: _timeControl.pgn));
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlayScreen(config: cfg)));
    if (mounted) {
      unawaited(ref.read(gamesProvider.notifier).refresh());
      unawaited(ref.read(statsProvider.notifier).refresh());
    }
  }

  Future<void> _editFen() async {
    final controller = TextEditingController(text: _startFen ?? Chess.initial.fen);
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        String? error;
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Starting position (FEN)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  maxLines: 3,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(hintText: 'Paste a FEN position'),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
                  ),
                const SizedBox(height: 8),
                Text('The position is validated before it can be used, so Stockfish never sees an illegal FEN.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Use standard'),
              ),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  final check = FenValidator.check(controller.text);
                  if (!check.isValid) {
                    setDialogState(() => error = check.errorMessage ?? 'Invalid FEN');
                    return;
                  }
                  Navigator.pop(context, check.position!.fen);
                },
                child: const Text('Use position'),
              ),
            ],
          );
        });
      },
    );
    if (result == null || !mounted) return;
    setState(() {
      _startFen = result.isEmpty || result == Chess.initial.fen ? null : result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final bot = _bot;
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final elo = bot?.elo ?? (settings.strengthFull ? StrengthSetting.maxElo : settings.strengthElo);

    return Scaffold(
      appBar: AppBar(
        title: const Text('New game'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 32),
        children: [
          const SectionHeader('Opponent', subtitle: 'Pick a personality or set Stockfish\'s exact strength'),
          SizedBox(
            height: 128,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                _OpponentCard(
                  title: RawStockfish.name,
                  subtitle: settings.strengthFull ? 'Full strength' : '${settings.strengthElo} Elo',
                  color: const Color(RawStockfish.accentColor),
                  selected: _botId == null,
                  badge: 'Raw',
                  isEngine: true,
                  onTap: () => setState(() => _botId = null),
                ),
                ...BotPersonality.all.map((b) => _OpponentCard(
                      title: b.name,
                      subtitle: b.elo >= StrengthSetting.maxElo ? 'Full strength' : '${b.elo} Elo',
                      color: Color(b.accentColor),
                      selected: _botId == b.id,
                      badge: b.name.startsWith('Reckless') ? 'Wild' : (b.name.startsWith('Zen') ? 'Boss' : null),
                      onTap: () => setState(() => _botId = b.id),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (bot == null)
            AppCard(
              borderColor: const Color(RawStockfish.accentColor).withValues(alpha: 0.3),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(RawStockfish.accentColor).withValues(alpha: theme.brightness == Brightness.dark ? 0.24 : 0.12),
                  theme.cardTheme.color ?? theme.colorScheme.surface,
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF4A6C80), Color(RawStockfish.accentColor)],
                          ),
                          boxShadow: [
                            BoxShadow(color: const Color(RawStockfish.accentColor).withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 5), spreadRadius: -4),
                          ],
                        ),
                        child: const Icon(Icons.memory_rounded, color: Colors.white, size: 23),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(RawStockfish.fullName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                            Text('“${RawStockfish.tagline}”', style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic, color: theme.colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      Pill(label: '$elo Elo', color: theme.colorScheme.primary),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(RawStockfish.description, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                  const SizedBox(height: 10),
                  const Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Pill(label: 'Top move only', color: Color(RawStockfish.accentColor)),
                      Pill(label: 'No opening book', color: Color(RawStockfish.accentColor)),
                      Pill(label: 'No blunders', color: Color(RawStockfish.accentColor)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: Text('Full strength', style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
                      Switch(
                        value: settings.strengthFull,
                        onChanged: (v) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(strengthFull: v)),
                      ),
                    ],
                  ),
                  if (!settings.strengthFull) ...[
                    Slider(
                      value: settings.strengthElo.clamp(StrengthSetting.minElo, StrengthSetting.maxElo).toDouble(),
                      min: StrengthSetting.minElo.toDouble(),
                      max: StrengthSetting.maxElo.toDouble(),
                      divisions: (StrengthSetting.maxElo - StrengthSetting.minElo) ~/ 10,
                      label: '${(settings.strengthElo / 10).round() * 10} Elo',
                      onChanged: (v) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(strengthElo: (v / 10).round() * 10)),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${StrengthSetting.minElo} · beginner', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        Text('${StrengthSetting.maxElo} · elite', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                  ] else
                    Text('Stockfish will search at full strength. Expect a tough game!', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 14),
                  Text('Thinking time', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SegmentedButton<EngineThinkPreset>(
                    segments: [
                      for (final preset in RawStockfish.thinkPresets)
                        ButtonSegment(value: preset, label: Text(preset.label)),
                    ],
                    selected: {_thinkPreset},
                    onSelectionChanged: (selection) => setState(() => _thinkPreset = selection.first),
                    showSelectedIcon: false,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_thinkPreset.description}. Battery saver caps engine thinking during the game.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            )
          else
            AppCard(
              borderColor: Color(bot.accentColor).withValues(alpha: 0.3),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(bot.accentColor).withValues(alpha: theme.brightness == Brightness.dark ? 0.24 : 0.12),
                  theme.cardTheme.color ?? theme.colorScheme.surface,
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(bot.accentColor), Color.lerp(Color(bot.accentColor), Colors.white, 0.24)!],
                      ),
                      boxShadow: [
                        BoxShadow(color: Color(bot.accentColor).withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 5), spreadRadius: -4),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(bot.name.characters.first, style: theme.textTheme.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(bot.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
                            Pill(label: bot.elo >= StrengthSetting.maxElo ? 'Full strength' : '${bot.elo} Elo', color: Color(bot.accentColor)),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text('“${bot.tagline}”', style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic, color: theme.colorScheme.onSurfaceVariant)),
                        const SizedBox(height: 8),
                        Text(bot.description, style: theme.textTheme.bodySmall?.copyWith(height: 1.35)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Pill(label: bot.blunderChance >= 0.1 ? 'Loves a swindle' : 'Rarely blunders', color: Color(bot.accentColor)),
                            Pill(label: bot.prefersChecks ? 'Hunts checks' : 'Positional', color: Color(bot.accentColor)),
                            Pill(label: bot.prefersBook ? 'Knows theory' : 'Off-book improviser', color: Color(bot.accentColor)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 18),

          const SectionHeader('Play as'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'white', label: Text('White'), icon: Icon(Icons.circle, color: Colors.white)),
              ButtonSegment(value: 'random', label: Text('Random'), icon: Icon(Icons.shuffle_rounded)),
              ButtonSegment(value: 'black', label: Text('Black'), icon: Icon(Icons.circle, color: Colors.black)),
            ],
            selected: {_colorChoice},
            onSelectionChanged: (selection) => setState(() => _colorChoice = selection.first),
            showSelectedIcon: false,
          ),
          const SizedBox(height: 18),

          const SectionHeader('Time control', subtitle: 'Takebacks are available in casual (no clock) games'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const [
              TimeControl.unlimited,
              TimeControl.blitz3_2,
              TimeControl.blitz5,
              TimeControl.rapid10,
              TimeControl.rapid15_10,
            ].map((tc) {
              final selected = _timeControl == tc;
              return ChoiceChip(
                label: Text(tc.isUnlimited ? 'Casual' : tc.label),
                avatar: Icon(tc.isUnlimited ? Icons.all_inclusive_rounded : Icons.timer_outlined, size: 16),
                selected: selected,
                showCheckmark: false,
                onSelected: (_) => setState(() => _timeControl = tc),
              );
            }).toList(),
          ),
          if (_timeControl.isUnlimited)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Casual games have no clock and allow takebacks. Rated bot games count toward your local rating either way.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
          const SizedBox(height: 18),

          const SectionHeader('Board & position'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Column(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(Icons.grid_on_rounded, color: theme.colorScheme.primary),
                  title: Text(_startFen == null ? 'Standard starting position' : 'Custom position'),
                  subtitle: Text(
                    _startFen ?? 'The normal 32-piece setup',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_startFen != null)
                        IconButton(
                          tooltip: 'Use standard position',
                          onPressed: () => setState(() => _startFen = null),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      TextButton(onPressed: _editFen, child: const Text('Edit FEN')),
                    ],
                  ),
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  secondary: Icon(Icons.visibility_off_outlined, color: theme.colorScheme.primary),
                  title: const Text('Blindfold'),
                  subtitle: const Text('Hide the pieces and play from memory'),
                  value: _blindfold,
                  onChanged: (v) => setState(() => _blindfold = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          const SectionHeader('Match preview'),
          AppCard(
            padding: const EdgeInsets.all(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                (bot == null ? const Color(RawStockfish.accentColor) : Color(bot.accentColor)).withValues(alpha: theme.brightness == Brightness.dark ? 0.2 : 0.09),
                theme.cardTheme.color ?? theme.colorScheme.surface,
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7)),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: theme.brightness == Brightness.dark ? 0.3 : 0.1), blurRadius: 12, offset: const Offset(0, 5), spreadRadius: -4),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: MiniBoard(
                    position: FenValidator.check(_startFen ?? Chess.initial.fen).position ?? Chess.initial,
                    theme: boardTheme,
                    pieceSet: pieceSet,
                    showCoordinates: false,
                    blindfold: _blindfold,
                    flipped: _colorChoice == 'black',
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(bot == null ? RawStockfish.fullName : bot.name, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(Icons.person_outline_rounded, size: 15, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'vs ${settings.playerName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Pill(
                            label: _timeControl.isUnlimited ? 'Casual · no clock' : _timeControl.label,
                            color: theme.colorScheme.primary,
                            icon: _timeControl.isUnlimited ? Icons.all_inclusive_rounded : Icons.timer_outlined,
                          ),
                          Pill(
                            label: switch (_colorChoice) {
                              'white' => 'White pieces',
                              'black' => 'Black pieces',
                              _ => 'Random colour',
                            },
                            color: const Color(0xFF2F6FD8),
                          ),
                          if (_startFen != null) const Pill(label: 'Custom FEN', color: Color(0xFF8E5AC8)),
                          if (_blindfold) const Pill(label: 'Blindfold', color: Color(0xFFD9343A)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: GradientButton(
              onPressed: _startGame,
              icon: Icons.play_arrow_rounded,
              label: 'Start game',
            ),
          ),
        ],
      ),
    );
  }
}

class _OpponentCard extends StatelessWidget {
  const _OpponentCard({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.selected,
    required this.onTap,
    this.badge,
    this.isEngine = false,
  });

  final String title;
  final String subtitle;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;
  final bool isEngine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final short = title.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join();
    final surface = theme.cardTheme.color ?? theme.colorScheme.surface;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: AnimatedScale(
        scale: selected ? 1.035 : 1,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              width: 116,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    color.withValues(alpha: selected ? (isDark ? 0.3 : 0.18) : (isDark ? 0.1 : 0.05)),
                    surface,
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: selected ? color : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                  width: selected ? 2 : 1,
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: color.withValues(alpha: isDark ? 0.3 : 0.22),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                          spreadRadius: -5,
                        ),
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [color, Color.lerp(color, Colors.white, 0.26)!],
                          ),
                          boxShadow: [
                            BoxShadow(color: color.withValues(alpha: 0.32), blurRadius: 10, offset: const Offset(0, 4), spreadRadius: -3),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: isEngine
                            ? const Icon(Icons.memory_rounded, color: Colors.white, size: 22)
                            : Text(short, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                      ),
                      if (badge != null)
                        Positioned(
                          right: -16,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: surface, width: 1.5),
                            ),
                            child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      if (selected)
                        Positioned(
                          right: -4,
                          bottom: -2,
                          child: Container(
                            width: 17,
                            height: 17,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                              border: Border.all(color: surface, width: 1.8),
                            ),
                            child: const Icon(Icons.check_rounded, size: 11, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                      color: selected ? (isDark ? Color.lerp(color, Colors.white, 0.42)! : color) : theme.colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
