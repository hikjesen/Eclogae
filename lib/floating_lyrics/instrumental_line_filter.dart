import 'package:lrc/lrc.dart';

final _noticeSeparators = RegExp(r'[\s，,。.!！~～、:：·\-—()（）\[\]【】]+');
final _noticePatterns = [
  RegExp(r'^(此歌曲为)?没有填词的纯音乐(请(您)?欣赏)?$'),
  RegExp(r'^纯音乐(请(您)?欣赏|请静心聆听)?$'),
  RegExp(r'^(暂无歌词|没有歌词|歌词加载中|未找到歌词)$'),
  RegExp(r'^(instrumental|纯音乐instrumental)$'),
];

bool isInstrumentalNoticeLine(String rawText) {
  final normalized = rawText.replaceAll(_noticeSeparators, '').toLowerCase();
  if (normalized.isEmpty || normalized.length > 30) return false;
  return _noticePatterns.any((pattern) => pattern.hasMatch(normalized));
}

Lrc? filterInstrumentalLrc(Lrc lrc) {
  final seen = <Duration>{};
  final excluded = <Duration>{};
  for (final line in lrc.lyrics) {
    if (!line.isBGLyrics && seen.add(line.timestamp) && isInstrumentalNoticeLine(line.readableText)) {
      excluded.add(line.timestamp);
    }
  }
  final lyrics = lrc.lyrics.where((line) => !excluded.contains(line.timestamp)).toList();
  if (!lyrics.any((line) => !line.isBGLyrics && line.readableText.trim().isNotEmpty)) return null;
  return Lrc(type: lrc.type, tags: lrc.tags, lyrics: lyrics, untimedLines: lrc.untimedLines, personCount: lrc.personCount);
}
