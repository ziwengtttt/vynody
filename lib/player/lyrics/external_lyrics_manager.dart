import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vynody/models/music_file.dart';
import 'package:vynody/player/audio/audio_riverpod.dart';
import 'package:vynody/player/lyrics/bilingual_lyrics_display.dart';
import 'package:vynody/player/lyrics/floating_lyrics_bridge.dart';
import 'package:vynody/player/lyrics/floating_lyrics_lifecycle.dart';
import 'package:vynody/player/lyrics/lyrics_controller_state.dart';
import 'package:vynody/player/lyrics/lyrics_riverpod.dart';
import 'package:vynody/player/settings/settings_service.dart';

/// Sends the current lyric to Android outputs:
/// - Flyme: status bar lyrics via the notification ticker.
/// - Other Android systems: Vynody's built-in floating lyric window.
/// - MacroDroid: optional lyric broadcasts.
///
/// On non-Flyme systems the floating window is switched between normal
/// application overlay and accessibility overlay by Shizuku. Clock commands are
/// executed directly through Shizuku, without MacroDroid broadcasts.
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
  bool _appTaskRemoved = false;
  bool _floatingAccessibilityEnabled = false;
  bool _accessibilityPreparing = false;
  bool _shizukuPermissionPrompted = false;

  int _lastActiveLineIndex = -1;
  String? _lastSongPath;
  bool? _lastStatusBarEnabled;
  bool? _lastFloatingEnabled;
  bool? _lastMacroEnabled;
  bool? _lastOnlyShowChinese;
  double? _lastFloatingFontSize;
  bool? _lastFloatingCompact;
  bool? _lastFloatingShowTranslation;
  double? _lastFloatingBackgroundOpacity;
  bool? _lastFloatingLocked;

  /// null while the native platform probe is still running.
  bool? _isFlyme;

  void _init() {
    WidgetsBinding.instance.addObserver(this);
    FloatingLyricsLifecycle.taskRemoved.addListener(_onTaskRemoved);

    final settings = ref.read(settingsServiceProvider);
    _lastStatusBarEnabled = settings.enableStatusBarLyrics;
    _lastFloatingEnabled = settings.enableFloatingLyrics;
    _lastMacroEnabled = settings.enableMacroDroidLyrics;
    _lastOnlyShowChinese = settings.onlyShowChineseLyrics;
    _lastFloatingFontSize = settings.floatingLyricsFontSize;
    _lastFloatingCompact = settings.floatingLyricsCompact;
    _lastFloatingShowTranslation = settings.floatingLyricsShowTranslation;
    _lastFloatingBackgroundOpacity = settings.floatingLyricsBackgroundOpacity;
    _lastFloatingLocked = settings.floatingLyricsLocked;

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
    final onlyShowChinese = settings.onlyShowChineseLyrics;
    final fontSize = settings.floatingLyricsFontSize;
    final compact = settings.floatingLyricsCompact;
    final showTranslation = settings.floatingLyricsShowTranslation;
    final backgroundOpacity = settings.floatingLyricsBackgroundOpacity;
    final locked = settings.floatingLyricsLocked;

    if (statusEnabled == _lastStatusBarEnabled &&
        floatingEnabled == _lastFloatingEnabled &&
        macroEnabled == _lastMacroEnabled &&
        onlyShowChinese == _lastOnlyShowChinese &&
        fontSize == _lastFloatingFontSize &&
        compact == _lastFloatingCompact &&
        showTranslation == _lastFloatingShowTranslation &&
        backgroundOpacity == _lastFloatingBackgroundOpacity &&
        locked == _lastFloatingLocked) {
      return;
    }

    if (floatingEnabled != _lastFloatingEnabled) {
      _shizukuPermissionPrompted = false;
    }

    _lastStatusBarEnabled = statusEnabled;
    _lastFloatingEnabled = floatingEnabled;
    _lastMacroEnabled = macroEnabled;
    _lastOnlyShowChinese = onlyShowChinese;
    _lastFloatingFontSize = fontSize;
    _lastFloatingCompact = compact;
    _lastFloatingShowTranslation = showTranslation;
    _lastFloatingBackgroundOpacity = backgroundOpacity;
    _lastFloatingLocked = locked;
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
    _appTaskRemoved = true;
    _shizukuPermissionPrompted = false;
    unawaited(_handleTaskRemoved());
  }

  Future<void> _handleTaskRemoved() async {
    await _restoreFloatingClockIfNeeded();
    await _releaseFloatingAccessibilityIfNeeded(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      if (_appTaskRemoved) {
        _appTaskRemoved = false;
        _shizukuPermissionPrompted = false;
      }
      _sync(force: true);
    }
  }

  void _sync({bool force = false}) {
    if (_disposed) return;
    unawaited(_syncAsync(force: force));
  }

  Future<void> _prepareFloatingAccessibility() async {
    if (_accessibilityPreparing || _floatingAccessibilityEnabled) return;
    _accessibilityPreparing = true;
    try {
      final settings = ref.read(settingsServiceProvider);
      if (!settings.enableFloatingLyrics || _isFlyme != false) return;
      if (_appTaskRemoved) return;
      if (!await FloatingLyricsBridge.hasOverlayPermission()) return;
      if (!await FloatingLyricsBridge.isShizukuAvailable()) return;

      var authorized = await FloatingLyricsBridge.isShizukuAuthorized();
      if (!authorized) {
        if (_shizukuPermissionPrompted) return;
        _shizukuPermissionPrompted = true;
        authorized = await FloatingLyricsBridge.requestShizukuPermission();
        if (!authorized) return;
      }
      final enabled =
          await FloatingLyricsBridge.setFloatingAccessibility(true);
      if (enabled && !_disposed) {
        _floatingAccessibilityEnabled = true;
        if (_floatingActive) {
          await _hideFloatingClockIfNeeded();
        }
      }
    } finally {
      _accessibilityPreparing = false;
    }
  }

  Future<void> _releaseFloatingAccessibilityIfNeeded({
    bool force = false,
  }) async {
    if (!force && !_floatingAccessibilityEnabled) return;
    _floatingAccessibilityEnabled = false;
    await FloatingLyricsBridge.setFloatingAccessibility(false);
  }

  Future<void> _syncAsync({required bool force}) async {
    if (_disposed || _appTaskRemoved) return;
    final settings = ref.read(settingsServiceProvider);
    final isFlyme = _isFlyme ?? true;
    final statusEnabled = settings.enableStatusBarLyrics && isFlyme;
    final floatingEnabled = settings.enableFloatingLyrics && !isFlyme;
    final macroEnabled = settings.enableMacroDroidLyrics;

    if (floatingEnabled) {
      unawaited(_prepareFloatingAccessibility());
    }

    if (!statusEnabled) {
      await _clearStatusBarIfNeeded();
    }
    if (!macroEnabled) {
      await _clearMacroDroidIfNeeded();
    }
    if (!floatingEnabled) {
      await _clearFloatingIfNeeded();
      await _restoreFloatingClockIfNeeded();
      await _releaseFloatingAccessibilityIfNeeded();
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

    final resolved = BilingualLyricsDisplay.resolve(
      original: line.text,
      translation: translation,
      lyrics: baseLyrics,
      originalIndex: activeIndex,
      chineseOnly: settings.onlyShowChineseLyrics,
    );
    final lyric = resolved.text.trim();
    final resolvedTranslation = resolved.translation.trim();

    if (lyric.isEmpty) {
      await _clearStatusBarIfNeeded();
      await _clearMacroDroidIfNeeded();
      if (floatingEnabled) {
        await _showFloating('♪', '', isPlaying, settings);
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
        'translation': resolvedTranslation,
      });
      _macroActive = true;
    } else {
      await _clearMacroDroidIfNeeded();
    }

    if (floatingEnabled) {
      final floatingTranslation =
          settings.floatingLyricsShowTranslation &&
              !settings.floatingLyricsCompact
          ? resolvedTranslation
          : '';
      await _showFloating(lyric, floatingTranslation, isPlaying, settings);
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
    SettingsService settings,
  ) async {
    final shown = await _invokeBool('updateFloatingLyric', {
      'text': lyric,
      'translation': translation,
      'isPlaying': isPlaying,
      'fontSize': settings.floatingLyricsFontSize,
      'compact': settings.floatingLyricsCompact,
      'backgroundAlpha': settings.floatingLyricsBackgroundOpacity,
      'locked': settings.floatingLyricsLocked,
    });
    if (!shown) return;
    _floatingActive = true;
    if (_floatingAccessibilityEnabled && !_floatingClockHidden) {
      await _hideFloatingClockIfNeeded();
    }
  }

  Future<void> _hideFloatingClockIfNeeded() async {
    if (_floatingClockHidden) return;
    final ok = await FloatingLyricsBridge.setStatusBarClockHidden(true);
    if (ok) {
      _floatingClockHidden = true;
    }
  }

  Future<void> _restoreFloatingClockIfNeeded() async {
    if (!_floatingClockHidden) return;
    final ok = await FloatingLyricsBridge.setStatusBarClockHidden(false);
    if (ok) {
      _floatingClockHidden = false;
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
    await _releaseFloatingAccessibilityIfNeeded(force: true);
  }
}
