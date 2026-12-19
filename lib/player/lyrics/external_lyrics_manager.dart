import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vynody/models/music_file.dart';
import 'package:vynody/player/audio/audio_riverpod.dart';
import 'package:vynody/player/lyrics/floating_lyrics_bridge.dart';
import 'package:vynody/player/lyrics/floating_lyrics_lifecycle.dart';
import 'package:vynody/player/lyrics/lyrics_controller_state.dart';
import 'package:vynody/player/lyrics/lyrics_riverpod.dart';
import 'package:vynody/player/settings/settings_service.dart';

/// Sends the current lyric to Android outputs:
/// - Flyme: status bar lyrics via the notification ticker.
/// - Other Android systems: Vynody's built-in floating lyric window.
/// - MacroDroid: optional lyric broadcasts and floating-window clock commands.
///
/// The active line calculation mirrors DesktopLyricsManager so all outputs
/// stay in sync with the in-app lyrics panel.
class ExternalLyricsManager with WidgetsBindingObserver {
  ExternalLyricsManager(this.ref) {
    if (!Platform.isAndroid) return;
    _init();
  }

  static const MethodChannel _channel = MethodChannel(
    'app.vynody.player/status_bar_lyrics',
  );

  final Ref ref;

  ProviderSubscription<SettingsService>? _settingsSub;
  ProviderSubscription<bool>? _isPlayingSub;
  ProviderSubscription<MusicFile?>? _musicSub;
  ProviderSubscription<LyricsControllerState>? _lyricsSub;

  Duration _currentPosition = Duration.zero;
  bool _hasPosition = false;
  bool _disposed = false;
  bool _statusBarShown = false;
  bool _floatingActive = false;
  bool _floatingClockHidden = false;
  bool _macroActive = false;

  int _lastActiveLineIndex = -1;
  String? _lastSongPath;
  bool? _lastStatusBarEnabled;
  bool? _lastFloatingEnabled;
  bool? _lastMacroEnabled;

  /// null while the native platform probe is still running.
  bool? _isFlyme;

  void _init() {
    WidgetsBinding.instance.addObserver(this);
    FloatingLyricsLifecycle.taskRemoved.addListener(_onTaskRemoved);

    final settings = ref.read(settingsServiceProvider);
    _lastStatusBarEnabled = settings.enableStatusBarLyrics;
    _lastFloatingEnabled = settings.enableFloatingLyrics;
    _lastMacroEnabled = settings.enableMacroDroidLyrics;

    final audio = ref.read(audioServiceProvider);
    audio.addPositionListener(_onPositionChanged);

    _settingsSub = ref.listen<SettingsService>(
      settingsServiceProvider,
      (_, next) => _onSettingsChanged(next),
    );
    _isPlayingSub = ref.listen<bool>(
      audioIsPlayingProvider,
      (_, _) => _sync(force: true),
    );
    _musicSub = ref.listen<MusicFile?>(
      audioCurrentMusicProvider,
      (_, _) {
        _lastSongPath = null;
        _lastActiveLineIndex = -1;
        _sync(force: true);
      },
    );
    _lyricsSub = ref.listen<LyricsControllerState>(
      lyricsControllerProvider,
      (_, _) => _sync(force: true),
    );

    unawaited(_detectPlatform());
    _sync(force: true);
  }

  Future<void> _detectPlatform() async {
    final isFlyme = await FloatingLyricsBridge.isFlymeDevice();
    if (_disposed) return;
    _isFlyme = isFlyme;
    _sync(force: true);
  }

  void _onSettingsChanged(SettingsService settings) {
    final statusEnabled = settings.enableStatusBarLyrics;
    final floatingEnabled = settings.enableFloatingLyrics;
    final macroEnabled = settings.enableMacroDroidLyrics;
    if (statusEnabled == _lastStatusBarEnabled &&
        floatingEnabled == _lastFloatingEnabled &&
        macroEnabled == _lastMacroEnabled) {
      return;
    }
    _lastStatusBarEnabled = statusEnabled;
    _lastFloatingEnabled = floatingEnabled;
    _lastMacroEnabled = macroEnabled;
    _sync(force: true);
  }

  void _onPositionChanged(Duration position) {
    _currentPosition = position;
    _hasPosition = true;
    if (!ref.read(audioIsPlayingProvider)) return;
    _sync();
  }

