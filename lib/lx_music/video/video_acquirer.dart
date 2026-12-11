import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:eclogae/class/media_info.dart';
import 'package:eclogae/controller/ffmpeg_controller.dart';

import '../lx_audio_sniffer.dart';
import '../lx_bridge_service.dart';
import '../lx_models.dart';
import 'video_bridge.dart';
import 'video_contracts.dart';
import 'video_parser.dart';

({String extension, List<String> args}) planRemuxCommand({required String codecName, required String inputPath, required String outputPathStem}) {
  final (extension, options) = switch (codecName.toLowerCase()) {
    'aac' || 'alac' => ('m4a', ['-c', 'copy', '-movflags', '+faststart', '-f', 'mp4']),
    'flac' => ('flac', ['-c', 'copy', '-f', 'flac']),
    'mp3' => ('mp3', ['-c', 'copy', '-id3v2_version', '3', '-f', 'mp3']),
    'opus' || 'vorbis' => ('ogg', ['-c', 'copy', '-f', 'ogg']),
    _ => ('m4a', ['-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', '-f', 'mp4']),
  };
  return (extension: extension, args: ['-y', '-i', inputPath, '-map', '0:a:0', '-map_metadata', '-1', '-map_chapters', '-1', ...options, '$outputPathStem.$extension']);
}

final _speed = RegExp(r'\bat\s+([\d.]+)\s*(B|KiB|MiB|GiB|KB|MB|GB)/s', caseSensitive: false);
final _total = RegExp(r'\bof\s+~?\s*([\d.]+)\s*(B|KiB|MiB|GiB|KB|MB|GB)\b', caseSensitive: false);

int? _bytes(RegExpMatch? match) {
  if (match == null) return null;
  final value = double.tryParse(match[1]!);
  if (value == null || !value.isFinite) return null;
  const units = {'b': 1, 'kb': 1000, 'mb': 1000000, 'gb': 1000000000, 'kib': 1024, 'mib': 1048576, 'gib': 1073741824};
  return (value * units[match[2]!.toLowerCase()]!).round();
}

int? parseYtdlpSpeedBytesPerSec(String line) => _bytes(_speed.firstMatch(line));
int? parseYtdlpTotalBytes(String line) => _bytes(_total.firstMatch(line));

class DefaultVideoAcquirer implements VideoAcquirer {
  Future<Directory> _root() async => Directory(p.join((await getTemporaryDirectory()).path, 'video_dl'));

  @override
  Future<void> cleanStaleWorkDirs() async {
    try {
      final root = await _root();
      if (await root.exists()) await root.delete(recursive: true);
    } catch (error) {
      _warn('清理视频下载缓存失败：$error');
    }
  }

  @override
  Future<void> cancel(String taskId) async {
    await VideoBridge.inst.cancel(taskId);
  }

