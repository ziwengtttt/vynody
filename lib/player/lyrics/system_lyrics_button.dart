import 'package:vynody/l10n/app_localizations.dart';
import 'package:vynody/player/lyrics/floating_lyrics_bridge.dart';

/// Label for the platform-adaptive system-lyrics button.
///
/// Flyme uses the original status bar lyrics; other Android systems use the
/// built-in floating lyric window. The label follows the actual route.
String systemLyricsButtonLabel(AppLocalizations l10n, {bool? isFlyme}) {
  final isZh = l10n.localeName.startsWith('zh');
  final flyme = isFlyme ?? FloatingLyricsBridge.cachedFlymeDevice;
  if (flyme == true) {
    return isZh ? '状态栏歌词' : 'Status bar lyrics';
  }
  if (flyme == false) {
    return isZh ? '悬浮歌词' : 'Floating lyrics';
  }
  return isZh ? '系统歌词' : 'System lyrics';
}
