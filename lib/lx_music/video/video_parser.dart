import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../download_meta_resolver.dart';
import '../lx_bridge_service.dart';
import '../lx_http_proxy.dart';
import 'video_bridge.dart';
import 'video_contracts.dart';
import 'video_naming.dart';

class VideoAudioTrackOption {
  const VideoAudioTrackOption({required this.formatId, required this.ext, required this.acodec, this.abr, this.asr, this.filesize});

  final String formatId;
  final String ext;
  final String acodec;
  final double? abr;
  final int? asr;
  final int? filesize;

  String get label => [
    ext.toUpperCase(),
    acodec.startsWith('mp4a') ? 'AAC' : acodec.toUpperCase(),
    if (abr != null) '${abr!.round()} kbps',
    if (filesize != null) '${(filesize! / (1024 * 1024)).toStringAsFixed(1)} MB',
  ].join(' · ');

  int get _priority {
    if (acodec.startsWith('flac')) return 4;
    if (ext == 'm4a' || acodec.startsWith('mp4a')) return 3;
    if (acodec == 'mp3') return 2;
    if (acodec == 'opus' || ext == 'webm') return 1;
    return 0;
  }
}

class VideoEntryItem {
  const VideoEntryItem({
    required this.index,
    required this.videoId,
    required this.extractorKey,
    required this.siteLabel,
    required this.title,
    required this.uploader,
    required this.sourceUrl,
    this.durationSec,
    this.thumbnailUrl,
    this.fallbackThumbnailUrls = const <String>[],
  });

  final int index;
  final String videoId;
  final String extractorKey;
  final String siteLabel;
  final String title;
  final String uploader;
  final String sourceUrl;
  final int? durationSec;
  final String? thumbnailUrl;
  final List<String> fallbackThumbnailUrls;

  String get identityKey => videoId.isEmpty ? 'video:url:${sourceUrl.trim()}' : 'video:${extractorKey.toLowerCase()}:$videoId';

  MetaSource toMetaSource({int? originalTotal}) => MetaSource(
    identityKey: identityKey,
    title: title,
    artist: uploader,
    originalIndex: originalTotal == null ? null : index,
    originalTotal: originalTotal,
  );

  VideoAudioPayload toPayload({
    DownloadMeta? meta,
    String formatSelector = VideoAudioPayload.autoFormatSelector,
    String qualityLabel = '自动最佳',
    int? estimatedBytes,
  }) => VideoAudioPayload(
    sourceUrl: sourceUrl,
    extractorKey: extractorKey,
    videoId: videoId,
    meta: meta ?? resolveSingle(toMetaSource(), null),
    siteLabel: siteLabel,
    thumbnailUrl: thumbnailUrl,
    fallbackThumbnailUrls: fallbackThumbnailUrls,
    formatSelector: formatSelector,
    qualityLabel: qualityLabel,
    estimatedBytes: estimatedBytes,
  );
}

class VideoProbeResult {
  const VideoProbeResult({
    required this.isPlaylist,
    required this.title,
    required this.uploader,
    required this.siteLabel,
    required this.extractorKey,
    required this.sourceUrl,
    required this.entries,
    required this.audioTracks,
    this.originalTotal,
    this.thumbnailUrl,
    this.durationSec,
    this.highlightPart,
    this.expandablePlaylistUrl,
  });

  final bool isPlaylist;
  final String title;
  final String uploader;
  final String siteLabel;
  final String extractorKey;
  final String sourceUrl;
  final String? thumbnailUrl;
  final int? durationSec;
  final List<VideoEntryItem> entries;
  final List<VideoAudioTrackOption> audioTracks;
  final int? originalTotal;
  final int? highlightPart;
  final String? expandablePlaylistUrl;
}

String videoSiteLabel(String extractorKey) {
  const sites = {
    'bilibili': 'B站', 'youtube': 'YouTube', 'soundcloud': 'SoundCloud', 'niconico': 'NicoNico',
    'vimeo': 'Vimeo', 'douyin': '抖音', 'tiktok': 'TikTok', 'twitter': 'X',
  };
  final key = extractorKey.toLowerCase();
  return sites.entries.where((site) => key.startsWith(site.key)).firstOrNull?.value ?? extractorKey;
}

