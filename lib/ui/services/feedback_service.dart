import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import '../../data/storage/app_settings.dart';

/// Every sound in a pack (file names match `assets/sounds/<pack>/<name>.wav`).
enum SoundEvent {
  move,
  capture,
  castle,
  check,
  promote,
  illegal,
  gameEnd,
  select,
  notify;

  String get fileName => switch (this) {
        SoundEvent.move => 'move',
        SoundEvent.capture => 'capture',
        SoundEvent.castle => 'castle',
        SoundEvent.check => 'check',
        SoundEvent.promote => 'promote',
        SoundEvent.illegal => 'illegal',
        SoundEvent.gameEnd => 'game_end',
        SoundEvent.select => 'select',
        SoundEvent.notify => 'notify',
      };
}

/// Plays sound effects and haptics, respecting user settings.
///
/// All platform calls are best-effort: audio or haptics failing (for example
/// on a simulator without an audio device, or in widget tests) must never
/// interrupt a game.
class FeedbackService {
  FeedbackService({AudioPlayer? player}) : _player = player ?? AudioPlayer(playerId: 'gambit-sfx');

  final AudioPlayer _player;
  bool _soundReady = false;
  bool _disposed = false;

  Future<void> _ensureMode() async {
    if (_soundReady) return;
    try {
      await _player.setReleaseMode(ReleaseMode.stop);
      await _player.setPlayerMode(PlayerMode.lowLatency);
      _soundReady = true;
    } catch (_) {
      // Low-latency mode is unavailable on some platforms; ordinary playback
      // still works, so mark ready and continue.
      _soundReady = true;
    }
  }

  Future<void> _playSound(String pack, SoundEvent event) async {
    if (_disposed) return;
    try {
      await _ensureMode();
      await _player.stop();
      await _player.play(AssetSource('sounds/$pack/${event.fileName}.wav'), volume: 0.85);
    } catch (_) {
      // Never let feedback break gameplay.
    }
  }

  Future<void> _haptic(SoundEvent event) async {
    try {
      switch (event) {
        case SoundEvent.move:
        case SoundEvent.select:
          await HapticFeedback.selectionClick();
        case SoundEvent.capture:
        case SoundEvent.castle:
        case SoundEvent.promote:
        case SoundEvent.notify:
          await HapticFeedback.lightImpact();
        case SoundEvent.check:
          await HapticFeedback.mediumImpact();
        case SoundEvent.illegal:
          await HapticFeedback.heavyImpact();
        case SoundEvent.gameEnd:
          await HapticFeedback.mediumImpact();
      }
    } catch (_) {}
  }

  /// Plays [event] using the user's current feedback preferences.
  Future<void> play(SoundEvent event, AppSettings settings) async {
    if (settings.hapticsEnabled) await _haptic(event);
    if (settings.soundEnabled) await _playSound(settings.soundPackId, event);
  }

  /// Plays a move sound without haptics (used for previews and autoplay).
  Future<void> preview(SoundEvent event, {String pack = 'wood', double volume = 0.85}) async {
    if (_disposed) return;
    try {
      await _ensureMode();
      await _player.stop();
      await _player.play(AssetSource('sounds/$pack/${event.fileName}.wav'), volume: volume);
    } catch (_) {}
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _player.dispose();
    } catch (_) {}
  }
}

/// Picks the right sound for a played move.
SoundEvent soundForMove({
  required bool isCapture,
  required bool isCastle,
  required bool isCheck,
  required bool isPromotion,
  required bool isGameEnd,
}) {
  if (isGameEnd) return SoundEvent.gameEnd;
  if (isPromotion) return SoundEvent.promote;
  if (isCastle) return SoundEvent.castle;
  if (isCheck) return SoundEvent.check;
  if (isCapture) return SoundEvent.capture;
  return SoundEvent.move;
}
