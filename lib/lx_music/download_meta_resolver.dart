enum LxBatchKind { playlist, album, videoParts, multiSelect }

bool defaultOnlyFolderFor(LxBatchKind kind) => kind == LxBatchKind.playlist || kind == LxBatchKind.multiSelect;

class MetaSource {
  const MetaSource({required this.identityKey, required this.title, required this.artist, this.album, this.originalIndex, this.originalTotal});

  final String identityKey;
  final String title;
  final String artist;
  final String? album;
  final int? originalIndex;
  final int? originalTotal;
}

class SingleMetaEdit {
  const SingleMetaEdit({this.title, this.artist, this.album, this.trackNo});

  final String? title;
  final String? artist;
  final String? album;
  final int? trackNo;
}

class BatchMetaEdit {
  const BatchMetaEdit({
    this.groupName,
    required this.onlyFolder,
    this.artist,
    this.prefix,
    this.suffix,
    this.startNo,
    this.titleByKey = const {},
    this.trackNoByKey = const {},
  });

  final String? groupName;
  final bool onlyFolder;
  final String? artist;
  final String? prefix;
  final String? suffix;
  final int? startNo;
  final Map<String, String> titleByKey;
  final Map<String, int> trackNoByKey;
}

final class DownloadMeta {
  const DownloadMeta({required this.title, required this.artist, this.album, this.trackNumber, this.trackTotal, this.subDir, this.artistLocked = false});

  final String title;
  final String artist;
  final String? album;
  final int? trackNumber;
  final int? trackTotal;
  final String? subDir;
  final bool artistLocked;
}

String? _clean(String? v) {
  final clean = v?.trim();
  return clean == null || clean.isEmpty ? null : clean;
}

int? _positive(int? n) => n != null && n > 0 ? n : null;

DownloadMeta resolveSingle(MetaSource source, SingleMetaEdit? edit, {String? subDir}) {
  final artist = _clean(edit?.artist);
  final manualNo = _positive(edit?.trackNo);
  return DownloadMeta(
    title: _clean(edit?.title) ?? source.title,
    artist: artist ?? source.artist,
    artistLocked: artist != null,
    album: _clean(edit?.album) ?? _clean(source.album),
    trackNumber: manualNo ?? source.originalIndex,
    trackTotal: manualNo == null && source.originalIndex != null ? source.originalTotal : null,
    subDir: _clean(subDir),
  );
}

List<DownloadMeta> resolveBatch(List<MetaSource> sources, LxBatchKind kind, BatchMetaEdit? edit, {String? defaultGroupName}) {
  final onlyFolder = edit?.onlyFolder ?? defaultOnlyFolderFor(kind);
  final groupName = _clean(edit?.groupName) ?? _clean(defaultGroupName);
  final artist = _clean(edit?.artist);
  final prefix = edit?.prefix ?? '';
  final suffix = edit?.suffix ?? '';
  final startNo = _positive(edit?.startNo);
  final numbers = <int?>[];
  int? maxSeqTrackNo;
  for (final (i, source) in sources.indexed) {
    final number = _positive(edit?.trackNoByKey[source.identityKey]) ??
        (startNo != null ? startNo + i : (kind == LxBatchKind.multiSelect ? null : source.originalIndex));
    numbers.add(number);
    if (startNo != null && number != null && (maxSeqTrackNo == null || number > maxSeqTrackNo)) maxSeqTrackNo = number;
  }
  return [
    for (final (i, source) in sources.indexed)
      DownloadMeta(
        title: '$prefix${_clean(edit?.titleByKey[source.identityKey]) ?? source.title}$suffix',
        artist: artist ?? source.artist,
        artistLocked: artist != null,
        album: !onlyFolder && groupName != null ? groupName : _clean(source.album),
        trackNumber: numbers[i],
        trackTotal: startNo != null ? maxSeqTrackNo : (kind != LxBatchKind.multiSelect && source.originalIndex != null ? source.originalTotal : null),
        subDir: groupName,
      ),
  ];
}
