import 'package:flutter/foundation.dart';

import 'package:uuid/uuid.dart';

import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';

import '../lx_download_manager.dart';
import '../lx_models.dart';
import 'lx_download_quality_dialog.dart';
import 'lx_source_dialogs.dart';

class LxDownloadActions {
  @visibleForTesting
  static List<LxTrack> selectOrderedTargets({
    required List<LxTrack> tracks,
    required Set<String> inQueueKeys,
    required Set<String> onDiskKeys,
    required bool onlyFresh,
  }) => [
    for (final track in tracks)
      if (!inQueueKeys.contains(track.uniqueKey) && !(onlyFresh && onDiskKeys.contains(track.uniqueKey))) track,
  ];

  static Future<bool> downloadTracks(
    List<LxTrack> tracks, {
    bool forceDialog = false,
    VoidCallback? onOpenDownloads,
    String? subfolderName,
    bool isSonglistBatch = false,
  }) async {
    final downloads = LxDownloadManager.inst;
    final single = tracks.length == 1;
    final queuedMessage = single ? '已在下载队列中' : '所选歌曲均已在下载队列中';
    try {
      await downloads.ensureLoaded();
      await downloads.refreshExistingFiles();
      final (:fresh, :onDisk, :inQueue) = downloads.classifyDuplicates(tracks, subfolderName: subfolderName);
      if (fresh.isEmpty && onDisk.isEmpty) {
        snackyy(icon: Broken.info_circle, message: queuedMessage);
        return false;
      }

      var onlyFresh = false;
      if (onDisk.isNotEmpty && (!forceDialog || !single)) {
        final action = await LxDuplicateConfirmDialog.show(
          freshCount: fresh.length,
          onDiskCount: onDisk.length,
          inQueueCount: inQueue.length,
          singleTrackName: single ? tracks.single.name : null,
        );
        if (action == LxDuplicateAction.cancel) return false;
        onlyFresh = action == LxDuplicateAction.onlyFresh;
      }
      final targets = selectOrderedTargets(
        tracks: tracks,
        inQueueKeys: {for (final track in inQueue) track.uniqueKey},
        onDiskKeys: {for (final track in onDisk) track.uniqueKey},
        onlyFresh: onlyFresh,
      );
      if (targets.isEmpty) return false;

      final options = downloads.settingsNotifier.value;
      final quality = !forceDialog && options.rememberLastQuality
          ? options.effectiveQuickQuality
          : await LxDownloadQualityDialog.show(
              trackCount: targets.length,
              singleTrack: targets.length == 1 ? targets.single : null,
              initialSettings: options,
              effectiveDir: downloads.resolveTargetDir(subfolderName: subfolderName),
              onSettingsChanged: downloads.updateSettings,
            );
      if (quality == null) return false;

      final finalTargets = targets.where((track) => downloads.latestTaskForTrack(track)?.isActive != true).toList();
      if (finalTargets.isEmpty) {
        snackyy(icon: Broken.info_circle, message: queuedMessage);
        return false;
      }

      final batchId = isSonglistBatch && finalTargets.length > 1 && options.forceSonglistOrder ? const Uuid().v4() : null;
      final added = downloads.enqueueBatch(finalTargets, quality: quality, subfolderName: subfolderName, batchId: batchId);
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
