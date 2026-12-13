import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:path/path.dart' as p;

import 'package:eclogae/class/track.dart';
import 'package:eclogae/controller/indexer_controller.dart';
import 'package:eclogae/core/constants.dart';
import 'package:eclogae/lx_music/download_meta_resolver.dart';
import 'package:eclogae/lx_music/lx_download_manager.dart';
import 'package:eclogae/lx_music/lx_download_task.dart';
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
  meta: DownloadMeta(title: 'A video', artist: 'Artist'), siteLabel: 'Example',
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
    const edited = VideoAudioPayload(
      sourceUrl: 'https://example.org/other', extractorKey: 'Example', videoId: 'other', siteLabel: 'Example',
      meta: DownloadMeta(title: 'A video', artist: 'New artist', subDir: 'A', trackNumber: 4),
    );
    expect(manager.classifyVideoDuplicates([edited], subfolderName: 'B').onDisk, [edited]);
    expect(LxDownloadTask.video(id: 'video', payload: edited, createdAt: DateTime.utc(2026)).subfolderName, 'A');
  });

  test('music duplicate checks use edited paths on disk and original identity in the active queue', () async {
    final root = await Directory.systemTemp.createTemp('music-duplicates-');
    final manager = LxDownloadManager.inst;
    final previous = manager.settingsNotifier.value;
    final previousTasks = manager.tasksNotifier.value;
    addTearDown(() async {
      manager.tasksNotifier.value = previousTasks;
      manager.settingsNotifier.value = previous;
      await root.delete(recursive: true);
    });
    manager.settingsNotifier.value = previous.copyWith(downloadDir: root.path, archiveSonglistToSubfolder: true);
    final track = _track('original');
    const meta = DownloadMeta(title: 'Edited/Title', artist: 'Edited artist', subDir: 'Folder', trackNumber: 7, trackTotal: 18);
    final edited = LxMusicPayload(track: track, requestedQuality: 'flac', meta: meta);
    final original = LxMusicPayload(track: track, requestedQuality: 'flac');
    final folder = await Directory('${root.path}/Folder').create();
    await File('${folder.path}/Edited artist - Edited_Title.flac').create();
    await manager.refreshExistingFiles();
    expect(manager.classifyMusicPayloads([edited]).onDisk, [edited]);
    expect(manager.classifyMusicPayloads([original]).fresh, [original]);
    final task = LxDownloadTask.music(id: 'task', track: track, requestedQuality: 'flac', createdAt: DateTime.utc(2026), meta: meta);
    expect(task.subfolderName, 'Folder');
    expect(task.copyWith(stage: LxDownloadStage.downloading).payload.meta, same(meta));
    manager.tasksNotifier.value = [task];
    expect(manager.classifyMusicPayloads([original, edited]).inQueue, [original, edited]);
  });

  test('preview rechecks indexed namesakes after a rename or deletion without rescanning', () async {
    final root = await Directory.systemTemp.createTemp('lx-preview-');
    final manager = LxDownloadManager.inst;
    final previous = manager.settingsNotifier.value;
    final library = Indexer.inst.allTracksMappedByPath;
    final a = File(p.join(root.path, 'A', 'Artist - Song.flac'));
    final b = File(p.join(root.path, 'B', 'Artist - Song.flac'));
    addTearDown(() async {
      library.remove(a.path);
      library.remove(b.path);
      manager.settingsNotifier.value = previous;
      await root.delete(recursive: true);
    });
    manager.settingsNotifier.value = previous.copyWith(downloadDir: root.path);
    await a.create(recursive: true);
    await b.create(recursive: true);
    await manager.refreshExistingFiles();

    void check(String album, String? expected) {
      final track = LxTrack.fromMusicInfo(LxPlatform.kw, {'id': album, 'name': 'Song', 'singer': 'Artist', 'albumName': album, 'interval': '03:00'});
      expect(manager.cachedExistingAudioPathAnywhere(track), expected);
      expect(manager.findExistingAudioPathAnywhere(track), expected);
    }

    check('A', null);
    library[a.path] = kDummyExtendedTrack.copyWith(path: a.path, originalAlbum: 'A', durationMS: 180000, generatePathHash: false);
    library[b.path] = kDummyExtendedTrack.copyWith(path: b.path, originalAlbum: 'B', durationMS: 188001, generatePathHash: false);
    check('A', a.path);
    check('B', null);
    library[b.path] = library[b.path]!.copyWith(durationMS: 180000, generatePathHash: false);
    check('B', b.path);
    check('C', null);

    await a.rename(p.join(root.path, 'A', 'renamed.flac'));
    check('A', null);
    check('B', b.path);
    await b.delete();
    check('B', null);
  });

  test('root probes include new files without bypassing ambiguity or counting a cached path twice', () async {
    final root = await Directory.systemTemp.createTemp('lx-preview-root-');
    final manager = LxDownloadManager.inst;
    final previous = manager.settingsNotifier.value;
    addTearDown(() async {
      manager.settingsNotifier.value = previous;
      await root.delete(recursive: true);
    });
    manager.settingsNotifier.value = previous.copyWith(downloadDir: root.path);
    final track = _track('Song');
    await manager.refreshExistingFiles();
    final first = await File(p.join(root.path, 'Song.flac')).create();
    expect(manager.cachedExistingAudioPathAnywhere(track), isNull);
    expect(manager.findExistingAudioPathAnywhere(track), first.path);
    await manager.refreshExistingFiles();
    expect(manager.findExistingAudioPathAnywhere(track), first.path);
    await File(p.join(root.path, 'Song.mp3')).create();
    expect(manager.findExistingAudioPathAnywhere(track), isNull);
    await manager.refreshExistingFiles();
    expect(manager.cachedExistingAudioPathAnywhere(track), isNull);
    expect(manager.findExistingAudioPathAnywhere(track), isNull);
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
    LxMusicPayload payload(String id) => LxMusicPayload(track: _track(id), requestedQuality: 'flac');
    final first = payload('on disk first');
    final second = payload('fresh second');
    final third = payload('in queue');
    final fourth = payload('on disk fourth');
    final fifth = payload('fresh fifth');

    List<LxMusicPayload> select({required bool onlyFresh}) => LxDownloadActions.selectOrderedTargets(
      payloads: [first, second, third, fourth, fifth],
      inQueueKeys: {third.identityKey},
      onDiskKeys: {first.identityKey, fourth.identityKey},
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
