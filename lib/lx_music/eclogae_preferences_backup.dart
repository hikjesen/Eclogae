import 'dart:convert';
import 'dart:io';

import 'package:dart_extensions/dart_extensions.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:eclogae/floating_lyrics/floating_lyrics_controller.dart';
import 'package:eclogae/floating_lyrics/floating_lyrics_models.dart';

import 'lx_comment_match_store.dart';
import 'lx_download_manager.dart';
import 'lx_models.dart';

class EclogaePreferencesBackup {
  EclogaePreferencesBackup._(Directory supportDir)
    : _lxSettings = File(p.join(supportDir.path, 'lx_music', 'settings.json')),
      _commentMatches = File(p.join(supportDir.path, 'lx_music', 'comment_matches.json')),
      _floatingLyrics = File(p.join(supportDir.path, 'floating_lyrics', 'settings.json'));

  static const _fileName = 'eclogae_preferences_backup.json';
  static const _version = 1;

  final File _lxSettings;
  final File _commentMatches;
  final File _floatingLyrics;

  static Future<File?> stageBackupFile(String stagingDirPath, {Directory? supportDir}) async {
    final files = EclogaePreferencesBackup._(supportDir ?? await getApplicationSupportDirectory());
    final lx = await _readIfPresent(files._lxSettings);
    final comments = await _readIfPresent(files._commentMatches);
    final lyrics = await _readIfPresent(files._floatingLyrics);
    if (lx == null && comments == null && lyrics == null) return null;

    return _write(File(p.join(stagingDirPath, _fileName)), {
      'version': _version,
      if (lx != null) 'lxSettings': _portableSettings(lx).toJson(),
      if (comments != null) 'lxCommentMatches': _portableComments(comments),
      if (lyrics != null) 'floatingLyrics': _portableLyrics(lyrics).toJson(),
    });
  }

  static Future<void> restoreFromExtractedDir(String extractedUserDataDir, {Directory? supportDir, bool overwrite = false, bool reloadMemory = true}) async {
    final file = File(p.join(extractedUserDataDir, _fileName));
    if (!await file.exists()) return;
    try {
      final backup = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      if (backup['version'] != _version) throw const FormatException('不支持的 Eclogae 偏好备份版本');
      final files = EclogaePreferencesBackup._(supportDir ?? await getApplicationSupportDirectory());
      final lx = backup['lxSettings'] as Map<String, dynamic>?;
      final comments = backup['lxCommentMatches'] as Map<String, dynamic>?;
      final lyrics = backup['floatingLyrics'] as Map<String, dynamic>?;
      if (lx != null) {
        final settings = _portableSettings(lx);
        final dir = settings.downloadDir;
        final keepDir = dir != null && dir.isNotEmpty && Directory(dir).existsSync();
        await _write(files._lxSettings, settings.copyWith(downloadDir: keepDir ? dir : null).toJson());
      }
      if (comments != null) {
        final local = overwrite ? null : await _readIfPresent(files._commentMatches);
        await _write(files._commentMatches, _portableComments(comments, local: local));
      }
      if (lyrics != null) await _write(files._floatingLyrics, _portableLyrics(lyrics).toJson());
      if (reloadMemory) await reloadFromStorage();
    } finally {
      await file.delete();
    }
  }

  static Future<void> reloadFromStorage() async {
    await Future.wait([
      LxDownloadManager.inst.reloadSettingsFromStorage(),
      LxCommentMatchStore.inst.reloadFromStorage(),
      FloatingLyricsController.inst.reloadSettingsFromStorage(),
    ]);
  }

  static LxDownloadSettings _portableSettings(Map<String, dynamic> json) => LxDownloadSettings.fromJson(json).copyWith(videoUseCookies: false);

  static FloatingLyricsSettings _portableLyrics(Map<String, dynamic> json) => FloatingLyricsSettings.fromJson(json).copyWith(enabled: false, locked: false);

  // Manual matches store raw SDK responses. Keep only the platform identifiers and track metadata used for matching.
  static const _trackFields = {'id', 'source', 'songmid', 'songId', 'copyrightId', 'hash', 'name', 'singer', 'albumName', 'albumId', 'albumMid', 'album_id', 'interval'};

  static Map<String, dynamic> _portableComments(Map<String, dynamic> json, {Map<String, dynamic>? local}) {
    final existing = local?['manualMatches'] as Map<String, dynamic>?;
    final incoming = json['manualMatches'] as Map<String, dynamic>;
    final matches = LxCommentMatchStore.collectManualMatches([
      ...?existing?.entries,
      for (final entry in incoming.entries)
        MapEntry(entry.key, {
          for (final field in (entry.value as Map<String, dynamic>).entries)
            if (_trackFields.contains(field.key) && (field.value is String || field.value is num)) field.key: field.value,
        }),
    ]);
    return {
      'lastLocalPlatform': LxPlatform.values.byName(json['lastLocalPlatform'] as String).code,
      'manualMatches': matches,
      if (local != null)
        for (final key in const ['scrollStates', 'lastTabs'])
          if (local.containsKey(key)) key: local[key],
    };
  }

  static Future<Map<String, dynamic>?> _readIfPresent(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) return null;
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  static Future<File> _write(File file, Map<String, dynamic> data) async {
    await file.parent.create(recursive: true);
    final written = await file.writeAsJsonAtomic(data, flush: true);
    if (written == null) throw FileSystemException('写入 Eclogae 偏好失败', file.path);
    return written;
  }
}
