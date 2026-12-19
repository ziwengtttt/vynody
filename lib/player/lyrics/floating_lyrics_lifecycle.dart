import 'package:flutter/foundation.dart';

/// Process-local event bus for the audio service task lifecycle.
///
/// `AudioHandler.onTaskRemoved` is the Android task-removal signal. It is not
/// tied to pause/stop, so the floating lyric clock can be restored only when
/// the app task is removed or the floating lyric setting is turned off.
class FloatingLyricsLifecycle {
  static final ValueNotifier<int> taskRemoved = ValueNotifier<int>(0);

  static void notifyTaskRemoved() {
    taskRemoved.value = taskRemoved.value + 1;
  }
}
