import 'dart:io';

import 'package:flutter/services.dart';

/// Keeps only one primary media player active across app features.
class AudioPlaybackCoordinator {
  AudioPlaybackCoordinator._();

  static const MethodChannel _nativePlayback = MethodChannel(
    'q360education/novel_playback',
  );
  static const MethodChannel _iosMediaControls = MethodChannel(
    'q360education/media_controls',
  );
  static final Map<Object, Future<void> Function()> _stopCallbacks = {};
  static final Map<Object, Future<void> Function()> _pauseCallbacks = {};
  static final Map<Object, Future<void> Function()> _playCallbacks = {};
  static Object? _activeOwner;
  static bool _iosHandlerReady = false;
  static bool _activeIsPlaying = false;

  static Future<void> initialize() async {
    if (!Platform.isIOS || _iosHandlerReady) return;
    _iosHandlerReady = true;
    _iosMediaControls.setMethodCallHandler((call) async {
      final owner = _activeOwner;
      if (owner == null) return;
      switch (call.method) {
        case 'pause':
          _activeIsPlaying = false;
          await _pauseCallbacks[owner]?.call();
          break;
        case 'play':
          _activeIsPlaying = true;
          await _playCallbacks[owner]?.call();
          break;
        case 'stop':
          _activeIsPlaying = false;
          await _stopCallbacks[owner]?.call();
          break;
        case 'toggle':
          if (_activeIsPlaying) {
            _activeIsPlaying = false;
            await _pauseCallbacks[owner]?.call();
          } else {
            _activeIsPlaying = true;
            await _playCallbacks[owner]?.call();
          }
          break;
      }
    });
    try {
      await _iosMediaControls.invokeMethod<void>('configure');
    } on PlatformException {
      // Native lock screen controls are optional; keep in-app playback usable.
    } on MissingPluginException {
      // Native lock screen controls are unavailable on this build.
    }
  }

  static void register(
    Object owner, {
    required Future<void> Function() stop,
    Future<void> Function()? pause,
    Future<void> Function()? play,
  }) {
    _stopCallbacks[owner] = stop;
    if (pause != null) _pauseCallbacks[owner] = pause;
    if (play != null) _playCallbacks[owner] = play;
  }

  static void unregister(Object owner) {
    _stopCallbacks.remove(owner);
    _pauseCallbacks.remove(owner);
    _playCallbacks.remove(owner);
    if (identical(_activeOwner, owner)) {
      _activeOwner = null;
      if (Platform.isIOS) {
        _iosMediaControls.invokeMethod<void>('clear');
      }
    }
  }

  static bool isActiveOwner(Object owner) => identical(_activeOwner, owner);

  static Future<void> claim(Object owner) async {
    await initialize();
    final stops = _stopCallbacks.entries
        .where((entry) => !identical(entry.key, owner))
        .map((entry) => entry.value());
    await Future.wait(stops.map((stop) async {
      try {
        await stop;
      } catch (_) {}
    }));
    if (Platform.isIOS) {
      _activeIsPlaying = false;
      try {
        await _iosMediaControls.invokeMethod<void>('clear');
      } on PlatformException {
        // Lock screen metadata is best effort.
      } on MissingPluginException {
        // Lock screen metadata is unavailable on this build.
      }
    }
    _activeOwner = owner;
    if (Platform.isAndroid) {
      try {
        await _nativePlayback.invokeMethod<void>('stop');
      } on PlatformException {
        // The foreground service may not have been started in this session.
      } on MissingPluginException {
        // Native playback is unavailable on this build.
      }
    }
  }

  static Future<void> updateNowPlaying({
    required Object owner,
    required String title,
    required String artist,
    required Duration position,
    required Duration duration,
    required bool isPlaying,
  }) async {
    if (!Platform.isIOS || !isActiveOwner(owner)) return;
    _activeIsPlaying = isPlaying;
    await initialize();
    try {
      await _iosMediaControls.invokeMethod<void>('nowPlaying', {
        'title': title,
        'artist': artist,
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
        'isPlaying': isPlaying,
      });
    } on PlatformException {
      // Lock screen metadata is best effort; audio playback remains available.
    } on MissingPluginException {
      // Lock screen metadata is unavailable on this build.
    }
  }
}
