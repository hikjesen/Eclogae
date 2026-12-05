import 'dart:io';

import 'package:flutter/services.dart';

import 'video_contracts.dart';

class VideoBridge {
  VideoBridge._();

  static final inst = VideoBridge._();
  static const _methods = MethodChannel('eclogae/video_bridge');
  static const _events = EventChannel('eclogae/video_events');
  static bool get isSupported => Platform.isAndroid;

  Future<T> _invoke<T>(String method, [Map<String, Object?>? arguments]) async {
    if (!isSupported) throw const VideoBridgeException('UNSUPPORTED', '视频解析仅支持 Android');
    try {
      return (await _methods.invokeMethod<T>(method, arguments))!;
    } on PlatformException catch (e) {
      throw VideoBridgeException(e.code, e.message ?? e.code);
    }
  }

  Future<({String version, bool hasCookies})> ensureReady() async {
    final value = await _invoke<Map<Object?, Object?>>('ensureReady');
    return (version: value['version'] as String, hasCookies: value['hasCookies'] as bool);
  }

  Future<String> probe({required String url, required bool flat, required bool useCookies, String? requestId}) =>
      _invoke<String>('probe', {'url': url, 'flat': flat, 'useCookies': useCookies, 'requestId': requestId});

  Future<({String path, String? infoJsonPath})> download({
    required String taskId,
    required String url,
    required String format,
    required String workDir,
    required bool useCookies,
  }) async {
    final value = await _invoke<Map<Object?, Object?>>('download', {
      'taskId': taskId, 'url': url, 'format': format, 'workDir': workDir, 'useCookies': useCookies,
    });
    return (path: value['path'] as String, infoJsonPath: value['infoJsonPath'] as String?);
  }

  Future<bool> cancel(String taskId) => _invoke<bool>('cancel', {'taskId': taskId});

  Future<({String status, String version})> update({required bool nightly}) async {
    final value = await _invoke<Map<Object?, Object?>>('update', {'nightly': nightly});
    return (status: value['status'] as String, version: value['version'] as String);
  }

  Future<bool> setCookies(String? text) => _invoke<bool>('setCookies', {'text': text});
  Future<bool> hasCookies() => _invoke<bool>('hasCookies');

  late final Stream<VideoProgressEvent> progressEvents = _events.receiveBroadcastStream().map((event) {
    final data = event as Map<Object?, Object?>;
    return VideoProgressEvent(
      taskId: data['taskId'] as String,
      percent: (data['percent'] as num).toDouble(),
      etaSec: (data['etaSec'] as num).toInt(),
      line: data['line'] as String? ?? '',
    );
  }).handleError((Object error) {
    if (error is PlatformException) throw VideoBridgeException(error.code, error.message ?? error.code);
    throw error;
  });
}
