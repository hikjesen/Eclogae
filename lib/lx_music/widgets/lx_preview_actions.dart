import 'package:flutter/material.dart';

import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/controller/player_controller.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

import '../lx_comment_page.dart';
import '../lx_models.dart';
import '../lx_preview_player.dart';
import '../lx_settings_page.dart';
import '../open_album_for.dart';
import 'lx_download_actions.dart';
import 'lx_lyrics_sheet.dart';

extension LxPreviewActions on LxPreviewPlayer {
  Future<void> triggerDownload(LxTrack track, {bool forceDialog = false}) async {
    await LxDownloadActions.downloadTracks([track], forceDialog: forceDialog, onOpenDownloads: LxSettingsPage.openDownloads);
  }

  Future<void> showPreviewTrackMenu(String path) async {
    final track = trackForPath(path);
    if (track == null) return;

    ListTile action(IconData icon, String title, Future<void> Function() run) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      onTap: () async {
        await NamidaNavigator.inst.closeDialog();
        await run();
      },
    );

    await NamidaNavigator.inst.navigateDialog<void>(
      dialog: CustomBlurryDialog(
        normalTitleStyle: true,
        title: track.name,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            action(Broken.document_download, '下载歌曲', () => triggerDownload(track)),
            action(Broken.slider_horizontal, '选择音质下载', () => triggerDownload(track, forceDialog: true)),
            action(Broken.document_text, '查看完整歌词与详情', () => _showLyrics(track)),
            action(Broken.messages_2, '查看评论', () => LxCommentPage.openForLxTrack(track)),
            action(Broken.cd, '搜索所在专辑', () => openAlbumForLxTrack(track)),
            action(Broken.close_circle, '退出在线试听', Player.inst.clearQueue),
          ],
        ),
      ),
    );
  }

  void openPreviewLyrics(String path) {
    final track = trackForPath(path);
    if (track != null) _showLyrics(track);
  }

  Future<void> _showLyrics(LxTrack track) => LxLyricsSheet.show(
    track: track,
    onShowComments: () => LxCommentPage.openForLxTrack(track),
    onSearchAlbum: () => openAlbumForLxTrack(track),
    onDownload: () => triggerDownload(track),
    onChooseQualityDownload: () => triggerDownload(track, forceDialog: true),
  );
}
