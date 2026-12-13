import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'lx_models.dart';

class LxUserApiStore {
  LxUserApiStore({Directory? rootDir}) : _rootDir = rootDir;

  static const maxSearchHistory = 30;

  static final _headerPattern = RegExp(r'^/\*[\s\S]+?\*/');
  static final _fieldPattern = RegExp(r'^\s*(?:\*\s*)?@(\w+)\s+(.+)$');
  static final _idPattern = RegExp(r'^user_api_[a-f0-9-]+$');
  static const _fieldLengths = {'name': 24, 'description': 36, 'author': 56, 'homepage': 1024, 'version': 36};

  final Directory? _rootDir;
  late final Future<Directory> _root = _rootDir == null
      ? getApplicationSupportDirectory().then((dir) => Directory(p.join(dir.path, 'lx_music')))
      : Future.value(_rootDir);

  Future<({List<LxUserApiMeta> scripts, String? activeId})> loadAll() async {
    final manifest = File(p.join((await _root).path, 'manifest.json'));
    if (!await manifest.exists()) return (scripts: const <LxUserApiMeta>[], activeId: null);
    final json = jsonDecode(await manifest.readAsString()) as Map<String, dynamic>;
    return (
      scripts: (json['scripts'] as List<dynamic>).map((data) => LxUserApiMeta.fromJson(data as Map<String, dynamic>)).toList(),
      activeId: json['activeId'] as String?,
    );
  }

  Future<LxUserApiMeta> importFromFile(File file) async {
    final fileName = p.basename(file.path);
    if (p.extension(fileName).toLowerCase() != '.js') throw const FormatException('请选择 .js 音源文件');
    return importFromScriptContent(await file.readAsString(), fileName: fileName);
  }

  Future<LxUserApiMeta> importFromScriptContent(String rawScript, {required String fileName}) async {
    final script = rawScript.startsWith('\uFEFF') ? rawScript.substring(1) : rawScript;
    final header = _headerPattern.stringMatch(script);
    if (header == null) throw const FormatException('文件开头缺少自定义音源注释');

    final fields = <String, String>{};
    for (final line in const LineSplitter().convert(header.substring(2, header.length - 2))) {
      final field = _fieldPattern.firstMatch(line);
      if (field == null) continue;
      final key = field[1]!;
      final limit = _fieldLengths[key];
      if (limit == null) continue;
      final value = field[2]!.trim();
      fields[key] = value.length > limit ? '${value.substring(0, limit)}...' : value;
    }

    final now = DateTime.now();
    final name = fields['name'] ?? '';
    final meta = LxUserApiMeta(
      id: 'user_api_${const Uuid().v4()}',
      name: name.isEmpty ? 'user_api_$now' : name,
      description: fields['description'] ?? '',
      version: fields['version'] ?? '',
      author: fields['author'] ?? '',
      homepage: fields['homepage'] ?? '',
      fileName: fileName,
      importedAt: now,
    );
    final saved = await loadAll();
    final target = await _scriptFile(meta.id);
    await target.parent.create(recursive: true);
    try {
      await target.writeAsString(script, flush: true);
      await _writeManifest([...saved.scripts, meta], saved.activeId);
      return meta;
    } on FileSystemException {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  Future<String> readScript(LxUserApiMeta meta) async => (await _scriptFile(meta.id)).readAsString();

  Future<LxDownloadSettings> loadSettings() async {
    final file = File(p.join((await _root).path, 'settings.json'));
    if (!await file.exists()) return const LxDownloadSettings();
    return LxDownloadSettings.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
  }

  Future<void> saveSettings(LxDownloadSettings settings) => _writeJson('settings.json', settings.toJson());

  Future<List<String>> loadSearchHistory() async {
    final file = File(p.join((await _root).path, 'search_history.json'));
    if (!await file.exists()) return const <String>[];
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return List<String>.from(json['keywords'] as List<dynamic>);
  }

  Future<void> saveSearchHistory(List<String> keywords) => _writeJson('search_history.json', {'keywords': keywords.take(maxSearchHistory).toList()});

  Future<void> setActiveId(String? id) async {
    final saved = await loadAll();
    await _writeManifest(saved.scripts, id);
  }

  Future<void> remove(String id) async {
    final saved = await loadAll();
    final scripts = saved.scripts.where((script) => script.id != id).toList();
    final target = await _scriptFile(id);
    await _writeManifest(scripts, saved.activeId == id ? null : saved.activeId);
    if (await target.exists()) await target.delete();
  }

  Future<File> _scriptFile(String id) async {
    if (!_idPattern.hasMatch(id)) throw const FormatException('音源 ID 无效');
    return File(p.join((await _root).path, 'sources', '$id.js'));
  }

  Future<void> _writeManifest(List<LxUserApiMeta> scripts, String? activeId) =>
      _writeJson('manifest.json', {'scripts': scripts, 'activeId': activeId});

  Future<void> _writeJson(String fileName, Map<String, dynamic> json) async {
    final root = await _root;
    await root.create(recursive: true);
    final staging = File(p.join(root.path, '$fileName.${const Uuid().v4()}.tmp'));
    try {
      await staging.writeAsString(jsonEncode(json), flush: true);
      await staging.rename(p.join(root.path, fileName));
    } on FileSystemException {
      if (await staging.exists()) await staging.delete();
      rethrow;
    }
  }
}
