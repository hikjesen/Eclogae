import 'lx_models.dart';

class AlbumQuery {
  const AlbumQuery({required this.title, required this.artist, this.albumName, this.source, this.albumId});

  factory AlbumQuery.fromLxTrack(LxTrack track) => AlbumQuery(
    title: track.name,
    artist: track.singer,
    albumName: track.albumName,
    source: track.source,
    albumId: track.albumId,
  );

  final String title;
  final String artist;
  final String? albumName;
  final LxPlatform? source;
  final String? albumId;

  bool get hasDirectAlbum => source != null && isValidAlbumId(albumId);
}

class AlbumCandidate {
  const AlbumCandidate({
    required this.source,
    required this.albumId,
    required this.albumName,
    required this.artist,
    this.coverUrl,
    required this.hitCount,
    required this.containsSong,
  });

  final LxPlatform source;
  final String albumId;
  final String albumName;
  final String artist;
  final String? coverUrl;
  final int hitCount;
  final bool containsSong;

  LxSonglist toSonglist() => LxSonglist(id: albumId, name: albumName, source: source, author: artist, img: coverUrl);
}

bool isValidAlbumId(Object? raw) {
  final id = raw?.toString().trim() ?? '';
  return id.isNotEmpty && id != '0' && id != 'null' && id != 'undefined';
}

final _albumPunctuation = RegExp(r'''[\s\-_—·.,，。!?！？:：()（）\[\]【】'"《》<>]+''');

String normalizeAlbumMatchText(String text) => text.toLowerCase().replaceAll(_albumPunctuation, '');

bool isPlaceholderAlbumName(String? raw) =>
    raw == null || raw.trim().isEmpty || const {'unknown', 'unknownalbum', '未知', '未知专辑', '默认专辑', '无', '空'}.contains(normalizeAlbumMatchText(raw));

List<String> buildAlbumSearchKeywords(AlbumQuery query) {
  String keyword(String name) => [name.trim(), query.artist.trim()].where((part) => part.isNotEmpty).join(' ');
  return {
    keyword(query.title),
    if (!isPlaceholderAlbumName(query.albumName)) keyword(query.albumName!),
  }.where((value) => value.isNotEmpty).toList();
}

List<AlbumCandidate> aggregateAlbumCandidates(Iterable<LxTrack> tracks, {required AlbumQuery query}) {
  final groups = <String, List<LxTrack>>{};
  for (final track in tracks) {
    if (!isValidAlbumId(track.albumId) || track.albumName.trim().isEmpty) continue;
    groups.putIfAbsent('${track.source.code}:${track.albumId}', () => []).add(track);
  }

  final title = normalizeAlbumMatchText(query.title);
  final candidates = <AlbumCandidate>[];
  for (final group in groups.values) {
    final songs = <String>{};
    final artistCounts = <String, int>{};
    String? cover;
    var containsSong = false;
    for (final track in group) {
      final url = track.picUrl?.trim();
      if (url != null && url.isNotEmpty) cover ??= url;
      if (title.isNotEmpty && normalizeAlbumMatchText(track.name) == title) containsSong = true;
      if (!songs.add(track.uniqueKey)) continue;
      final artist = track.singer.trim();
      if (artist.isNotEmpty) artistCounts.update(artist, (count) => count + 1, ifAbsent: () => 1);
    }
    var artist = '';
    var mostHits = 0;
    for (final entry in artistCounts.entries) {
      if (entry.value > mostHits) {
        artist = entry.key;
        mostHits = entry.value;
      }
    }
    candidates.add(AlbumCandidate(
      source: group.first.source,
      albumId: group.first.albumId,
      albumName: group.first.albumName.trim(),
      artist: artist,
      coverUrl: cover,
      hitCount: songs.length,
      containsSong: containsSong,
    ));
  }

  final target = isPlaceholderAlbumName(query.albumName) ? null : normalizeAlbumMatchText(query.albumName!);
  candidates.sort((a, b) {
    final aExact = target != null && normalizeAlbumMatchText(a.albumName) == target;
    final bExact = target != null && normalizeAlbumMatchText(b.albumName) == target;
    if (aExact != bExact) return aExact ? -1 : 1;
    if (a.containsSong != b.containsSong) return a.containsSong ? -1 : 1;
    final hits = b.hitCount.compareTo(a.hitCount);
    return hits != 0 ? hits : a.albumName.compareTo(b.albumName);
  });
  return candidates;
}

AlbumCandidate? pickUniqueDirectMatch(List<AlbumCandidate> candidates, {required AlbumQuery query}) {
  if (isPlaceholderAlbumName(query.albumName)) return null;
  final target = normalizeAlbumMatchText(query.albumName!);
  final matches = candidates.where((candidate) => normalizeAlbumMatchText(candidate.albumName) == target);
  return matches.length == 1 ? matches.single : null;
}
