import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import 'package:eclogae/controller/backup_controller.dart';
import 'package:eclogae/controller/settings_controller.dart';
import 'package:eclogae/core/constants.dart';
import 'package:eclogae/core/translations/language.dart';
import 'package:eclogae/floating_lyrics/floating_lyrics_models.dart';
import 'package:eclogae/floating_lyrics/floating_lyrics_store.dart';
import 'package:eclogae/lx_music/eclogae_preferences_backup.dart';
import 'package:eclogae/lx_music/lx_comment_match_store.dart';
import 'package:eclogae/lx_music/lx_download_manager.dart';
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/lx_user_api_store.dart';

const _fileName = 'eclogae_preferences_backup.json';
const _target = LxCommentTarget(title: 'Track', artist: 'Artist', album: 'Album', durationMs: 180000);
const _trackInfo = {'songmid': 'mid', 'songId': 42, 'name': 'Matched', 'singer': 'Artist', 'interval': '03:00'};
const _lyrics = FloatingLyricsSettings(
  enabled: true,
  locked: true,
  showInApp: true,
  idleHideEnabled: false,
  idleHideSeconds: 135,
  showTranslation: false,
  showRomanization: false,
  singleLine: true,
  maxLines: 5,
  toggleAnimation: false,
  fontSizeSp: 24.5,
  opacity: 0.65,
  widthPercent: 73,
  textAlign: FloatingLyricsAlign.right,
  colorPreset: FloatingLyricsColorPreset.custom,
  customTextColorArgb: 0xFF336699,
  textOutline: false,
  outlineColorArgb: 0xFF220044,
  xPercent: 17.5,
  yPercent: 81,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory source;
  late Directory target;
  late Directory staging;
  final matchKey = '${_target.storageKey}::tx';

  Directory lx(Directory dir) => Directory(p.join(dir.path, 'lx_music'));
  Directory lyrics(Directory dir) => Directory(p.join(dir.path, 'floating_lyrics'));
  File comments(Directory dir) => File(p.join(lx(dir).path, 'comment_matches.json'));

  void writeJson(File file, Map<String, dynamic> data) {
    file.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(data));
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('eclogae_preferences_');
    source = Directory(p.join(root.path, 'source'))..createSync();
    target = Directory(p.join(root.path, 'target'))..createSync();
    staging = Directory(p.join(root.path, 'staging'))..createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('settings backup contains one portable entry and restores into clean stores and loaded singletons', () async {
    AppDirs.USER_DATA = '${p.join(root.path, 'user_data')}${Platform.pathSeparator}';
    AppDirs.INTERNAL_STORAGE = root.path;
    Directory(AppDirs.YOUTUBE_MAIN_DIRECTORY).createSync(recursive: true);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    var support = source;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') return support.path;
      if (call.method == 'getTemporaryDirectory') return root.path;
      throw UnsupportedError(call.method);
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });

    // Load the snackbar language without scheduling an asynchronous settings write.
    final baseSettings = File(AppPaths.SETTINGS);
    writeJson(baseSettings, {'_v': 2, 'language': {'code': 'en'}});
    await settings.prepareSettingsFile();
    Language.initialize();
    baseSettings.deleteSync();

    final downloads = Directory(p.join(root.path, 'custom_downloads'));
    final downloadSettings = LxDownloadSettings(
      downloadDir: downloads.path,
      archiveSonglistToSubfolder: false,
      forceSonglistOrder: false,
      preferredQuality: 'flac24bit',
      previewQuality: '128k',
      autoSwitchSource: false,
      exportLrc: false,
      embedCover: false,
      rememberLastQuality: true,
      lastSelectedQuality: '320k',
      includeTranslationLyric: false,
      includeRomanizationLyric: false,
      videoUseCookies: true,
      videoYtdlpNightly: true,
      maxConcurrent: 3,
    );
    await LxUserApiStore(rootDir: lx(source)).saveSettings(downloadSettings);
    await FloatingLyricsStore(rootDir: lyrics(source)).save(_lyrics);
    final sourceComments = LxCommentMatchStore(rootDir: lx(source));
    final track = LxTrack.fromMusicInfo(LxPlatform.tx, {..._trackInfo, 'headers': {'cookie': 'excluded-fixture'}});
    await sourceComments.setLastLocalPlatform(LxPlatform.tx);
    await sourceComments.saveManualMatch(_target, track);
    await sourceComments.saveTab(track, 1);
    await sourceComments.saveScrollState(track, 1, page: 4, offset: 52.5);
    for (final path in ['lx_music/sources/user_api_1.js', 'lx_music/manifest.json', 'lx_music/tmp/a.part', 'video/cookies.txt', 'lx_music/search_history.json']) {
      File(p.join(source.path, path))
        ..createSync(recursive: true)
        ..writeAsStringSync('excluded-fixture');
    }

    writeJson(File(AppPaths.SETTINGS_PLAYER), {'_v': 2});
    final playerOnly = (await BackupController.inst.createBackupFile([AppPaths.SETTINGS_PLAYER], fileSuffix: ' - player'))!;
    expect(ZipDecoder().decodeBytes(playerOnly.readAsBytesSync()).files.map((file) => file.name), ['LOCAL_FILES.zip']);

    // Select settings without a base settings file so every extra archive entry would be a leak.
    final zip = (await BackupController.inst.createBackupFile([AppPaths.SETTINGS]))!;
    final archive = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    expect(archive.files.map((file) => file.name), [_fileName]);
    final content = utf8.decode(archive.files.single.readBytes()!);
    final safeSettings = downloadSettings.copyWith(videoUseCookies: false);
    final safeLyrics = _lyrics.copyWith(enabled: false, locked: false);
    expect(jsonDecode(content), {
      'version': 1,
      'lxSettings': safeSettings.toJson(),
      'lxCommentMatches': {
        'lastLocalPlatform': 'tx',
        'manualMatches': {matchKey: _trackInfo},
      },
      'floatingLyrics': safeLyrics.toJson(),
    });
    expect(content, isNot(contains('excluded-fixture')));
    expect(Directory(p.join(AppDirs.USER_DATA, 'TEMP_BACKUP')).existsSync(), isFalse);

    support = target;
    final manager = LxDownloadManager.inst;
    await manager.ensureLoaded();
    await LxCommentMatchStore.inst.ensureLoaded();
    expect(await BackupController.inst.mergeBackup(zip), isEmpty);
    final restarted = await LxUserApiStore(rootDir: lx(target)).loadSettings();
    expect(restarted.toJson(), safeSettings.copyWith(downloadDir: null).toJson());
    expect(manager.settingsNotifier.value.toJson(), restarted.toJson());
    final restored = LxCommentMatchStore(rootDir: lx(target));
    await restored.ensureLoaded();
    expect(restored.lastLocalPlatform, LxPlatform.tx);
    expect(restored.savedManualMatch(_target, LxPlatform.tx)!.rawMusicInfo, _trackInfo);
    expect(LxCommentMatchStore.inst.savedManualMatch(_target, LxPlatform.tx)!.id, 'mid');
    expect(restored.savedTab(track), isNull);
    expect(restored.savedScrollState(track, 1), isNull);
    expect((await FloatingLyricsStore(rootDir: lyrics(target)).load()).toJson(), safeLyrics.toJson());
    final restoredPaths = target.listSync(recursive: true).whereType<File>().map((f) => p.relative(f.path, from: target.path));
    expect(restoredPaths, unorderedEquals([
      p.join('lx_music', 'settings.json'),
      p.join('lx_music', 'comment_matches.json'),
      p.join('floating_lyrics', 'settings.json'),
    ]));

    final scanVersion = manager.existingFilesVersion.value;
    downloads.createSync();
    expect(await BackupController.inst.mergeBackup(zip), isEmpty);
    expect((await LxUserApiStore(rootDir: lx(target)).loadSettings()).downloadDir, downloads.path);
    expect(manager.settingsNotifier.value.downloadDir, downloads.path);
    expect(manager.existingFilesVersion.value, greaterThan(scanVersion));

    await restored.saveTab(track, 1);
    await BackupController.inst.extractBackup(zip);
    expect(File(p.join(AppDirs.USER_DATA, _fileName)).existsSync(), isFalse);
    expect(jsonDecode(comments(target).readAsStringSync()).containsKey('lastTabs'), isFalse);
  });

  test('merge promotes backup matches, evicts the oldest at 200 and keeps local reading state', () async {
    final local = {
      'lastLocalPlatform': 'wy',
      'manualMatches': {
        matchKey: {'name': 'Old', 'songmid': 'old'},
        for (var i = 1; i < 200; i++) 'local:$i::wy': {'name': 'Local $i', 'songmid': i},
      },
      'scrollStates': {'tx:mid::1': {'page': 3, 'offset': 35.5}},
      'lastTabs': {'tx:mid': 1},
    };
    writeJson(comments(target), local);
    writeJson(comments(source), {
      'lastLocalPlatform': 'tx',
      'manualMatches': {
        matchKey: _trackInfo,
        'local:new::kg': {'name': 'New', 'hash': 'hash-id', 'songmid': 12},
      },
    });
    final file = await EclogaePreferencesBackup.stageBackupFile(staging.path, supportDir: source);
    expect((jsonDecode(file!.readAsStringSync()) as Map).keys, unorderedEquals(['version', 'lxCommentMatches']));
    await EclogaePreferencesBackup.restoreFromExtractedDir(staging.path, supportDir: target, reloadMemory: false);
    expect(file.existsSync(), isFalse);
    final merged = jsonDecode(comments(target).readAsStringSync()) as Map<String, dynamic>;
    final matches = merged['manualMatches'] as Map<String, dynamic>;
    expect(matches, hasLength(200));
    expect(matches.containsKey('local:1::wy'), isFalse);
    expect(matches['local:2::wy'], {'name': 'Local 2', 'songmid': 2});
    expect(matches['local:new::kg']['hash'], 'hash-id');
    expect(merged['lastTabs'], local['lastTabs']);
    expect(merged['scrollStates'], local['scrollStates']);
    final store = LxCommentMatchStore(rootDir: lx(target));
    await store.ensureLoaded();
    expect(store.lastLocalPlatform, LxPlatform.tx);
    expect(store.savedManualMatch(_target, LxPlatform.tx)!.rawMusicInfo, _trackInfo);
  });

  test('overwrite revalidates all sections and discards reading state from both devices', () async {
    writeJson(comments(target), {
      'lastLocalPlatform': 'wy',
      'manualMatches': {'local:old::wy': {'name': 'Old', 'songmid': 10}},
      'lastTabs': {'wy:10': 1},
    });
    final file = File(p.join(staging.path, _fileName));
    writeJson(file, {
      'version': 1,
      'lxSettings': {'videoUseCookies': true, 'maxConcurrent': 99, 'credentials': 'excluded-fixture'},
      'lxCommentMatches': {
        'lastLocalPlatform': 'tx',
        'manualMatches': {matchKey: {..._trackInfo, 'cookie': 'excluded-fixture'}},
        'scrollStates': {'tx:mid::1': {'page': 5, 'offset': 17}},
        'lastTabs': {'tx:mid': 1},
      },
      'floatingLyrics': {..._lyrics.toJson(), 'hasPermission': true},
    });
    await EclogaePreferencesBackup.restoreFromExtractedDir(staging.path, supportDir: target, overwrite: true, reloadMemory: false);
    expect(file.existsSync(), isFalse);
    expect(jsonDecode(File(p.join(lx(target).path, 'settings.json')).readAsStringSync()), const LxDownloadSettings(maxConcurrent: 3).toJson());
    expect(jsonDecode(comments(target).readAsStringSync()), {
      'lastLocalPlatform': 'tx',
      'manualMatches': {matchKey: _trackInfo},
    });
    expect(jsonDecode(File(p.join(lyrics(target).path, 'settings.json')).readAsStringSync()), _lyrics.copyWith(enabled: false, locked: false).toJson());
  });

  test('absent settings and older archives leave both directories untouched', () async {
    expect(await EclogaePreferencesBackup.stageBackupFile(staging.path, supportDir: source), isNull);
    expect(staging.listSync(), isEmpty);
    await EclogaePreferencesBackup.restoreFromExtractedDir(staging.path, supportDir: target);
    expect(target.listSync(), isEmpty);
  });

  test('an unsupported version fails without leaving an extracted file or changing preferences', () async {
    final file = File(p.join(staging.path, _fileName));
    writeJson(file, {'version': 2, 'floatingLyrics': _lyrics.toJson()});
    await expectLater(EclogaePreferencesBackup.restoreFromExtractedDir(staging.path, supportDir: target), throwsFormatException);
    expect(file.existsSync(), isFalse);
    expect(target.listSync(), isEmpty);
  });
}
