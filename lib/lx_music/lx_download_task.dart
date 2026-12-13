import 'package:eclogae/class/track.dart';

import 'download_meta_resolver.dart';
import 'lx_models.dart';
import 'video/video_contracts.dart';

class LxDownloadTask {
  const LxDownloadTask({
    required this.id,
    required this.payload,
    required this.createdAt,
    this.subfolderName,
    this.batchId,
    this.stage = LxDownloadStage.queued,
    this.resolvedQuality,
    this.resolvedSource,
    this.resolveDetail,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.bytesPerSecond = 0,
    this.savedPath,
    this.lrcPath,
    this.indexedTrack,
    this.failedStage,
    this.errorMessage,
  });

  factory LxDownloadTask.music({
    required String id,
    required LxTrack track,
    required String requestedQuality,
    required DateTime createdAt,
    DownloadMeta? meta,
    String? subfolderName,
    String? batchId,
    LxDownloadStage stage = LxDownloadStage.queued,
    String? resolvedQuality,
    LxPlatform? resolvedSource,
    String? resolveDetail,
    int receivedBytes = 0,
    int totalBytes = 0,
    int bytesPerSecond = 0,
    String? savedPath,
    String? lrcPath,
    Track? indexedTrack,
    LxDownloadStage? failedStage,
    String? errorMessage,
  }) => LxDownloadTask(
    id: id,
    payload: LxMusicPayload(track: track, requestedQuality: requestedQuality, meta: meta),
    createdAt: createdAt,
    subfolderName: subfolderName ?? meta?.subDir,
    batchId: batchId,
    stage: stage,
    resolvedQuality: resolvedQuality,
    resolvedSource: resolvedSource,
    resolveDetail: resolveDetail,
    receivedBytes: receivedBytes,
    totalBytes: totalBytes,
    bytesPerSecond: bytesPerSecond,
    savedPath: savedPath,
    lrcPath: lrcPath,
    indexedTrack: indexedTrack,
    failedStage: failedStage,
    errorMessage: errorMessage,
  );

  factory LxDownloadTask.video({
    required String id,
    required VideoAudioPayload payload,
    required DateTime createdAt,
    String? subfolderName,
    String? batchId,
    LxDownloadStage stage = LxDownloadStage.queued,
    String? resolvedQuality,
    LxPlatform? resolvedSource,
    String? resolveDetail,
    int receivedBytes = 0,
    int totalBytes = 0,
    int bytesPerSecond = 0,
    String? savedPath,
    String? lrcPath,
    Track? indexedTrack,
    LxDownloadStage? failedStage,
    String? errorMessage,
  }) => LxDownloadTask(
    id: id,
    payload: payload,
    createdAt: createdAt,
    subfolderName: subfolderName ?? payload.meta.subDir,
    batchId: batchId,
    stage: stage,
    resolvedQuality: resolvedQuality,
    resolvedSource: resolvedSource,
    resolveDetail: resolveDetail,
    receivedBytes: receivedBytes,
    totalBytes: totalBytes,
    bytesPerSecond: bytesPerSecond,
    savedPath: savedPath,
    lrcPath: lrcPath,
    indexedTrack: indexedTrack,
    failedStage: failedStage,
    errorMessage: errorMessage,
  );

  final String id;
  final LxDownloadPayload payload;
  final String? subfolderName;
  final String? batchId;
  final LxDownloadStage stage;
  final String? resolvedQuality;
  final LxPlatform? resolvedSource;
  final String? resolveDetail;
  final int receivedBytes;
  final int totalBytes;
  final int bytesPerSecond;
  final String? savedPath;
  final String? lrcPath;
  final Track? indexedTrack;
  final LxDownloadStage? failedStage;
  final String? errorMessage;
  final DateTime createdAt;

  LxTrack? get musicTrack => switch (payload) {
    LxMusicPayload(:final track) => track,
    VideoAudioPayload() => null,
  };

  String get requestedQuality => switch (payload) {
    LxMusicPayload(:final requestedQuality) => requestedQuality,
    VideoAudioPayload(:final qualityLabel) => qualityLabel,
  };

  bool get isActive => switch (stage) {
    LxDownloadStage.completed || LxDownloadStage.failed || LxDownloadStage.canceled => false,
    _ => true,
  };

  String get stageLabel => labelForStage(stage);

  String labelForStage(LxDownloadStage step) => step == LxDownloadStage.verifying && payload is VideoAudioPayload ? '处理中' : step.label;

  bool get canRetry => stage == LxDownloadStage.failed || stage == LxDownloadStage.canceled;
  bool get canCancel => isActive && stage != LxDownloadStage.tagging && stage != LxDownloadStage.indexing;
  double? get progress => totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0).toDouble() : null;

  LxDownloadTask copyWith({
    LxDownloadPayload? payload,
    LxDownloadStage? stage,
    String? resolvedQuality,
    LxPlatform? resolvedSource,
    String? resolveDetail,
    int? receivedBytes,
    int? totalBytes,
    int? bytesPerSecond,
    String? savedPath,
    String? lrcPath,
    Track? indexedTrack,
    LxDownloadStage? failedStage,
    String? errorMessage,
  }) => LxDownloadTask(
    id: id,
    payload: payload ?? this.payload,
    createdAt: createdAt,
    subfolderName: subfolderName,
    batchId: batchId,
    stage: stage ?? this.stage,
    resolvedQuality: resolvedQuality ?? this.resolvedQuality,
    resolvedSource: resolvedSource ?? this.resolvedSource,
    resolveDetail: resolveDetail ?? this.resolveDetail,
    receivedBytes: receivedBytes ?? this.receivedBytes,
    totalBytes: totalBytes ?? this.totalBytes,
    bytesPerSecond: bytesPerSecond ?? this.bytesPerSecond,
    savedPath: savedPath ?? this.savedPath,
    lrcPath: lrcPath ?? this.lrcPath,
    indexedTrack: indexedTrack ?? this.indexedTrack,
    failedStage: failedStage ?? this.failedStage,
    errorMessage: errorMessage ?? this.errorMessage,
  );
}
