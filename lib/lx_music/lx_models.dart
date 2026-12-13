import 'package:eclogae/class/track.dart';

import 'download_meta_resolver.dart';
import 'lx_preview_player.dart';
import 'video/video_contracts.dart';

enum LxPlatform {
  kw('酷我'),
  kg('酷狗'),
  tx('QQ'),
  wy('网易云'),
  mg('咪咕');

  const LxPlatform(this.label);

  String get code => name;
  final String label;
}

enum LxSearchMode {
  songs('歌曲'),
  songlists('歌单');

  const LxSearchMode(this.label);

  final String label;
}

enum LxSearchSource {
  all('聚合'),
  kw('酷我'),
  kg('酷狗'),
  tx('QQ'),
  wy('网易云'),
  mg('咪咕');

  const LxSearchSource(this.label);

  final String label;

  LxPlatform? get platform => switch (this) {
    LxSearchSource.all => null,
    LxSearchSource.kw => LxPlatform.kw,
    LxSearchSource.kg => LxPlatform.kg,
    LxSearchSource.tx => LxPlatform.tx,
    LxSearchSource.wy => LxPlatform.wy,
    LxSearchSource.mg => LxPlatform.mg,
  };
}

class LxTrack {
  LxTrack.fromMusicInfo(this.source, this.rawMusicInfo)
    : id = (rawMusicInfo['id'] ?? rawMusicInfo['songmid']).toString(),
      name = rawMusicInfo['name'] as String,
      singer = rawMusicInfo['singer'] as String? ?? '',
      albumName = rawMusicInfo['albumName'] as String? ?? '',
      albumId = _readAlbumId(rawMusicInfo),
      interval = rawMusicInfo['interval']?.toString() ?? '',
      picUrl = (rawMusicInfo['picUrl'] ?? rawMusicInfo['img']) as String?,
      qualities = _readQualities(rawMusicInfo);

  final String id;
  final String name;
  final String singer;
  final String albumName;
  final String albumId;
  final String interval;
  final LxPlatform source;
  final String? picUrl;
  final List<String> qualities;
  final Map<String, dynamic> rawMusicInfo;

  String get uniqueKey => '${source.code}:$id';

  MetaSource toMetaSource({int? originalIndex, int? originalTotal}) => MetaSource(
    identityKey: uniqueKey,
    title: name,
    artist: singer,
    album: albumName,
    originalIndex: originalIndex,
    originalTotal: originalTotal,
  );

  int get durationMs {
    final parts = interval.trim().split(':');
    if (parts.length < 2 || parts.length > 3) return 0;
    var seconds = 0;
    for (var i = 0; i < parts.length; i++) {
      final part = int.tryParse(parts[i], radix: 10);
      if (part == null || part < 0 || (i > 0 && part >= 60)) return 0;
      seconds = seconds * 60 + part;
    }
    return seconds * 1000;
  }

  String? get highestQuality => LxDownloadSettings.qualityOptions.where(qualities.contains).firstOrNull ?? qualities.firstOrNull;

  static String _readAlbumId(Map<String, dynamic> info) {
    final id = (info['albumId'] ?? info['albumMid'] ?? info['album_id'])?.toString().trim() ?? '';
    return id == '0' || id == 'null' ? '' : id;
  }

  static List<String> _readQualities(Map<String, dynamic> info) {
    final types = info['types'] as List<dynamic>?;
    final indexed = info['_types'] as Map<String, dynamic>?;
    return List.unmodifiable({
      if (types != null)
        for (final entry in types) (entry as Map<String, dynamic>)['type'] as String,
      ...?indexed?.keys,
    });
  }
}

class LxSearchResult {
  LxSearchResult.fromJson(Map<String, dynamic> json, LxPlatform platform)
    : tracks = List.unmodifiable(
        (json['list'] as List<dynamic>).map((item) => LxTrack.fromMusicInfo(platform, item as Map<String, dynamic>)),
      ),
      total = json['total'] as int,
      page = json['page'] as int,
      limit = json['limit'] as int,
      allPage = json['allPage'] as int;

  final List<LxTrack> tracks;
  final int total;
  final int page;
  final int limit;
  final int allPage;
}

class LxComment {
  const LxComment({
    required this.id,
    required this.text,
    required this.userName,
    this.avatar,
    required this.timeStr,
    required this.location,
    this.likedCount,
    this.images = const <String>[],
    this.replies = const <LxComment>[],
  });

  factory LxComment.fromJson(Map<String, dynamic> json) {
    final avatar = (json['avatar'] as String? ?? '').trim();
    return LxComment(
      id: json['id'] as String,
      text: json['text'] as String,
      userName: json['userName'] as String,
      avatar: avatar.isEmpty ? null : avatar,
      timeStr: json['timeStr'] as String,
      location: json['location'] as String,
      likedCount: (json['likedCount'] as num?)?.toInt(),
      images: List<String>.unmodifiable(json['images'] as List<dynamic>),
      replies: List<LxComment>.unmodifiable((json['reply'] as List<dynamic>).map((item) => LxComment.fromJson(item as Map<String, dynamic>))),
    );
  }

