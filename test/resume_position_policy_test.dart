import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/class/track.dart';
import 'package:eclogae/controller/resume_position_policy.dart';
import 'package:eclogae/youtube/class/youtube_id_stats.dart';

void main() {
  final midnight = DateTime(2026, 1, 1);
  final yesterday = midnight.subtract(const Duration(milliseconds: 1));
  const twentyMinutesMs = 20 * 60 * 1000;

  bool restores({DateTime? saved, DateTime? now, int position = 1, int duration = 0, int today = 0, int permanent = 20}) =>
      shouldRestoreLastPosition(
        lastPositionMs: position,
        lastPositionUpdatedAtMs: saved?.millisecondsSinceEpoch,
        durationMs: duration,
        todaySlotMinutes: today,
        permanentSlotMinutes: permanent,
        now: now ?? midnight,
      );

  test('today expires exactly at local midnight, including across years', () {
    expect(restores(saved: yesterday, now: yesterday), isTrue);
    expect(restores(saved: yesterday), isFalse);
    expect(restores(saved: midnight, now: DateTime(2026, 1, 1, 23, 59)), isTrue);
    expect(restores(saved: DateTime(2025, 1, 1)), isFalse);
    expect(restores(saved: DateTime(2025, 12, 1)), isFalse);
    expect(restores(saved: DateTime(2026, 2, 1)), isFalse);
  });

  test('legacy and older saves use only the permanent threshold', () {
    for (final saved in [null, yesterday]) {
      expect(restores(saved: saved, duration: twentyMinutesMs - 1), isFalse);
      expect(restores(saved: saved, duration: twentyMinutesMs), isTrue);
      expect(restores(saved: saved, permanent: 0), isTrue);
      expect(restores(saved: saved, permanent: -1), isFalse);
    }
  });

  test('either slot can qualify independently on the same day', () {
    expect(restores(saved: midnight, today: 20, permanent: -1, duration: twentyMinutesMs - 1), isFalse);
    expect(restores(saved: midnight, today: 20, permanent: -1, duration: twentyMinutesMs), isTrue);
    expect(restores(saved: midnight, today: 21, duration: twentyMinutesMs), isTrue);
    expect(restores(saved: midnight, today: -1, permanent: 0), isTrue);
    expect(restores(saved: midnight, today: -1, permanent: -1, duration: twentyMinutesMs), isFalse);
    expect(restores(saved: midnight, permanent: -1), isTrue);
  });

  test('a zero or negative position never restores', () {
    for (final position in [0, -1]) {
      expect(restores(position: position, saved: midnight, permanent: 0), isFalse);
    }
  });

  test('position timestamps survive track copies and YouTube stats round trips independently of _mt', () {
    final data = {'pms': 500, 'pdt': yesterday.millisecondsSinceEpoch, '_mt': midnight.millisecondsSinceEpoch};
    final trackStats = TrackStats.fromJsonWithoutTrack(Track.explicit('song'), data);
    expect(trackStats.copyWithTrack(Track.explicit('renamed')).toJsonWithoutTrack(), data);
    expect(YoutubeIDStats.fromJsonWithoutVideoId('video', data).toJsonWithoutVideoId(), data);
  });

  test('only an explicit positive position stamps a save', () {
    final previous = yesterday.millisecondsSinceEpoch;
    expect(PlayableItemStats.updatedPositionTimestamp(null, previous), previous);
    expect(PlayableItemStats.updatedPositionTimestamp(null, null), isNull);
    expect(PlayableItemStats.updatedPositionTimestamp(0, previous), isNull);
    expect(PlayableItemStats.updatedPositionTimestamp(-1, previous), isNull);
    final before = DateTime.now().millisecondsSinceEpoch;
    final updated = PlayableItemStats.updatedPositionTimestamp(1, previous);
    expect(updated, inInclusiveRange(before, DateTime.now().millisecondsSinceEpoch));
  });

  test('legacy stats and cleared positions omit the position timestamp', () {
    final legacy = PlayableItemStats.fromJson({'lastPositionInMs': 500, '_mt': 900});
    expect(legacy.lastPositionUpdatedAtMs, isNull);
    expect(legacy.toJson(), {'pms': 500, '_mt': 900});
    for (final position in [0, -1]) {
      final cleared = PlayableItemStats.fromJson({'pms': position, 'pdt': 800, '_mt': 900});
      expect(cleared.toJson(), {'_mt': 900});
    }
  });
}
