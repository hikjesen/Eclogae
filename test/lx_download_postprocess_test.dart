import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:path/path.dart' as p;

import 'package:eclogae/class/faudiomodel.dart';
import 'package:eclogae/class/track.dart';
import 'package:eclogae/lx_music/lx_download_manager.dart';
import 'package:eclogae/lx_music/lx_download_task.dart';
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/video/video_contracts.dart';
import 'package:eclogae/lx_music/widgets/lx_download_task_card.dart';

const _cover = [0xff, 0xd8, 0xff, 0x12, 0x34, 0xff, 0xd9];
const _lyrics = '[00:01.00]First line';

class _Download {
  _Download() {
    addTearDown(() => directory.delete(recursive: true));
  }

  final directory = Directory.systemTemp.createTempSync('lx-postprocess-');
  final calls = <String>[];
  final states = <LxDownloadTask>[];
  late FTags tags;
  late List<int> artwork;
  late Track indexed;
  String? tagError;
  bool rejectIndex = false;

  late final manager = LxDownloadManager.forTesting(
    directory: directory,
    acquire: (task, _) async {
      calls.add('acquire');
      final part = File(p.join(directory.path, 'audio.part'))..writeAsStringSync('fLaC');
      final cover = File(p.join(directory.path, 'staged.jpg'))..writeAsBytesSync(_cover);
      return StagedAudio(
        audioFile: part, extension: 'flac', targetStem: 'song', title: 'Edited title', artist: 'Artist', album: 'Album',
        trackNumber: 3, trackTotal: 12, coverFile: cover, exportLrc: true, lxTagSource: task.musicTrack,
        cleanup: () async => cover.deleteSync(),
      );
    },
    fetchLyrics: (_, _) async {
      calls.add('lyrics');
      return _lyrics;
    },
    writeTagsRaw: ({required path, required newTags}) async {
      calls.add('tag $path');
      tags = newTags;
      artwork = newTags.artwork.file!.readAsBytesSync();
      return tagError;
    },
    scanMediaFiles: (paths) async => calls.add('scan ${paths.single}'),
    indexTrack: (path) async {
      calls.add('index $path');
      if (rejectIndex) return null;
      indexed = Track.explicit(path);
      return indexed;
    },
  );

  Future<LxDownloadTask> run([LxDownloadTask? retry]) {
    calls.clear();
    states.clear();
    final done = Completer<LxDownloadTask>();
    void onChange() {
      final task = manager.tasksNotifier.value.single;
      states.add(task);
      if (!task.isActive) {
        manager.tasksNotifier.removeListener(onChange);
        done.complete(task);
      }
    }

    manager.tasksNotifier.addListener(onChange);
    if (retry == null) {
      manager.enqueue(LxTrack.fromMusicInfo(LxPlatform.kw, {'id': '1', 'name': 'Original'}));
    } else {
      manager.retry(retry.id);
    }
    return done.future;
  }

  void expectSaved(LxDownloadTask task, LxDownloadStage stage) {
    expect(task.stage, stage, reason: task.errorMessage);
    final audio = directory.listSync().where((file) => file.path.endsWith('.flac'));
    expect(audio.single.path, task.savedPath);
    for (final state in states) {
      if (state.stage == LxDownloadStage.tagging || state.stage == LxDownloadStage.indexing) expect(state.canCancel, isFalse);
    }
    if (stage == LxDownloadStage.completed) {
      expect(task.indexedTrack, same(indexed));
      expect(indexed.path, task.savedPath);
      expect(task.failedStage, isNull);
      expect(task.errorMessage, isNull);
    } else {
      expect(task.canRetry, isTrue);
      expect(task.indexedTrack, isNull);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tag failure keeps the saved audio, staged artwork and exported lyrics for retry', () async {
    final download = _Download()..tagError = 'write error';
    final failed = await download.run();
    download.expectSaved(failed, LxDownloadStage.failed);
    final path = failed.savedPath!;
    expect(failed.failedStage, LxDownloadStage.tagging);
    expect(failed.errorMessage, contains('音频已保存，写入标签失败：write error'));
    expect(LxDownloadTaskCard(task: failed).retryLabel, '重试写入标签');
    expect(download.calls, ['acquire', 'lyrics', 'tag $path']);
    expect(download.tags.artwork.file!.existsSync(), isFalse);
    final lrc = File(failed.lrcPath!);
    expect(lrc.readAsStringSync(), _lyrics);
    lrc.writeAsStringSync('user edit');

    download.tagError = null;
    final completed = await download.run(failed);
    download.expectSaved(completed, LxDownloadStage.completed);
    expect(completed.savedPath, path);
    expect(download.states.map((t) => t.stage), [LxDownloadStage.queued, LxDownloadStage.tagging, LxDownloadStage.indexing, LxDownloadStage.completed]);
    expect(download.calls, ['tag $path', 'scan $path', 'index $path']);
    final tags = download.tags;
    expect(tags.path, path);
    expect(tags.title, 'Edited title');
    expect(tags.album, 'Album');
    expect(tags.trackNumber, '3');
    expect(tags.trackTotal, '12');
    expect(download.artwork, _cover);
    expect(tags.lyrics, _lyrics);
    expect(completed.lrcPath, lrc.path);
    expect(lrc.readAsStringSync(), 'user edit');
  });

  test('null index result retries only media scan and library indexing', () async {
    final download = _Download()..rejectIndex = true;
    final failed = await download.run();
    download.expectSaved(failed, LxDownloadStage.failed);
    final path = failed.savedPath!;
    expect(failed.failedStage, LxDownloadStage.indexing);
    expect(failed.errorMessage, contains('音频已保存，曲库入库失败'));
    expect(LxDownloadTaskCard(task: failed).retryLabel, '重试曲库入库');
    expect(download.calls, ['acquire', 'lyrics', 'tag $path', 'scan $path', 'index $path']);

    download.rejectIndex = false;
    final completed = await download.run(failed);
    download.expectSaved(completed, LxDownloadStage.completed);
    expect(completed.savedPath, path);
    expect(download.states.map((t) => t.stage), [LxDownloadStage.queued, LxDownloadStage.indexing, LxDownloadStage.completed]);
    expect(download.calls, ['scan $path', 'index $path']);
    expect(completed.lrcPath, failed.lrcPath);
  });

  for (final queued in [false, true]) {
    test('deleting audio ${queued ? 'while queued' : 'before retry'} resets the task to resolving', () async {
      final download = _Download()..rejectIndex = true;
      final failed = await download.run();
      download.expectSaved(failed, LxDownloadStage.failed);
      final audio = File(failed.savedPath!);
      if (queued) {
        final tasks = download.manager.tasksNotifier;
        tasks.addListener(() {
          if (tasks.value.single.stage == LxDownloadStage.queued) audio.deleteSync();
        });
      } else {
        audio.deleteSync();
      }

      download.rejectIndex = false;
      final completed = await download.run(failed);
      download.expectSaved(completed, LxDownloadStage.completed);
      expect(download.states.first.savedPath, queued ? failed.savedPath : isNull);
      final resolving = download.states[1];
      expect(resolving.stage, LxDownloadStage.resolving);
      expect(resolving.savedPath, isNull);
      expect(resolving.lrcPath, isNull);
      expect(resolving.receivedBytes, 0);
      final path = completed.savedPath!;
      expect(download.calls, ['acquire', 'lyrics', 'tag $path', 'scan $path', 'index $path']);
    });
  }
}
