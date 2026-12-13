import 'dart:convert';

import 'lx_models.dart';

final _invalidFilenameChars = RegExp(r'[\\/:*?"<>|\x00-\x1f]');
final _filenameEdges = RegExp(r'^[. ]+|[. ]+$');

String baseFilenameForTrack(LxTrack track) => baseFilenameForMeta(artist: track.singer, title: track.name);

String baseFilenameForMeta({required String artist, required String title}) {
  final label = artist.isEmpty ? title : '$artist - $title';
  final name = _sanitizePathSegment(label);
  return name.isEmpty ? '在线曲库' : name;
}

String? sanitizeSubfolderName(String? raw) {
  if (raw == null) return null;
  final name = _sanitizePathSegment(raw);
  return name.isEmpty ? null : name;
}

String _sanitizePathSegment(String raw) {
  final clean = raw.replaceAll(_invalidFilenameChars, '_').replaceAll(_filenameEdges, '');
  var nameBytes = 0;
  final prefix = clean.runes.take(120).takeWhile((rune) {
    nameBytes += utf8.encode(String.fromCharCode(rune)).length;
    return nameBytes <= 235;
  });
  return String.fromCharCodes(prefix).replaceAll(_filenameEdges, '');
}

final _albumPunctuation = RegExp(r'''[\s\-_—·.,，。!?！？:：()（）\[\]【】'"《》<>]+''');

String normalizeAlbumMatchText(String text) => text.toLowerCase().replaceAll(_albumPunctuation, '');

final _singerSeparators = RegExp(r'[\s,，、/&＆;+；|·]+');
final _versionSpacing = RegExp(r'[\s-]+');
final _versionWords = RegExp(
  r'\b(?:remix|dj|live|cover|instrumental|acoustic|karaoke|demo|acappella|sped up|slowed|nightcore)\b|伴奏|纯音乐|现场|翻唱|混音|清唱|铃声',
);

Set<String> trackVersionTags(String title) => {
  for (final match in _versionWords.allMatches(title.toLowerCase().replaceAll(_versionSpacing, ' '))) match[0]!,
};

const _durationToleranceMs = 8000;

int? _durationGapMs(int a, int b) => a > 0 && b > 0 ? (a - b).abs() : null;

LxTrack? selectBestSwitchCandidate(LxTrack source, Iterable<LxTrack> candidates) {
  final title = source.name.trim().toLowerCase();
  final singer = source.singer.trim().toLowerCase();
  final singers = singer.split(_singerSeparators).where((token) => token.isNotEmpty).toSet();
  if (title.isEmpty || singers.isEmpty) return null;

  final versions = trackVersionTags(title);
  final album = normalizeAlbumMatchText(source.albumName);
  final duration = source.durationMs;
  LxTrack? best;
  var bestScore = -1;
  for (final candidate in candidates) {
    final name = candidate.name.trim().toLowerCase();
    if (name.isEmpty || (!title.contains(name) && !name.contains(title))) continue;
    final candidateSinger = candidate.singer.trim().toLowerCase();
    if (!candidateSinger.split(_singerSeparators).any(singers.contains)) continue;
    final candidateVersions = trackVersionTags(name);
    if (versions.length != candidateVersions.length || !versions.containsAll(candidateVersions)) continue;
    final gap = _durationGapMs(duration, candidate.durationMs);
    if (gap != null && gap > _durationToleranceMs) continue;

    final sameAlbum = album.isNotEmpty && album == normalizeAlbumMatchText(candidate.albumName);
    final score = (name == title ? 20 : 0) + (candidateSinger == singer ? 10 : 0) + (gap == null ? 0 : 9 - gap ~/ 1000) + (sameAlbum ? 5 : 0);
    if (score > bestScore) {
      best = candidate;
      bestScore = score;
    }
  }
  return best;
}

typedef LocalAudioMeta = ({String album, int durationMs});

String? selectUnambiguousLocalAudio({
  required LxTrack track,
  required Iterable<String> candidatePaths,
  required LocalAudioMeta? Function(String path) lookupMeta,
}) {
  final paths = candidatePaths.toSet();
  if (paths.isEmpty) return null;

  final album = normalizeAlbumMatchText(track.albumName);
  final duration = track.durationMs;
  String? exact;
  var exactHasDuration = false;
  for (final path in paths) {
    final meta = lookupMeta(path);
    if (meta != null) {
      final gap = _durationGapMs(duration, meta.durationMs);
      if (gap != null && gap > _durationToleranceMs) continue;
      final localAlbum = normalizeAlbumMatchText(meta.album);
      if (album.isNotEmpty && localAlbum.isNotEmpty) {
        if (album != localAlbum) continue;
        // Multiple album matches need a verified duration for each copy.
        if (exact != null && (!exactHasDuration || gap == null)) return null;
        exact ??= path;
        exactHasDuration = gap != null;
      }
    }
    // A rejected recording must not make an unverified sibling look unique.
    if (paths.length == 1) return path;
  }
  return exact;
}
