import 'package:flutter/foundation.dart';

import 'package:uuid/uuid.dart';

import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';

import '../download_meta_resolver.dart';
import '../lx_download_manager.dart';
import '../lx_models.dart';
import '../video/video_contracts.dart';
import 'lx_download_advanced_editor.dart';
import 'lx_download_quality_dialog.dart';
import 'lx_source_dialogs.dart';

class LxDownloadActions {
  @visibleForTesting
  static List<LxMusicPayload> selectOrderedTargets({
    required List<LxMusicPayload> payloads,
    required Set<String> inQueueKeys,
    required Set<String> onDiskKeys,
    required bool onlyFresh,
  }) => [
    for (final payload in payloads)
      if (!inQueueKeys.contains(payload.identityKey) && !(onlyFresh && onDiskKeys.contains(payload.identityKey))) payload,
  ];

  static Future<bool> downloadTracks(
    List<LxTrack> tracks, {
    bool forceDialog = false,
    bool openAdvanced = false,
    VoidCallback? onOpenDownloads,
    String? subfolderName,
    bool isSonglistBatch = false,
    LxBatchKind? batchKind,
    Map<String, int>? originalIndices,
    int? originalTotal,
  }) async {
    final downloads = LxDownloadManager.inst;
    final kind = batchKind ?? (isSonglistBatch ? LxBatchKind.playlist : (tracks.length > 1 ? LxBatchKind.multiSelect : null));
    final single = kind == null;
    final queuedMessage = single ? '已在下载队列中' : '所选歌曲均已在下载队列中';
    try {
      await downloads.ensureLoaded();
      await downloads.refreshExistingFiles();
      final queuedKeys = {for (final task in downloads.tasksNotifier.value) if (task.isActive) task.payload.identityKey};
      final targets = tracks.where((track) => !queuedKeys.contains(track.uniqueKey)).toList();
      if (targets.isEmpty) {
        snackyy(icon: Broken.info_circle, message: queuedMessage);
        return false;
      }
      final sources = [
        for (final track in targets) track.toMetaSource(originalIndex: originalIndices?[track.uniqueKey], originalTotal: originalTotal),
      ];
      final options = downloads.settingsNotifier.value;
      final effectiveDir = downloads.resolveTargetDir(subfolderName: subfolderName);
      var quality = options.effectiveQuickQuality;
      if (!openAdvanced && (forceDialog || !options.rememberLastQuality)) {
        final choice = await LxDownloadQualityDialog.show(
          trackCount: targets.length,
          singleTrack: single ? targets.single : null,
          initialSettings: options,
          effectiveDir: effectiveDir,
          onSettingsChanged: downloads.updateSettings,
        );
        if (choice == null) return false;
        openAdvanced = choice.openAdvanced;
        if (!openAdvanced) quality = choice.quality!;
      }

      LxAdvancedSelection? selection;
      if (openAdvanced) {
        selection = await LxDownloadAdvancedDialog.show(
          sources: sources,
          batchKind: kind,
          defaultGroupName: subfolderName,
          initialSettings: downloads.settingsNotifier.value,
          effectiveDir: effectiveDir,
          onSettingsChanged: (settings) => downloads.recordSelectedQuality(settings.lastSelectedQuality!),
          singleTrack: single ? targets.single : null,
        );
        if (selection == null) return false;
        quality = selection.quality;
      }
      final metas = kind == null
          ? [resolveSingle(sources.single, selection?.singleEdit, subDir: subfolderName)]
          : resolveBatch(sources, kind, selection?.batchEdit, defaultGroupName: subfolderName);
      final payloads = [
        for (final (i, track) in targets.indexed) LxMusicPayload(track: track, requestedQuality: quality, meta: metas[i]),
      ];
      final (:fresh, :onDisk, :inQueue) = downloads.classifyMusicPayloads(payloads);
      var onlyFresh = false;
      if (onDisk.isNotEmpty && (!forceDialog || !single || openAdvanced)) {
        final action = await LxDuplicateConfirmDialog.show(
          freshCount: fresh.length,
          onDiskCount: onDisk.length,
          inQueueCount: tracks.length - targets.length + inQueue.length,
          singleTrackName: single ? payloads.single.displayTitle : null,
        );
        if (action == LxDuplicateAction.cancel) return false;
        onlyFresh = action == LxDuplicateAction.onlyFresh;
      }
      final finalPayloads = selectOrderedTargets(
        payloads: payloads,
        inQueueKeys: {
          for (final payload in inQueue) payload.identityKey,
          for (final task in downloads.tasksNotifier.value) if (task.isActive) task.payload.identityKey,
        },
        onDiskKeys: {for (final payload in onDisk) payload.identityKey},
        onlyFresh: onlyFresh,
      );
      if (finalPayloads.isEmpty) {
        if (!onlyFresh || fresh.isNotEmpty) snackyy(icon: Broken.info_circle, message: queuedMessage);
        return false;
      }

      final ordered = kind == LxBatchKind.playlist || kind == LxBatchKind.album;
      final batchId = ordered && finalPayloads.length > 1 && options.forceSonglistOrder ? const Uuid().v4() : null;
      final added = downloads.enqueuePayloads(finalPayloads, batchId: batchId);
      snackyy(
        icon: Broken.document_download,
        message: '已将 ${added.length} 首歌曲加入下载队列',
        button: onOpenDownloads == null ? null : SnackbarButton(text: '查看下载', function: onOpenDownloads),
      );
      return added.isNotEmpty;
    } catch (error) {
      snackyy(icon: Broken.info_circle, message: '加入下载队列失败：$error', isError: true);
      return false;
    }
  }
}
