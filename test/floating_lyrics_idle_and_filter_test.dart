import 'package:flutter_test/flutter_test.dart';
import 'package:lrc/lrc.dart';

import 'package:eclogae/floating_lyrics/floating_lyrics_models.dart';
import 'package:eclogae/floating_lyrics/idle_hide_state.dart';
import 'package:eclogae/floating_lyrics/instrumental_line_filter.dart';

LrcLine _line(int index, int seconds, String text, {bool background = false}) => LrcLine(
  timestamp: Duration(seconds: seconds),
  originalIndex: index,
  lyrics: text,
  readableText: text,
  type: LrcTypes.simple,
  parts: null,
  person: background ? 0 : null,
  isRTL: false,
);

void main() {
  group('idle timer', () {
    late IdleHideState state;
    setUp(() => state = IdleHideState());

    test('activation starts once and deactivation clears hidden state', () {
      expect(state.syncActive(false), IdleTimerAction.none);
      expect(state.onTimeout(), IdleTimerAction.none);
      expect(state.idleHidden, isFalse);
      expect(state.syncActive(true), IdleTimerAction.start);
      expect(state.active, isTrue);
      expect(state.syncActive(true), IdleTimerAction.none);
      expect(state.onTimeout(), IdleTimerAction.none);
      expect(state.idleHidden, isTrue);
      expect(state.syncActive(true), IdleTimerAction.none);
      expect(state.idleHidden, isTrue);
      expect(state.syncActive(false), IdleTimerAction.cancel);
      expect(state.active, isFalse);
      expect(state.idleHidden, isFalse);
    });

    test('empty gaps and repeated indices leave the deadline and visibility alone', () {
      state.syncActive(true);
      expect(state.onResolvedLineIndex(null), IdleTimerAction.none);
      expect(state.onResolvedLineIndex(3), IdleTimerAction.start);
      expect(state.onResolvedLineIndex(null), IdleTimerAction.none);
      expect(state.onResolvedLineIndex(3), IdleTimerAction.none);
      state.onTimeout();
      expect(state.onResolvedLineIndex(null), IdleTimerAction.none);
      expect(state.lastNonEmptyLineIndex, 3);
      expect(state.onResolvedLineIndex(3), IdleTimerAction.none);
      expect(state.idleHidden, isTrue);
      expect(state.onResolvedLineIndex(4), IdleTimerAction.start);
      expect(state.idleHidden, isFalse);
      expect(state.onResolvedLineIndex(3), IdleTimerAction.start);
    });

    test('reload clears the index and resume wakes the current line', () {
      expect(state.onResolvedLineIndex(2), IdleTimerAction.none);
      expect(state.onLyricsLoaded(), IdleTimerAction.cancel);
      expect(state.lastNonEmptyLineIndex, isNull);
      expect(state.onPlaybackResumed(), IdleTimerAction.none);
      state.syncActive(true);
      state.onResolvedLineIndex(2);
      state.onTimeout();
      expect(state.onPlaybackResumed(), IdleTimerAction.start);
      expect(state.idleHidden, isFalse);
      expect(state.lastNonEmptyLineIndex, 2);
      state.onTimeout();
      expect(state.onLyricsLoaded(), IdleTimerAction.start);
      expect(state.lastNonEmptyLineIndex, isNull);
      expect(state.idleHidden, isFalse);
      expect(state.onResolvedLineIndex(2), IdleTimerAction.start);
    });

    test('screen and duration changes restart only an active visible timer', () {
      expect(state.onScreenOn(), IdleTimerAction.cancel);
      expect(state.onDurationChanged(), IdleTimerAction.none);
      state.syncActive(true);
      expect(state.onScreenOff(), IdleTimerAction.cancel);
      expect(state.onScreenOn(), IdleTimerAction.start);
      expect(state.onDurationChanged(), IdleTimerAction.start);
      state.onTimeout();
      expect(state.onScreenOff(), IdleTimerAction.cancel);
      expect(state.onScreenOn(), IdleTimerAction.cancel);
      expect(state.onDurationChanged(), IdleTimerAction.none);
      expect(state.idleHidden, isTrue);
    });
  });

  test('idle settings default, clamp and round trip', () {
    final legacy = FloatingLyricsSettings.fromJson({});
    expect(legacy.idleHideEnabled, isTrue);
    expect(legacy.idleHideSeconds, 60);
    expect(legacy.copyWith(idleHideSeconds: 9).idleHideSeconds, 10);
    expect(FloatingLyricsSettings.fromJson({'idleHideSeconds': 601}).idleHideSeconds, 600);
    final saved = legacy.copyWith(idleHideEnabled: false, idleHideSeconds: 130).copyWith(locked: true);
    final restored = FloatingLyricsSettings.fromJson(saved.toJson());
    expect(restored.idleHideEnabled, isFalse);
    expect(restored.idleHideSeconds, 130);
  });

  test('recognizes only normalized full-line notices', () {
    for (final text in [
      '此歌曲为没有填词的纯音乐，请您欣赏！', '没有填词的纯音乐', '没有填词的纯音乐 请欣赏',
      '纯音乐', '纯音乐（请静心聆听）', '纯音乐，请欣赏', '纯音乐 请您欣赏',
      '暂无歌词', '没有歌词', '歌词加载中', '未找到歌词', '【 InStrUmental 】', '纯音乐 — [Instrumental]',
    ]) {
      expect(isInstrumentalNoticeLine(text), isTrue, reason: text);
    }
    for (final text in ['', ' ～。', '我喜欢纯音乐', 'Instrumental love', '暂无歌词以外的解释', '纯音乐请你欣赏', '歌' * 31]) {
      expect(isInstrumentalNoticeLine(text), isFalse, reason: text);
    }
  });

  test('filter removes whole notice groups and preserves display indices and metadata', () {
    final lines = [
      _line(0, 0, 'backing', background: true),
      _line(1, 0, '纯音乐，请欣赏'),
      _line(2, 0, 'translation'),
      _line(3, 0, 'romanization'),
      _line(4, 2, 'instrumental', background: true),
      _line(5, 2, 'a real lyric'),
      _line(6, 2, 'Instrumental'),
      _line(7, 4, 'another verse'),
    ];
    final lrc = Lrc(lyrics: List.unmodifiable(lines), tags: {'ar': 'artist', 'offset': '100', 'length': '0:10'}, personCount: 2);
    final filtered = filterInstrumentalLrc(lrc)!;
    expect(lrc.lyrics, lines);
    expect(filtered.lyrics, lines.sublist(4));
    expect(filtered.tags, lrc.tags);
    expect(filtered.type, lrc.type);
    expect(filtered.personCount, 2);
    final ui = filtered.forUiDisplay(1);
    final index = ui.lineResolver.indexAt(3900);
    expect(ui.uiLyricsLines[index].originalIndex, 7);
    expect(ui.highlightTimestampsMap[const Duration(milliseconds: 1900)], [0, 1, 2]);
  });

  test('returns null for no lyrics, notice-only groups or only blanks and background vocals left', () {
    expect(filterInstrumentalLrc(Lrc(lyrics: [])), isNull);
    expect(filterInstrumentalLrc(LrcParser.parse('[00:00.00]歌词加载中')), isNull);
    final lrc = Lrc(lyrics: [
      _line(0, 0, 'instrumental'),
      _line(1, 0, 'translation'),
      _line(2, 1, '   '),
      _line(3, 2, 'background', background: true),
    ]);
    expect(filterInstrumentalLrc(lrc), isNull);
  });
}