  final String id;
  final String text;
  final String userName;
  final String? avatar;
  final String timeStr;
  final String location;
  final int? likedCount;
  final List<String> images;
  final List<LxComment> replies;
}

class LxCommentResult {
  LxCommentResult.fromJson(Map<String, dynamic> json, this.source)
    : comments = List<LxComment>.unmodifiable((json['comments'] as List<dynamic>).map((item) => LxComment.fromJson(item as Map<String, dynamic>))),
      total = (json['total'] as num).toInt(),
      page = (json['page'] as num).toInt(),
      limit = (json['limit'] as num).toInt(),
      maxPage = (json['maxPage'] as num).toInt();

  final LxPlatform source;
  final List<LxComment> comments;
  final int total;
  final int page;
  final int limit;
  final int maxPage;

  bool get hasMore => comments.isNotEmpty && page < maxPage;
}

class LxCommentTarget {
  const LxCommentTarget({required this.title, required this.artist, required this.album, required this.durationMs, this.localPath, this.originTrack});

  factory LxCommentTarget.fromLxTrack(LxTrack track) =>
      LxCommentTarget(title: track.name, artist: track.singer, album: track.albumName, durationMs: track.durationMs, originTrack: track);

  factory LxCommentTarget.fromTrack(Track track) {
    if (LxPreviewPlayer.isPreviewPath(track.path)) {
      final origin = LxPreviewPlayer.inst.trackForPath(track.path);
      if (origin != null) return LxCommentTarget.fromLxTrack(origin);
    }
    final ext = track.toTrackExt();
    return LxCommentTarget(title: ext.title, artist: ext.displayArtist(), album: ext.originalAlbum, durationMs: ext.durationMS, localPath: track.path);
  }

  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String? localPath;
  final LxTrack? originTrack;

  bool get isLocal => originTrack == null;

  String get storageKey {
    if (originTrack != null) return 'lx:${originTrack!.uniqueKey}';
    if (localPath?.isNotEmpty == true) return 'local:$localPath';
    return 'meta:${title.trim().toLowerCase()}|${artist.trim().toLowerCase()}';
  }

  String get searchQuery => [title.trim(), artist.trim()].where((part) => part.isNotEmpty).join(' ');

  bool isSameSongAs(LxCommentTarget other) {
    if (!isLocal && !other.isLocal) return originTrack!.uniqueKey == other.originTrack!.uniqueKey;
    if (isLocal && other.isLocal && localPath?.isNotEmpty == true && other.localPath?.isNotEmpty == true) return localPath == other.localPath;
    return title.trim().toLowerCase() == other.title.trim().toLowerCase() && artist.trim().toLowerCase() == other.artist.trim().toLowerCase();
  }
}

class LxSonglist {
  const LxSonglist({
    required this.id,
    required this.name,
    required this.source,
    this.author = '',
    this.img,
    this.playCount = '',
    this.total,
    this.desc = '',
    this.time = '',
  });

  factory LxSonglist.fromJson(Map<String, dynamic> json, LxPlatform platform) => LxSonglist._fromJson(json, platform, null);

  factory LxSonglist._fromJson(Map<String, dynamic> json, LxPlatform platform, LxSonglist? fallback) {
    String? readText(String key) {
      return switch (json[key]) {
        String text when text.trim().isNotEmpty => text,
        num count => count.toString(),
        _ => null,
      };
    }

    final total = json['total'];
    return LxSonglist(
      id: readText('id') ?? fallback?.id ?? '',
      name: readText('name') ?? fallback?.name ?? '',
      source: platform,
      author: readText('author') ?? fallback?.author ?? '',
      img: readText('img') ?? fallback?.img,
      playCount: readText('play_count') ?? fallback?.playCount ?? '',
      total: (total is int ? total : int.tryParse(total is String ? total.trim() : '')) ?? fallback?.total,
      desc: readText('desc') ?? fallback?.desc ?? '',
      time: readText('time') ?? fallback?.time ?? '',
    );
  }

  final String id;
  final String name;
  final String author;
  final String? img;
  final String playCount;
  final int? total;
  final String desc;
  final String time;
  final LxPlatform source;

  String get uniqueKey => '${source.code}:$id';
}

class LxSonglistSearchResult {
  LxSonglistSearchResult.fromJson(Map<String, dynamic> json, LxPlatform platform)
    : list = List.unmodifiable((json['list'] as List<dynamic>).map((item) => LxSonglist.fromJson(item as Map<String, dynamic>, platform))),
      total = json['total'] as int,
      page = json['page'] as int,
      limit = json['limit'] as int;

