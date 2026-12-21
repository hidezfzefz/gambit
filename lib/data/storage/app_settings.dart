import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/errors.dart';
import '../../domain/chess/chess_game.dart';
import '../../domain/engine/engine_types.dart';

/// Persistent user preferences. Immutable; use [copyWith].
class AppSettings {
  const AppSettings({
    this.themeMode = 'system',
    this.boardThemeId = 'walnut',
    this.pieceSetId = 'classic',
    this.soundPackId = 'wood',
    this.soundEnabled = true,
    this.hapticsEnabled = true,
    this.showCoordinates = true,
    this.showLegalMoves = true,
    this.showEvalBar = true,
    this.animatePieces = true,
    this.blindfold = false,
    this.confirmMoves = false,
    this.autoAnalyze = true,
    this.batterySaver = false,
    this.playerName = 'Player',
    this.strengthFull = false,
    this.strengthElo = 1600,
    this.threadsOverride = 0,
    this.hashOverrideMb = 0,
    this.reviewPreset = 'Balanced',
    this.defaultTimeControl = '600+0',
    this.lichessUsername = '',
    this.chesscomUsername = '',
    this.hintDepth = 14,
    this.autoPromoteToQueen = false,
    this.showThreatHints = true,
  });

  // Appearance.
  /// 'system', 'light' or 'dark'.
  final String themeMode;
  final String boardThemeId;
  final String pieceSetId;

  // Feedback.
  final String soundPackId;
  final bool soundEnabled;
  final bool hapticsEnabled;

  // Board.
  final bool showCoordinates;
  final bool showLegalMoves;
  final bool showEvalBar;
  final bool animatePieces;
  final bool blindfold;
  final bool confirmMoves;
  final bool autoAnalyze;
  final bool showThreatHints;

  // Engine.
  final bool batterySaver;

  /// 0 means "choose automatically from CPU count".
  final int threadsOverride;

  /// 0 means "choose automatically from CPU count".
  final int hashOverrideMb;
  final int hintDepth;

  // Play / training.
  final String playerName;
  final bool strengthFull;
  final int strengthElo;
  final String reviewPreset;
  final String defaultTimeControl;
  final bool autoPromoteToQueen;
  final String lichessUsername;
  final String chesscomUsername;

  StrengthSetting get strength =>
      strengthFull ? const StrengthSetting.full() : StrengthSetting.elo(strengthElo.clamp(StrengthSetting.minElo, StrengthSetting.maxElo));

  TimeControl get defaultTimeControlValue => TimeControl.parsePgn(defaultTimeControl) ?? TimeControl.rapid10;

  /// Builds an engine profile for this device using CPU count and overrides.
  EngineProfile engineProfile({int? cpuCount}) {
    final cores = cpuCount ?? 4;
    return EngineProfile.forDevice(
      cpuCount: cores,
      batterySaver: batterySaver,
      overrideThreads: threadsOverride > 0 ? threadsOverride : null,
      overrideHashMb: hashOverrideMb > 0 ? hashOverrideMb : null,
    );
  }

