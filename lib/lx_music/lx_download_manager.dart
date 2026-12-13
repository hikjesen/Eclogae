import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'package:eclogae/class/faudiomodel.dart';
import 'package:eclogae/class/track.dart';
import 'package:eclogae/controller/directory_index.dart';
import 'package:eclogae/controller/files_download_manager.dart';
import 'package:eclogae/controller/indexer_controller.dart';
import 'package:eclogae/controller/platform/namida_channel/namida_channel.dart';
import 'package:eclogae/controller/settings_controller.dart';
import 'package:eclogae/controller/tagger_controller.dart';
import 'package:eclogae/core/constants.dart';

import 'download_meta_resolver.dart';
import 'lx_audio_sniffer.dart';
import 'lx_bridge_service.dart';
import 'lx_download_resolver.dart';
import 'lx_download_task.dart';
import 'lx_models.dart';
import 'lx_track_matching.dart' as matching;
import 'lx_user_api_store.dart';
import 'video/video_acquirer.dart';
import 'video/video_contracts.dart';

class LxDownloadManager {
  LxDownloadManager._();

  @visibleForTesting
  LxDownloadManager.forTesting({
    required Directory directory,
    required Future<StagedAudio> Function(LxDownloadTask, LxDownloadSettings) acquire,
    required Future<String?> Function(LxTrack, LxDownloadSettings) fetchLyrics,
    required Future<String?> Function({required String path, required FTags newTags}) writeTagsRaw,
    required Future<void> Function(List<String>) scanMediaFiles,
    required Future<Track?> Function(String) indexTrack,
  }) {
    settingsNotifier.value = LxDownloadSettings(downloadDir: directory.path);
    _settingsLoaded = true;
    _loading = Future<void>.value();
    _tempDir = Future.value(directory);
    _acquire = acquire;
    _loadLyrics = fetchLyrics;
    _writeTagsRaw = writeTagsRaw;
    _scanMediaFiles = scanMediaFiles;
    _indexTrack = indexTrack;
  }

  static final inst = LxDownloadManager._();
  static const _downloadUa = 'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36';
  static final _lrcTimestamp = RegExp(r'\[(\d{1,4}):([0-5]\d)(?:[.:](\d{1,3}))?\]');

  final tasksNotifier = ValueNotifier<List<LxDownloadTask>>(const []);
  final settingsNotifier = ValueNotifier<LxDownloadSettings>(const LxDownloadSettings());
  final activeCountNotifier = ValueNotifier<int>(0);
  final existingFilesVersion = ValueNotifier<int>(0);

  final _store = LxUserApiStore();
  final _bridge = LxBridgeService.inst;
  final _useLoadedQuality = <String>{};
  final VideoAcquirer _videoAcquirer = DefaultVideoAcquirer();
  late final Future<void> _videoCacheCleanup = _videoAcquirer.cleanStaleWorkDirs();
  // Retain tag inputs for retries after commit. Temporary files belong to the acquisition.
  final _committedAudio = <String, _CommittedAudio>{};
  final _running = <String, _RunningTask>{};
  final _existingFilesByDir = <String, Map<String, String>>{};
  final _existingFilesAnyDir = <String, List<String>>{};
  final _uncommittedAudioPaths = <String>{};
  late Future<Directory> _tempDir = getApplicationSupportDirectory().then((dir) => Directory(p.join(dir.path, 'lx_music', 'tmp')));
  late var _acquire = (LxDownloadTask task, LxDownloadSettings options) => switch (task.payload) {
    LxMusicPayload payload => _acquireLx(task, payload, options),
    VideoAudioPayload payload => _acquireVideo(task, payload, options),
  };
  late var _loadLyrics = _fetchLyrics;
  late var _writeTagsRaw = NamidaTaggerController.inst.writeTagsRaw;
  late var _scanMediaFiles = NamidaChannel.inst.scanMediaFilesTry;
  late var _indexTrack = Indexer.inst.convertPathToTracksAndAddToListsSingle;

  Future<void>? _loading;
  bool _settingsLoaded = false;
  Future<void> _settingsWrites = Future.value();
  String? _existingFilesDirectory;
  ({Map<String, Map<String, String>> byDir, Map<String, List<String>> anyDir})? _existingFilesScan;

  Future<void> ensureLoaded() => _loading ??= _loadSettings();

  Future<void> reloadSettingsFromStorage() async {
    if (!_settingsLoaded) return;
    await _settingsWrites;
    await _applySettings(await _store.loadSettings());
  }

