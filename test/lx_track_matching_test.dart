// Run with: dart --enable-asserts test/lx_track_matching_test.dart
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/lx_track_matching.dart';

LxTrack _track({String title = 'Song', String singer = 'Artist', String album = 'Album A', String interval = '03:00'}) =>
    LxTrack.fromMusicInfo(LxPlatform.kw, {'id': title, 'name': title, 'singer': singer, 'albumName': album, 'interval': interval});

void main() {
  _checkFilenames();
  _checkSwitchVersions();
  _checkSwitchScoring();
  _checkLocalRecordings();
  _checkAmbiguousPaths();
}

void _checkFilenames() {
  assert(baseFilenameForTrack(_track()) == 'Artist - Song');
  assert(baseFilenameForTrack(_track(singer: '', title: ' ..Song. ')) == 'Song');
  assert(baseFilenameForMeta(artist: 'A/B', title: 'C:D?') == 'A_B - C_D_');
  assert(baseFilenameForMeta(artist: '', title: ' .. ') == '在线曲库');
  assert(sanitizeSubfolderName(null) == null);
  assert(sanitizeSubfolderName(' .. ') == null);
  assert(sanitizeSubfolderName(' .A\\B/演出\x00. ') == 'A_B_演出_');
  assert(sanitizeSubfolderName('a' * 121) == 'a' * 120);
  assert(sanitizeSubfolderName('${'a' * 119}.b') == 'a' * 119);
  assert(baseFilenameForMeta(artist: '', title: '🎵' * 60) == '🎵' * 58);
  assert(sanitizeSubfolderName('${'歌' * 78}ab') == '${'歌' * 78}a');
}

void _checkSwitchVersions() {
  final original = _track();
  for (final tag in [
    'Live', 'REMIX', 'DJ', 'Cover', 'Instrumental', 'Acoustic', 'Karaoke', 'Demo', 'Acappella', 'Sped Up', 'Slowed', 'Nightcore',
    '伴奏', '纯音乐', '现场', '翻唱', '混音', '清唱', '铃声',
  ]) {
    final version = _track(title: 'Song ($tag)');
    assert(selectBestSwitchCandidate(original, [version]) == null, tag);
    assert(selectBestSwitchCandidate(version, [original]) == null, tag);
  }
  assert(trackVersionTags('Alive, Delivery, Discovery, Remixed').isEmpty);
  assert(trackVersionTags('Sped-Up / SPED   UP').single == 'sped up');
  final remix = _track(title: 'Song (Remix)');
  final match = _track(title: 'Song (REMIX) Extended', singer: 'Artist & Guest');
  final extraTag = _track(title: 'Song (Remix) DJ');
  assert(selectBestSwitchCandidate(remix, [original, extraTag]) == null);
  assert(selectBestSwitchCandidate(remix, [original, extraTag, match]) == match);
}

void _checkSwitchScoring() {
  final source = _track();
  final albumMatch = _track(album: ' 《ALBUM-A》 ');
  assert(selectBestSwitchCandidate(source, [_track(album: 'B'), albumMatch]) == albumMatch);
  assert(selectBestSwitchCandidate(source, [_track(title: 'Else'), _track(singer: 'Other')]) == null);
  final duet = _track(title: 'Song (Edit)', singer: 'Guest、ARTIST', interval: '02:52');
  assert(selectBestSwitchCandidate(source, [duet]) == duet);
  assert(selectBestSwitchCandidate(source, [_track(interval: '03:09')]) == null);
  assert(selectBestSwitchCandidate(source, [_track(interval: '02:51')]) == null);
  final unknownDuration = _track(interval: '');
  assert(selectBestSwitchCandidate(source, [unknownDuration]) == unknownDuration);
  assert(selectBestSwitchCandidate(source, [duet, _track(interval: '03:01'), albumMatch]) == albumMatch);
}

const _a = 'A/Artist - Song.flac';
const _b = 'B/Artist - Song.flac';

String? _local(LxTrack track, Iterable<String> paths, Map<String, LocalAudioMeta> library) =>
    selectUnambiguousLocalAudio(track: track, candidatePaths: paths, lookupMeta: (path) => library[path]);

void _checkLocalRecordings() {
  const paths = [_a, _b];
  const albums = {
    _a: (album: ' album A ', durationMs: 180000),
    _b: (album: 'Album B', durationMs: 180000),
  };
  assert(_local(_track(), paths, albums) == _a);
  assert(_local(_track(album: 'Album B'), paths, albums) == _b);
  assert(_local(_track(album: 'Album C'), paths, albums) == null);
  assert(_local(_track(), [_b], albums) == null);
  assert(_local(_track(), [], albums) == null);

  const durations = {
    _a: (album: 'Album A', durationMs: 180000),
    _b: (album: 'Album A', durationMs: 200000),
  };
  assert(_local(_track(), paths, durations) == _a);
  assert(_local(_track(interval: '03:20'), paths, durations) == _b);
  assert(_local(_track(), [_b], durations) == null);
  assert(_local(_track(), [_a], {_a: (album: '', durationMs: 188000)}) == _a);
  assert(_local(_track(), [_a], {_a: (album: '', durationMs: 188001)}) == null);
}

void _checkAmbiguousPaths() {
  final track = _track();
  const paths = [_a, _b];
  const exact = (album: 'Album A', durationMs: 180000);
  const wrong = (album: 'Other', durationMs: 180000);
  const untimed = (album: 'Album A', durationMs: 0);
  assert(_local(track, paths, {}) == null);
  assert(_local(track, paths, {_a: wrong}) == null);
  assert(_local(track, paths, {_a: (album: '', durationMs: 180000)}) == null);
  assert(_local(track, paths, {_b: exact}) == _b);
  assert(_local(track, paths, {_b: untimed}) == _b);
  assert(_local(track, paths, {_a: exact, _b: exact}) == _a);
  assert(_local(track, paths.reversed, {_a: exact, _b: exact}) == _b);
  assert(_local(track, paths, {_a: untimed, _b: exact}) == null);
  assert(_local(track, paths, {_a: exact, _b: untimed}) == null);
  assert(_local(_track(album: ''), paths, {_a: exact, _b: wrong}) == null);
  assert(_local(track, [_a], {}) == _a);
  assert(_local(track, [_a, _a], {}) == _a);
  assert(_local(track, [], {}) == null);
}
