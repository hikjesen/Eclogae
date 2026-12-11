import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/core/utils.dart' show namida;
import 'package:eclogae/lx_music/download_meta_resolver.dart';
import 'package:eclogae/lx_music/lx_models.dart';
import 'package:eclogae/lx_music/video/video_contracts.dart';
import 'package:eclogae/lx_music/video/video_parser.dart';
import 'package:eclogae/lx_music/widgets/lx_download_advanced_editor.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

const first = MetaSource(identityKey: 'a', title: 'First', artist: 'Artist A', album: ' Original ', originalIndex: 4, originalTotal: 20);
const second = MetaSource(identityKey: 'b', title: 'Second', artist: 'Artist B', album: ' ', originalIndex: 9, originalTotal: 20);
const subset = [first, second];

void main() {
  test('single defaults keep the source artist and absolute position for blank edits', () {
    for (final edit in [null, const SingleMetaEdit(title: ' ', artist: ' ', album: ' ', trackNo: 0)]) {
      final meta = resolveSingle(first, edit, subDir: ' Folder ');
      expect((meta.title, meta.artist, meta.artistLocked, meta.album), ('First', 'Artist A', false, 'Original'));
      expect((meta.trackNumber, meta.trackTotal, meta.subDir), (4, 20, 'Folder'));
    }
    const noIndex = MetaSource(identityKey: 'c', title: 'Solo', artist: '', originalTotal: 20);
    final solo = resolveSingle(noIndex, null, subDir: ' ');
    expect((solo.trackNumber, solo.trackTotal, solo.subDir), (null, null, null));
  });

  testWidgets('editing a prefilled single title preserves uploader enrichment and the original track total', (tester) async {
    SingleMetaEdit? edit;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LxSingleMetaEditor(source: first, isVideo: true, onChanged: (value) => edit = value)),
    ));
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), 'Edited');
    expect((edit!.artist, edit!.trackNo), (null, null));
    expect(resolveSingle(first, edit).trackTotal, 20);
    await tester.enterText(fields.at(1), 'New uploader');
    expect(resolveSingle(first, edit).artistLocked, isTrue);
    await tester.enterText(fields.at(1), first.artist);
    expect(resolveSingle(first, edit).artistLocked, isFalse);
  });

  test('single overrides trim text, lock an edited artist, and drop the original total on renumber', () {
    final meta = resolveSingle(first, const SingleMetaEdit(title: ' Intro ', artist: ' Guest ', album: ' Live ', trackNo: 3));
    expect((meta.title, meta.artist, meta.artistLocked, meta.album), ('Intro', 'Guest', true, 'Live'));
    expect((meta.trackNumber, meta.trackTotal), (3, null));
  });

  for (final kind in LxBatchKind.values) {
    test('${kind.name} folder and album defaults can be reversed', () {
      final folderOnly = kind == LxBatchKind.playlist || kind == LxBatchKind.multiSelect;
      expect(defaultOnlyFolderFor(kind), folderOnly);
      final defaults = resolveBatch(subset, kind, null, defaultGroupName: ' Group ');
      expect(defaults.map((m) => m.subDir), ['Group', 'Group']);
      expect(defaults.map((m) => m.album), folderOnly ? ['Original', null] : ['Group', 'Group']);
      expect(defaults.map((m) => m.artistLocked), [false, false]);

      final toggled = resolveBatch(subset, kind, BatchMetaEdit(onlyFolder: !folderOnly, groupName: ' New '));
      expect(toggled.map((m) => m.subDir), ['New', 'New']);
      expect(toggled.map((m) => m.album), folderOnly ? ['New', 'New'] : ['Original', null]);
    });
  }

  testWidgets('playlist advanced editor starts and resets with folder-only disabled', (tester) async {
    late BatchMetaEdit edit;
    await tester.pumpWidget(MaterialApp(
      navigatorKey: namida.rootNavigatorKey,
      home: Scaffold(
        body: SingleChildScrollView(
          child: LxBatchMetaEditor(
            sources: const [first],
            kind: LxBatchKind.playlist,
            defaultGroupName: 'Group',
            onChanged: (value) => edit = value,
          ),
        ),
      ),
    ));
    final folderSwitch = find.byType(CustomSwitch);
    expect(tester.widget<CustomSwitch>(folderSwitch).active, isFalse);

    await tester.enterText(find.byType(TextFormField).first, 'Renamed');
    expect((edit.groupName, edit.onlyFolder), ('Renamed', false));
    final tile = find.byType(CustomSwitchListTile);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pump();
    expect(tester.widget<CustomSwitch>(folderSwitch).active, isTrue);
    expect(edit.onlyFolder, isTrue);

    final reset = find.text('恢复默认');
    await tester.ensureVisible(reset);
    await tester.pumpAndSettle();
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(tester.widget<CustomSwitch>(folderSwitch).active, isFalse);
    expect((edit.groupName, edit.onlyFolder), ('Group', false));
  });

  test('playlist and album subsets retain absolute positions, including one-item batches', () {
    for (final kind in [LxBatchKind.playlist, LxBatchKind.album]) {
      final metas = resolveBatch(subset, kind, null);
      expect(metas.map((m) => (m.trackNumber, m.trackTotal)), [(4, 20), (9, 20)]);
      final manual = resolveBatch([second], kind, const BatchMetaEdit(onlyFolder: true, trackNoByKey: {'b': 8})).single;
      expect((manual.trackNumber, manual.trackTotal), (8, 20));
    }
  });

  test('batch preview and output wrap the edited base title once and preserve affix spacing', () {
    const edit = BatchMetaEdit(
      onlyFolder: false, groupName: ' ', artist: ' Guest ', prefix: 'OST - ', suffix: ' (Live)',
      titleByKey: {'a': ' Intro ', 'b': '   '},
    );
    final metas = resolveBatch(subset, LxBatchKind.videoParts, edit, defaultGroupName: ' Collection ');
    expect(metas.map((m) => m.title), ['OST - Intro (Live)', 'OST - Second (Live)']);
    expect(metas.map((m) => (m.album, m.artist, m.artistLocked)), [('Collection', 'Guest', true), ('Collection', 'Guest', true)]);
  });

  test('sequential numbering takes the maximum after per-track overrides', () {
    const edit = BatchMetaEdit(onlyFolder: true, startNo: 6, trackNoByKey: {'a': 17, 'b': -1});
    final metas = resolveBatch(subset, LxBatchKind.multiSelect, edit);
    expect(metas.map((m) => (m.trackNumber, m.trackTotal)), [(17, 17), (7, 17)]);
    final lowered = resolveBatch(subset, LxBatchKind.playlist, const BatchMetaEdit(onlyFolder: true, startNo: 6, trackNoByKey: {'b': 1}));
    expect(lowered.map((m) => (m.trackNumber, m.trackTotal)), [(6, 6), (1, 6)]);
    expect(resolveBatch([], LxBatchKind.multiSelect, edit), isEmpty);
  });

  test('multi-selection has no implicit folder, album override, or numbering', () {
    final metas = resolveBatch(subset, LxBatchKind.multiSelect, const BatchMetaEdit(onlyFolder: false, artist: ' ', startNo: -1, trackNoByKey: {'b': 3}));
    expect(metas.map((m) => (m.trackNumber, m.trackTotal, m.subDir)), [(null, null, null), (3, null, null)]);
    expect(metas.map((m) => (m.artist, m.artistLocked, m.album)), [('Artist A', false, 'Original'), ('Artist B', false, null)]);
  });

  test('renaming only sanitizes filename stems and never changes payload identity or tag text', () {
    final track = LxTrack.fromMusicInfo(LxPlatform.kw, {'id': '42', 'name': 'Original', 'singer': 'Singer'});
    const entry = VideoEntryItem(index: 3, videoId: '42', extractorKey: 'Example', siteLabel: 'Example',
        title: 'Original', uploader: 'Original uploader', sourceUrl: 'https://example.org/42');
    const meta = DownloadMeta(title: 'New / title?', artist: 'A:B', trackNumber: 3, trackTotal: 10);
    final music = LxMusicPayload(track: track, requestedQuality: 'flac', meta: meta);
    final video = entry.toPayload(meta: meta);
    expect(music.identityKey, track.uniqueKey);
    expect(video.identityKey, entry.toPayload().identityKey);
    expect(video.identityKey, entry.identityKey);
    expect(music.targetStem, 'A_B - New _ title_');
    expect(video.targetStem, 'New ／ title？');
    for (final payload in <LxDownloadPayload>[music, video]) {
      expect((payload.displayTitle, payload.displayArtist), ('New / title?', 'A:B'));
      expect((payload.meta.trackNumber, payload.meta.trackTotal), (3, 10));
    }
    final instrumental = LxMusicPayload(track: track, requestedQuality: 'flac', meta: const DownloadMeta(title: 'Solo', artist: ''));
    expect(instrumental.targetStem, 'Solo');
  });
}
