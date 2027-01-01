import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

class AudioHapticHelper {
  static bool hapticsEnabled = true;
  static bool sfxEnabled = false;

  static const List<String> _arrowWhooshAssets = [
    'sfx/arrow_whoosh_1.wav',
    'sfx/arrow_whoosh_bright.wav',
    'sfx/arrow_whoosh_deep.wav',
    'sfx/arrow_whoosh_makoto.wav',
    'sfx/arrow_whoosh_soft.wav',
    'sfx/arrow_whoosh_airy.wav',
  ];
  static const String _levelClearAsset = 'sfx/level_clear.wav';
  static const String _pathBlockedAsset = 'sfx/path_blocked.wav';
  static const int _playersPerVariant = 2;
  static final List<List<AudioPlayer>> _whooshPools = [];
  static final List<int> _poolIndices = [];
  static AudioPlayer? _levelClearPlayer;
  static AudioPlayer? _pathBlockedPlayer;
  static Future<void>? _poolInit;
  static int _generation = 0;
  static final Random _rng = Random();
  static int _lastVariant = -1;

  static void init() {}

  static Future<AudioPlayer> _createPlayer(String asset) async {
    final player = AudioPlayer();
    await player.setPlayerMode(PlayerMode.lowLatency);
    await player.setReleaseMode(ReleaseMode.stop);
    await player.setSource(AssetSource(asset));
    return player;
  }

  static Future<void> _disposePlayer(AudioPlayer? player) async {
    if (player == null) return;
    try {
      await player.release();
      await player.dispose();
    } catch (_) {}
  }

  static Future<void> _ensurePool(int gen) {
    return _poolInit ??= () async {
      final pools = <List<AudioPlayer>>[];
      final indices = <int>[];
      AudioPlayer? levelClear;
      AudioPlayer? pathBlocked;
      try {
        for (final asset in _arrowWhooshAssets) {
          final players = <AudioPlayer>[];
          for (int i = 0; i < _playersPerVariant; i++) {
            players.add(await _createPlayer(asset));
          }
          pools.add(players);
          indices.add(0);
        }
        levelClear = await _createPlayer(_levelClearAsset);
        pathBlocked = await _createPlayer(_pathBlockedAsset);
        if (gen != _generation || !sfxEnabled) {
          for (final group in pools) {
            for (final player in group) {
              await _disposePlayer(player);
            }
          }
          await _disposePlayer(levelClear);
          await _disposePlayer(pathBlocked);
          return;
        }
        _whooshPools
          ..clear()
          ..addAll(pools);
        _poolIndices
          ..clear()
          ..addAll(indices);
        _levelClearPlayer = levelClear;
        _pathBlockedPlayer = pathBlocked;
      } catch (_) {
        for (final group in pools) {
          for (final player in group) {
            await _disposePlayer(player);
          }
        }
        await _disposePlayer(levelClear);
        await _disposePlayer(pathBlocked);
        if (gen == _generation) {
          _poolInit = null;
        }
        rethrow;
      }
    }();
  }

  static Future<void> dispose() async {
    _generation++;
    final pending = _poolInit;
    _poolInit = null;
    final existing = List<List<AudioPlayer>>.from(_whooshPools);
    final levelClear = _levelClearPlayer;
    final pathBlocked = _pathBlockedPlayer;
    _whooshPools.clear();
    _poolIndices.clear();
    _levelClearPlayer = null;
    _pathBlockedPlayer = null;
    _lastVariant = -1;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
    }
    for (final group in existing) {
      for (final player in group) {
        await _disposePlayer(player);
      }
    }
    await _disposePlayer(levelClear);
    await _disposePlayer(pathBlocked);
  }

  static Future<void> _playOneShot(AudioPlayer? Function() pick, double volume) async {
    if (!sfxEnabled) return;
    final gen = _generation;
    try {
      if (_whooshPools.isEmpty) {
        await _ensurePool(gen);
      }
      if (gen != _generation || !sfxEnabled) return;
      final player = pick();
      if (player == null) return;
      await player.setVolume(volume);
      await player.stop();
      if (gen != _generation || !sfxEnabled) return;
      await player.resume();
    } catch (_) {}
  }

  static Future<void> _playArrowWhoosh() async {
    final volume = 0.78 + _rng.nextDouble() * 0.14;
    await _playOneShot(() {
      if (_whooshPools.isEmpty) return null;
      int variant = _rng.nextInt(_whooshPools.length);
      if (variant == _lastVariant && _whooshPools.length > 1) {
        variant = (variant + 1) % _whooshPools.length;
      }
      _lastVariant = variant;
      final group = _whooshPools[variant];
      final idx = _poolIndices[variant];
      _poolIndices[variant] = (idx + 1) % group.length;
      return group[idx];
    }, volume);
  }

  static Future<void> playClick() async {
    if (hapticsEnabled) {
      await HapticFeedback.selectionClick();
    }
  }

  static Future<void> playSuccess({int combo = 1, bool isLast = false}) async {
    if (sfxEnabled) {
      if (isLast) {
        _playOneShot(() => _levelClearPlayer, 0.85);
      } else {
        _playArrowWhoosh();
      }
    }
    if (!hapticsEnabled) return;
    if (isLast) {
      await HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 120), () => HapticFeedback.mediumImpact());
    } else if (combo >= 4) {
      await HapticFeedback.heavyImpact();
    } else if (combo >= 2) {
      await HapticFeedback.mediumImpact();
    } else {
      await HapticFeedback.lightImpact();
    }
  }

  static Future<void> playFailure() async {
    if (sfxEnabled) {
      _playOneShot(() => _pathBlockedPlayer, 0.78);
    }
    if (hapticsEnabled) {
      await HapticFeedback.vibrate();
    }
  }
}