({String? main, List<String> fallbacks}) videoThumbnails(Map<String, dynamic> json) {
  final urls = <String>{
    for (final image in (json['thumbnails'] as List<dynamic>? ?? const <dynamic>[]).reversed.whereType<Map<String, dynamic>>())
      if (normalizeHttpsUrl(image['url'] as String?) case final String url when Uri.tryParse(url)?.host.isNotEmpty == true) url,
  };
  final main = normalizeHttpsUrl(json['thumbnail'] as String?) ?? urls.firstOrNull;
  urls.remove(main);
  final preferStandard = main != null && Uri.tryParse(main)?.path.toLowerCase().endsWith('.webp') == true;
  final fallbacks = <String>{
    if (preferStandard) ...urls.where((url) => RegExp(r'\.(?:jpe?g|png)$', caseSensitive: false).hasMatch(Uri.parse(url).path)),
    ...urls,
  };
  return (main: main, fallbacks: fallbacks.take(2).toList());
}

List<VideoAudioTrackOption> _audioTracks(List<dynamic> formats) {
  final tracks = <VideoAudioTrackOption>[];
  for (final f in formats.whereType<Map<String, dynamic>>()) {
    final codec = f['acodec'] as String?;
    final video = f['vcodec'];
    final id = f['format_id']?.toString();
    if (id == null || codec == null || codec == 'none' || (video != null && video != 'none')) continue;
    tracks.add(VideoAudioTrackOption(
      formatId: id,
      ext: f['ext'] as String? ?? '',
      acodec: codec,
      abr: ((f['abr'] ?? f['tbr']) as num?)?.toDouble(),
      asr: (f['asr'] as num?)?.toInt(),
      filesize: ((f['filesize'] ?? f['filesize_approx']) as num?)?.toInt(),
    ));
  }
  return tracks..sort((a, b) {
    final priority = b._priority.compareTo(a._priority);
    return priority != 0 ? priority : (b.abr ?? 0).compareTo(a.abr ?? 0);
  });
}

VideoProbeResult parseYtdlpJson(
  Map<String, dynamic> json, {
  int? highlightPart,
  String? expandablePlaylistUrl,
  Map<String, dynamic>? bilibiliViewData,
}) {
  if (json['is_live'] == true || const {'is_live', 'is_upcoming'}.contains(json['live_status'])) {
    throw const FormatException('暂不支持解析直播或未开播视频');
  }
  final playlist = json['_type'] == 'playlist';
  final formats = json['formats'] as List<dynamic>?;
  if (!playlist && json['_type'] != 'video' && formats == null) throw const FormatException('未找到视频信息');
  final key = (json['extractor_key'] ?? json['extractor'] ?? '') as String;
  final url = (json['webpage_url'] ?? json['original_url'] ?? json['url'] ?? '') as String;
  final isMultiPart = playlist && key.toLowerCase() == 'bilibili';
  final view = isMultiPart ? bilibiliViewData : null;
  final title = (view?['title'] ?? json['title'] ?? '') as String;
  final owner = view?['owner'] as Map<String, dynamic>?;
  final artist = (owner?['name'] ?? json['uploader'] ?? json['channel'] ?? '') as String;
  final images = videoThumbnails(json);
  final cover = normalizeHttpsUrl(view?['pic'] as String?) ?? images.main;
  final bvid = view?['bvid'] as String? ?? extractBilibiliBvid(url) ?? json['id']?.toString();
  final pages = <int, Map<String, dynamic>>{
    for (final page in (view?['pages'] as List<dynamic>? ?? const <dynamic>[]).whereType<Map<String, dynamic>>())
      if (page['page'] case final int number) number: page,
  };
  final entries = <VideoEntryItem>[];
  final rawEntries = playlist ? (json['entries'] as List<dynamic>? ?? const <dynamic>[]) : [json];
  for (final (offset, item) in rawEntries.indexed) {
    if (item is! Map<String, dynamic>) continue;
    final entryUrl = (item['webpage_url'] ?? (playlist ? item['url'] : url)) as String?;
    var index = (item['playlist_index'] as num?)?.toInt() ?? offset + 1;
    if (isMultiPart && bvid != null) {
      final part = int.tryParse(Uri.tryParse(entryUrl ?? '')?.queryParameters['p'] ?? '');
      if (part != null && part > 0) index = part;
      final page = pages[index];
      final partTitle = (page?['part'] as String?)?.trim();
      entries.add(VideoEntryItem(
        index: index, videoId: '${bvid}_p$index', extractorKey: key, siteLabel: videoSiteLabel(key),
        title: partTitle == null || partTitle.isEmpty ? 'P$index' : partTitle, uploader: artist,
        durationSec: (page?['duration'] as num?)?.toInt(), thumbnailUrl: cover, fallbackThumbnailUrls: images.fallbacks,
        sourceUrl: 'https://www.bilibili.com/video/$bvid?p=$index',
      ));
    } else if (entryUrl != null && entryUrl.isNotEmpty) {
      final entryKey = (item['ie_key'] ?? item['extractor_key'] ?? key) as String;
      final thumbnails = playlist ? videoThumbnails(item) : images;
      entries.add(VideoEntryItem(
        index: index, videoId: item['id']?.toString() ?? '', extractorKey: entryKey, siteLabel: videoSiteLabel(entryKey),
        title: (item['title'] ?? title) as String, uploader: (item['uploader'] ?? item['channel'] ?? artist) as String,
        durationSec: (item['duration'] as num?)?.toInt(), thumbnailUrl: thumbnails.main ?? cover,
        fallbackThumbnailUrls: thumbnails.fallbacks, sourceUrl: entryUrl,
      ));
    }
  }
  if (entries.isEmpty) throw const FormatException('未找到可下载的视频条目');
  return VideoProbeResult(
    isPlaylist: playlist, title: title, uploader: artist, siteLabel: videoSiteLabel(key), extractorKey: key, sourceUrl: url,
    originalTotal: playlist ? (json['playlist_count'] as num?)?.toInt() ?? rawEntries.length : null,
    entries: entries, audioTracks: playlist ? const <VideoAudioTrackOption>[] : _audioTracks(formats ?? const <dynamic>[]),
    durationSec: (json['duration'] as num?)?.toInt(), thumbnailUrl: cover, highlightPart: highlightPart, expandablePlaylistUrl: expandablePlaylistUrl,
  );
}

