import 'dart:convert';
import 'dart:math' as math;

String sanitizeVideoSegment(String raw, {int maxUtf8Bytes = 200}) {
  const replacements = {':': '：', '?': '？', '*': '＊', '"': '＂', '<': '＜', '>': '＞', '|': '｜', '/': '／', '\\': '＼'};
  final clean = raw
      .replaceAllMapped(RegExp(r'[\\/:*?"<>|]'), (m) => replacements[m[0]]!)
      .replaceAll(RegExp(r'[\x00-\x1f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  var bytes = 0;
  final runes = clean.runes.takeWhile((rune) {
    bytes += utf8.encode(String.fromCharCode(rune)).length;
    return bytes <= maxUtf8Bytes;
  });
  final result = String.fromCharCodes(runes).replaceFirst(RegExp(r'[. ]+$'), '');
  return result.isEmpty ? '视频音频' : result;
}

String formatIndexPrefix(int trackNo, int? trackTotal) =>
    trackNo.toString().padLeft(math.max(2, (trackTotal ?? trackNo).toString().length), '0');

String formatVideoTrackStem({required String title, int? trackNo, int? trackTotal}) {
  if (trackNo == null) return sanitizeVideoSegment(title);
  final prefix = '${formatIndexPrefix(trackNo, trackTotal)} - ';
  return '$prefix${sanitizeVideoSegment(title, maxUtf8Bytes: 200 - prefix.length)}';
}

String? normalizeHttpsUrl(String? raw) {
  final url = raw?.trim();
  return url == null || url.isEmpty ? null : url.replaceFirst(RegExp(r'^http://', caseSensitive: false), 'https://');
}

String? extractFirstUrl(String input) => RegExp(r'https?://[^\s<>]+', caseSensitive: false)
    .firstMatch(input)?[0]?.replaceFirst(RegExp(r'''[.,;:!?)'"】》」』，。！？；：]+$'''), '');

bool _onHost(String host, String domain) => host == domain || host.endsWith('.$domain');

bool isB23ShortLink(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return _onHost(host, 'b23.tv') || _onHost(host, 'bili2233.cn');
}

String? extractBilibiliBvid(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !_onHost(uri.host, 'bilibili.com')) return null;
  return RegExp(r'^/video/(BV[0-9A-Za-z]+)(?:/|$)').firstMatch(uri.path)?[1];
}

({String probeUrl, bool flat, int? highlightPart, String? expandablePlaylistUrl}) planProbeRequest(String rawUrl, {bool expandPlaylist = false}) {
  final uri = Uri.parse(rawUrl.trim());
  final host = uri.host;
  final path = uri.path;
  final query = uri.queryParameters;
  final listId = query['list'];
  String without(Set<String> keys) {
    final kept = Map.of(uri.queryParametersAll)..removeWhere((key, _) => keys.contains(key));
    return kept.isEmpty ? uri.toString().replaceFirst(RegExp(r'\?[^#]*'), '') : uri.replace(queryParameters: kept).toString();
  }

  var probeUrl = uri.toString();
  var flat = false;
  int? highlightPart;
  String? expandablePlaylistUrl;
  if (_onHost(host, 'bilibili.com')) {
    if (RegExp(r'^/video/(?:BV[0-9A-Za-z]+|av\d+)(?:/|$)').hasMatch(path)) {
      final part = int.tryParse(query['p'] ?? '');
      highlightPart = part != null && part > 0 ? part : null;
      if (query.containsKey('p')) probeUrl = without({'p'});
      flat = true;
    } else {
      flat = RegExp(r'/(?:lists|list|medialist|collection|favlist|channel/(?:collectiondetail|seriesdetail))(?:/|$)|/bangumi/(?:media/md|play/ss)').hasMatch(path);
    }
  } else if (_onHost(host, 'youtube.com') || _onHost(host, 'youtu.be')) {
    if (listId != null && listId.isNotEmpty) {
      if (listId.startsWith('RD')) {
        probeUrl = without({'list', 'index'});
      } else if (path == '/playlist') {
        flat = true;
      } else if ((path == '/watch' && query.containsKey('v')) || _onHost(host, 'youtu.be')) {
        final playlist = Uri.https('www.youtube.com', '/playlist', {'list': listId}).toString();
        flat = expandPlaylist;
        probeUrl = expandPlaylist ? playlist : without({'list', 'index'});
        if (!expandPlaylist) expandablePlaylistUrl = playlist;
      }
    }
  } else {
    flat = path.split('/').any(const {'sets', 'playlist', 'playlists', 'collections', 'mylist', 'showcase'}.contains);
  }
  return (probeUrl: probeUrl, flat: flat, highlightPart: highlightPart, expandablePlaylistUrl: expandablePlaylistUrl);
}
