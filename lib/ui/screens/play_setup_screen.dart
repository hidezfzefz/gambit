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

  /// Bots ordered from gentlest to strongest so beginners can pick from the left.
  static final List<BotPersonality> _botsByStrength = [...BotPersonality.all]..sort((a, b) => a.elo.compareTo(b.elo));

  static String _levelFor(int elo) {
    if (elo >= StrengthSetting.maxElo) return 'Expert · Full';
    if (elo <= 1500) return 'Beginner · $elo';
    if (elo <= 1700) return 'Casual · $elo';
    if (elo <= 2000) return 'Intermediate · $elo';
    if (elo <= 2400) return 'Advanced · $elo';
    return 'Expert · $elo';
  }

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
                Text(
                  'The position is validated before it can be used, so Stockfish never sees an illegal FEN.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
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
    final opponentName = bot?.name ?? RawStockfish.fullName;
    final moreOptionsSummary = [
      if (_startFen != null) 'Custom position',
      if (_blindfold) 'Blindfold',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('New game'),
        automaticallyImplyLeading: false,
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(Insets.page, 8, Insets.page, 10),
        child: GradientButton(
          onPressed: _startGame,
          icon: Icons.play_arrow_rounded,
          label: 'Start game',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 24),
        children: [
          const SectionHeader('Opponent', subtitle: 'Who do you want to play?'),
          SizedBox(
            height: 108,
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(vertical: 2),
              children: [
                _OpponentCard(
                  title: RawStockfish.name,
                  subtitle: settings.strengthFull ? 'Engine · Full' : 'Engine · ${settings.strengthElo}',
                  selected: _botId == null,
                  isEngine: true,
                  onTap: () => setState(() => _botId = null),
                ),
                ..._botsByStrength.map((b) => _OpponentCard(
                      title: b.name,
                      subtitle: _levelFor(b.elo),
                      selected: _botId == b.id,
                      onTap: () => setState(() => _botId = b.id),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  'New to chess? Reckless Rita and Gambit Gus are the friendliest opponents.',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _botId = _botsByStrength.first.id),
                child: const Text('Pick Rita'),
              ),
            ],
          ),
          const SizedBox(height: 6),

          if (bot == null)
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerLow, shape: BoxShape.circle),
                        child: Icon(Icons.memory_rounded, color: theme.colorScheme.primary, size: 22),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(RawStockfish.fullName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                            Text(
                              'The bare engine — no persona, no book',
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(RawStockfish.description, style: theme.textTheme.bodySmall?.copyWith(height: 1.4)),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Full strength', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    subtitle: Text('Let Stockfish search at maximum strength', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    value: settings.strengthFull,
                    onChanged: (v) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(strengthFull: v)),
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
                    Text('Full strength plays the strongest moves. Expect a tough game!', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 10),
                  Text('Thinking time', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  SegmentedButton<EngineThinkPreset>(
                    segments: [
                      for (final preset in RawStockfish.thinkPresets) ButtonSegment(value: preset, label: Text(preset.label)),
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
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      bot.name.characters.first,
                      style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(bot.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 1),
                        Text(
                          '${_levelFor(bot.elo).split(' · ').first}${bot.elo >= StrengthSetting.maxElo ? ' · Full strength' : ''} · “${bot.tagline}”',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontStyle: FontStyle.italic),
                        ),
                        const SizedBox(height: 6),
                        Text(bot.description, style: theme.textTheme.bodySmall?.copyWith(height: 1.4)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),

          const SectionHeader('Play as'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'white', label: Text('White')),
              ButtonSegment(value: 'random', label: Text('Random')),
              ButtonSegment(value: 'black', label: Text('Black')),
            ],
            selected: {_colorChoice},
            onSelectionChanged: (selection) => setState(() => _colorChoice = selection.first),
            showSelectedIcon: false,
          ),
          const SizedBox(height: 14),

          const SectionHeader('Time control', subtitle: 'Casual games have no clock and allow takebacks'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tc in const [
                TimeControl.unlimited,
                TimeControl.blitz3_2,
                TimeControl.blitz5,
                TimeControl.rapid10,
                TimeControl.rapid15_10,
              ])
                ChoiceChip(
                  label: Text(tc.isUnlimited ? 'Casual' : tc.label),
                  selected: _timeControl == tc,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _timeControl = tc),
                ),
            ],
          ),
          if (_timeControl.isUnlimited)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No clock — take your time and use takebacks whenever you like. Games still count toward your local rating.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          const SizedBox(height: 14),

          AppCard(
            padding: EdgeInsets.zero,
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: EdgeInsets.zero,
                leading: Icon(Icons.tune_rounded, color: theme.colorScheme.onSurfaceVariant),
                title: Text('More options', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  moreOptionsSummary.isEmpty ? 'Custom starting position, blindfold' : moreOptionsSummary.join(' · '),
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    title: Text(_startFen == null ? 'Standard starting position' : 'Custom starting position'),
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
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    title: const Text('Blindfold'),
                    subtitle: const Text('Hide the pieces and play from memory'),
                    value: _blindfold,
                    onChanged: (v) => setState(() => _blindfold = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          const SectionHeader('Match preview'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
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
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'You play ${switch (_colorChoice) { 'white' => 'White', 'black' => 'Black', _ => 'a random colour' }}',
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text('vs $opponentName', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Text(
                        [
                          _timeControl.isUnlimited ? 'Casual · no clock' : _timeControl.label,
                          if (_startFen != null) 'Custom position',
                          if (_blindfold) 'Blindfold',
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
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

class _OpponentCard extends StatelessWidget {
  const _OpponentCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.isEngine = false,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final bool isEngine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final short = title.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? theme.colorScheme.primaryContainer : theme.cardTheme.color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 104,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: selected
                              ? theme.colorScheme.primary.withValues(alpha: 0.14)
                              : theme.colorScheme.surfaceContainerLow,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: isEngine
                            ? Icon(Icons.memory_rounded, color: selected ? theme.colorScheme.onPrimaryContainer : theme.colorScheme.onSurfaceVariant, size: 19)
                            : Text(short, style: theme.textTheme.labelLarge?.copyWith(color: selected ? theme.colorScheme.onPrimaryContainer : theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                      if (selected)
                        Positioned(
                          right: -3,
                          top: -3,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: selected ? theme.colorScheme.primaryContainer : theme.cardTheme.color ?? Colors.white, width: 1.6),
                            ),
                            child: Icon(Icons.check_rounded, size: 10, color: theme.colorScheme.onPrimary),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                      color: selected ? theme.colorScheme.onPrimaryContainer : theme.colorScheme.onSurface,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      color: selected ? theme.colorScheme.onPrimaryContainer.withValues(alpha: 0.8) : theme.colorScheme.onSurfaceVariant,
                    ),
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