  AppSettings copyWith({
    String? themeMode,
    String? boardThemeId,
    String? pieceSetId,
    String? soundPackId,
    bool? soundEnabled,
    bool? hapticsEnabled,
    bool? showCoordinates,
    bool? showLegalMoves,
    bool? showEvalBar,
    bool? animatePieces,
    bool? blindfold,
    bool? confirmMoves,
    bool? autoAnalyze,
    bool? showThreatHints,
    bool? batterySaver,
    String? playerName,
    bool? strengthFull,
    int? strengthElo,
    int? threadsOverride,
    int? hashOverrideMb,
    String? reviewPreset,
    String? defaultTimeControl,
    String? lichessUsername,
    String? chesscomUsername,
    int? hintDepth,
    bool? autoPromoteToQueen,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        boardThemeId: boardThemeId ?? this.boardThemeId,
        pieceSetId: pieceSetId ?? this.pieceSetId,
        soundPackId: soundPackId ?? this.soundPackId,
        soundEnabled: soundEnabled ?? this.soundEnabled,
        hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
        showCoordinates: showCoordinates ?? this.showCoordinates,
        showLegalMoves: showLegalMoves ?? this.showLegalMoves,
        showEvalBar: showEvalBar ?? this.showEvalBar,
        animatePieces: animatePieces ?? this.animatePieces,
        blindfold: blindfold ?? this.blindfold,
        confirmMoves: confirmMoves ?? this.confirmMoves,
        autoAnalyze: autoAnalyze ?? this.autoAnalyze,
        showThreatHints: showThreatHints ?? this.showThreatHints,
        batterySaver: batterySaver ?? this.batterySaver,
        playerName: playerName ?? this.playerName,
        strengthFull: strengthFull ?? this.strengthFull,
        strengthElo: strengthElo ?? this.strengthElo,
        threadsOverride: threadsOverride ?? this.threadsOverride,
        hashOverrideMb: hashOverrideMb ?? this.hashOverrideMb,
        reviewPreset: reviewPreset ?? this.reviewPreset,
        defaultTimeControl: defaultTimeControl ?? this.defaultTimeControl,
        lichessUsername: lichessUsername ?? this.lichessUsername,
        chesscomUsername: chesscomUsername ?? this.chesscomUsername,
        hintDepth: hintDepth ?? this.hintDepth,
        autoPromoteToQueen: autoPromoteToQueen ?? this.autoPromoteToQueen,
      );

  Map<String, dynamic> toJson() => {
        'v': 1,
        'themeMode': themeMode,
        'boardThemeId': boardThemeId,
        'pieceSetId': pieceSetId,
        'soundPackId': soundPackId,
        'soundEnabled': soundEnabled,
        'hapticsEnabled': hapticsEnabled,
        'showCoordinates': showCoordinates,
        'showLegalMoves': showLegalMoves,
        'showEvalBar': showEvalBar,
        'animatePieces': animatePieces,
        'blindfold': blindfold,
        'confirmMoves': confirmMoves,
        'autoAnalyze': autoAnalyze,
        'showThreatHints': showThreatHints,
        'batterySaver': batterySaver,
        'playerName': playerName,
        'strengthFull': strengthFull,
        'strengthElo': strengthElo,
        'threadsOverride': threadsOverride,
        'hashOverrideMb': hashOverrideMb,
        'reviewPreset': reviewPreset,
        'defaultTimeControl': defaultTimeControl,
        'lichessUsername': lichessUsername,
        'chesscomUsername': chesscomUsername,
        'hintDepth': hintDepth,
        'autoPromoteToQueen': autoPromoteToQueen,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    const defaults = AppSettings();
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    int integer(String key, int fallback) => json[key] is num ? (json[key] as num).toInt() : fallback;
    String text(String key, String fallback) => json[key] is String ? json[key] as String : fallback;
    final elo = integer('strengthElo', defaults.strengthElo).clamp(StrengthSetting.minElo, StrengthSetting.maxElo);
    return AppSettings(
      themeMode: ['system', 'light', 'dark'].contains(json['themeMode']) ? json['themeMode'] as String : defaults.themeMode,
      boardThemeId: text('boardThemeId', defaults.boardThemeId),
      pieceSetId: text('pieceSetId', defaults.pieceSetId),
      soundPackId: text('soundPackId', defaults.soundPackId),
      soundEnabled: flag('soundEnabled', defaults.soundEnabled),
      hapticsEnabled: flag('hapticsEnabled', defaults.hapticsEnabled),
      showCoordinates: flag('showCoordinates', defaults.showCoordinates),
      showLegalMoves: flag('showLegalMoves', defaults.showLegalMoves),
      showEvalBar: flag('showEvalBar', defaults.showEvalBar),
      animatePieces: flag('animatePieces', defaults.animatePieces),
      blindfold: flag('blindfold', defaults.blindfold),
      confirmMoves: flag('confirmMoves', defaults.confirmMoves),
      autoAnalyze: flag('autoAnalyze', defaults.autoAnalyze),
      showThreatHints: flag('showThreatHints', defaults.showThreatHints),
      batterySaver: flag('batterySaver', defaults.batterySaver),
      playerName: text('playerName', defaults.playerName).trim().isEmpty ? defaults.playerName : text('playerName', defaults.playerName),
      strengthFull: flag('strengthFull', defaults.strengthFull),
      strengthElo: elo,
      threadsOverride: integer('threadsOverride', defaults.threadsOverride).clamp(0, EngineProfile.maxThreads),
      hashOverrideMb: integer('hashOverrideMb', defaults.hashOverrideMb).clamp(0, EngineProfile.maxHashMb),
      reviewPreset: text('reviewPreset', defaults.reviewPreset),
      defaultTimeControl: text('defaultTimeControl', defaults.defaultTimeControl),
      lichessUsername: text('lichessUsername', defaults.lichessUsername),
      chesscomUsername: text('chesscomUsername', defaults.chesscomUsername),
      hintDepth: integer('hintDepth', defaults.hintDepth).clamp(6, 24),
      autoPromoteToQueen: flag('autoPromoteToQueen', defaults.autoPromoteToQueen),
    );
  }
}

/// Minimal key-value abstraction so settings can be tested without platform
/// channels.
abstract interface class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

class SharedPrefsStore implements KeyValueStore {
  SharedPrefsStore([SharedPreferences? prefs]) : _prefs = prefs;

  SharedPreferences? _prefs;

  Future<SharedPreferences> _instance() async => _prefs ??= await SharedPreferences.getInstance();

  @override
  Future<String?> read(String key) async => (await _instance()).getString(key);

  @override
  Future<void> write(String key, String value) async {
    final ok = await (await _instance()).setString(key, value);
    if (!ok) throw const StorageException('Could not save settings.');
  }

  @override
  Future<void> remove(String key) async {
    await (await _instance()).remove(key);
  }
}

class MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

class SettingsRepository {
  SettingsRepository(this._store);

  final KeyValueStore _store;
  static const String _key = 'gambit.settings.v1';
  AppSettings? _cache;

  Future<AppSettings> load({bool force = false}) async {
    final cached = _cache;
    if (cached != null && !force) return cached;
    try {
      final raw = await _store.read(_key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final settings = AppSettings.fromJson(Map<String, dynamic>.from(decoded));
          _cache = settings;
          return settings;
        }
      }
    } catch (_) {
      // Corrupt or unavailable storage falls back to defaults; the next save
      // will overwrite the bad value.
    }
    const defaults = AppSettings();
    _cache = defaults;
    return defaults;
  }

  Future<void> save(AppSettings settings) async {
    _cache = settings;
    await _store.write(_key, jsonEncode(settings.toJson()));
  }

  Future<void> reset() async {
    _cache = const AppSettings();
    await _store.remove(_key);
  }
}
