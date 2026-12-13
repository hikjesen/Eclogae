import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/lx_music/lx_collection_paging.dart';
import 'package:eclogae/lx_music/lx_models.dart';

LxSonglistDetail _page(int page, int total, Iterable<int> ids) => LxSonglistDetail.fromJson({
  'page': page,
  'limit': 500,
  'total': total,
  'list': [
    for (final id in ids) {'songmid': '$id', 'name': 'Track $id'},
  ],
}, LxPlatform.tx);

Future<({LxCollectionPagingResult result, List<LxTrack> tracks})> _collect(
  LxSonglistDetail first,
  Future<LxSonglistDetail> Function(int page) fetchPage, {
  bool Function()? isActive,
}) async {
  var tracks = first.tracks;
  final result = await fetchRemainingCollectionTracks(
    collected: tracks,
    currentPage: first.page,
    total: first.total,
    hasMore: first.hasMore,
    fetchPage: fetchPage,
    isActive: isActive ?? () => true,
    onPage: (_, collected, _) => tracks = collected,
  );
  return (result: result, tracks: tracks);
}

void main() {
  for (final (total, expectedPages) in const [(499, <int>[]), (500, <int>[]), (501, [2]), (1001, [2, 3])]) {
    test('collects $total tracks in order', () async {
      final ids = List.generate(total, (i) => i + 1);
      LxSonglistDetail page(int n) => _page(n, total, ids.skip((n - 1) * 500).take(500));
      final requests = <int>[];
      final (:result, :tracks) = await _collect(page(1), (n) async {
        requests.add(n);
        return page(n);
      });

      expect(result, LxCollectionPagingResult.complete);
      expect(requests, expectedPages);
      expect(tracks.map((track) => track.uniqueKey), orderedEquals(ids.map((id) => 'tx:$id')));
    });
  }

  final first = _page(1, 501, List.generate(500, (i) => i + 1));

  test('keeps the first occurrence across overlapping pages', () async {
    final (:result, :tracks) = await _collect(first, (n) async => _page(n, 501, [500, 501, 501]));
    expect(result, LxCollectionPagingResult.complete);
    expect(tracks, hasLength(501));
    expect(tracks[499], same(first.tracks.last));
    expect(tracks.last.id, '501');
  });

  test('stalled, duplicate and empty pages cannot complete a short collection', () async {
    for (final next in [first, _page(1, 501, [501]), _page(2, 1001, [500]), _page(2, 501, [500]), _page(2, 0, [])]) {
      var requests = 0;
      final (:result, :tracks) = await _collect(first, (n) async {
        expect(n, 2);
        expect(++requests, 1);
        return next;
      });
      expect(result, LxCollectionPagingResult.incomplete);
      expect(tracks, same(first.tracks));
    }
  });

  test('a final page with fewer tracks than total still completes once paging ends', () async {
    final (:result, :tracks) = await _collect(first, (n) async => _page(n, 502, [501]));
    expect(result, LxCollectionPagingResult.complete);
    expect(tracks, hasLength(501));
  });

  test('cancellation discards the in-flight page', () async {
    var active = true;
    final (:result, :tracks) = await _collect(first, (n) async {
      active = false;
      return _page(n, 501, [501]);
    }, isActive: () => active);
    expect(result, LxCollectionPagingResult.canceled);
    expect(tracks, same(first.tracks));
  });
}
