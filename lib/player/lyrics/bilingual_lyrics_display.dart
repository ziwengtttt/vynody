import 'package:vynody/models/music_lyric.dart';

/// Resolved text for one lyric row after applying the Chinese-only mode.
class BilingualLyricResolution {
  const BilingualLyricResolution({
    required this.text,
    required this.translation,
  });

  final String text;
  final String translation;
}

/// Script-based helpers for bilingual LRC rows.
///
/// The app's parser historically treated "the first line at a timestamp" as
/// the original and the rest as translation. That makes reversed Chinese /
/// English pairs lose the Chinese line. These helpers detect Chinese by script
/// and select it regardless of which row it came from.
class BilingualLyricsDisplay {
  BilingualLyricsDisplay._();

  static final RegExp _han = RegExp(
    r'[\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF]',
  );
  static final RegExp _kana = RegExp(r'[\u3040-\u30FF\u31F0-\u31FF]');
  static final RegExp _hangul = RegExp(
    r'[\uAC00-\uD7AF\u1100-\u11FF\u3130-\u318F]',
  );
  static final RegExp _cyrillic = RegExp(r'[\u0400-\u04FF]');
  static final RegExp _latin = RegExp(r'[A-Za-z]');

  static bool isLikelyChinese(String text) {
    final value = text.trim();
    if (value.isEmpty) return false;
    return _han.hasMatch(value) && !_kana.hasMatch(value) && !_hangul.hasMatch(value);
  }

  static String? detectLanguageCode(Iterable<String> lines) {
    final text = lines.where((line) => line.trim().isNotEmpty).join(' ').trim();
    if (text.isEmpty) return null;
    if (_kana.hasMatch(text)) return 'ja';
    if (_hangul.hasMatch(text)) return 'ko';
    if (_han.hasMatch(text)) return 'zh-cn';
    if (_cyrillic.hasMatch(text)) return 'ru';
    if (_latin.hasMatch(text)) return 'en';
    return null;
  }

  /// Finds a Chinese line among all translations at [index].
  ///
  /// The translation language code is only a preference; embedded bilingual
  /// LRCs may have been stored under the current app language code instead of
  /// the actual language of the second line.
  static String? _chineseTranslationAt(MusicLyric? lyrics, int index) {
    if (lyrics == null) return null;
    for (final translation in lyrics.translations.values) {
      final line = translation.translatedLineAt(index).trim();
      if (line.isNotEmpty && isLikelyChinese(line)) {
        return line;
      }
      if (translation.translatedLines.isEmpty) {
        final parts = translation.translatedText.split('\n');
        if (index >= 0 && index < parts.length) {
          final text = parts[index].trim();
          if (text.isNotEmpty && isLikelyChinese(text)) {
            return text;
          }
        }
      }
    }
    return null;
  }

  static BilingualLyricResolution resolve({
    required String original,
    String translation = '',
    MusicLyric? lyrics,
    int? originalIndex,
    bool chineseOnly = false,
  }) {
    final normalizedTranslation = translation.trim();
    if (!chineseOnly) {
      return BilingualLyricResolution(
        text: original,
        translation: normalizedTranslation,
      );
    }

    if (isLikelyChinese(original)) {
      return BilingualLyricResolution(text: original, translation: '');
    }
    if (isLikelyChinese(normalizedTranslation)) {
      return BilingualLyricResolution(
        text: normalizedTranslation,
        translation: '',
      );
    }
    if (originalIndex != null) {
      final fromAnyLanguage = _chineseTranslationAt(lyrics, originalIndex);
      if (fromAnyLanguage != null) {
        return BilingualLyricResolution(text: fromAnyLanguage, translation: '');
      }
    }
    return BilingualLyricResolution(text: original, translation: '');
  }
}
