import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'lx_bridge_service.dart';
import 'lx_models.dart';
import 'lx_track_matching.dart';

class LxCommentScrollState {
  const LxCommentScrollState({required this.page, required this.offset});

  final int page;
  final double offset;
}

class LxCommentCachedFeed {
  const LxCommentCachedFeed({
    required this.items,
    required this.page,
    required this.total,
    required this.hasMore,
    required this.offset,
  });

  final List<LxComment> items;
  final int page;
  final int total;
  final bool hasMore;
  final double offset;
}

class LxCommentMatchStore {
  LxCommentMatchStore({Directory? rootDir}) : _rootDir = rootDir;

  static final inst = LxCommentMatchStore();
  static const _maxManualMatches = 200;
  static const _maxCandidates = 40;
  static const _maxReadingEntries = 200;
  static const _maxCachedFeeds = 12;
  static final _artistSeparators = RegExp(r'[\s,，、/&＆;+；|·]+');

  final _candidates = <String, List<LxTrack>>{};
  final _feedCache = <String, LxCommentCachedFeed>{};
  var _manualMatches = <String, Map<String, dynamic>>{};
  var _scrollStates = <String, LxCommentScrollState>{};
  var _lastTabs = <String, int>{};
  var _lastLocalPlatform = LxPlatform.wy;
  final Directory? _rootDir;
  late File _file;
  Future<void>? _loading;
  Future<void> _writes = Future<void>.value();

  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> reloadFromStorage() async {
    if (_loading == null) return;
    await _write(() => _loading = _load());
  }

  static Map<String, Map<String, dynamic>> collectManualMatches(Iterable<MapEntry<String, dynamic>> entries) {
    final matches = <String, Map<String, dynamic>>{};
    for (final entry in entries) {
      _remember(matches, entry.key, entry.value as Map<String, dynamic>, _maxManualMatches);
    }
    return matches;
  }

