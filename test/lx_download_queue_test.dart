import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/lx_music/lx_download_manager.dart';
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/video/video_contracts.dart';
import 'package:eclogae/lx_music/widgets/lx_download_actions.dart';

LxTrack _track(String id) => LxTrack.fromMusicInfo(LxPlatform.kw, {'id': id, 'name': id});

LxDownloadTask _task(String id, {String? batchId}) => LxDownloadTask.music(
  id: id,
  track: _track(id),
  requestedQuality: 'flac',
  createdAt: DateTime.utc(2026),
  batchId: batchId,
);

const _video = VideoAudioPayload(
  sourceUrl: 'https://example.org/video/song', extractorKey: 'Example', videoId: 'song',
  title: 'A video', uploader: 'Artist', siteLabel: 'Example',
);

void main() {
  test('mixed payloads share batch slots and keep their distinct identities', () {
    final music = _task('song', batchId: 'A');
    final video = LxDownloadTask.video(id: 'part', payload: _video, createdAt: music.createdAt, batchId: 'A');
    final solo = _task('solo');
    final tasks = [music, video, solo];
    final pick = LxDownloadManager.pickNextQueuedTask;
    expect(pick(tasks, <String>{}), same(music));
    expect(pick(tasks, {music.id}), same(solo));
    expect(pick([music.copyWith(stage: LxDownloadStage.completed), video, solo], <String>{}), same(video));

    final done = video.copyWith(stage: LxDownloadStage.completed, savedPath: 'music/A/movie.m4a');
    final select = LxDownloadManager.selectLatestTaskForIdentityKey;
    final a = LxDownloadManager.normalizeDirKey('music/A');
    final b = LxDownloadManager.normalizeDirKey('music/B');
    expect(select([music, done], 'video:example:song', a), same(done));
    expect(select([music, done], _video.identityKey, b), isNull);
    expect(select([video, done], _video.identityKey, b), same(video));
    expect(select(tasks, music.payload.identityKey, a), same(music));
    expect(video.musicTrack, isNull);
    expect(video.requestedQuality, '自动最佳');
  });

  test('video duplicate lookup is confined to the requested directory', () async {
    final root = await Directory.systemTemp.createTemp('video-duplicates-');
    final manager = LxDownloadManager.inst;
    final previous = manager.settingsNotifier.value;
    addTearDown(() async {
      manager.settingsNotifier.value = previous;
      await root.delete(recursive: true);
    });
    manager.settingsNotifier.value = previous.copyWith(downloadDir: root.path, archiveSonglistToSubfolder: true);
    final folder = await Directory('${root.path}/A').create();
    await File('${folder.path}/A video.m4a').create();
    await manager.refreshExistingFiles();
    expect(manager.cachedExistingVideoPath(_video, subfolderName: 'A'), isNotNull);
    expect(manager.findExistingVideoPath(_video, subfolderName: 'A'), isNotNull);
    expect(manager.cachedExistingVideoPath(_video, subfolderName: 'B'), isNull);
    expect(manager.findExistingVideoPath(_video, subfolderName: 'B'), isNull);
    expect(manager.classifyVideoDuplicates([_video], subfolderName: 'B').fresh, [_video]);
  });

  test('video settings default off and round-trip independently', () {
    final defaults = LxDownloadSettings.fromJson(const <String, dynamic>{});
    expect(defaults.videoUseCookies, isFalse);
    expect(defaults.videoYtdlpNightly, isFalse);
    for (final cookies in [false, true]) {
      for (final nightly in [false, true]) {
        final json = defaults.copyWith(videoUseCookies: cookies, videoYtdlpNightly: nightly).toJson();
        final restored = LxDownloadSettings.fromJson(json).copyWith();
        expect(restored.videoUseCookies, cookies);
        expect(restored.videoYtdlpNightly, nightly);
      }
    }
  });

  test('completed tasks match their saved directory and active tasks take priority across directories', () {
    final active = _task('song');
    final completed = active.copyWith(stage: LxDownloadStage.completed);
    final inA = completed.copyWith(savedPath: 'music/A/song.flac');
    final inB = completed.copyWith(savedPath: 'music/B/song.flac');
    final history = [inA, inB, completed];

    LxDownloadTask? select(List<LxDownloadTask> tasks, String dir) =>
        LxDownloadManager.selectLatestTaskForTrack(tasks, active.musicTrack!, LxDownloadManager.normalizeDirKey(dir));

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
