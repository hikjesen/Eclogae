import 'dart:io';

import '../download_meta_resolver.dart';
import '../lx_download_manager.dart';
import '../lx_models.dart';
import 'video_naming.dart';

sealed class LxDownloadPayload {
  const LxDownloadPayload();

  DownloadMeta get meta;
  String get identityKey;
  String get displayTitle;
  String get displayArtist;
  String? get coverUrl;
  String get sourceLabel;
  String get badgeLabel;
  String get targetStem;
}

final class LxMusicPayload extends LxDownloadPayload {
  LxMusicPayload({required this.track, required this.requestedQuality, DownloadMeta? meta})
      : meta = meta ?? DownloadMeta(title: track.name, artist: track.singer, album: track.albumName.isEmpty ? null : track.albumName);

  @override
  final DownloadMeta meta;

  final LxTrack track;
  final String requestedQuality;

  @override
  String get identityKey => track.uniqueKey;
  @override
  String get displayTitle => meta.title;
  @override
  String get displayArtist => meta.artist;
  @override
  String? get coverUrl => track.picUrl;
  @override
  String get sourceLabel => track.source.label;
  @override
  String get badgeLabel => requestedQuality;
  @override
  String get targetStem => LxDownloadManager.baseFilenameForMeta(artist: meta.artist, title: meta.title);
}

final class VideoAudioPayload extends LxDownloadPayload {
  const VideoAudioPayload({
    required this.sourceUrl,
    required this.extractorKey,
    required this.videoId,
    required this.meta,
    required this.siteLabel,
    this.thumbnailUrl,
    this.fallbackThumbnailUrls = const <String>[],
    this.formatSelector = autoFormatSelector,
    this.qualityLabel = '自动最佳',
    this.estimatedBytes,
  });

  static const autoFormatSelector = 'ba[acodec^=flac]/ba[ext=m4a]/ba[acodec^=mp4a]/ba[acodec=mp3]/ba/b';

  final String sourceUrl;
  final String extractorKey;
  final String videoId;
  @override
  final DownloadMeta meta;
  final String siteLabel;
  final String? thumbnailUrl;
  final List<String> fallbackThumbnailUrls;
  final String formatSelector;
  final String qualityLabel;
  final int? estimatedBytes;

  @override
  String get identityKey => videoId.isEmpty ? 'video:url:${sourceUrl.trim()}' : 'video:${extractorKey.toLowerCase()}:$videoId';
  @override
  String get displayTitle => meta.title;
  @override
  String get displayArtist => meta.artist;
  @override
  String? get coverUrl => thumbnailUrl;
  @override
  String get sourceLabel => siteLabel;
  @override
  String get badgeLabel => qualityLabel;
  @override
  String get targetStem => formatVideoTrackStem(title: meta.title);
}

class StagedAudio {
  const StagedAudio({
    required this.audioFile,
    required this.extension,
    required this.targetStem,
    required this.title,
    required this.artist,
    required this.album,
    required this.exportLrc,
    this.trackNumber,
    this.trackTotal,
    this.comment,
    this.coverFile,
    this.lxTagSource,
    this.resolvedQuality,
    this.resolvedSource,
    this.resolveDetail,
    this.cleanup,
  });

  final File audioFile;
  final String extension;
  final String targetStem;
  final String title;
  final String artist;
  final String album;
  final int? trackNumber;
  final int? trackTotal;
  final String? comment;
  final File? coverFile;
  final bool exportLrc;
  final LxTrack? lxTagSource;
  final String? resolvedQuality;
  final LxPlatform? resolvedSource;
  final String? resolveDetail;
  final Future<void> Function()? cleanup;
}

class VideoProgressEvent {
  const VideoProgressEvent({required this.taskId, required this.percent, required this.etaSec, required this.line});

  final String taskId;
  final double percent;
  final int etaSec;
  final String line;
}

class VideoBridgeException implements Exception {
  const VideoBridgeException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '[$code] $message';
}

typedef VideoProgressReporter = void Function(LxDownloadStage stage, {int? receivedBytes, int? totalBytes, int? bytesPerSecond, String? resolveDetail});

abstract interface class VideoAcquirer {
  Future<StagedAudio> acquire({
    required LxDownloadTask task,
    required VideoAudioPayload payload,
    required bool useCookies,
    required VideoProgressReporter report,
    required bool Function() isCanceled,
  });

  Future<void> cancel(String taskId);
  Future<void> cleanStaleWorkDirs();
}