  final List<LxSonglist> list;
  final int total;
  final int page;
  final int limit;

  bool get hasMore => list.isNotEmpty && page * limit < total;
}

class LxSonglistDetail {
  LxSonglistDetail.fromJson(Map<String, dynamic> json, LxPlatform platform, {LxSonglist? fallbackInfo})
    : info = LxSonglist._fromJson(json['info'] as Map<String, dynamic>? ?? const {}, platform, fallbackInfo),
      tracks = List.unmodifiable((json['list'] as List<dynamic>).map((item) => LxTrack.fromMusicInfo(platform, item as Map<String, dynamic>))),
      total = json['total'] as int,
      page = json['page'] as int,
      limit = json['limit'] as int;

  final LxSonglist info;
  final List<LxTrack> tracks;
  final int total;
  final int page;
  final int limit;

  bool get hasMore => tracks.isNotEmpty && (limit > 0 ? page * limit < total : tracks.length < total);
}

class LxLyricResult {
  LxLyricResult.fromJson(Map<String, dynamic> json)
    : lyric = json['lyric'] as String? ?? '',
      tlyric = json['tlyric'] as String?,
      rlyric = json['rlyric'] as String?,
      lxlyric = json['lxlyric'] as String?;

  final String lyric;
  final String? tlyric;
  final String? rlyric;
  final String? lxlyric;
}

class LxUserApiMeta {
  const LxUserApiMeta({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    required this.author,
    required this.homepage,
    required this.fileName,
    required this.importedAt,
  });

  factory LxUserApiMeta.fromJson(Map<String, dynamic> json) => LxUserApiMeta(
    id: json['id'] as String,
    name: json['name'] as String,
    description: json['description'] as String,
    version: json['version'] as String,
    author: json['author'] as String,
    homepage: json['homepage'] as String,
    fileName: json['fileName'] as String,
    importedAt: DateTime.parse(json['importedAt'] as String),
  );

  final String id;
  final String name;
  final String description;
  final String version;
  final String author;
  final String homepage;
  final String fileName;
  final DateTime importedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'version': version,
    'author': author,
    'homepage': homepage,
    'fileName': fileName,
    'importedAt': importedAt.toIso8601String(),
  };
}

enum LxUserApiStatus { idle, loading, ready, error }

class LxUserApiState {
  const LxUserApiState({
    this.status = LxUserApiStatus.idle,
    this.meta,
    this.supportedQualities = const {},
    this.supportedActions = const {},
    this.errorMessage,
  });

  final LxUserApiStatus status;
  final LxUserApiMeta? meta;
  final Map<String, List<String>> supportedQualities;
  final Map<String, List<String>> supportedActions;
  final String? errorMessage;
}

class LxLogEntry {
  const LxLogEntry({required this.timestamp, required this.engine, required this.level, required this.message});

  final DateTime timestamp;
  final String engine;
  final String level;
  final String message;

  @override
  String toString() => '${timestamp.toIso8601String()} [$engine/$level] $message';
}

class LxUpdateAlert {
  const LxUpdateAlert({required this.sourceName, required this.log, this.updateUrl});

  final String sourceName;
  final String log;
  final String? updateUrl;
}

class LxDownloadSettings {
  const LxDownloadSettings({
    this.downloadDir,
    this.archiveSonglistToSubfolder = true,
    this.forceSonglistOrder = true,
    this.preferredQuality = 'flac',
    this.previewQuality = '320k',
    this.autoSwitchSource = true,
    this.exportLrc = true,
    this.embedCover = true,
    this.rememberLastQuality = false,
    this.lastSelectedQuality,
    this.includeTranslationLyric = true,
    this.includeRomanizationLyric = true,
    this.videoUseCookies = false,
    this.videoYtdlpNightly = false,
    this.maxConcurrent = 1,
  });

  static const qualityOptions = ['flac24bit', 'flac', '320k', '128k'];
  static const concurrentOptions = [1, 2, 3];
  static const _unchanged = Object();

  final String? downloadDir;
  final bool archiveSonglistToSubfolder;
  final bool forceSonglistOrder;
  final String preferredQuality;
  final String previewQuality;
  final bool autoSwitchSource;
  final bool exportLrc;
  final bool embedCover;
  final bool rememberLastQuality;
  final String? lastSelectedQuality;
  final bool includeTranslationLyric;
  final bool includeRomanizationLyric;
  final bool videoUseCookies;
  final bool videoYtdlpNightly;
  final int maxConcurrent;

  static String qualityLabel(String quality) => switch (quality) {
    'flac24bit' => 'FLAC Hi-Res',
    'flac' => 'FLAC 无损',
    '320k' => 'MP3 320K',
    '128k' => 'MP3 128K',
    _ => quality,
  };

