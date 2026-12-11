import 'package:flutter/material.dart';

import 'package:eclogae/class/route.dart';
import 'package:eclogae/class/track.dart';
import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

import 'album_candidates.dart';
import 'lx_bridge_service.dart';
import 'lx_comment_match_store.dart';
import 'lx_models.dart';
import 'lx_preview_player.dart';
import 'lx_songlist_detail_page.dart';
import 'widgets/lx_cover_thumb.dart';

AlbumQuery albumQueryFromTrack(Track track) {
  if (LxPreviewPlayer.isPreviewPath(track.path)) {
    final origin = LxPreviewPlayer.inst.trackForPath(track.path);
    if (origin != null) return AlbumQuery.fromLxTrack(origin);
  }
  final ext = track.toTrackExt();
  return AlbumQuery(title: ext.title, artist: ext.displayArtist(), albumName: ext.originalAlbum);
}

Future<void> openAlbumForLxTrack(LxTrack track, {VoidCallback? onOpenDownloads}) =>
    openAlbumFor(AlbumQuery.fromLxTrack(track), onOpenDownloads: onOpenDownloads);

Future<void> openAlbumForTrack(Track track, {VoidCallback? onOpenDownloads}) =>
    openAlbumFor(albumQueryFromTrack(track), onOpenDownloads: onOpenDownloads);

Future<void> openAlbumFor(AlbumQuery query, {VoidCallback? onOpenDownloads}) async {
  if (!LxBridgeService.isSupported) {
    snackyy(icon: Broken.info_circle, message: '当前平台不支持在线专辑搜索', displayDuration: SnackDisplayDuration.short);
    return;
  }

  LxSonglist? album;
  if (query.hasDirectAlbum) {
    album = LxSonglist(
      id: query.albumId!.trim(),
      name: isPlaceholderAlbumName(query.albumName) ? '专辑详情' : query.albumName!.trim(),
      source: query.source!,
      author: query.artist,
    );
  } else {
    var platform = query.source ?? LxPlatform.wy;
    if (query.source == null) {
      final store = LxCommentMatchStore.inst;
      try {
        await store.ensureLoaded();
        platform = store.lastLocalPlatform;
      } catch (error) {
        snackyy(icon: Broken.info_circle, message: '读取平台偏好失败：$error', isError: true);
      }
    }
    await NamidaNavigator.inst.navigateDialog<void>(
      dialog: LxAlbumCandidatesDialog(
        query: query,
        initialPlatform: platform,
        onSelected: (candidate) => album = candidate.toSonglist(),
      ),
    );
  }
  final selected = album;
  if (selected != null) await LxSonglistDetailPage.album(album: selected, onOpenDownloads: onOpenDownloads).navigate();
}

Future<List<AlbumCandidate>> _fetchCandidates(AlbumQuery query, LxPlatform platform) async {
  final tracks = <LxTrack>[];
  final keywords = buildAlbumSearchKeywords(query);
  var successful = false;
  for (final keyword in keywords) {
    try {
      final result = await LxBridgeService.inst.search(platform: platform, keyword: keyword, limit: 20);
      tracks.addAll(result.tracks);
      successful = true;
    } catch (_) {
      if (!successful && keyword == keywords.last) rethrow;
    }
  }
  return aggregateAlbumCandidates(tracks, query: query);
}

class LxAlbumCandidatesDialog extends StatefulWidget {
  const LxAlbumCandidatesDialog({super.key, required this.query, required this.initialPlatform, required this.onSelected});

  final AlbumQuery query;
  final LxPlatform initialPlatform;
  final ValueChanged<AlbumCandidate> onSelected;

  @override
  State<LxAlbumCandidatesDialog> createState() => _LxAlbumCandidatesDialogState();
}

class _LxAlbumCandidatesDialogState extends State<LxAlbumCandidatesDialog> {
  late LxPlatform _platform = widget.initialPlatform;
  final _cache = <LxPlatform, Future<List<AlbumCandidate>>>{};

  void _select(AlbumCandidate candidate) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    widget.onSelected(candidate);
    NamidaNavigator.inst.closeDialog();
  }

  Future<List<AlbumCandidate>> _load(LxPlatform platform) async {
    final candidates = await _fetchCandidates(widget.query, platform);
    if (mounted && widget.query.source != null) {
      final match = pickUniqueDirectMatch(candidates, query: widget.query);
      if (match != null) _select(match);
    }
    return candidates;
  }

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    final summary = [query.title, query.artist, if (!isPlaceholderAlbumName(query.albumName)) query.albumName!]
        .where((part) => part.trim().isNotEmpty)
        .join(' · ');
    return CustomBlurryDialog(
      normalTitleStyle: true,
      title: '搜索所在专辑',
      icon: Broken.cd,
      actions: const [CancelButton()],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(summary),
          const SizedBox(height: 8),
          if (query.source == null)
            Wrap(
              spacing: 6,
              children: [
                for (final platform in LxPlatform.values)
                  ChoiceChip(
                    label: Text(platform.label),
                    selected: platform == _platform,
                    onSelected: (selected) {
                      if (selected) setState(() => _platform = platform);
                    },
                  ),
              ],
            )
          else
            Text(_platform.label),
          const SizedBox(height: 8),
          FutureBuilder<List<AlbumCandidate>>(
            future: _cache.putIfAbsent(_platform, () => _load(_platform)),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator(semanticsLabel: '正在搜索专辑'));
              }
              final candidates = snapshot.data;
              if (candidates == null || candidates.isEmpty) {
                return Column(
                  children: [
                    Text(snapshot.hasError ? '搜索专辑失败：${snapshot.error}' : '未找到相关专辑'),
                    NamidaButton(
                      text: '重试',
                      icon: Broken.refresh,
                      dense: true,
                      onTap: () => setState(() {
                        _cache.remove(_platform);
                      }),
                    ),
                  ],
                );
              }
              return ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
                child: ListView.builder(
                  primary: false,
                  shrinkWrap: true,
                  itemCount: candidates.length,
                  itemBuilder: (context, index) {
                    final candidate = candidates[index];
                    final hits = [if (candidate.containsSong) '含原曲', '命中 ${candidate.hitCount} 首'].join(' · ');
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: LxCoverThumb(url: candidate.coverUrl),
                      title: Text(candidate.albumName, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (candidate.artist.isNotEmpty) Text(candidate.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(hits, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSecondaryContainer)),
                          ),
                        ],
                      ),
                      onTap: () => _select(candidate),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