  void _onTaskRemoved() {
    if (_disposed) return;
    unawaited(_restoreFloatingClockIfNeeded());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      _sync(force: true);
    }
  }

  void _sync({bool force = false}) {
    if (_disposed) return;
    unawaited(_syncAsync(force: force));
  }

  Future<void> _syncAsync({required bool force}) async {
    final settings = ref.read(settingsServiceProvider);
    // Preserve the Flyme status bar path while the native probe is in flight.
    final isFlyme = _isFlyme ?? true;
    final statusEnabled = settings.enableStatusBarLyrics && isFlyme;
    final floatingEnabled = settings.enableFloatingLyrics && !isFlyme;
    final macroEnabled = settings.enableMacroDroidLyrics;

    if (!statusEnabled) {
      await _clearStatusBarIfNeeded();
    }
    if (!macroEnabled) {
      await _clearMacroDroidIfNeeded();
    }
    if (!floatingEnabled) {
      await _clearFloatingIfNeeded();
      await _restoreFloatingClockIfNeeded();
    }
    if (!statusEnabled && !macroEnabled && !floatingEnabled) {
      _lastActiveLineIndex = -1;
      return;
    }

    final currentMusic = ref.read(audioCurrentMusicProvider);
    if (currentMusic == null) {
      await _clearOutputs();
      _lastActiveLineIndex = -1;
      return;
    }

    final isPlaying = ref.read(audioIsPlayingProvider);
    final lyricsState = ref.read(lyricsControllerProvider);
    final lyricsController = ref.read(lyricsControllerProvider.notifier);
    final baseLyrics =
        lyricsController.currentLyricsForCurrentSong() ?? currentMusic.lyrics;
    final lines = lyricsState.currentLyricsLines.isNotEmpty
        ? lyricsState.currentLyricsLines
        : (baseLyrics?.syncedLines ?? const []);

    if (lines.isEmpty) {
      await _clearOutputs();
      _lastActiveLineIndex = -1;
      if (!lyricsState.hasLyrics && !lyricsState.isLyricsLoading) {
        ref.read(audioServiceProvider).ensureLyricsLoadedForCurrentSong();
      }
      return;
    }

    final position = _hasPosition
        ? _currentPosition
        : ref.read(audioPositionProvider);
    final offsetMs = baseLyrics?.timelineOffset.inMilliseconds ?? 0;
    final currentMs = position.inMilliseconds - offsetMs;

    var activeIndex = -1;
    for (var i = 0; i < lines.length; i++) {
      if (currentMs >= lines[i].timestamp.inMilliseconds) {
        activeIndex = i;
      } else {
        break;
      }
    }
    if (activeIndex < 0) activeIndex = 0;

    if (!force &&
        activeIndex == _lastActiveLineIndex &&
        currentMusic.path == _lastSongPath) {
      return;
    }

    final line = lines[activeIndex];
    final lyric = line.text.trim();
    final title = currentMusic.displayName;
    final artist = currentMusic.artist?.trim() ?? '';
    final titleArtist = artist.isEmpty ? title : '$title - $artist';

    var translation = '';
    if (baseLyrics != null) {
      final language = lyricsController.effectiveTranslationLanguageFor(
        baseLyrics,
      );
      if (language.isNotEmpty) {
        translation = baseLyrics
            .translatedLineAt(activeIndex, language)
            .trim();
      }
    }

    if (lyric.isEmpty) {
      await _clearStatusBarIfNeeded();
      await _clearMacroDroidIfNeeded();
      if (floatingEnabled) {
        await _showFloating('♪', translation, isPlaying);
      } else {
        await _clearFloatingIfNeeded();
      }
      _lastActiveLineIndex = activeIndex;
      _lastSongPath = currentMusic.path;
      return;
    }

    if (statusEnabled && isPlaying) {
      final ok = await _invokeBool(
        'updateStatusBarLyric',
        {'text': lyric, 'title': titleArtist},
      );
      _statusBarShown = ok;
    } else {
      await _clearStatusBarIfNeeded();
    }

    if (macroEnabled && isPlaying) {
      await _invokeVoid('sendLyricBroadcast', {
        'lyric': lyric,
        'title': title,
        'artist': artist,
        'isPlaying': '1',
        'lineIndex': activeIndex.toString(),
        'positionMs': position.inMilliseconds.toString(),
        'translation': translation,
      });
      _macroActive = true;
    } else {
      await _clearMacroDroidIfNeeded();
    }

    if (floatingEnabled) {
      await _showFloating(lyric, translation, isPlaying);
    } else {
      await _clearFloatingIfNeeded();
    }

    _lastActiveLineIndex = activeIndex;
    _lastSongPath = currentMusic.path;
  }

  Future<void> _showFloating(
    String lyric,
    String translation,
    bool isPlaying,
  ) async {
    final shown = await _invokeBool('updateFloatingLyric', {
      'text': lyric,
      'translation': translation,
      'isPlaying': isPlaying,
    });
    if (!shown) return;
    _floatingActive = true;
    if (!_floatingClockHidden) {
      _floatingClockHidden = true;
      await _invokeVoid('sendFloatingClockHideBroadcast');
    }
  }

  Future<void> _clearStatusBarIfNeeded() async {
    if (!_statusBarShown) return;
    await _invokeVoid('clearStatusBarLyric');
    _statusBarShown = false;
  }

  Future<void> _clearFloatingIfNeeded() async {
    if (!_floatingActive) return;
    await _invokeVoid('hideFloatingLyric');
    _floatingActive = false;
  }

  Future<void> _restoreFloatingClockIfNeeded() async {
    if (!_floatingClockHidden) return;
    _floatingClockHidden = false;
    await _invokeVoid('sendFloatingClockShowBroadcast');
  }

  Future<void> _clearMacroDroidIfNeeded() async {
    if (!_macroActive) return;
    await _invokeVoid('sendLyricClearBroadcast');
    _macroActive = false;
  }

  Future<void> _clearOutputs() async {
    await _clearStatusBarIfNeeded();
    await _clearFloatingIfNeeded();
    await _clearMacroDroidIfNeeded();
  }

  Future<bool> _invokeBool(String method, Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _invokeVoid(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
    } on PlatformException {
    } catch (_) {
    }
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    FloatingLyricsLifecycle.taskRemoved.removeListener(_onTaskRemoved);
    _settingsSub?.close();
    _isPlayingSub?.close();
    _musicSub?.close();
    _lyricsSub?.close();
    try {
      ref.read(audioServiceProvider).removePositionListener(_onPositionChanged);
    } catch (_) {
    }
    if (Platform.isAndroid) {
      unawaited(_disposeAndroidOutputs());
    }
  }

  Future<void> _disposeAndroidOutputs() async {
    await _clearOutputs();
    await _restoreFloatingClockIfNeeded();
  }
}