  static String qualityBadge(String quality) => switch (quality) {
    'flac24bit' => 'Hi-Res',
    'flac' => 'SQ',
    '320k' => 'HQ',
    '128k' => 'STD',
    _ => quality.toUpperCase(),
  };

  String get effectiveQuickQuality {
    final selected = lastSelectedQuality;
    return rememberLastQuality && selected != null && qualityOptions.contains(selected) ? selected : preferredQuality;
  }

  LxDownloadSettings copyWith({
    Object? downloadDir = _unchanged,
    bool? archiveSonglistToSubfolder,
    bool? forceSonglistOrder,
    String? preferredQuality,
    String? previewQuality,
    bool? autoSwitchSource,
    bool? exportLrc,
    bool? embedCover,
    bool? rememberLastQuality,
    Object? lastSelectedQuality = _unchanged,
    bool? includeTranslationLyric,
    bool? includeRomanizationLyric,
    bool? videoUseCookies,
    bool? videoYtdlpNightly,
    int? maxConcurrent,
  }) => LxDownloadSettings(
    downloadDir: identical(downloadDir, _unchanged) ? this.downloadDir : downloadDir as String?,
    archiveSonglistToSubfolder: archiveSonglistToSubfolder ?? this.archiveSonglistToSubfolder,
    forceSonglistOrder: forceSonglistOrder ?? this.forceSonglistOrder,
    preferredQuality: preferredQuality ?? this.preferredQuality,
    previewQuality: previewQuality ?? this.previewQuality,
    autoSwitchSource: autoSwitchSource ?? this.autoSwitchSource,
    exportLrc: exportLrc ?? this.exportLrc,
    embedCover: embedCover ?? this.embedCover,
    rememberLastQuality: rememberLastQuality ?? this.rememberLastQuality,
    lastSelectedQuality: identical(lastSelectedQuality, _unchanged) ? this.lastSelectedQuality : lastSelectedQuality as String?,
    includeTranslationLyric: includeTranslationLyric ?? this.includeTranslationLyric,
    includeRomanizationLyric: includeRomanizationLyric ?? this.includeRomanizationLyric,
    videoUseCookies: videoUseCookies ?? this.videoUseCookies,
    videoYtdlpNightly: videoYtdlpNightly ?? this.videoYtdlpNightly,
    maxConcurrent: maxConcurrent ?? this.maxConcurrent,
  );

  factory LxDownloadSettings.fromJson(Map<String, dynamic> json) => LxDownloadSettings(
    downloadDir: json['downloadDir'] as String?,
    archiveSonglistToSubfolder: json['archiveSonglistToSubfolder'] as bool? ?? true,
    forceSonglistOrder: json['forceSonglistOrder'] as bool? ?? true,
    preferredQuality: json['preferredQuality'] as String? ?? 'flac',
    previewQuality: qualityOptions.contains(json['previewQuality']) ? json['previewQuality'] as String : '320k',
    autoSwitchSource: json['autoSwitchSource'] as bool? ?? true,
    exportLrc: json['exportLrc'] as bool? ?? true,
    embedCover: json['embedCover'] as bool? ?? true,
    rememberLastQuality: json['rememberLastQuality'] as bool? ?? false,
    lastSelectedQuality: json['lastSelectedQuality'] as String?,
    includeTranslationLyric: json['includeTranslationLyric'] as bool? ?? true,
    includeRomanizationLyric: json['includeRomanizationLyric'] as bool? ?? true,
    videoUseCookies: json['videoUseCookies'] as bool? ?? false,
    videoYtdlpNightly: json['videoYtdlpNightly'] as bool? ?? false,
    maxConcurrent: (json['maxConcurrent'] as int? ?? 1).clamp(1, 3).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'downloadDir': downloadDir,
    'archiveSonglistToSubfolder': archiveSonglistToSubfolder,
    'forceSonglistOrder': forceSonglistOrder,
    'preferredQuality': preferredQuality,
    'previewQuality': previewQuality,
    'autoSwitchSource': autoSwitchSource,
    'exportLrc': exportLrc,
    'embedCover': embedCover,
    'rememberLastQuality': rememberLastQuality,
    'lastSelectedQuality': lastSelectedQuality,
    'includeTranslationLyric': includeTranslationLyric,
    'includeRomanizationLyric': includeRomanizationLyric,
    'videoUseCookies': videoUseCookies,
    'videoYtdlpNightly': videoYtdlpNightly,
    'maxConcurrent': maxConcurrent,
  };
}

enum LxDownloadStage {
  queued('排队中'),
  resolving('解析直链'),
  downloading('网络下载'),
  verifying('文件头校验'),
  tagging('写入标签'),
  indexing('曲库入库'),
  completed('已完成'),
  failed('失败'),
  canceled('已取消');

  const LxDownloadStage(this.label);

  final String label;
}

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
