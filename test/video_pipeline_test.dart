import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/lx_music/download_meta_resolver.dart';
import 'package:eclogae/lx_music/video/video_acquirer.dart';
import 'package:eclogae/lx_music/video/video_contracts.dart';
import 'package:eclogae/lx_music/video/video_naming.dart';
import 'package:eclogae/lx_music/video/video_parser.dart';

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('test/fixtures/video/$name.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('yt-dlp fixtures', () {
    test('single Bilibili video exposes full audio formats after a flat probe', () {
      final result = parseYtdlpJson(_fixture('bilibili_single'));
      expect(result.isPlaylist, isFalse);
      expect(result.siteLabel, 'B站');
      expect(result.thumbnailUrl, startsWith('https://'));
      expect(result.audioTracks.map((t) => t.formatId), ['30280', '30232', '30216']);
      final best = result.audioTracks.first;
      expect(best.filesize, 5410339);
      expect(best.label, 'M4A · AAC · 204 kbps · 5.2 MB');
      final video = result.entries.single.toPayload(formatSelector: best.formatId, qualityLabel: best.label, estimatedBytes: best.filesize);
      expect(video.identityKey, 'video:bilibili:BV1GJ411x7h7');
      expect(video.meta.trackNumber, isNull);
      expect(video.meta.album, isNull);
      expect(video.displayArtist, '索尼音乐中国');
      expect(video.targetStem, result.title);
      expect(video.formatSelector, '30280');
      expect(video.estimatedBytes, best.filesize);
    });

    test('flat Bilibili parts keep distinct identities with and without view enrichment', () {
      final json = _fixture('bilibili_multip_flat');
      final flat = parseYtdlpJson(json);
      expect(flat.isPlaylist, isTrue);
      expect(flat.entries.map((e) => e.title), ['P1', 'P2', 'P3', 'P4']);
      final result = parseYtdlpJson(json, highlightPart: 3, bilibiliViewData: _fixture('bilibili_view_api')['data'] as Map<String, dynamic>);
      expect(result.highlightPart, 3);
      expect(result.uploader, '3Blue1Brown');
      expect(result.thumbnailUrl, startsWith('https://i2.'));
      expect(result.entries[2].index, 3);
      expect(result.entries[2].durationSec, 599);
      expect(result.entries[2].videoId, flat.entries[2].videoId);
      expect(result.entries[2].sourceUrl, 'https://www.bilibili.com/video/BV1ys411472E?p=3');
      final sources = [for (final entry in result.entries) entry.toMetaSource(originalTotal: result.originalTotal)];
      final metas = resolveBatch(sources, LxBatchKind.videoParts, null, defaultGroupName: result.title);
      final first = result.entries.first.toPayload(meta: metas.first);
      expect(first.identityKey, 'video:bilibili:BV1ys411472E_p1');
      expect(first.targetStem, '00 - 序言');
      expect(first.meta.album, result.title);
      expect((first.meta.trackNumber, first.meta.trackTotal), (1, 16));
      expect(first.coverUrl, result.thumbnailUrl);
    });

    test('YouTube formats omit muxed video and rank codec before bitrate', () {
      final json = _fixture('youtube_single');
      final result = parseYtdlpJson(json);
      expect(result.siteLabel, 'YouTube');
      expect(result.audioTracks.map((t) => t.formatId), ['140', '139', '251', '249']);
      expect(result.audioTracks.first.asr, 44100);
      final entry = result.entries.single;
      expect(entry.thumbnailUrl, endsWith('.webp'));
      expect(entry.fallbackThumbnailUrls.first, endsWith('.jpg'));
      expect(entry.fallbackThumbnailUrls.length, 2);

      final formats = json['formats'] as List<dynamic>;
      final muxed = parseYtdlpJson({...json, 'formats': [formats.last]});
      expect(muxed.audioTracks, isEmpty);
      expect(muxed.entries.single.toPayload().formatSelector, VideoAudioPayload.autoFormatSelector);
      final additional = parseYtdlpJson({
        ...json,
        'formats': [
          ...formats,
          {'format_id': 'lossless', 'ext': 'flac', 'acodec': 'flac'},
          {'format_id': 'mp3', 'ext': 'mp3', 'acodec': 'mp3', 'tbr': 320},
        ],
      });
      expect(additional.audioTracks.map((t) => t.formatId), ['lossless', '140', '139', 'mp3', '251', '249']);
    });

    test('flat YouTube entries use their individual URL and inherit the parent uploader', () {
      final json = _fixture('youtube_playlist_flat');
      final result = parseYtdlpJson(json);
      expect(result.isPlaylist, isTrue);
      expect(result.audioTracks, isEmpty);
      expect(result.extractorKey, 'YoutubeTab');
      final second = result.entries[1];
      expect(second.index, 2);
      expect(second.extractorKey, 'Youtube');
      expect(second.uploader, 'by Redlist - Just Hits');
      expect(second.durationSec, 249);
      expect(second.thumbnailUrl, contains('/XXYlFuWEuKI/'));
      expect(second.sourceUrl, 'https://www.youtube.com/watch?v=XXYlFuWEuKI');
      final source = second.toMetaSource(originalTotal: result.originalTotal);
      final meta = resolveBatch([source], LxBatchKind.videoParts, null, defaultGroupName: result.title).single;
      expect((meta.trackNumber, meta.trackTotal), (2, 200));
      expect(second.toPayload(meta: meta).targetStem, sanitizeVideoSegment(second.title));
      final entries = json['entries'] as List<dynamic>;
      final sparse = parseYtdlpJson({...json, 'entries': [null, entries[1], {...entries[2] as Map<String, dynamic>, 'playlist_index': 7}]});
      expect(sparse.entries.map((e) => e.index), [2, 7]);
    });

    test('live and upcoming broadcasts are rejected before selection', () {
      for (final fields in [
        {'is_live': true},
        {'live_status': 'is_live'},
        {'live_status': 'is_upcoming'},
      ]) {
        expect(() => parseYtdlpJson({..._fixture('youtube_single'), ...fields}),
            throwsA(isA<FormatException>().having((e) => e.message, 'message', '暂不支持解析直播或未开播视频')));
      }
    });
  });

  test('empty video IDs fall back to the trimmed URL', () {
    const video = VideoAudioPayload(
      sourceUrl: ' https://example.org/watch ', extractorKey: 'Example', videoId: '',
      meta: DownloadMeta(title: 'Title', artist: 'Artist'), siteLabel: 'Example',
    );
    expect(video.identityKey, 'video:url:https://example.org/watch');
    expect(video.targetStem, 'Title');
  });

  test('video filenames preserve Unicode characters and fit a 200-byte component', () {
    expect(sanitizeVideoSegment(' .. A:\t?*"<>|/\\ B\x01  C. '), 'A： ？＊＂＜＞｜／＼ B C');
    expect(sanitizeVideoSegment('... '), '视频音频');
    final longTitle = List.filled(100, '章').join();
    expect(sanitizeVideoSegment(longTitle), List.filled(66, '章').join());
    final stem = formatVideoTrackStem(title: longTitle);
    expect(stem, List.filled(66, '章').join());
    expect(utf8.encode(stem).length, lessThanOrEqualTo(200));
    expect(sanitizeVideoSegment('😀😀', maxUtf8Bytes: 7), '😀');
  });

  group('probe URL planning', () {
    test('share text and short links', () {
      expect(extractFirstUrl('观看 https://b23.tv/abc！？》 https://example.org'), 'https://b23.tv/abc');
      expect(extractFirstUrl('没有链接'), isNull);
      expect(isB23ShortLink('https://m.bili2233.cn/a'), isTrue);
      expect(isB23ShortLink('https://b23.tv.example.org/a'), isFalse);
      expect(extractBilibiliBvid('https://www.bilibili.com/video/BV123?p=3'), 'BV123');
    });

    test('all Bilibili video probes are flat and preserve the originally selected part', () {
      final result = planProbeRequest('https://www.bilibili.com/video/BV123?p=3&x=1');
      expect(result.probeUrl, 'https://www.bilibili.com/video/BV123?x=1');
      expect(result.highlightPart, 3);
      expect(result.flat, isTrue);
      final invalid = planProbeRequest('https://www.bilibili.com/video/av123?p=0');
      expect(invalid.highlightPart, isNull);
      expect(invalid.probeUrl, 'https://www.bilibili.com/video/av123');
      expect(invalid.flat, isTrue);
      expect(planProbeRequest('https://space.bilibili.com/123/lists/42').flat, isTrue);
      expect(planProbeRequest('https://soundcloud.com/artist/sets/collection').flat, isTrue);
    });

    test('YouTube video, explicit playlist and infinite mix are planned independently', () {
      const watch = 'https://www.youtube.com/watch?v=x';
      const playlist = 'https://www.youtube.com/playlist?list=PLabc';
      final mix = planProbeRequest('$watch&list=RDx&index=2', expandPlaylist: true);
      expect(mix.probeUrl, watch);
      expect(mix.flat, isFalse);
      expect(mix.expandablePlaylistUrl, isNull);
      final single = planProbeRequest('$watch&list=PLabc&index=2');
      expect(single.probeUrl, watch);
      expect(single.expandablePlaylistUrl, playlist);
      expect(single.flat, isFalse);
      final expanded = planProbeRequest('https://youtu.be/x?list=PLabc', expandPlaylist: true);
      expect(expanded.probeUrl, playlist);
      expect(expanded.flat, isTrue);
      expect(planProbeRequest(playlist).flat, isTrue);
    });
  });

  group('audio post-processing', () {
    const copyMp4 = ['-c', 'copy', '-movflags', '+faststart', '-f', 'mp4'];
    const copyOgg = ['-c', 'copy', '-f', 'ogg'];
    const cases = {
      'aac': ('m4a', copyMp4),
      'alac': ('m4a', copyMp4),
      'flac': ('flac', ['-c', 'copy', '-f', 'flac']),
      'mp3': ('mp3', ['-c', 'copy', '-id3v2_version', '3', '-f', 'mp3']),
      'opus': ('ogg', copyOgg),
      'vorbis': ('ogg', copyOgg),
      'ac3': ('m4a', ['-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', '-f', 'mp4']),
    };
    for (final entry in cases.entries) {
      test('selects the output container and codec for ${entry.key}', () {
        final plan = planRemuxCommand(codecName: entry.key, inputPath: 'input file', outputPathStem: 'work/out');
        final (extension, args) = entry.value;
        expect(plan.extension, extension);
        expect(plan.args, ['-y', '-i', 'input file', '-map', '0:a:0', '-map_metadata', '-1', '-map_chapters', '-1', ...args, 'work/out.$extension']);
      });
    }

    test('parses decimal and binary units from progress lines', () {
      const line = '[download] 15.0% of ~ 2.50MiB at 1.5 KiB/s ETA 00:10';
      expect(parseYtdlpSpeedBytesPerSec(line), 1536);
      expect(parseYtdlpTotalBytes(line), 2621440);
      expect(parseYtdlpSpeedBytesPerSec('at 1.5 MB/s'), 1500000);
      expect(parseYtdlpTotalBytes('of 1 gib'), 1073741824);
      expect(parseYtdlpSpeedBytesPerSec('at 24B/s'), 24);
      expect(parseYtdlpTotalBytes('of 3GB'), 3000000000);
      expect(parseYtdlpSpeedBytesPerSec('Unknown speed'), isNull);
      expect(parseYtdlpTotalBytes('of unknown size'), isNull);
    });
  });
}
