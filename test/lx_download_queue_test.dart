import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/lx_music/lx_download_manager.dart';
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/widgets/lx_download_actions.dart';

LxTrack _track(String id) => LxTrack.fromMusicInfo(LxPlatform.kw, {'id': id, 'name': id});

LxDownloadTask _task(String id, {String? batchId}) => LxDownloadTask(
  id: id,
  track: _track(id),
  requestedQuality: 'flac',
  createdAt: DateTime.utc(2026),
  batchId: batchId,
);

void main() {
  test('completed tasks match their saved directory and active tasks take priority across directories', () {
    final active = _task('song');
    final completed = active.copyWith(stage: LxDownloadStage.completed);
    final inA = completed.copyWith(savedPath: 'music/A/song.flac');
    final inB = completed.copyWith(savedPath: 'music/B/song.flac');
    final history = [inA, inB, completed];

    LxDownloadTask? select(List<LxDownloadTask> tasks, String dir) =>
        LxDownloadManager.selectLatestTaskForTrack(tasks, active.track, LxDownloadManager.normalizeDirKey(dir));

    expect(select(history, 'music/A'), same(inA));
    expect(select(history, 'music/B'), same(inB));
    expect(select(history, 'music'), isNull);
    expect(select([active, ...history], 'music/A'), same(active));
  });

  group('pickNextQueuedTask', () {
    final pick = LxDownloadManager.pickNextQueuedTask;

    test('available slots admit standalone tasks and one track per batch', () {
      final tasks = [
        _task('a1', batchId: 'A'),
        _task('a2', batchId: 'A'),
        _task('solo'),
        _task('b1', batchId: 'B'),
        _task('b2', batchId: 'B'),
      ];
      final runningIds = <String>{};
      const settings = LxDownloadSettings(maxConcurrent: 3);
      for (var slot = 0; slot < settings.maxConcurrent; slot++) {
        runningIds.add(pick(tasks, runningIds)!.id);
      }
      expect(runningIds.toList(), ['a1', 'solo', 'b1']);
      expect(pick(tasks, runningIds), isNull);
    });

    for (final stage in [LxDownloadStage.completed, LxDownloadStage.failed, LxDownloadStage.canceled]) {
      test('releasing a ${stage.name} task admits the next track in songlist order', () {
        final first = _task('first', batchId: 'A').copyWith(stage: stage);
        final second = _task('second', batchId: 'A');
        final tasks = [first, second, _task('third', batchId: 'A')];
        final runningIds = {first.id};
        expect(pick(tasks, runningIds), isNull);
        runningIds.remove(first.id);
        expect(pick(tasks, runningIds), same(second));
      });
    }
  });

  group('selectOrderedTargets', () {
    final first = _track('on disk first');
    final second = _track('fresh second');
    final third = _track('in queue');
    final fourth = _track('on disk fourth');
    final fifth = _track('fresh fifth');

    List<LxTrack> select({required bool onlyFresh}) => LxDownloadActions.selectOrderedTargets(
      tracks: [first, second, third, fourth, fifth],
      inQueueKeys: {third.uniqueKey},
      onDiskKeys: {first.uniqueKey, fourth.uniqueKey},
      onlyFresh: onlyFresh,
    );

    test('including on-disk tracks preserves songlist order and skips queued tracks', () {
      expect(select(onlyFresh: false), [first, second, fourth, fifth]);
    });

    test('fresh-only selection preserves order and skips queued and on-disk tracks', () {
      expect(select(onlyFresh: true), [second, fifth]);
    });
  });

  test('songlist order defaults on for new and legacy settings and round-trips both values', () {
    const defaults = LxDownloadSettings();
    expect(defaults.forceSonglistOrder, isTrue);
    expect(LxDownloadSettings.fromJson({}).forceSonglistOrder, isTrue);
    for (final enabled in [true, false]) {
      final json = defaults.copyWith(forceSonglistOrder: enabled).toJson();
      expect(json['forceSonglistOrder'], enabled);
      expect(LxDownloadSettings.fromJson(json).copyWith().forceSonglistOrder, enabled);
    }
  });
}
