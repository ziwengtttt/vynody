import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scoped_file_access/scoped_file_access.dart';
import 'package:vynody/dialogs/ai_guide_dialog.dart';
import 'package:vynody/l10n/app_localizations.dart';
import 'package:vynody/player/lyrics/floating_lyrics_bridge.dart';
import 'package:vynody/player/lyrics/lyrics_cache_models.dart';
import 'package:vynody/player/lyrics/lyrics_cache_repository.dart';
import 'package:vynody/player/lyrics/lyrics_import_export_service.dart';
import 'package:vynody/player/pro/app_channel.dart';
import 'package:vynody/player/settings/settings_service.dart';
import 'package:vynody/utils/file_selector_helper.dart';
import 'package:vynody/utils/language_code_utils.dart';
import 'package:vynody/widgets/lyrics_provider_icon.dart';
import 'package:vynody/dialogs/lyrics_font_picker_dialog.dart';
import '../dialogs/custom_provider_config_dialog.dart';
import '../dialogs/lyrics_model_picker_dialog.dart';
import '../widgets/settings_dropdown_tile.dart';
import '../widgets/settings_group_card.dart';
import '../widgets/settings_section_header.dart';
import 'package:vynody/utils/app_snack_bar.dart';

import 'package:vynody/utils/app_icons.dart';
class LyricsSection extends ConsumerWidget {
  final SettingsService settings;

  const LyricsSection({
    super.key,
    required this.settings,
  });

  Widget _buildProviderIcon(LyricsAiProvider provider) {
    return LyricsProviderIcon(provider: provider, size: 24);
  }

  String _translationLanguageLabel(BuildContext context, String languageCode) {
    final l10n = AppLocalizations.of(context)!;
    final normalized = LanguageCodeUtils.normalizeLanguageCode(languageCode);
    if (normalized.isEmpty) {
      return l10n.followSystemLanguage;
    }
    return LanguageCodeUtils.languageDisplayName(normalized);
  }

  Widget _buildLyricsTranslationLanguageSection(
    BuildContext context,
    SettingsService settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final value = settings.lyricsTranslationTargetLanguageCode;
    final targetValue = value.isEmpty ? '' : value;

    final options = <SettingsDropdownOption<String>>[
      SettingsDropdownOption<String>(
        value: '',
        label: l10n.followSystemLanguage,
      ),
      ...LanguageCodeUtils.supportedTranslationLanguageCodes.map(
        (languageCode) => SettingsDropdownOption<String>(
          value: languageCode,
          label: _translationLanguageLabel(context, languageCode),
        ),
      ),
    ];

    return SettingsDropdownTile<String>(
      title: l10n.lyricsTranslationTargetLanguageLabel,
      subtitle: l10n.lyricsTranslationTargetLanguageDescription,
      value: targetValue,
      options: options,
      onChanged: (newValue) {
        if (newValue == null) return;
        settings.lyricsTranslationTargetLanguageCode = newValue;
      },
    );
  }

  Widget _buildLyricsSaveMethodSection(
    BuildContext context,
    SettingsService settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsDropdownTile<LyricsSaveMethod>(
      title: l10n.lyricsSaveMethodLabel,
      subtitle: l10n.lyricsSaveMethodDescription,
      value: settings.lyricsSaveMethod,
      options: [
        SettingsDropdownOption<LyricsSaveMethod>(
          value: LyricsSaveMethod.original,
          label: l10n.lyricsSaveMethodOriginal,
        ),
        SettingsDropdownOption<LyricsSaveMethod>(
          value: LyricsSaveMethod.embedded,
          label: l10n.lyricsSaveMethodEmbedded,
        ),
        SettingsDropdownOption<LyricsSaveMethod>(
          value: LyricsSaveMethod.lrcFile,
          label: l10n.lyricsSaveMethodLrcFile,
        ),
      ],
      onChanged: (newValue) {
        if (newValue == null) return;
        settings.lyricsSaveMethod = newValue;
      },
    );
  }

  Widget _buildLyricsTimelineMaxHistorySection(
    BuildContext context,
    SettingsService settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final options = SettingsService.lyricsTimelineMaxHistoryCountOptions.map((count) {
      final String label;
      if (count == SettingsService.defaultLyricsTimelineMaxHistoryCount) {
        label = l10n.lyricsTimelineMaxHistoryCountOptionDefault(count);
      } else if (count == SettingsService.maxLyricsTimelineHistoryCount) {
        label = l10n.lyricsTimelineMaxHistoryCountOptionMax(count);
      } else {
        label = l10n.lyricsTimelineMaxHistoryCountOption(count);
      }
      return SettingsDropdownOption<int>(
        value: count,
        label: label,
      );
    }).toList();

    return SettingsDropdownTile<int>(
      title: l10n.lyricsTimelineMaxHistoryLabel,
      subtitle: l10n.lyricsTimelineMaxHistoryDescription,
      value: settings.lyricsTimelineMaxHistoryCount,
      options: options,
      onChanged: (newValue) {
        if (newValue == null) return;
        settings.lyricsTimelineMaxHistoryCount = newValue;
      },
    );
  }

