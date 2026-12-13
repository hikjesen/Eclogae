import 'dart:math' as math;

import 'lx_models.dart';

enum LxCollectionPagingResult { complete, incomplete, canceled }

Future<LxCollectionPagingResult> fetchRemainingCollectionTracks({
  required List<LxTrack> collected,
  required int currentPage,
  required int total,
  required bool hasMore,
  required Future<LxSonglistDetail> Function(int page) fetchPage,
  required bool Function() isActive,
  required void Function(LxSonglistDetail detail, List<LxTrack> tracks, int total) onPage,
}) async {
  final seen = collected.map((track) => track.uniqueKey).toSet();
  while (hasMore) {
    if (!isActive()) return LxCollectionPagingResult.canceled;
    final detail = await fetchPage(currentPage + 1);
    if (!isActive()) return LxCollectionPagingResult.canceled;

    // The SDK can report the page length as the total when a response omits it.
    total = math.max(total, detail.total);
    if (detail.page <= currentPage) return LxCollectionPagingResult.incomplete;
    final added = detail.tracks.where((track) => seen.add(track.uniqueKey)).toList();
    if (added.isEmpty) {
      return detail.hasMore || collected.length < total
          ? LxCollectionPagingResult.incomplete
          : LxCollectionPagingResult.complete;
    }

    currentPage = detail.page;
    hasMore = detail.hasMore;
    collected = [...collected, ...added];
    onPage(detail, collected, total);
  }
  return LxCollectionPagingResult.complete;
}
