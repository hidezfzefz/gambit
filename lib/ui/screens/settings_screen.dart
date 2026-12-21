import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage/app_settings.dart';
import '../../domain/engine/engine_types.dart';
import '../../providers/providers.dart';
import '../theme.dart';
import '../services/feedback_service.dart';
import '../widgets/common.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _name;
  late final TextEditingController _lichess;
  late final TextEditingController _chesscom;
  late final FocusNode _nameFocus;
  late final FocusNode _lichessFocus;
  late final FocusNode _chesscomFocus;
  double? _eloDraft;

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _name = TextEditingController(text: s.playerName);
    _lichess = TextEditingController(text: s.lichessUsername);
    _chesscom = TextEditingController(text: s.chesscomUsername);
    _nameFocus = FocusNode()..addListener(_saveTextsOnBlur);
    _lichessFocus = FocusNode()..addListener(_saveTextsOnBlur);
    _chesscomFocus = FocusNode()..addListener(_saveTextsOnBlur);
  }

  @override
  void dispose() {
    _name.dispose();
    _lichess.dispose();
    _chesscom.dispose();
    _nameFocus.dispose();
    _lichessFocus.dispose();
    _chesscomFocus.dispose();
    super.dispose();
  }

  void _saveTextsOnBlur() {
    if (_nameFocus.hasFocus || _lichessFocus.hasFocus || _chesscomFocus.hasFocus) return;
    _saveTexts();
  }

  void _saveTexts() {
    final name = _name.text.trim().isEmpty ? 'Player' : _name.text.trim();
    _save((s) => s.copyWith(
          playerName: name,
          lichessUsername: _lichess.text.trim(),
          chesscomUsername: _chesscom.text.trim(),
        ));
  }

  void _save(AppSettings Function(AppSettings) change) {
    ref.read(settingsProvider.notifier).update(change);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final engineStatus = ref.watch(engineStatusProvider);

    ref.listen<AppSettings>(settingsProvider, (previous, next) {
      if (!_nameFocus.hasFocus && _name.text != next.playerName) _name.text = next.playerName;
      if (!_lichessFocus.hasFocus && _lichess.text != next.lichessUsername) _lichess.text = next.lichessUsername;
      if (!_chesscomFocus.hasFocus && _chesscom.text != next.chesscomUsername) _chesscom.text = next.chesscomUsername;
    });

    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final elo = _eloDraft ?? settings.strengthElo.toDouble();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Insets.page, 4, Insets.page, 36),
        children: [
          const SectionHeader('Appearance', subtitle: 'Theme, board and pieces'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('App theme', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'system', label: Text('System'), icon: Icon(Icons.brightness_auto_rounded)),
                    ButtonSegment(value: 'light', label: Text('Light'), icon: Icon(Icons.light_mode_outlined)),
                    ButtonSegment(value: 'dark', label: Text('Dark'), icon: Icon(Icons.dark_mode_outlined)),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (selection) => _save((s) => s.copyWith(themeMode: selection.first)),
                  showSelectedIcon: false,
                ),
                const SizedBox(height: 18),
                Text('Board theme', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.86,
                  children: BoardTheme.all.map((t) {
                    final selected = t.id == settings.boardThemeId;
                    return _PickerTile(
                      label: t.name,
                      selected: selected,
                      onTap: () => _save((s) => s.copyWith(boardThemeId: t.id)),
                      child: MiniBoard(theme: t, pieceSet: pieceSet, showCoordinates: false),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 18),
                Text('Piece set', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Row(
                  children: PieceSetStyle.all.map((p) {
                    final selected = p.id == settings.pieceSetId;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _PickerTile(
                          label: p.name,
                          selected: selected,
                          compact: true,
                          onTap: () => _save((s) => s.copyWith(pieceSetId: p.id)),
                          child: MiniBoard(theme: boardTheme, pieceSet: p, showCoordinates: false),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                if (pieceSet.kind == PieceSetKind.letters)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Letters uses K Q R B N P discs instead of glyphs.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const SectionHeader('Sound & touch'),
          AppCard(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sound effects'),
                  subtitle: const Text('Move, capture, check and game-end sounds'),
                  value: settings.soundEnabled,
                  onChanged: (v) => _save((s) => s.copyWith(soundEnabled: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Haptics'),
                  subtitle: const Text('Gentle vibration on moves and errors'),
                  value: settings.hapticsEnabled,
                  onChanged: (v) => _save((s) => s.copyWith(hapticsEnabled: v)),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Sound pack', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: SoundPack.all.map((pack) {
                    final selected = pack.id == settings.soundPackId;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            _save((s) => s.copyWith(soundPackId: pack.id));
                            ref.read(feedbackProvider).preview(SoundEvent.move, pack: pack.id);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: selected ? theme.colorScheme.primaryContainer.withValues(alpha: 0.55) : null,
                              border: Border.all(color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant, width: selected ? 1.6 : 1),
                            ),
                            child: Column(
                              children: [
                                Icon(selected ? Icons.volume_up_rounded : Icons.volume_up_outlined, size: 20),
                                const SizedBox(height: 4),
                                Text(pack.name, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
                                Text(pack.description, textAlign: TextAlign.center, style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: theme.colorScheme.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const SectionHeader('Board & game', subtitle: 'Preferences saved automatically'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(
              children: [
                _SwitchRow('Show coordinates', 'Files and ranks on the board edge', settings.showCoordinates, (v) => _save((s) => s.copyWith(showCoordinates: v))),
                _SwitchRow('Show legal moves', 'Dots and capture rings for the selected piece', settings.showLegalMoves, (v) => _save((s) => s.copyWith(showLegalMoves: v))),
                _SwitchRow('Evaluation bar', 'Live Stockfish evaluation while you play', settings.showEvalBar, (v) => _save((s) => s.copyWith(showEvalBar: v))),
                _SwitchRow('Confirm moves', 'Ask before committing a move', settings.confirmMoves, (v) => _save((s) => s.copyWith(confirmMoves: v))),
                _SwitchRow('Auto-analyse finished games', 'Start game review as soon as the game ends', settings.autoAnalyze, (v) => _save((s) => s.copyWith(autoAnalyze: v))),
                _SwitchRow('Blindfold by default', 'Start new games with the pieces hidden', settings.blindfold, (v) => _save((s) => s.copyWith(blindfold: v))),
                _SwitchRow('Auto-promote to queen', 'Skip the promotion picker', settings.autoPromoteToQueen, (v) => _save((s) => s.copyWith(autoPromoteToQueen: v))),
                _SwitchRow('Piece animation & hints', 'Reserved for move hint suggestions', settings.showThreatHints, (v) => _save((s) => s.copyWith(showThreatHints: v))),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('Hint strength', style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
                          Pill(label: 'Depth ${settings.hintDepth}', color: theme.colorScheme.primary),
                        ],
                      ),
                      Slider(
                        value: settings.hintDepth.toDouble(),
                        min: 6,
                        max: 24,
                        divisions: 18,
                        label: '${settings.hintDepth}',
                        onChanged: (v) => _save((s) => s.copyWith(hintDepth: v.round())),
                      ),
                      Text('Hints use full Stockfish strength at this depth (3 per game).', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const SectionHeader('Player & engine strength'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _name,
                  focusNode: _nameFocus,
                  maxLength: 24,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Your name', counterText: ''),
                  onSubmitted: (_) => _saveTexts(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Full strength', style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                          Text('Turn off UCI_LimitStrength and let Stockfish play its best chess.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    Switch(
                      value: settings.strengthFull,
                      onChanged: (v) => _save((s) => s.copyWith(strengthFull: v)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (!settings.strengthFull) ...[
                  Row(
                    children: [
                      Text('Engine strength', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Pill(label: '${elo.round()} Elo', color: theme.colorScheme.primary, filled: true),
                    ],
                  ),
                  Slider(
                    value: elo.clamp(StrengthSetting.minElo.toDouble(), StrengthSetting.maxElo.toDouble()),
                    min: StrengthSetting.minElo.toDouble(),
                    max: StrengthSetting.maxElo.toDouble(),
                    divisions: (StrengthSetting.maxElo - StrengthSetting.minElo) ~/ 10,
                    label: '${(elo / 10).round() * 10}',
                    onChanged: (v) => setState(() => _eloDraft = v),
                    onChangeEnd: (v) {
                      setState(() => _eloDraft = null);
                      _save((s) => s.copyWith(strengthFull: false, strengthElo: (v / 10).round() * 10));
                    },
                  ),
                  Text(
                    'Maps to Stockfish UCI_Elo (${StrengthSetting.minElo}–${StrengthSetting.maxElo}). Used for "Custom Stockfish" and as the default when no bot is chosen.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Stockfish will use full strength. Bots still play at their own listed rating.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const SectionHeader('Engine health', subtitle: 'Battery, CPU and crash recovery'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      engineStatus.isUsable ? Icons.check_circle_rounded : (engineStatus == EngineStatus.failed ? Icons.error_rounded : Icons.hourglass_top_rounded),
                      color: engineStatus.isUsable ? const Color(0xFF2E8B57) : (engineStatus == EngineStatus.failed ? const Color(0xFFD9343A) : const Color(0xFFD9891A)),
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Stockfish 19: ${engineStatus.name}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
                    TextButton(
                      onPressed: () => ref.read(engineStatusProvider.notifier).restart(),
                      child: const Text('Restart'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _SwitchRow('Battery saver', 'Cap searches to short movetimes and low depth', settings.batterySaver, (v) => _save((s) => s.copyWith(batterySaver: v))),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: Text('Threads', style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
                    Text(settings.threadsOverride == 0 ? 'Auto' : '${settings.threadsOverride}', style: theme.textTheme.labelLarge),
                  ],
                ),
                Slider(
                  value: settings.threadsOverride.toDouble(),
                  min: 0,
                  max: EngineProfile.maxThreads.toDouble(),
                  divisions: EngineProfile.maxThreads,
                  label: settings.threadsOverride == 0 ? 'Auto' : '${settings.threadsOverride}',
                  onChanged: (v) => _save((s) => s.copyWith(threadsOverride: v.round())),
                ),
                Row(
                  children: [
                    Expanded(child: Text('Hash (MB)', style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
                    Text(settings.hashOverrideMb == 0 ? 'Auto' : '${settings.hashOverrideMb} MB', style: theme.textTheme.labelLarge),
                  ],
                ),
                Slider(
                  value: settings.hashOverrideMb.clamp(0, 512).toDouble(),
                  min: 0,
                  max: 512,
                  divisions: 16,
                  label: settings.hashOverrideMb == 0 ? 'Auto' : '${settings.hashOverrideMb} MB',
                  onChanged: (v) {
                    final stepped = v == 0 ? 0 : (v / 32).round() * 32;
                    _save((s) => s.copyWith(hashOverrideMb: stepped.clamp(0, 512)));
                  },
                ),
                Text(
                  'Auto uses a modest thread count and 32–128 MB of hash depending on CPU cores, which keeps phones cool. Changes apply before the next search.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final log = ref.read(engineProvider).recentLog;
                      showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Engine log'),
                          content: SizedBox(
                            width: double.maxFinite,
                            height: 320,
                            child: log.isEmpty
                                ? const Center(child: Text('No engine activity yet.'))
                                : SingleChildScrollView(
                                    reverse: true,
                                    child: SelectableText(log.reversed.take(60).join('\n'), style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                                  ),
                          ),
                          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
                        ),
                      );
                    },
                    icon: const Icon(Icons.terminal_rounded, size: 18),
                    label: const Text('View log'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const SectionHeader('Online import', subtitle: 'Saved usernames for Lichess and Chess.com'),
          AppCard(
            child: Column(
              children: [
                TextField(
                  controller: _lichess,
                  focusNode: _lichessFocus,
                  decoration: const InputDecoration(labelText: 'Lichess username', prefixIcon: Icon(Icons.public_rounded)),
                  onSubmitted: (_) => _saveTexts(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _chesscom,
                  focusNode: _chesscomFocus,
                  decoration: const InputDecoration(labelText: 'Chess.com username', prefixIcon: Icon(Icons.public_rounded)),
                  onSubmitted: (_) => _saveTexts(),
                ),
                const SizedBox(height: 8),
                Text('Only used when you tap Import online. Nothing is uploaded and no account is needed.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(height: 20),

          const SectionHeader('Data & about'),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.restart_alt_rounded),
                  title: const Text('Reset statistics'),
                  subtitle: const Text('Clears rating, streaks and charts. Games and puzzles are kept.'),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Reset statistics?'),
                        content: const Text('Your rating, streaks, accuracy history and opening stats will be cleared. This cannot be undone.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await ref.read(statsProvider.notifier).reset();
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Statistics reset.')));
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.settings_backup_restore_rounded),
                  title: const Text('Restore default settings'),
                  subtitle: const Text('Appearance, board, sound and engine preferences'),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Restore defaults?'),
                        content: const Text('All preferences return to their default values. Your games and stats are untouched.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Restore')),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await ref.read(settingsProvider.notifier).reset();
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Settings restored to defaults.')));
                    }
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('About Gambit'),
                  onTap: () => showAboutDialog(
                    context: context,
                    applicationName: 'Gambit',
                    applicationVersion: '1.0.0',
                    applicationLegalese: 'Offline chess powered by Stockfish 19 (GPLv3) and dartchess (MIT).\nStockfish is a trademark of the Stockfish project; Gambit is an independent app.',
                    children: [
                      const SizedBox(height: 8),
                      const Text('All features work without an account, ads or an internet connection. Online import only runs when you ask for it.'),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => showLicensePage(context: context, applicationName: 'Gambit', applicationVersion: '1.0.0'),
                        child: const Text('Open-source licences'),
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

class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.title, this.subtitle, this.value, this.onChanged);

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      title: Text(title),
      subtitle: Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({required this.label, required this.selected, required this.onTap, required this.child, this.compact = false});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? theme.colorScheme.primary : Colors.transparent, width: 2.5),
            ),
            padding: const EdgeInsets.all(1.5),
            child: ClipRRect(borderRadius: BorderRadius.circular(9), child: child),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) Icon(Icons.check_circle_rounded, size: 13, color: theme.colorScheme.primary),
              if (selected) const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(fontWeight: selected ? FontWeight.w800 : FontWeight.w500, color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