  Widget _buildLyricsFontSection(
    BuildContext context,
    SettingsService settings,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context)!;
    final currentFont = settings.lyricsFontFamily;
    final fontLabel = currentFont.isEmpty ? l10n.followSystemLanguage : currentFont;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: Text(
        l10n.selectLyricsFont,
        style: theme.textTheme.bodyLarge?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          '落霞与孤鹜齐飞 · The quick brown fox 0123456789',
          style: TextStyle(
            fontFamily: currentFont.isNotEmpty ? currentFont : null,
            fontSize: 13,
            color: colorScheme.primary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      trailing: FilledButton.tonalIcon(
        icon: Icon(AppIcons.pick(AppIcons.textAa, Icons.font_download_outlined), size: 16),
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: Text(
            fontLabel,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: currentFont.isNotEmpty ? currentFont : null,
            ),
          ),
        ),
        onPressed: () async {
          final originalFont = settings.lyricsFontFamily;
          final selected = await showLyricsFontPickerDialog(
            context,
            initialFont: originalFont,
            title: l10n.selectLyricsFont,
            onFontPreview: (previewFont) {
              settings.lyricsFontFamily = previewFont;
            },
          );
          if (selected != null) {
            settings.lyricsFontFamily = selected;
          } else {
            settings.lyricsFontFamily = originalFont;
          }
        },
      ),
    );
  }

  Widget _buildLyricsImportExportSection(
    BuildContext context,
    SettingsService settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        ListTile(
          leading: Icon(AppIcons.pick(AppIcons.download, Icons.download_rounded)),
          title: Text(l10n.importLyricsLabel),
          subtitle: Text(l10n.importLyricsDescription),
          trailing: FilledButton.tonal(
            onPressed: () => _importLyrics(context),
            child: Text(l10n.importAction),
          ),
        ),
        const Divider(height: 1),
        ListTile(
          leading: Icon(AppIcons.pick(AppIcons.upload, Icons.upload_rounded)),
          title: Text(l10n.exportLyricsLabel),
          subtitle: Text(l10n.exportLyricsDescription),
          trailing: FilledButton.tonal(
            onPressed: () => _exportLyrics(context),
            child: Text(l10n.exportAction),
          ),
        ),
      ],
    );
  }

  Future<String?> _pickOpenJsonPath() async {
    return FileSelectorHelper.pickFile(
      label: 'JSON',
      extensions: const ['json'],
      fileType: FileType.custom,
    );
  }

  Future<void> _exportLyrics(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final service = const LyricsImportExportService();
      final repository = LyricsCacheRepository();

      final jsonStr = await service.exportLyrics(repository);
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));

      final path = await FileSelectorHelper.saveFile(
        suggestedName: 'vynody_lyrics_backup.json',
        label: 'JSON',
        extensions: const ['json'],
        dialogTitle: 'Export Lyrics',
        bytes: bytes,
      );
      if (path == null) return;

      final count = (jsonDecode(jsonStr)['lyricsCaches'] as List).length;

      if (!context.mounted) return;
      AppSnackBar.show(
        context,
        null,
        SnackBar(content: Text(l10n.exportSuccess(count))),
      );
    } catch (e) {
      debugPrint('Export error: $e');
      if (!context.mounted) return;
      AppSnackBar.show(
        context,
        null,
        SnackBar(content: Text(l10n.exportFailed(e.toString()))),
      );
    }
  }

  Future<void> _importLyrics(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final path = await _pickOpenJsonPath();
      if (path == null) return;

      final jsonStr = await ScopedFileAccess.readString(path);

      final parsed = jsonDecode(jsonStr);
      if (parsed is! Map || !parsed.containsKey('lyricsCaches')) {
        throw Exception(l10n.invalidBackupFile);
      }

      final service = const LyricsImportExportService();
      final repository = LyricsCacheRepository();

      if (!context.mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      final result = await service.scanBackup(jsonStr, repository);

      if (!context.mounted) return;
      Navigator.of(context).pop();

      if (result.conflicts.isEmpty) {
        AppSnackBar.show(
          context,
          null,
          SnackBar(content: Text(l10n.importSuccess(result.autoImportedCount))),
        );
        return;
      }

      await _resolveConflicts(context, result.conflicts, repository);
    } catch (e) {
      debugPrint('Import error: $e');
      if (!context.mounted) return;
      AppSnackBar.show(
        context,
        null,
        SnackBar(content: Text(l10n.importFailed(e.toString()))),
      );
    }
  }

  Future<void> _resolveConflicts(
    BuildContext context,
    List<LyricsConflict> conflicts,
    LyricsCacheRepository repository,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.importConflictsTitle),
          content: Text(l10n.importConflictsMessage(conflicts.length)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'skip'),
              child: Text(l10n.skipAllConflicts),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'one_by_one'),
              child: Text(l10n.decideOneByOne),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'overwrite'),
              child: Text(l10n.overwriteAll),
            ),
          ],
        );
      },
    );

    if (choice == null) return;

    final service = const LyricsImportExportService();

    if (choice == 'overwrite') {
      for (final conflict in conflicts) {
        await service.importRecord(
          conflict.imported,
          conflict.importedTranslations,
          repository,
        );
      }
      if (!context.mounted) return;
      AppSnackBar.show(
        context,
        null,
        SnackBar(content: Text(l10n.importSuccess(conflicts.length))),
      );
    } else if (choice == 'one_by_one') {
      int importedCount = 0;
      bool overwriteRemaining = false;
      bool skipRemaining = false;

      for (int i = 0; i < conflicts.length; i++) {
        if (overwriteRemaining) {
          final conflict = conflicts[i];
          await service.importRecord(
            conflict.imported,
            conflict.importedTranslations,
            repository,
          );
          importedCount++;
          continue;
        }

        if (skipRemaining) {
          continue;
        }

        if (!context.mounted) return;
        final conflict = conflicts[i];
        final resolution = await _showConflictCompareDialog(
          context,
          conflict,
          i + 1,
          conflicts.length,
        );

        if (resolution == 'overwrite') {
          await service.importRecord(
            conflict.imported,
            conflict.importedTranslations,
            repository,
          );
          importedCount++;
        } else if (resolution == 'overwrite_remaining') {
          overwriteRemaining = true;
          await service.importRecord(
            conflict.imported,
            conflict.importedTranslations,
            repository,
          );
          importedCount++;
        } else if (resolution == 'skip_remaining') {
          skipRemaining = true;
        } else if (resolution == 'cancel') {
          break;
        }
      }

      if (!context.mounted) return;
      AppSnackBar.show(
        context,
        null,
        SnackBar(content: Text(l10n.importSuccess(importedCount))),
      );
    }
  }

  String _getLyricsPreview(LyricsCacheRecord record) {
    if (record.syncedLines.isEmpty) {
      return record.syncedLyrics ?? '';
    }
    return record.syncedLines
        .take(4)
        .map((line) => line.text)
        .join('\n');
  }

  Future<String?> _showConflictCompareDialog(
    BuildContext context,
    LyricsConflict conflict,
    int current,
    int total,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final meta = LyricsImportExportService.parseCacheKey(conflict.imported.cacheKey);
    final title = meta['title'] ?? 'Unknown';
    final artist = meta['artist'] ?? 'Unknown';

    final existingPreview = _getLyricsPreview(conflict.existing);
    final importedPreview = _getLyricsPreview(conflict.imported);

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: Text(l10n.conflictResolutionTitle(current, total)),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$title - $artist',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            border: Border.all(color: theme.dividerColor),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.conflictExistingLabel,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l10n.conflictSourceLabel(conflict.existing.source.name),
                                style: theme.textTheme.bodySmall,
                              ),
                              const Divider(),
                              Text(
                                existingPreview.isEmpty ? l10n.emptyParen : existingPreview,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                ),
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            border: Border.all(color: theme.dividerColor),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.conflictImportedLabel,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.secondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l10n.conflictSourceLabel(conflict.imported.source.name),
                                style: theme.textTheme.bodySmall,
                              ),
                              const Divider(),
                              Text(
                                importedPreview.isEmpty ? l10n.emptyParen : importedPreview,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                ),
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 'cancel'),
                  child: Text(l10n.cancel),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 'skip'),
                  child: Text(l10n.skipThis),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 'skip_remaining'),
                  child: Text(l10n.skipRemaining),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 'overwrite'),
                  child: Text(l10n.overwriteThis),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, 'overwrite_remaining'),
                  child: Text(l10n.overwriteRemaining),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Future<void> _selectLyricsModel({
    required BuildContext context,
    required WidgetRef ref,
    required SettingsService settings,
    required LyricsAiModelPurpose purpose,
    required LyricsAiModelSlot slot,
  }) async {
    if (!settings.hasAnyLyricsModelProvider) {
      return;
    }
    final currentSelection = _selectionFor(settings, purpose, slot);
    final selected = await showDialog<LyricsAiModelSelection>(
      context: context,
      builder: (dialogContext) {
        return LyricsModelPickerDialog(
          ref: ref,
          purpose: purpose,
          slot: slot,
          initialSelection: currentSelection,
        );
      },
    );
    if (selected == null) {
      return;
    }
    _saveSelection(settings, purpose, slot, selected);
  }

  LyricsAiModelSelection _selectionFor(
    SettingsService settings,
    LyricsAiModelPurpose purpose,
    LyricsAiModelSlot slot,
  ) {
    return switch ((purpose, slot)) {
      (LyricsAiModelPurpose.generation, LyricsAiModelSlot.primary) =>
        settings.generationPrimaryModel,
      (LyricsAiModelPurpose.generation, LyricsAiModelSlot.fallback) =>
        settings.generationFallbackModel,
      (LyricsAiModelPurpose.karaoke, LyricsAiModelSlot.primary) =>
        settings.karaokePrimaryModel,
      (LyricsAiModelPurpose.karaoke, LyricsAiModelSlot.fallback) =>
        settings.karaokeFallbackModel,
      (LyricsAiModelPurpose.translation, LyricsAiModelSlot.primary) =>
        settings.translationPrimaryModel,
      (LyricsAiModelPurpose.translation, LyricsAiModelSlot.fallback) =>
        settings.translationFallbackModel,
    };
  }

  void _saveSelection(
    SettingsService settings,
    LyricsAiModelPurpose purpose,
    LyricsAiModelSlot slot,
    LyricsAiModelSelection selection,
  ) {
    switch ((purpose, slot)) {
      case (LyricsAiModelPurpose.generation, LyricsAiModelSlot.primary):
        settings.generationPrimaryModel = selection;
      case (LyricsAiModelPurpose.generation, LyricsAiModelSlot.fallback):
        settings.generationFallbackModel = selection;
      case (LyricsAiModelPurpose.karaoke, LyricsAiModelSlot.primary):
        settings.karaokePrimaryModel = selection;
      case (LyricsAiModelPurpose.karaoke, LyricsAiModelSlot.fallback):
        settings.karaokeFallbackModel = selection;
      case (LyricsAiModelPurpose.translation, LyricsAiModelSlot.primary):
        settings.translationPrimaryModel = selection;
      case (LyricsAiModelPurpose.translation, LyricsAiModelSlot.fallback):
        settings.translationFallbackModel = selection;
    }
  }

  Widget _buildLyricsModelSection(
    BuildContext context,
    WidgetRef ref,
    SettingsService settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildModelGroupCard(
          context,
          title: l10n.lyricsGenerationModel,
          description: l10n.lyricsGenerationModelDescription,
          primarySelection: settings.generationPrimaryModel,
          fallbackSelection: settings.generationFallbackModel,
          enabled: settings.hasAnyLyricsModelProvider,
          onPrimaryTap: () => _selectLyricsModel(
            context: context,
            ref: ref,
            settings: settings,
            purpose: LyricsAiModelPurpose.generation,
            slot: LyricsAiModelSlot.primary,
          ),
          onFallbackTap: () => _selectLyricsModel(
            context: context,
            ref: ref,
            settings: settings,
            purpose: LyricsAiModelPurpose.generation,
            slot: LyricsAiModelSlot.fallback,
          ),
        ),
        const SizedBox(height: 16),
        _buildModelGroupCard(
          context,
          title: l10n.lyricsKaraokeModel,
          description: l10n.lyricsKaraokeModelDescription,
          primarySelection: settings.karaokePrimaryModel,
          fallbackSelection: settings.karaokeFallbackModel,
          enabled: settings.hasAnyLyricsModelProvider,
          onPrimaryTap: () => _selectLyricsModel(
            context: context,
            ref: ref,
            settings: settings,
            purpose: LyricsAiModelPurpose.karaoke,
            slot: LyricsAiModelSlot.primary,
          ),
          onFallbackTap: () => _selectLyricsModel(
            context: context,
            ref: ref,
            settings: settings,
            purpose: LyricsAiModelPurpose.karaoke,
            slot: LyricsAiModelSlot.fallback,
          ),
        ),
        const SizedBox(height: 16),
        _buildModelGroupCard(
          context,
          title: l10n.lyricsTranslationModel,
          description: l10n.lyricsTranslationModelDescription,
          primarySelection: settings.translationPrimaryModel,
          fallbackSelection: settings.translationFallbackModel,
          enabled: settings.hasAnyLyricsModelProvider,
          onPrimaryTap: () => _selectLyricsModel(
            context: context,
            ref: ref,
            settings: settings,
            purpose: LyricsAiModelPurpose.translation,
            slot: LyricsAiModelSlot.primary,
          ),
          onFallbackTap: () => _selectLyricsModel(
            context: context,
            ref: ref,
            settings: settings,
            purpose: LyricsAiModelPurpose.translation,
            slot: LyricsAiModelSlot.fallback,
          ),
        ),
      ],
    );
  }

  Widget _buildModelGroupCard(
    BuildContext context, {
    required String title,
    required String description,
    required LyricsAiModelSelection primarySelection,
    required LyricsAiModelSelection fallbackSelection,
    required bool enabled,
    required VoidCallback onPrimaryTap,
    required VoidCallback onFallbackTap,
  }) {
    final theme = Theme.of(context);
    final content = Opacity(
      opacity: enabled ? 1 : 0.45,
      child: IgnorePointer(
        ignoring: !enabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(description, style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            _buildModelTile(
              context,
              title: AppLocalizations.of(context)!.primaryModelLabel,
              selection: primarySelection,
              onTap: onPrimaryTap,
            ),
            const SizedBox(height: 12),
            _buildModelTile(
              context,
              title: AppLocalizations.of(context)!.backupModelLabel,
              selection: fallbackSelection,
              onTap: onFallbackTap,
            ),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: content,
    );
  }

  Widget _buildModelTile(
    BuildContext context, {
    required String title,
    required LyricsAiModelSelection selection,
    required VoidCallback onTap,
  }) {
    final modelLabel = SettingsService.lyricsModelSelectionLabel(selection);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(
            context,
          ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 4),
                  Text(
                    modelLabel,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(AppIcons.pick(AppIcons.chevronRight, Icons.chevron_right_rounded)),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopLyricsGroup(
    BuildContext context,
    SettingsService settings,
  ) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsGroupCard(
      title: l10n.desktopLyrics,
      icon: AppIcons.pick(AppIcons.desktopLyrics, Icons.subtitles_rounded),
      children: [
        SwitchListTile(
          title: Text(l10n.enableDesktopLyrics),
          subtitle: Text(l10n.enableDesktopLyricsDescription),
          value: settings.enableDesktopLyrics,
          onChanged: (val) {
            settings.enableDesktopLyrics = val;
          },
        ),
        if (settings.enableDesktopLyrics) ...[
          SwitchListTile(
            title: Text(l10n.lockDesktopLyrics),
            subtitle: Text(l10n.lockDesktopLyricsDescription),
            value: settings.desktopLyricsLocked,
            onChanged: (val) {
              settings.desktopLyricsLocked = val;
            },
          ),
          SwitchListTile(
            title: Text(l10n.desktopLyricsShowTranslation),
            subtitle: Text(l10n.desktopLyricsShowTranslationDescription),
            value: settings.desktopLyricsShowTranslation,
            onChanged: (val) {
              settings.desktopLyricsShowTranslation = val;
            },
          ),
          SwitchListTile(
            title: Text(l10n.desktopLyricsShowBackground),
            subtitle: Text(l10n.desktopLyricsShowBackgroundDescription),
            value: settings.desktopLyricsShowBackground,
            onChanged: (val) {
              settings.desktopLyricsShowBackground = val;
            },
          ),
          ListTile(
            title: Text(
              l10n.desktopLyricsFontSize(
                settings.desktopLyricsFontSize.toInt(),
              ),
            ),
            subtitle: Slider(
              value: settings.desktopLyricsFontSize.clamp(16.0, 56.0),
              min: 16.0,
              max: 56.0,
              divisions: 20,
              label: '${settings.desktopLyricsFontSize.toInt()} px',
              onChanged: (val) {
                settings.desktopLyricsFontSize = val;
              },
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildFloatingLyricsStyleTiles(
    BuildContext context,
    SettingsService settings,
  ) {
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    final fontSize = settings.floatingLyricsFontSize.clamp(12.0, 28.0);
    final opacity = settings.floatingLyricsBackgroundOpacity.clamp(0.0, 1.0);
    return [
      ListTile(
        leading: const Icon(Icons.accessibility_new_rounded),
        title: Text(isZh ? 'Shizuku 自动无障碍' : 'Shizuku accessibility'),
        subtitle: Text(
          isZh
              ? '开启悬浮歌词时通过 Shizuku 自动启用无障碍，使歌词窗可以进入状态栏；关闭时自动停用。'
              : 'Uses Shizuku to enable accessibility while floating lyrics are on, allowing the window to enter the status bar.',
        ),
        trailing: FilledButton.tonal(
          onPressed: () async {
            final granted =
                await FloatingLyricsBridge.requestShizukuPermission();
            if (granted) {
              await FloatingLyricsBridge.setFloatingAccessibility(true);
            }
          },
          child: Text(isZh ? '授权' : 'Grant'),
        ),
      ),
      SwitchListTile(
        title: Text(isZh ? '紧凑模式' : 'Compact mode'),
        subtitle: Text(
          isZh
              ? '缩小内边距，只显示一行主歌词，隐藏翻译。'
              : 'Reduce padding, show one lyric line, and hide translation.',
        ),
        value: settings.floatingLyricsCompact,
        onChanged: (value) {
          settings.floatingLyricsCompact = value;
        },
      ),
      SwitchListTile(
        title: Text(isZh ? '显示翻译' : 'Show translation'),
        subtitle: Text(
          isZh
              ? '有译文时在主歌词下方显示第二行；紧凑模式下自动隐藏。'
              : 'Show a second translation line below the lyric; hidden in compact mode.',
        ),
        value: settings.floatingLyricsShowTranslation,
        onChanged: (value) {
          settings.floatingLyricsShowTranslation = value;
        },
      ),
      SwitchListTile(
        title: Text(isZh ? '锁定位置' : 'Lock position'),
        subtitle: Text(
          isZh ? '锁定后不能拖动悬浮歌词窗。' : 'Disable dragging the floating window.',
        ),
        value: settings.floatingLyricsLocked,
        onChanged: (value) {
          settings.floatingLyricsLocked = value;
        },
      ),
      ListTile(
        title: Text(isZh ? '悬浮歌词字号' : 'Floating lyric font size'),
        subtitle: Slider(
          value: fontSize,
          min: 12,
          max: 28,
          divisions: 16,
          label: '${fontSize.round()}sp',
          onChanged: (value) {
            settings.floatingLyricsFontSize = value;
          },
        ),
        trailing: Text('${fontSize.round()}sp'),
      ),
      ListTile(
        title: Text(isZh ? '悬浮歌词背景' : 'Floating lyric background'),
        subtitle: Slider(
          value: opacity,
          min: 0,
          max: 1,
          divisions: 10,
          label: '${(opacity * 100).round()}%',
          onChanged: (value) {
            settings.floatingLyricsBackgroundOpacity = value;
          },
        ),
        trailing: Text('${(opacity * 100).round()}%'),
      ),
    ];
  }

  Widget _buildAndroidLyricsOutputGroup(
    BuildContext context,
    SettingsService settings,
  ) {
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    return FutureBuilder<bool>(
      future: FloatingLyricsBridge.isFlymeDevice(),
      builder: (context, snapshot) {
        final isFlyme = snapshot.data;
        final children = <Widget>[];

        if (isFlyme == true) {
          children.add(
            SwitchListTile(
              title: Text(
                isZh ? '魅族状态栏歌词' : 'Flyme status bar lyrics',
              ),
              subtitle: Text(
                isZh
                    ? '使用 Flyme 通知 ticker 在状态栏显示当前歌词，仅支持的魅族系统生效。'
                    : 'Show the current lyric in the status bar using Flyme notification ticker. Supported Flyme devices only.',
              ),
              value: settings.enableStatusBarLyrics,
              onChanged: (value) {
                settings.enableStatusBarLyrics = value;
              },
            ),
          );
        }

        if (isFlyme == false) {
          children.add(
            SwitchListTile(
              title: Text(isZh ? '悬浮歌词' : 'Floating lyrics'),
              subtitle: Text(
                isZh
                    ? '由 Vynody 在其他应用上方显示可拖动的歌词窗口；首次开启需要悬浮窗权限。'
                    : 'Display draggable lyrics over other apps. Overlay permission is required.',
              ),
              value: settings.enableFloatingLyrics,
              onChanged: (value) async {
                settings.enableFloatingLyrics = value;
                if (!value) return;
                final granted =
                    await FloatingLyricsBridge.hasOverlayPermission();
                if (!granted) {
                  await FloatingLyricsBridge.requestOverlayPermission();
                }
              },
            ),
          );
          if (settings.enableFloatingLyrics) {
            children.add(
              ListTile(
                leading: const Icon(Icons.layers_rounded),
                title: Text(isZh ? '悬浮窗权限' : 'Overlay permission'),
                subtitle: Text(
                  isZh
                      ? '若悬浮歌词未显示，请允许 Vynody 显示在其他应用上层。'
                      : 'Allow Vynody to display over other apps if floating lyrics do not appear.',
                ),
                trailing: FilledButton.tonal(
                  onPressed: () {
                    FloatingLyricsBridge.requestOverlayPermission();
                  },
                  child: Text(isZh ? '授权' : 'Grant'),
                ),
              ),
            );
            children.addAll(_buildFloatingLyricsStyleTiles(context, settings));
          }
        }

        children.add(
          SwitchListTile(
            title: Text(
              isZh ? '发送歌词给 MacroDroid' : 'Send lyrics to MacroDroid',
            ),
            subtitle: Text(
              isZh
                  ? '发送带歌词 extras 的广播，MacroDroid 可用 Intent Received 触发器读取变量。'
                  : 'Broadcast lyric extras for MacroDroid Intent Received triggers.',
            ),
            value: settings.enableMacroDroidLyrics,
            onChanged: (value) {
              settings.enableMacroDroidLyrics = value;
            },
          ),
        );

        return SettingsGroupCard(
          title: isFlyme == false
              ? (isZh ? '悬浮歌词与外部输出' : 'Floating Lyrics & External Output')
              : (isZh ? '状态栏与外部歌词' : 'Status Bar & External Lyrics'),
          icon: AppIcons.pick(
            AppIcons.lyrics,
            Icons.notifications_active_rounded,
          ),
          children: children,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    final hasAnyProvider = settings.hasAnyLyricsModelProvider;

    return ListView(
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        SettingsSectionHeader(
          title: l10n.lyricsSectionTitle,
          description:
              AppFeatures.enableAi ? l10n.lyricsSectionDescription : null,
        ),
        if (!kIsWeb && (Platform.isWindows || Platform.isMacOS))
          _buildDesktopLyricsGroup(context, settings),
        if (!kIsWeb && Platform.isAndroid)
          _buildAndroidLyricsOutputGroup(context, settings),
        SettingsGroupCard(
          title: l10n.lyricsSectionTitle,
          icon: AppIcons.pick(AppIcons.sliders, Icons.tune_rounded),
          children: [
            if (AppFeatures.enableAi)
              _buildLyricsTranslationLanguageSection(context, settings),
            SwitchListTile(
              title: Text(
                isZh ? '双语歌词仅显示中文' : 'Show Chinese only for bilingual lyrics',
              ),
              subtitle: Text(
                isZh
                    ? '中英双语歌词位于同一时间轴时，按文字脚本识别中文并只显示中文；不再依赖中文在前还是英文在前。'
                    : 'For Chinese/English bilingual lyrics, detect Chinese by script and show only the Chinese line regardless of line order.',
              ),
              value: settings.onlyShowChineseLyrics,
              onChanged: (value) {
                settings.onlyShowChineseLyrics = value;
              },
            ),
            _buildLyricsSaveMethodSection(context, settings),
            _buildLyricsFontSection(context, settings),
            _buildLyricsTimelineMaxHistorySection(context, settings),
          ],
        ),
        SettingsGroupCard(
          title: l10n.lyricsImportExportHeader,
          icon: AppIcons.pick(AppIcons.swap, Icons.import_export_rounded),
          children: [
            _buildLyricsImportExportSection(context, settings),
          ],
        ),
        if (AppFeatures.enableAi) ...[
          SettingsGroupCard(
            title: AppFeatures.aiCustomProviderOnly
                ? l10n.customLyricsProcessingApi
                : l10n.platformApiKeysSectionTitle,
          icon: AppIcons.pick(AppIcons.key, Icons.key_rounded),
          children: [
            if (!AppFeatures.aiCustomProviderOnly) ...[
            ListTile(
              leading: _buildProviderIcon(LyricsAiProvider.googleAiStudio),
              title: Text(l10n.googleAiStudioApiKey),
              subtitle: Text(
                settings.geminiApiKey.trim().isEmpty
                    ? l10n.apiKeyMissingStatus
                    : l10n.apiKeySavedStatus,
              ),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final enteredApiKey = await showGoogleAiStudioApiKeyDialog(
                    context,
                    ref: ref,
                    initialApiKey: settings.geminiApiKey,
                  );
                  if (enteredApiKey == null) {
                    return;
                  }
                  settings.geminiApiKey = enteredApiKey;

                  if (!context.mounted) return;
                  AppSnackBar.show(
                    context,
                    ref,
                    SnackBar(
                      content: Text(
                        enteredApiKey.trim().isEmpty
                            ? l10n.clearedGoogleAiStudioApiKey
                            : l10n.apiKeySaved('Google AI Studio'),
                      ),
                    ),
                  );
                },
                child: Text(
                  settings.geminiApiKey.trim().isEmpty ? l10n.fill : l10n.modify,
                ),
              ),
            ),
            ListTile(
              leading: _buildProviderIcon(LyricsAiProvider.openRouter),
              title: Text(l10n.openRouterApiKey),
              subtitle: Text(
                settings.openRouterApiKey.trim().isEmpty
                    ? l10n.apiKeyMissingStatus
                    : l10n.apiKeySavedStatus,
              ),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final enteredApiKey = await showOpenRouterApiKeyDialog(
                    context,
                    ref: ref,
                    initialApiKey: settings.openRouterApiKey,
                  );
                  if (enteredApiKey == null) {
                    return;
                  }
                  settings.openRouterApiKey = enteredApiKey;
                  if (!context.mounted) return;
                  AppSnackBar.show(
                    context,
                    ref,
                    SnackBar(
                      content: Text(
                        enteredApiKey.trim().isEmpty
                            ? l10n.clearedOpenRouterApiKey
                            : l10n.apiKeySaved('OpenRouter'),
                      ),
                    ),
                  );
                },
                child: Text(
                  settings.openRouterApiKey.trim().isEmpty
                      ? l10n.fill
                      : l10n.modify,
                ),
              ),
            ),
            ListTile(
              leading: _buildProviderIcon(LyricsAiProvider.doubao),
              title: Text(l10n.doubaoApiKey),
              subtitle: Text(
                settings.doubaoApiKey.trim().isEmpty
                    ? l10n.apiKeyMissingStatus
                    : l10n.apiKeySavedStatus,
              ),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final enteredApiKey = await showDoubaoApiKeyDialog(
                    context,
                    ref: ref,
                    initialApiKey: settings.doubaoApiKey,
                  );
                  if (enteredApiKey == null) {
                    return;
                  }
                  settings.doubaoApiKey = enteredApiKey;
                  if (!context.mounted) return;
                  AppSnackBar.show(
                    context,
                    ref,
                    SnackBar(
                      content: Text(
                        enteredApiKey.trim().isEmpty
                            ? l10n.clearedDoubaoApiKey
                            : l10n.savedDoubaoApiKey,
                      ),
                    ),
                  );
                },
                child: Text(
                  settings.doubaoApiKey.trim().isEmpty ? l10n.fill : l10n.modify,
                ),
              ),
            ),
            ListTile(
              leading: _buildProviderIcon(LyricsAiProvider.deepseek),
              title: Text(l10n.deepseekApiKey),
              subtitle: Text(
                '${settings.deepseekApiKey.trim().isEmpty ? l10n.apiKeyMissingStatus : l10n.apiKeySavedStatus}  ·  ${l10n.onlyForLyricTranslation}',
              ),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final enteredApiKey = await showDeepSeekApiKeyDialog(
                    context,
                    ref: ref,
                    initialApiKey: settings.deepseekApiKey,
                  );
                  if (enteredApiKey == null) {
                    return;
                  }
                  settings.deepseekApiKey = enteredApiKey;
                  if (!context.mounted) return;
                  AppSnackBar.show(
                    context,
                    ref,
                    SnackBar(
                      content: Text(
                        enteredApiKey.trim().isEmpty
                            ? l10n.clearedDeepseekApiKey
                            : l10n.savedDeepseekApiKey,
                      ),
                    ),
                  );
                },
                child: Text(
                  settings.deepseekApiKey.trim().isEmpty ? l10n.fill : l10n.modify,
                ),
              ),
            ),
            ],
            ListTile(
              leading: _buildProviderIcon(LyricsAiProvider.custom),
              title: Text(
                AppFeatures.aiCustomProviderOnly
                    ? l10n.customLyricsProcessingApi
                    : (settings.customProviderName.trim().isEmpty
                        ? l10n.customApiProvider
                        : settings.customProviderName.trim()),
              ),
              subtitle: Text(
                AppFeatures.aiCustomProviderOnly
                    ? (settings.customProviderApiKey.trim().isEmpty
                        ? l10n.apiKeyMissingStatus
                        : l10n.apiKeySavedStatus)
                    : '${settings.customProviderApiKey.trim().isEmpty ? l10n.apiKeyMissingStatus : l10n.apiKeySavedStatus}  ·  ${l10n.onlyForLyricTranslation}',
              ),
              trailing: FilledButton.tonal(
                onPressed: () async {
                  final result = await showCustomProviderDialog(
                    context,
                    initialBaseUrl: settings.customProviderBaseUrl,
                    initialApiKey: settings.customProviderApiKey,
                    initialName: settings.customProviderName,
                  );
                  if (result == null) {
                    return;
                  }
                  settings.customProviderBaseUrl = result.baseUrl;
                  settings.customProviderApiKey = result.apiKey;
                  settings.customProviderName = result.name;
                  if (!context.mounted) return;
                  AppSnackBar.show(
                    context,
                    ref,
                    SnackBar(
                      content: Text(
                        result.apiKey.trim().isEmpty
                            ? l10n.clearedCustomProviderConfig
                            : l10n.savedCustomProviderConfig,
                      ),
                    ),
                  );
                },
                child: Text(
                  settings.customProviderApiKey.trim().isEmpty
                      ? l10n.fill
                      : l10n.modify,
                ),
              ),
            ),
          ],
        ),
        SettingsGroupCard(
          title: l10n.geminiModelsSectionTitle,
          icon: AppIcons.pick(AppIcons.brain, Icons.psychology_outlined),
          children: [
            if (!hasAnyProvider)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Text(
                  l10n.fillApiKeyFirstEnablesModels,
                  style: TextStyle(color: Theme.of(context).hintColor),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: _buildLyricsModelSection(context, ref, settings),
              ),
          ],
        ),
        ],
      ],
    );
  }
}