  @override
  Future<StagedAudio> acquire({
    required LxDownloadTask task,
    required VideoAudioPayload payload,
    required bool useCookies,
    required VideoProgressReporter report,
    required bool Function() isCanceled,
  }) async {
    if (!VideoBridge.isSupported) throw const VideoBridgeException('UNSUPPORTED', '视频下载仅支持 Android');
    if (!RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]*$').hasMatch(task.id)) throw ArgumentError.value(task.id, 'taskId');
    final dir = Directory(p.join((await _root()).path, task.id));
    await dir.create(recursive: true);
    Future<void> cleanup() async {
      await dir.delete(recursive: true);
    }
    void checkCanceled() {
      if (isCanceled()) throw const VideoBridgeException('CANCELED', '下载已取消');
    }

    try {
      checkCanceled();
      final bridge = VideoBridge.inst;
      var total = payload.estimatedBytes;
      report(LxDownloadStage.downloading, totalBytes: total);
      final subscription = bridge.progressEvents.where((event) => event.taskId == task.id).listen((event) {
        if (isCanceled()) return;
        total = parseYtdlpTotalBytes(event.line) ?? total;
        final size = total;
        report(
          LxDownloadStage.downloading,
          receivedBytes: size == null || event.percent < 0 ? null : (size * event.percent.clamp(0, 100) / 100).round(),
          totalBytes: size,
          bytesPerSecond: parseYtdlpSpeedBytesPerSec(event.line),
        );
      }, onError: (Object error) => _warn('读取下载进度失败：$error'));
      final ({String path, String? infoJsonPath}) result;
      try {
        result = await bridge.download(taskId: task.id, url: payload.sourceUrl, format: payload.formatSelector, workDir: dir.path, useCookies: useCookies);
      } finally {
        await subscription.cancel();
      }
      checkCanceled();
      report(LxDownloadStage.verifying, bytesPerSecond: 0);
      Map<String, dynamic> info = const <String, dynamic>{};
      final infoPath = result.infoJsonPath;
      if (infoPath != null && await File(infoPath).exists()) {
        info = jsonDecode(await File(infoPath).readAsString()) as Map<String, dynamic>;
      }
      final ffmpeg = NamidaFFMPEG.inst;
      final metadata = await ffmpeg.ffmpegExtractMetadata(result.path);
      final audio = metadata?.streams?.where((s) => s.streamType == StreamType.audio).firstOrNull;
      if (audio == null) throw const FormatException('下载的文件不包含有效音频流');
      checkCanceled();
      final plan = planRemuxCommand(codecName: audio.codecName ?? '', inputPath: result.path, outputPathStem: p.join(dir.path, 'out'));
      final output = File(plan.args.last);
      if (!await ffmpeg.executeVideoAudioRemux(plan.args) || !await output.exists() || await output.length() < 1024) {
        throw const FormatException('音频封装失败或输出文件不完整');
      }
      checkCanceled();
      final images = videoThumbnails(info);
      final urls = <String?>{payload.thumbnailUrl ?? images.main, ...payload.fallbackThumbnailUrls, images.main, ...images.fallbacks};
      final cover = await _cover(dir, urls.nonNulls);
      checkCanceled();
      final resolvedUploader = (info['uploader'] ?? info['channel'] ?? '') as String;
      final artist = payload.meta.artistLocked ? payload.meta.artist : (resolvedUploader.isNotEmpty ? resolvedUploader : payload.meta.artist);
      return StagedAudio(
        audioFile: output, extension: plan.extension, targetStem: payload.targetStem, title: payload.meta.title,
        artist: artist, album: payload.meta.album ?? '', trackNumber: payload.meta.trackNumber, trackTotal: payload.meta.trackTotal,
        comment: payload.sourceUrl.isEmpty ? info['webpage_url'] as String? : payload.sourceUrl,
        coverFile: cover, exportLrc: false, resolvedQuality: payload.qualityLabel, cleanup: cleanup,
      );
    } catch (_) {
      await cleanup();
      rethrow;
    }
  }

  Future<File?> _cover(Directory dir, Iterable<String> urls) async {
    File? fallback;
    for (final url in urls) {
      try {
        final bytes = await LxBridgeService.inst.fetchBinary(url);
        if (!LxAudioSniffer.isValidImageBytes(bytes)) throw const FormatException('无法识别封面文件头');
        final raw = await File(p.join(dir.path, 'thumb_raw')).writeAsBytes(bytes);
        if (fallback == null && (bytes.first == 0xff || bytes.first == 0x89)) {
          fallback = await raw.copy(p.join(dir.path, bytes.first == 0xff ? 'thumb.jpg' : 'thumb.png'));
        }
        final output = File(p.join(dir.path, 'cover.jpg'));
        if (await NamidaFFMPEG.inst.cropImageToCenterSquare(inputPath: raw.path, outputPath: output.path) &&
            await output.exists() && await output.length() > 0) return output;
        _warn('封面裁剪失败');
      } catch (error) {
        _warn('处理视频封面失败：$error');
      }
    }
    return fallback;
  }

  void _warn(String message) => LxBridgeService.inst.logDiagnostic('video', 'warning', message);
}