  Future<void> _load() async {
    try {
      final dir = _rootDir ?? Directory(p.join((await getApplicationSupportDirectory()).path, 'lx_music'));
      _file = File(p.join(dir.path, 'comment_matches.json'));
      if (!await _file.exists()) return;
      final json = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      final platform = LxPlatform.values.byName(json['lastLocalPlatform'] as String);
      final matches = collectManualMatches((json['manualMatches'] as Map<String, dynamic>).entries);
      final scrollStates = <String, LxCommentScrollState>{};
      for (final entry in (json['scrollStates'] as Map<String, dynamic>? ?? const <String, dynamic>{}).entries) {
        final state = entry.value as Map<String, dynamic>;
        _remember(scrollStates, entry.key, LxCommentScrollState(page: state['page'] as int, offset: (state['offset'] as num).toDouble()), _maxReadingEntries);
      }
      final lastTabs = <String, int>{};
      for (final entry in (json['lastTabs'] as Map<String, dynamic>? ?? const <String, dynamic>{}).entries) {
        _remember(lastTabs, entry.key, entry.value as int, _maxReadingEntries);
      }
      _scrollStates = scrollStates;
      _lastTabs = lastTabs;
      _manualMatches = matches;
      _lastLocalPlatform = platform;
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  LxPlatform get lastLocalPlatform => _lastLocalPlatform;

  LxPlatform defaultPlatformFor(LxCommentTarget target) => target.originTrack?.source ?? lastLocalPlatform;

  Future<void> setLastLocalPlatform(LxPlatform platform) => _write(() => _persist(platform: platform));

  static String _key(LxCommentTarget target, LxPlatform platform) => '${target.storageKey}::${platform.code}';

  static String _feedKey(LxTrack track, int tabIndex) => '${track.uniqueKey}::$tabIndex';

  static T? _readRecent<T extends Object>(Map<String, T> entries, String key) {
    final value = entries.remove(key);
    if (value != null) entries[key] = value;
    return value;
  }

  static void _remember<T>(Map<String, T> entries, String key, T value, int limit) {
    entries.remove(key);
    entries[key] = value;
    if (entries.length > limit) entries.remove(entries.keys.first);
  }

  LxTrack? savedManualMatch(LxCommentTarget target, LxPlatform platform) {
    final info = _readRecent(_manualMatches, _key(target, platform));
    return info == null ? null : LxTrack.fromMusicInfo(platform, info);
  }

  int? savedTab(LxTrack track) => _readRecent(_lastTabs, track.uniqueKey);

  Future<void> saveTab(LxTrack track, int tabIndex) => _write(() async {
    final tab = tabIndex.clamp(0, 1);
    if (savedTab(track) == tab) return;
    final tabs = Map.of(_lastTabs);
    _remember(tabs, track.uniqueKey, tab, _maxReadingEntries);
    await _persist(lastTabs: tabs);
  });

  LxCommentScrollState? savedScrollState(LxTrack track, int tabIndex) => _readRecent(_scrollStates, _feedKey(track, tabIndex));

  Future<void> saveScrollState(LxTrack track, int tabIndex, {required int page, required double offset}) => _write(() async {
    final key = _feedKey(track, tabIndex);
    final previous = _readRecent(_scrollStates, key);
    final nextPage = math.max(1, page);
    final nextOffset = math.max(0.0, offset);
    if (nextPage == 1 && nextOffset == 0) {
      if (previous == null) return;
      await _persist(scrollStates: Map.of(_scrollStates)..remove(key));
      return;
    }
    if (previous != null && previous.page == nextPage && (previous.offset - nextOffset).abs() < 2.0) return;
    final states = Map.of(_scrollStates);
    _remember(states, key, LxCommentScrollState(page: nextPage, offset: nextOffset), _maxReadingEntries);
    await _persist(scrollStates: states);
  });

  LxCommentCachedFeed? cachedFeed(LxTrack track, int tabIndex) => _readRecent(_feedCache, _feedKey(track, tabIndex));

  void cacheFeed(LxTrack track, int tabIndex, LxCommentCachedFeed feed) {
    final snapshot = LxCommentCachedFeed(items: List.unmodifiable(feed.items), page: feed.page, total: feed.total, hasMore: feed.hasMore, offset: feed.offset);
    _remember(_feedCache, _feedKey(track, tabIndex), snapshot, _maxCachedFeeds);
  }

  void clearCachedFeed(LxTrack track, int tabIndex) => _feedCache.remove(_feedKey(track, tabIndex));

  Future<({LxTrack? match, List<LxTrack> candidates, bool isManual, bool isExactOrigin})> resolveTrack(
    LxCommentTarget target,
    LxPlatform platform, {
    bool forceSearch = false,
  }) async {
    final key = _key(target, platform);
    if (!forceSearch) {
      final origin = target.originTrack;
      if (origin != null && origin.source == platform) return (match: origin, candidates: [origin], isManual: false, isExactOrigin: true);
      await ensureLoaded();
      final saved = savedManualMatch(target, platform);
      if (saved != null) return (match: saved, candidates: _readRecent(_candidates, key) ?? [saved], isManual: true, isExactOrigin: false);
    }

    if (target.searchQuery.isEmpty) {
      return (match: null, candidates: const <LxTrack>[], isManual: false, isExactOrigin: false);
    }
    final bridge = LxBridgeService.inst;
    var result = await bridge.search(platform: platform, keyword: target.searchQuery, page: 1, limit: 10);
    final title = target.title.trim();
    if (result.tracks.isEmpty && target.artist.trim().isNotEmpty && title.isNotEmpty) {
      result = await bridge.search(platform: platform, keyword: title, page: 1, limit: 10);
    }
    _remember(_candidates, key, result.tracks, _maxCandidates);
    return (match: _bestMatch(target, result.tracks), candidates: result.tracks, isManual: false, isExactOrigin: false);
  }

  static LxTrack? _bestMatch(LxCommentTarget target, List<LxTrack> tracks) {
    final title = target.title.trim().toLowerCase();
    final artists = target.artist.toLowerCase().split(_artistSeparators).where((token) => token.isNotEmpty).toSet();
    final versions = trackVersionTags(title);
    LxTrack? best;
    var bestScore = double.negativeInfinity;
    for (final track in tracks) {
      final name = track.name.trim().toLowerCase();
      var score = 0.0;
      if (title.isNotEmpty && name.isNotEmpty) {
        if (title == name) {
          score += 6;
        } else if (name.contains(title) || title.contains(name)) {
          score += 3;
        }
      }
      if (artists.isNotEmpty) {
        final overlap = track.singer.toLowerCase().split(_artistSeparators).toSet().intersection(artists);
        score += 3 * overlap.length / artists.length;
      }
      final duration = track.durationMs;
      if (target.durationMs > 0 && duration > 0) score += (1.0 - (duration - target.durationMs).abs() / 10000).clamp(0.0, 1.0);
      if (!versions.containsAll(trackVersionTags(name))) score -= 0.5;
      if (score > bestScore) {
        best = track;
        bestScore = score;
      }
    }
    return best;
  }

  Future<List<LxTrack>> fetchCandidates(LxCommentTarget target, LxPlatform platform, {String? customKeyword}) async {
    final key = _key(target, platform);
    final keyword = customKeyword?.trim() ?? '';
    if (keyword.isEmpty) {
      final cached = _readRecent(_candidates, key);
      if (cached != null && cached.isNotEmpty) return cached;
    }
    final result = await LxBridgeService.inst.search(platform: platform, keyword: keyword.isEmpty ? target.searchQuery : keyword, page: 1, limit: 15);
    if (keyword.isEmpty) _remember(_candidates, key, result.tracks, _maxCandidates);
    return result.tracks;
  }

  Future<void> saveManualMatch(LxCommentTarget target, LxTrack selected) => _write(() {
    final matches = Map.of(_manualMatches);
    _remember(matches, _key(target, selected.source), selected.rawMusicInfo, _maxManualMatches);
    return _persist(matches: matches);
  });

  Future<void> clearManualMatch(LxCommentTarget target, LxPlatform platform) => _write(() => _persist(matches: Map.of(_manualMatches)..remove(_key(target, platform))));

  Future<void> _write(Future<void> Function() update) async {
    final previous = _writes;
    final done = Completer<void>();
    _writes = done.future;
    try {
      await previous;
      await ensureLoaded();
      await update();
    } finally {
      done.complete();
    }
  }

  Future<void> _persist({LxPlatform? platform, Map<String, Map<String, dynamic>>? matches, Map<String, LxCommentScrollState>? scrollStates, Map<String, int>? lastTabs}) async {
    final content = jsonEncode({
      'lastLocalPlatform': (platform ?? _lastLocalPlatform).code,
      'manualMatches': matches ?? _manualMatches,
      'scrollStates': (scrollStates ?? _scrollStates).map((key, state) => MapEntry(key, {'page': state.page, 'offset': state.offset})),
      'lastTabs': lastTabs ?? _lastTabs,
    });
    await _writeAtomically(content);
    if (platform != null) _lastLocalPlatform = platform;
    if (matches != null) _manualMatches = matches;
    if (scrollStates != null) _scrollStates = scrollStates;
    if (lastTabs != null) _lastTabs = lastTabs;
  }

  Future<void> _writeAtomically(String content) async {
    await _file.parent.create(recursive: true);
    final staging = File('${_file.path}.${const Uuid().v4()}.tmp');
    try {
      await staging.writeAsString(content, flush: true);
      await staging.rename(_file.path);
    } on FileSystemException {
      if (await staging.exists()) await staging.delete();
      rethrow;
    }
  }
}
