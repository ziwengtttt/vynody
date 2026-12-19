import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android bridge for the built-in floating lyrics window.
///
/// The same native channel also exposes the Flyme status bar lyric path, so
/// both routes remain coordinated on one platform channel.
class FloatingLyricsBridge {
  static const MethodChannel _channel = MethodChannel(
    'app.vynody.player/status_bar_lyrics',
  );

  static Future<bool>? _flymeDetection;
  static bool? _flymeDeviceCache;

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Last known result; can be null before the first native probe completes.
  static bool? get cachedFlymeDevice => _flymeDeviceCache;

  /// Cached because the settings page and the lyric manager both need it.
  static Future<bool> isFlymeDevice() {
    return _flymeDetection ??= _loadFlymeDevice();
  }

  static Future<bool> _loadFlymeDevice() async {
    try {
      final result = await _channel.invokeMethod<bool>('isFlymeDevice') ?? false;
      _flymeDeviceCache = result;
      return result;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasOverlayPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasOverlayPermission') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestOverlayPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestOverlayPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }



  static Future<void> sendFloatingClockHideBroadcast() async {
    try {
      await _channel.invokeMethod<void>('sendFloatingClockHideBroadcast');
    } on MissingPluginException {
    } on PlatformException {
    } catch (_) {
    }
  }

  static Future<void> sendFloatingClockShowBroadcast() async {
    try {
      await _channel.invokeMethod<void>('sendFloatingClockShowBroadcast');
    } on MissingPluginException {
    } on PlatformException {
    } catch (_) {
    }
  }

  static Future<bool> openAccessibilitySettings() async {
    try {
      return await _channel.invokeMethod<bool>('openAccessibilitySettings') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isFloatingAccessibilityConnected() async {
    try {
      return await _channel.invokeMethod<bool>(
            'isFloatingAccessibilityConnected',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

}