  Future<void> _loadSettings() async {
    unawaited(_videoCacheCleanup);
    try {
      final loaded = await _store.loadSettings();
      _settingsLoaded = true;
      await _applySettings(loaded);
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<void> updateSettings(LxDownloadSettings next) async {
    _validateQuality(next.preferredQuality, 'preferredQuality');
    _validateQuality(next.previewQuality, 'previewQuality');
    final selected = next.lastSelectedQuality;
    if (selected != null) _validateQuality(selected, 'lastSelectedQuality');
    if (!LxDownloadSettings.concurrentOptions.contains(next.maxConcurrent)) {
      throw ArgumentError.value(next.maxConcurrent, 'maxConcurrent', '不支持的并行下载数量');
    }
    await _writeSettings((_) => next);
  }

  Future<void> recordSelectedQuality(String quality) async {
    _validateQuality(quality, 'lastSelectedQuality');
    await _writeSettings((current) => current.copyWith(lastSelectedQuality: quality));
  }

  static void _validateQuality(String quality, String field) {
    if (!LxDownloadSettings.qualityOptions.contains(quality)) {
      throw ArgumentError.value(quality, field, '不支持的下载音质');
    }
  }

  Future<void> _writeSettings(LxDownloadSettings Function(LxDownloadSettings) edit) async {
    final previous = _settingsWrites;
    final done = Completer<void>();
    _settingsWrites = done.future;
    try {
      await previous;
      await ensureLoaded();
      final next = edit(settingsNotifier.value);
      await _store.saveSettings(next);
      await _applySettings(next);
    } finally {
      done.complete();
    }
  }

  Future<void> _applySettings(LxDownloadSettings next) async {
    // Restoring the library's scan folders can also change the default download directory.
    final directoryChanged = normalizeDirKey(_effectiveDownloadDir(next)) != _existingFilesDirectory;
    if (directoryChanged) {
      _existingFilesDirectory = null;
      _existingFilesScan = null;
      _existingFilesByDir.clear();
      _existingFilesAnyDir.clear();
    }
    settingsNotifier.value = next;
    if (directoryChanged) await refreshExistingFiles();
    _startWorkers();
  }

  String resolveEffectiveDownloadDir() => _effectiveDownloadDir(settingsNotifier.value);

  String resolveTargetDir({String? subfolderName}) => p.normalize(p.absolute(_targetDir(settingsNotifier.value, subfolderName: subfolderName)));

  static String normalizeDirKey(String dir) {
    final path = p.normalize(p.absolute(dir));
    return Platform.isWindows || Platform.isAndroid ? path.toLowerCase() : path;
  }

  String _targetDir(LxDownloadSettings options, {String? subfolderName}) {
    final root = _effectiveDownloadDir(options);
    if (!options.archiveSonglistToSubfolder) return root;
    final sub = sanitizeSubfolderName(subfolderName);
    return sub == null ? root : p.join(root, sub);
  }

  String _effectiveDownloadDir(LxDownloadSettings options) {
    final configured = options.downloadDir?.trim();
    if (configured != null && configured.isNotEmpty) return configured;
    for (final dir in settings.directoriesToScan.value.whereType<DirectoryIndexLocal>()) {
      if (dir.existsSync()) return dir.sourceRaw;
    }
    return AppDirs.YOUTUBE_DOWNLOADS_DEFAULT;
  }

  Future<void> refreshExistingFiles() async {
    final directory = p.normalize(p.absolute(resolveEffectiveDownloadDir()));
    final directoryKey = normalizeDirKey(directory);
    if (directoryKey != _existingFilesDirectory) {
      _existingFilesDirectory = directoryKey;
      _existingFilesByDir.clear();
      _existingFilesAnyDir.clear();
    }
    final scan = _existingFilesScan = (byDir: <String, Map<String, String>>{}, anyDir: <String, List<String>>{});
    try {
      await for (final entry in Directory(directory).list(recursive: true, followLinks: false)) {
        if (entry is! File || _uncommittedAudioPaths.contains(entry.path)) continue;
        final extension = p.extension(entry.path).toLowerCase();
        if (LxAudioSniffer.audioExtensions.any((audioExtension) => extension == '.$audioExtension')) {
          _indexAudioPath(entry.path, scan.byDir, scan.anyDir);
        }
      }
    } on FileSystemException catch (error) {
      if (error is! PathNotFoundException) _log('warning', '读取下载目录失败：${_reason(error)}');
    }
    if (!identical(_existingFilesScan?.byDir, scan.byDir)) return;
    _existingFilesScan = null;
    _existingFilesByDir
      ..clear()
      ..addAll(scan.byDir);
    _existingFilesAnyDir
      ..clear()
      ..addAll(scan.anyDir);
    existingFilesVersion.value++;
  }

  static void _indexAudioPath(String path, Map<String, Map<String, String>> byDir, Map<String, List<String>> anyDir) {
    final name = p.basenameWithoutExtension(path).toLowerCase();
    (byDir[normalizeDirKey(p.dirname(path))] ??= {})[name] = path;
    final paths = anyDir[name] ??= [];
    if (!paths.contains(path)) paths.add(path);
  }

  String? cachedExistingAudioPath(LxTrack track, {String? subfolderName}) =>
      _existingFilesByDir[normalizeDirKey(resolveTargetDir(subfolderName: subfolderName))]?[baseFilenameFor(track).toLowerCase()];

  String? findExistingAudioPath(LxTrack track, {String? subfolderName}) {
    return _findStemInDir(baseFilenameFor(track), subfolderName);
  }

  String? findExistingAudioPathForMeta(DownloadMeta meta, {String? subfolderName}) =>
      _findStemInDir(baseFilenameForMeta(artist: meta.artist, title: meta.title), subfolderName ?? meta.subDir);

  String? _findStemInDir(String stem, String? subfolderName) {
    final directory = resolveTargetDir(subfolderName: subfolderName);
    final cached = _existingFilesByDir[normalizeDirKey(directory)]?[stem.toLowerCase()];
    if (cached != null && _isAvailableAudio(cached)) return cached;
    return _audioPaths(directory, stem).where(_isAvailableAudio).firstOrNull;
  }

  bool _isAvailableAudio(String path) => !_uncommittedAudioPaths.contains(path) && File(path).existsSync();

  static Iterable<String> _audioPaths(String directory, String base) {
    final stem = p.join(directory, base);
    return LxAudioSniffer.audioExtensions.map((extension) => '$stem.$extension');
  }

  String? cachedExistingAudioPathAnywhere(LxTrack track) => _existingAudioPathAnywhere(track, probeRoot: false);

  String? findExistingAudioPathAnywhere(LxTrack track) => _existingAudioPathAnywhere(track, probeRoot: true);

  String? _existingAudioPathAnywhere(LxTrack track, {required bool probeRoot}) {
    final base = baseFilenameFor(track);
    final cached = _existingFilesAnyDir[base.toLowerCase()] ?? const <String>[];
    final candidates = [
      ...cached,
      if (probeRoot)
        for (final path in _audioPaths(resolveTargetDir(), base))
          if (!cached.any((known) => p.equals(known, path))) path,
    ];
    return matching.selectUnambiguousLocalAudio(
      track: track,
      candidatePaths: candidates.where(_isAvailableAudio),
      lookupMeta: (path) {
        final trExt = Indexer.inst.allTracksMappedByPath[path];
        return trExt == null ? null : (album: trExt.originalAlbum, durationMs: trExt.durationMS);
      },
    );
  }

  String? cachedExistingVideoPath(VideoAudioPayload item, {String? subfolderName}) =>
      _existingFilesByDir[normalizeDirKey(resolveTargetDir(subfolderName: item.meta.subDir ?? subfolderName))]?[item.targetStem.toLowerCase()];

  String? findExistingVideoPath(VideoAudioPayload item, {String? subfolderName}) =>
      _findStemInDir(item.targetStem, item.meta.subDir ?? subfolderName);

  LxDownloadTask? latestTaskForIdentityKey(String identityKey, {String? subfolderName}) =>
      selectLatestTaskForIdentityKey(tasksNotifier.value, identityKey, normalizeDirKey(resolveTargetDir(subfolderName: subfolderName)));

  LxDownloadTask? latestTaskForTrack(LxTrack track, {String? subfolderName}) =>
      latestTaskForIdentityKey(track.uniqueKey, subfolderName: subfolderName);

  @visibleForTesting
  static LxDownloadTask? selectLatestTaskForTrack(List<LxDownloadTask> tasks, LxTrack track, String targetDirKey) =>
      selectLatestTaskForIdentityKey(tasks, track.uniqueKey, targetDirKey);

  @visibleForTesting
  static LxDownloadTask? selectLatestTaskForIdentityKey(List<LxDownloadTask> tasks, String identityKey, String targetDirKey) {
    LxDownloadTask? latest;
    for (final task in tasks.reversed) {
      if (task.payload.identityKey != identityKey) continue;
      if (task.isActive) return task;
      if (task.stage == LxDownloadStage.completed) {
        final path = task.savedPath;
        if (path == null || normalizeDirKey(p.dirname(path)) != targetDirKey) continue;
      }
      latest ??= task;
    }
    return latest;
  }

  ({List<LxTrack> fresh, List<LxTrack> inQueue, List<LxTrack> onDisk}) classifyDuplicates(Iterable<LxTrack> tracks, {String? subfolderName}) {
    return _classify(tracks, (track) => track.uniqueKey, (track) => findExistingAudioPath(track, subfolderName: subfolderName));
  }

  ({List<LxMusicPayload> fresh, List<LxMusicPayload> inQueue, List<LxMusicPayload> onDisk}) classifyMusicPayloads(Iterable<LxMusicPayload> payloads) =>
      _classify(payloads, (item) => item.identityKey, (item) => findExistingAudioPathForMeta(item.meta));

  ({List<VideoAudioPayload> fresh, List<VideoAudioPayload> inQueue, List<VideoAudioPayload> onDisk}) classifyVideoDuplicates(
    Iterable<VideoAudioPayload> items, {
    String? subfolderName,
  }) => _classify(items, (item) => item.identityKey, (item) => findExistingVideoPath(item, subfolderName: subfolderName));

  ({List<T> fresh, List<T> inQueue, List<T> onDisk}) _classify<T>(Iterable<T> items, String Function(T) key, String? Function(T) existing) {
    final queuedKeys = {for (final task in tasksNotifier.value) if (task.isActive) task.payload.identityKey};
    final fresh = <T>[];
    final inQueue = <T>[];
    final onDisk = <T>[];
    for (final item in items) {
      if (queuedKeys.contains(key(item))) {
        inQueue.add(item);
      } else if (existing(item) != null) {
        onDisk.add(item);
      } else {
        fresh.add(item);
      }
    }
    return (fresh: fresh, inQueue: inQueue, onDisk: onDisk);
  }

  LxDownloadTask enqueue(LxTrack track, {String? quality, String? subfolderName, String? batchId}) =>
      enqueueBatch([track], quality: quality, subfolderName: subfolderName, batchId: batchId).single;

  List<LxDownloadTask> enqueueBatch(Iterable<LxTrack> tracks, {String? quality, String? subfolderName, String? batchId}) {
    final requested = quality ?? settingsNotifier.value.effectiveQuickQuality;
    return _enqueue([
      for (final track in tracks)
        LxMusicPayload(track: track, requestedQuality: requested, meta: resolveSingle(track.toMetaSource(), null, subDir: subfolderName)),
    ], batchId: batchId, useLoadedQuality: quality == null && !_settingsLoaded);
  }

  List<LxDownloadTask> enqueuePayloads(Iterable<LxMusicPayload> payloads, {String? batchId}) => _enqueue(payloads, batchId: batchId);

  List<LxDownloadTask> enqueueVideo(Iterable<VideoAudioPayload> items, {String? subfolderName, String? batchId}) =>
      _enqueue(items, subfolderName: subfolderName, batchId: batchId);

  List<LxDownloadTask> _enqueue(Iterable<LxDownloadPayload> items, {String? subfolderName, String? batchId, bool useLoadedQuality = false}) {
    final now = DateTime.now();
    final added = [
      for (final item in items)
        LxDownloadTask(
          id: const Uuid().v4(), payload: item, createdAt: now,
          subfolderName: sanitizeSubfolderName(item.meta.subDir ?? subfolderName), batchId: batchId,
        ),
    ];
    if (useLoadedQuality) _useLoadedQuality.addAll(added.map((task) => task.id));
    if (added.isNotEmpty) {
      _publish([...tasksNotifier.value, ...added]);
      _startWorkers();
    }
    return added;
  }

  Future<void> cancel(String taskId) async {
    final task = _find(taskId);
    if (task == null || !task.canCancel) return;
    if (task.stage == LxDownloadStage.queued) {
      _replace(task.copyWith(stage: LxDownloadStage.canceled));
      return;
    }
    final running = _running[taskId]!;
    if (running.cancelRequested) return;
    running.cancelRequested = true;
    if (task.payload is VideoAudioPayload) {
      await (running.stopPending = _stopVideo(taskId));
      return;
    }
    final file = running.downloadingFile;
    if (file != null) await (running.stopPending = _stopDownload(file));
  }

  void retry(String taskId) {
    final task = _find(taskId);
    if (task == null || !task.canRetry) return;
    final reuseAudio = _canReuseAudio(task);
    if (!reuseAudio) _committedAudio.remove(task.id);
    _replace(_queuedCopy(task, reuseAudio: reuseAudio));
    _startWorkers();
  }

  bool _canReuseAudio(LxDownloadTask task) {
    final path = task.savedPath;
    return path != null && File(path).existsSync() && _committedAudio.containsKey(task.id);
  }

  void removeTask(String taskId) => _removeFinished((task) => task.id == taskId);

  void clearFinished() => _removeFinished((_) => true);

  void _removeFinished(bool Function(LxDownloadTask) matches) {
    final kept = <LxDownloadTask>[];
    for (final task in tasksNotifier.value) {
      if (task.isActive || !matches(task)) {
        kept.add(task);
      } else {
        _useLoadedQuality.remove(task.id);
        _committedAudio.remove(task.id);
      }
    }
    if (kept.length != tasksNotifier.value.length) _publish(kept);
  }

  LxDownloadTask _queuedCopy(LxDownloadTask task, {required bool reuseAudio}) => LxDownloadTask(
    id: task.id,
    payload: task.payload,
    createdAt: task.createdAt,
    subfolderName: task.subfolderName,
    batchId: task.batchId,
    resolvedQuality: reuseAudio ? task.resolvedQuality : null,
    resolvedSource: reuseAudio ? task.resolvedSource : null,
    resolveDetail: reuseAudio ? task.resolveDetail : null,
    receivedBytes: reuseAudio ? task.receivedBytes : 0,
    totalBytes: reuseAudio ? task.totalBytes : 0,
    savedPath: reuseAudio ? task.savedPath : null,
    lrcPath: reuseAudio ? task.lrcPath : null,
  );

  LxDownloadTask? _find(String id) => tasksNotifier.value.where((task) => task.id == id).firstOrNull;

  void _publish(List<LxDownloadTask> tasks) {
    tasksNotifier.value = List.unmodifiable(tasks);
    activeCountNotifier.value = tasksNotifier.value.where((task) => task.isActive).length;
  }

  void _replace(LxDownloadTask next) => _publish([for (final task in tasksNotifier.value) task.id == next.id ? next : task]);

  @visibleForTesting
  static LxDownloadTask? pickNextQueuedTask(List<LxDownloadTask> tasks, Set<String> runningIds) {
    final runningBatchIds = {for (final task in tasks) if (runningIds.contains(task.id) && task.batchId != null) task.batchId!};
    for (final task in tasks) {
      if (task.stage == LxDownloadStage.queued && !runningIds.contains(task.id) && (task.batchId == null || !runningBatchIds.contains(task.batchId))) {
        return task;
      }
    }
    return null;
  }

  void _startWorkers() {
    while (_running.length < settingsNotifier.value.maxConcurrent) {
      final task = pickNextQueuedTask(tasksNotifier.value, _running.keys.toSet());
      if (task == null) break;
      final wasIdle = _running.isEmpty;
      _running[task.id] = _RunningTask();
      if (wasIdle) unawaited(_keepRunning(true));
      unawaited(_process(task));
    }
  }

  Future<void> _process(LxDownloadTask task) async {
    final id = task.id;
    final running = _running[id]!;
    StagedAudio? staged;
    try {
      final resumed = _canReuseAudio(task);
      if (!resumed && task.savedPath != null) {
        _committedAudio.remove(id);
        task = _queuedCopy(task, reuseAudio: false);
      }
      _replace(task.copyWith(stage: resumed ? _committedAudio[id]!.nextStage : LxDownloadStage.resolving));
      await ensureLoaded();
      _checkCanceled(id);
      final options = settingsNotifier.value;
      if (_useLoadedQuality.remove(id)) {
        _replace(_find(id)!.copyWith(payload: LxMusicPayload(track: task.musicTrack!, requestedQuality: options.effectiveQuickQuality, meta: task.payload.meta)));
      }
      if (!resumed) {
        final current = _find(id)!;
        staged = await _acquire(current, options);
        await _commitAudio(current, staged);
      }
      final completed = await _tagAndIndex(_find(id)!, _committedAudio[id]!, options, staged?.coverFile);
      _committedAudio.remove(id);
      _replace(completed);
    } catch (error) {
      final current = _find(id)!;
      if (running.cancelRequested || error is DownloadCanceledException || (error is VideoBridgeException && error.code == 'CANCELED')) {
        _replace(current.copyWith(stage: LxDownloadStage.canceled, bytesPerSecond: 0));
      } else {
        final message = '[${current.stageLabel}] ${_reason(error)}';
        _log('error', message);
        _replace(current.copyWith(stage: LxDownloadStage.failed, bytesPerSecond: 0, failedStage: current.stage, errorMessage: message));
      }
    } finally {
      try {
        await staged?.cleanup?.call();
      } on FileSystemException catch (error) {
        _log('warning', '文件清理失败：${_reason(error)}');
      }
      await running.stopPending;
      _running.remove(id);
      if (_running.isEmpty) unawaited(_keepRunning(false));
      _startWorkers();
    }
  }

  Future<StagedAudio> _acquireVideo(LxDownloadTask task, VideoAudioPayload payload, LxDownloadSettings options) async {
    await _videoCacheCleanup;
    _checkCanceled(task.id);
    return _videoAcquirer.acquire(
      taskId: task.id, payload: payload, useCookies: options.videoUseCookies,
      isCanceled: () => _running[task.id]!.cancelRequested,
      report: (stage, {receivedBytes, totalBytes, bytesPerSecond, resolveDetail}) {
        _replace(_find(task.id)!.copyWith(
          stage: stage, receivedBytes: receivedBytes, totalBytes: totalBytes, bytesPerSecond: bytesPerSecond, resolveDetail: resolveDetail,
        ));
      },
    );
  }

  Future<StagedAudio> _acquireLx(LxDownloadTask task, LxMusicPayload payload, LxDownloadSettings options) async {
    final id = task.id;
    _checkCanceled(id);
    final resolved = await LxDownloadResolver.resolve(
      track: payload.track,
      preferredQuality: task.requestedQuality,
      autoSwitchSource: options.autoSwitchSource,
    );
    _checkCanceled(id);
    _log('info', '[${LxDownloadStage.resolving.label}] ${resolved.detail}');
    _replace(task.copyWith(
      stage: LxDownloadStage.downloading,
      resolvedQuality: resolved.quality,
      resolvedSource: resolved.track.source,
      resolveDetail: resolved.detail,
    ));

    _checkCanceled(id);
    final probedTotal = await _bridge.probeContentLength(resolved.url, headers: const {'User-Agent': _downloadUa});
    _checkCanceled(id);
    if (probedTotal != null) _replace(_find(id)!.copyWith(totalBytes: probedTotal));

    final part = File(p.join((await _tempDir).path, '$id.${const Uuid().v4()}.part'));
    try {
      await _download(id, resolved.url, part, totalBytes: probedTotal ?? 0);
      _checkCanceled(id);
      _replace(_find(id)!.copyWith(stage: LxDownloadStage.verifying, bytesPerSecond: 0));
      _checkCanceled(id);
      final extension = await LxAudioSniffer.verifyAndDetectExtension(part);
      return StagedAudio(
        audioFile: part, extension: extension, targetStem: payload.targetStem, title: payload.meta.title,
        artist: payload.meta.artist, album: payload.meta.album ?? '', trackNumber: payload.meta.trackNumber, trackTotal: payload.meta.trackTotal,
        exportLrc: options.exportLrc, lxTagSource: resolved.track,
        resolvedQuality: resolved.quality, resolvedSource: resolved.track.source, resolveDetail: resolved.detail,
        cleanup: () => _deleteTemp(part),
      );
    } catch (_) {
      await _deleteTemp(part);
      if (_running[id]!.cancelRequested) FilesDownloadManager.deleteDownloadFiles(part);
      rethrow;
    }
  }

  Future<void> _download(String id, String url, File part, {required int totalBytes}) async {
    await part.parent.create(recursive: true);
    final downloader = FilesDownloadManager.inst;
    if (!downloader.isInitialized) await downloader.initialize();
    _checkCanceled(id);

    final running = _running[id]!;
    running.downloadingFile = part;
    running.speedSampleStart = DateTime.now();
    try {
      final result = await downloader.download(
        url: Uri.parse(url),
        headers: const {'User-Agent': _downloadUa},
        file: part,
        totalBytes: totalBytes,
        threads: 1,
        downloadingStream: (bytes) => _updateProgress(id, bytes),
      );
      if (result != null) throw result;
    } finally {
      running.downloadingFile = null;
      final stop = running.stopPending;
      running.stopPending = null;
      if (stop != null) await stop;
    }
  }

  void _updateProgress(String id, int bytesDelta) {
    final task = _find(id);
    if (task == null || task.stage != LxDownloadStage.downloading) return;
    final running = _running[id]!;
    if (running.cancelRequested) return;

    final received = task.receivedBytes + bytesDelta;
    final nextBytes = received < 0 ? 0 : received;
    if (bytesDelta > 0) running.speedSampleBytes += bytesDelta;
    var bytesPerSecond = task.bytesPerSecond;
    final now = DateTime.now();
    final elapsedMs = now.difference(running.speedSampleStart).inMilliseconds;
    if (elapsedMs >= 500) {
      bytesPerSecond = running.speedSampleBytes * 1000 ~/ elapsedMs;
      running.speedSampleBytes = 0;
      running.speedSampleStart = now;
    }
    _replace(task.copyWith(
      receivedBytes: nextBytes,
      totalBytes: task.totalBytes > 0 && nextBytes > task.totalBytes ? nextBytes : task.totalBytes,
      bytesPerSecond: bytesPerSecond,
    ));
  }

  Future<void> _stopVideo(String taskId) async {
    try {
      await _videoAcquirer.cancel(taskId);
    } catch (error) {
      _log('warning', '停止视频下载失败：$error');
    }
  }

  Future<void> _stopDownload(File file) async {
    try {
      await FilesDownloadManager.inst.stopDownload(file: file);
    } catch (error) {
      _log('warning', '[${LxDownloadStage.downloading.label}] 停止下载失败：${_reason(error)}');
    }
  }

  void _checkCanceled(String id) {
    if (_running[id]!.cancelRequested) throw const DownloadCanceledException();
  }

  static String baseFilenameFor(LxTrack track) => matching.baseFilenameForTrack(track);

  static String baseFilenameForMeta({required String artist, required String title}) => matching.baseFilenameForMeta(artist: artist, title: title);

  static String? sanitizeSubfolderName(String? raw) => matching.sanitizeSubfolderName(raw);

  static File _allocateFile(Directory dir, String base, String extension, {required bool exportLrc}) {
    for (var n = 1; ; n++) {
      final stem = p.join(dir.path, n == 1 ? base : '$base ($n)');
      final path = '$stem.$extension';
      if (FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.notFound) continue;
      if (exportLrc &&
          (FileSystemEntity.typeSync('$stem.lrc', followLinks: false) != FileSystemEntityType.notFound ||
              LxAudioSniffer.audioExtensions.any((ext) => ext != extension && FileSystemEntity.typeSync('$stem.$ext', followLinks: false) != FileSystemEntityType.notFound))) {
        continue;
      }
      final file = File(path);
      try {
        file.createSync(exclusive: true);
        return file;
      } on PathExistsException {
        continue;
      }
    }
  }

  Future<void> _commitAudio(LxDownloadTask task, StagedAudio staged) async {
    final id = task.id;
    final size = await staged.audioFile.length();
    final dir = await Directory(resolveTargetDir(subfolderName: task.subfolderName)).create(recursive: true);
    _checkCanceled(id);
    final target = _allocateFile(dir, staged.targetStem, staged.extension, exportLrc: staged.exportLrc);
    _uncommittedAudioPaths.add(target.path);
    var committed = false;
    try {
      await _move(staged.audioFile, target);
      _checkCanceled(id);
      _committedAudio[id] = _CommittedAudio(staged);
      committed = true;
      _uncommittedAudioPaths.remove(target.path);
      final root = _existingFilesDirectory;
      final dirKey = normalizeDirKey(p.dirname(target.path));
      final cacheTarget = root != null && (dirKey == root || p.isWithin(root, dirKey));
      if (cacheTarget) {
        _indexAudioPath(target.path, _existingFilesByDir, _existingFilesAnyDir);
        final scan = _existingFilesScan;
        if (scan != null) _indexAudioPath(target.path, scan.byDir, scan.anyDir);
      }
      _replace(_find(id)!.copyWith(
        stage: LxDownloadStage.tagging, receivedBytes: size, totalBytes: size, bytesPerSecond: 0, savedPath: target.path,
        resolvedQuality: staged.resolvedQuality, resolvedSource: staged.resolvedSource, resolveDetail: staged.resolveDetail,
      ));
      if (cacheTarget) existingFilesVersion.value++;
    } finally {
      if (!committed) {
        await _deleteTemp(target);
        _uncommittedAudioPaths.remove(target.path);
      }
    }
  }

  static Future<void> _move(File part, File target) async {
    try {
      await part.rename(target.path);
    } on FileSystemException {
      await part.copy(target.path);
      await part.delete();
    }
  }

  Future<LxDownloadTask> _tagAndIndex(LxDownloadTask task, _CommittedAudio committed, LxDownloadSettings options, File? stagedCover) async {
    final path = task.savedPath!;
    if (!committed.tagsWritten) {
      final audio = committed.audio;
      final source = audio.lxTagSource;
      final temporaryCover = options.embedCover && stagedCover == null ? await _saveCover(task, source, committed.retryArtwork) : null;
      final cover = options.embedCover ? stagedCover ?? temporaryCover : null;
      try {
        if (task.lrcPath == null && audio.exportLrc && options.exportLrc && source != null) {
          final lyrics = committed.lyrics ??= await _loadLyrics(source, options);
          if (lyrics != null) {
            final lrc = await _saveLyrics(path, lyrics, task.id);
            if (lrc != null) _replace(task = task.copyWith(lrcPath: lrc));
          }
        }
        final error = await _writeTagsRaw(
          path: path,
          newTags: FTags.edit(
            path: path,
            title: audio.title,
            artist: audio.artist.isEmpty ? null : audio.artist,
            album: audio.album.isEmpty ? null : audio.album,
            trackNumber: audio.trackNumber?.toString(),
            trackTotal: audio.trackTotal?.toString(),
            comment: audio.comment,
            artwork: cover == null ? FArtwork.dummy() : FArtwork(file: cover),
            lyrics: committed.lyrics,
          ),
        );
        if (error != null) throw StateError('音频已保存，写入标签失败：$error');
        committed.tagsWritten = true;
        committed.retryArtwork = null;
        committed.lyrics = null;
        _replace(task = task.copyWith(stage: LxDownloadStage.indexing));
      } finally {
        if (!committed.tagsWritten && options.embedCover && stagedCover != null) await committed.retainArtwork(stagedCover, _tagWarning);
        if (temporaryCover != null) await _deleteTemp(temporaryCover);
      }
    }
    await _scanMediaFiles([path]);
    final indexed = await _indexTrack(path);
    if (indexed == null) throw StateError('音频已保存，曲库入库失败');
    return task.copyWith(stage: LxDownloadStage.completed, indexedTrack: indexed);
  }

  Future<File?> _saveCover(LxDownloadTask task, LxTrack? source, Uint8List? retained) async {
    File? cover;
    try {
      final Uint8List bytes;
      if (retained != null) {
        bytes = retained;
      } else {
        if (source == null) return null;
        final url = [task.payload.coverUrl, source.picUrl].nonNulls.firstWhere((url) => url.trim().isNotEmpty, orElse: () => '');
        final resolvedUrl = url.isNotEmpty ? url : await _bridge.fetchPic(track: source);
        if (resolvedUrl == null || resolvedUrl.trim().isEmpty) return null;
        bytes = await _bridge.fetchBinary(resolvedUrl);
      }
      if (!LxAudioSniffer.isValidImageBytes(bytes)) throw const FormatException('无法识别封面文件头');
      final extension = switch (bytes.first) { 0xff => 'jpg', 0x89 => 'png', _ => 'webp' };
      cover = File(p.join((await _tempDir).path, '${task.id}.cover.$extension'));
      await cover.parent.create(recursive: true);
      await cover.writeAsBytes(bytes);
      return cover;
    } catch (error) {
      _tagWarning('封面获取失败：${_reason(error)}');
      if (cover != null) await _deleteTemp(cover);
      return null;
    }
  }

  Future<String?> _fetchLyrics(LxTrack source, LxDownloadSettings options) async {
    try {
      final result = await _bridge.fetchLyric(track: source);
      final original = result.lyric.trim();
      if (original.isEmpty) return null;
      return mergeLyrics(original, [
        if (options.includeTranslationLyric) result.tlyric,
        if (options.includeRomanizationLyric) result.rlyric,
      ]);
    } catch (error) {
      _tagWarning('歌词获取失败：${_reason(error)}');
      return null;
    }
  }

  Future<String?> _saveLyrics(String audioPath, String lyrics, String id) async {
    final path = '${p.withoutExtension(audioPath)}.lrc';
    final staging = File(p.join(p.dirname(path), '.lx-$id.lrc.tmp'));
    try {
      await staging.writeAsString(lyrics, flush: true);
      await staging.rename(path);
      return path;
    } on FileSystemException catch (error) {
      _tagWarning('歌词导出失败：${_reason(error)}');
      return null;
    } finally {
      await _deleteTemp(staging);
    }
  }

  static String mergeLyrics(String original, List<String?> companions) {
    final byTime = <int, Set<String>>{};
    for (final companion in companions.nonNulls) {
      for (final line in companion.split('\n')) {
        final (timestamps, text) = _timedLine(line.trim());
        if (text.isEmpty) continue;
        for (final stamp in timestamps) {
          (byTime[_milliseconds(stamp)] ??= <String>{}).add(text);
        }
      }
    }
    if (byTime.isEmpty) return original;

    final merged = <String>[];
    var matched = false;
    for (final rawLine in original.split('\n')) {
      final line = rawLine.trimRight();
      final (timestamps, text) = _timedLine(line.trimLeft());
      if (!timestamps.any((stamp) => byTime.containsKey(_milliseconds(stamp)))) {
        merged.add(line);
        continue;
      }
      matched = true;
      for (final stamp in timestamps) {
        final prefix = stamp[0]!;
        merged.add('$prefix$text');
        for (final translation in byTime[_milliseconds(stamp)] ?? const <String>{}) {
          if (translation != text) merged.add('$prefix$translation');
        }
      }
    }
    return matched ? merged.join('\n') : original;
  }

  static (List<RegExpMatch>, String) _timedLine(String line) {
    final timestamps = <RegExpMatch>[];
    var end = 0;
    for (final stamp in _lrcTimestamp.allMatches(line)) {
      if (stamp.start != end) break;
      timestamps.add(stamp);
      end = stamp.end;
    }
    return (timestamps, line.substring(end).trim());
  }

  static int _milliseconds(RegExpMatch stamp) =>
      (int.parse(stamp[1]!) * 60 + int.parse(stamp[2]!)) * 1000 + int.parse(stamp[3]?.padRight(3, '0') ?? '0');

  Future<void> _deleteTemp(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (error) {
      _log('warning', '文件清理失败：${_reason(error)}');
    }
  }

  Future<void> _keepRunning(bool keepRunning) async {
    try {
      await NamidaChannel.inst.setKeepRunningInBackground(keepRunning);
    } catch (error) {
      _log('warning', '后台运行状态设置失败：${_reason(error)}');
    }
  }

  static String _reason(Object error) => switch (error) {
    FormatException(:final message) => message,
    StateError(:final message) => message,
    _ => error.toString().replaceFirst('Exception: ', ''),
  };

  void _tagWarning(String message) => _log('warning', '[${LxDownloadStage.tagging.label}] $message');
  void _log(String level, String message) => _bridge.logDiagnostic('download', level, message);
}

class _CommittedAudio {
  _CommittedAudio(this.audio);

  final StagedAudio audio;
  bool tagsWritten = false;
  Uint8List? retryArtwork;
  String? lyrics;

  LxDownloadStage get nextStage => tagsWritten ? LxDownloadStage.indexing : LxDownloadStage.tagging;

  // The acquirer removes its work directory even when tagging fails.
  Future<void> retainArtwork(File cover, void Function(String) warn) async {
    try {
      retryArtwork = await cover.readAsBytes();
    } on FileSystemException catch (error) {
      warn('保留重试封面失败：$error');
    }
  }
}

class _RunningTask {
  bool cancelRequested = false;
  File? downloadingFile;
  Future<void>? stopPending;
  int speedSampleBytes = 0;
  late DateTime speedSampleStart;
}
