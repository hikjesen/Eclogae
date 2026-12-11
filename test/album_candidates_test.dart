import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/lx_music/album_candidates.dart';
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/lx_songlist_detail_page.dart';

LxTrack track(
  String id, {
  Object? albumId = '1',
  String album = 'First',
  String title = 'Other song',
  String singer = 'Artist',
  String? cover,
  LxPlatform source = LxPlatform.wy,
}) => LxTrack.fromMusicInfo(source, {
  'id': id,
  'name': title,
  'albumId': albumId,
  'albumName': album,
  'singer': singer,
  'picUrl': cover,
});

void main() {
  test('album IDs accept trimmed numeric and QQ values and reject missing IDs', () {
    for (final raw in [null, '', ' ', 0, ' 0 ', 'null', ' undefined ']) {
      expect(isValidAlbumId(raw), isFalse, reason: 'ID "$raw"');
    }
    for (final raw in [27, ' 27 ', '003haVij2X1ZJw']) {
      expect(isValidAlbumId(raw), isTrue);
    }
  });

  test('track parsing reads album ID aliases in priority order', () {
    String read(Map<String, dynamic> fields) => LxTrack.fromMusicInfo(LxPlatform.tx, {'name': 'Song', 'id': 1, ...fields}).albumId;
    expect(read({'albumId': 42, 'albumMid': 'unused'}), '42');
    expect(read({'albumId': null, 'albumMid': ' 003haVij2X1ZJw ', 'album_id': 1}), '003haVij2X1ZJw');
    expect(read({'album_id': 17}), '17');
    for (final raw in [null, ' 0 ', 0, 'null']) {
      expect(read({'albumId': raw}), isEmpty);
    }
    final query = AlbumQuery.fromLxTrack(track('s1', albumId: 42));
    expect(query.hasDirectAlbum, isTrue);
    expect(query.source, LxPlatform.wy);
    expect(query.albumId, '42');
    expect(query.albumName, 'First');
    expect(AlbumQuery.fromLxTrack(track('s2', albumId: 'undefined')).hasDirectAlbum, isFalse);
    expect(const AlbumQuery(title: 'Song', artist: '', albumId: '42').hasDirectAlbum, isFalse);
  });

  test('album names ignore case, whitespace and punctuation when matching', () {
    for (final name in [null, ' ', '未知专辑', 'Unknown', 'Unknown-Album', '【默认专辑】', '空']) {
      expect(isPlaceholderAlbumName(name), isTrue);
    }
    expect(isPlaceholderAlbumName('Unknown Pleasures'), isFalse);
    expect(normalizeAlbumMatchText('《A—B》 【C】·（D） [E]！？'), 'abcde');
  });

  test('search builds at most two distinct non-empty keywords', () {
    List<String> keywords(String title, String artist, [String? album]) =>
        buildAlbumSearchKeywords(AlbumQuery(title: title, artist: artist, albumName: album));
    expect(keywords(' Title ', ' Artist ', ' Album '), ['Title Artist', 'Album Artist']);
    expect(keywords('Song', 'Singer'), ['Song Singer']);
    expect(keywords('Song', '', '未知专辑'), ['Song']);
    expect(keywords('Same', 'Artist', ' Same '), ['Same Artist']);
    expect(keywords(' ', ' ', 'Album'), ['Album']);
    expect(keywords('', ''), isEmpty);
  });

  test('groups by platform and album, counting each song once across searches', () {
    LxTrack firstHit() => track('1', title: '《SONG》', singer: 'Guest', album: ' First ', cover: ' ');
    final candidates = aggregateAlbumCandidates([
      firstHit(),
      firstHit(),
      track('2', singer: ' Artist ', album: 'Later name', cover: ' cover.jpg '),
      track('3', cover: 'later.jpg'),
      track('1', source: LxPlatform.tx, singer: 'QQ artist'),
      track('4', albumId: 0),
      track('5', albumId: 'undefined'),
      track('6', albumId: 9, album: ' '),
    ], query: const AlbumQuery(title: 'song', artist: 'Artist'));
    expect(candidates, hasLength(2));
    final found = candidates.first;
    expect(found.hitCount, 3);
    expect(found.containsSong, isTrue);
    expect(found.albumName, 'First');
    expect(found.artist, 'Artist');
    expect(found.coverUrl, 'cover.jpg');
    final album = found.toSonglist();
    expect([album.id, album.source, album.name, album.author, album.img], ['1', LxPlatform.wy, 'First', 'Artist', 'cover.jpg']);
    expect(candidates.last.source, LxPlatform.tx);
    expect(candidates.last.containsSong, isFalse);
  });

  test('artist ties favor the first singer and empty normalized titles cannot match', () {
    final found = aggregateAlbumCandidates([
      track('1', title: ' ', singer: ''),
      track('2', singer: 'Z'),
      track('3', singer: 'A'),
      track('4', singer: 'A'),
      track('5', singer: 'Z'),
    ], query: const AlbumQuery(title: '!', artist: '')).single;
    expect(found.artist, 'Z');
    expect(found.containsSong, isFalse);
    expect(found.coverUrl, isNull);
  });

  test('sorts by exact album, original song, hit count, then album name', () {
    final candidates = aggregateAlbumCandidates([
      track('1', albumId: 'z', album: 'Z'),
      track('2', albumId: 'a', album: 'A'),
      track('3', albumId: 'many', album: 'Many'),
      track('4', albumId: 'many', album: 'Many'),
      track('5', albumId: 'song', album: 'Single', title: 'Song!'),
      track('6', albumId: 'exact', album: 'My—Album'),
    ], query: const AlbumQuery(title: 'song', artist: '', albumName: 'My Album'));
    expect(candidates.map((c) => c.albumId), ['exact', 'song', 'many', 'a', 'z']);
  });

  test('only one exact non-placeholder album can be opened automatically', () {
    AlbumQuery query(String name) => AlbumQuery(title: '', artist: '', albumName: name);
    final target = query('My Album');
    final candidates = aggregateAlbumCandidates([
      track('1', albumId: 1, album: 'My-Album'),
      track('2', albumId: 2, album: 'My Album!'),
      track('3', albumId: 3, album: 'Unknown'),
    ], query: target);
    expect(pickUniqueDirectMatch(candidates, query: query('Missing')), isNull);
    expect(pickUniqueDirectMatch([candidates.first, candidates.last], query: target), same(candidates.first));
    expect(pickUniqueDirectMatch(candidates, query: target), isNull);
    expect(pickUniqueDirectMatch(candidates, query: query('unknown')), isNull);
  });

  test('same-name albums and playlists have distinct detail routes', () {
    const info = LxSonglist(id: '7', name: 'Live', source: LxPlatform.wy);
    const album = LxSonglistDetailPage.album(album: info);
    expect(album.isSameRouteAs(const LxSonglistDetailPage(songlist: info)), isFalse);
    expect(album.isSameRouteAs(const LxSonglistDetailPage.album(album: LxSonglist(id: '7', name: 'Live', source: LxPlatform.tx))), isFalse);
    expect(album.isSameRouteAs(const LxSonglistDetailPage.album(album: LxSonglist(id: '8', name: 'Live', source: LxPlatform.wy))), isFalse);
    expect(album.isSameRouteAs(const LxSonglistDetailPage.album(album: LxSonglist(id: '7', name: '专辑详情', source: LxPlatform.wy))), isTrue);
  });
}