Map<String, dynamic> _decodeJsonMap(String text) => jsonDecode(text) as Map<String, dynamic>;

class VideoProbeService {
  static final _http = LxHttpProxy();

  static Future<VideoProbeResult> probeUrl(String rawInput, {required bool useCookies, bool expandPlaylist = false, String? requestId}) async {
    final input = extractFirstUrl(rawInput);
    if (input == null) throw const FormatException('未找到视频链接');
    final id = requestId ?? const Uuid().v4();
    var url = input;
    if (isB23ShortLink(url)) {
      try {
        final response = await _http.execute(requestKey: 'short-$id', url: url, options: const {'method': 'HEAD'});
        url = response['url'] as String;
      } catch (error) {
        LxBridgeService.inst.logDiagnostic('video', 'warning', '短链接展开失败：$error');
      }
    }
    final plan = planProbeRequest(url, expandPlaylist: expandPlaylist);
    final rawJson = await VideoBridge.inst.probe(url: plan.probeUrl, flat: plan.flat, useCookies: useCookies, requestId: id);
    final json = await compute(_decodeJsonMap, rawJson);
    Map<String, dynamic>? view;
    if (json['_type'] == 'playlist' && json['extractor_key'] == 'BiliBili') {
      final entries = json['entries'] as List<dynamic>? ?? const <dynamic>[];
      final bvid = extractBilibiliBvid(json['webpage_url'] as String? ?? url) ?? json['id'] as String?;
      if (bvid != null && bvid.startsWith('BV') && entries.whereType<Map<String, dynamic>>().any((e) => (e['title'] as String? ?? '').isEmpty)) {
        try {
          final response = await _http.execute(
            requestKey: 'view-$id', url: Uri.https('api.bilibili.com', '/x/web-interface/view', {'bvid': bvid}).toString(),
            options: const <String, dynamic>{},
          );
          final body = response['body'];
          if (body is! Map<String, dynamic> || body['data'] is! Map<String, dynamic>) throw const FormatException('无分P信息');
          view = body['data'] as Map<String, dynamic>;
        } catch (error) {
          LxBridgeService.inst.logDiagnostic('video', 'warning', '读取分P信息失败：$error');
        }
      }
    }
    return parseYtdlpJson(json, highlightPart: plan.highlightPart, expandablePlaylistUrl: plan.expandablePlaylistUrl, bilibiliViewData: view);
  }
}
