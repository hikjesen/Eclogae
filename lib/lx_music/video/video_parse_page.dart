import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'package:eclogae/class/route.dart';
import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/core/dimensions.dart';
import 'package:eclogae/core/enums.dart';
import 'package:eclogae/core/extensions.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/core/ntheme.dart';
import 'package:eclogae/core/utils.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

import '../download_meta_resolver.dart';
import '../lx_download_manager.dart';
import '../lx_models.dart';
import '../lx_settings_page.dart';
import '../widgets/lx_cover_thumb.dart';
import '../widgets/lx_download_advanced_editor.dart';
import '../widgets/lx_source_dialogs.dart';
import 'video_bridge.dart';
import 'video_contracts.dart';
import 'video_parser.dart';

class VideoParsePage extends StatefulWidget with NamidaRouteWidget {
  const VideoParsePage({super.key, this.initialUrl, this.onOpenDownloads});

  static const title = '视频解析';
  final String? initialUrl;
  final VoidCallback? onOpenDownloads;

  @override
  RouteType get route => RouteType.YOUTUBE_HOME_SECTION;

  @override
  String? get name => title;

  @override
  State<VideoParsePage> createState() => _VideoParsePageState();
}

class _VideoParsePageState extends State<VideoParsePage> {
  final _downloads = LxDownloadManager.inst;
  late final _trackChanges = Listenable.merge([_downloads.tasksNotifier, _downloads.existingFilesVersion]);
  late final _url = TextEditingController(text: widget.initialUrl);
  int _requestSerial = 0;
  String? _activeRequestId;
  bool _expandPlaylist = false;
  String? _probeError;
  VideoProbeResult? _result;
  SingleMetaEdit? _singleEdit;
  BatchMetaEdit? _batchEdit;
  List<MetaSource> _sources = [];
  Map<String, DownloadMeta> _metaByKey = {};
  VideoAudioTrackOption? _track;
  bool _multiSelect = false;
  final _selected = <VideoEntryItem>{};
  bool _enqueueing = false;

  VoidCallback get _openDownloads => widget.onOpenDownloads ?? LxSettingsPage.openDownloads;

  @override
  void initState() {
    super.initState();
    if (_url.text.trim().isNotEmpty) _probe();
  }

  @override
  void dispose() {
    _requestSerial++;
    if (_activeRequestId case final id?) _cancelNative(id);
    _url.dispose();
    super.dispose();
  }

  Future<void> _cancelNative(String id) async {
    if (!VideoBridge.isSupported) return;
    try {
      await VideoBridge.inst.cancel(id);
    } on VideoBridgeException catch (error) {
      if (mounted) snackyy(icon: Broken.info_circle, message: '取消解析失败：$error', isError: true);
    }
  }

  void _cancelProbe() {
    final id = _activeRequestId!;
    setState(() {
      _requestSerial++;
      _activeRequestId = null;
    });
    _cancelNative(id);
  }

  Future<void> _probe({bool expandPlaylist = false}) async {
    if (_activeRequestId != null || _enqueueing) return;
    final text = _url.text.trim();
    if (text.isEmpty) return;
    final serial = ++_requestSerial;
    final requestId = const Uuid().v4();
    setState(() {
      _activeRequestId = requestId;
      _expandPlaylist = expandPlaylist;
      _result = null;
      _track = null;
      _probeError = null;
      _selected.clear();
      _multiSelect = false;
    });
    try {
      await _downloads.ensureLoaded();
      if (!mounted || serial != _requestSerial) return;
      final result = await VideoProbeService.probeUrl(
        text,
        useCookies: _downloads.settingsNotifier.value.videoUseCookies,
        expandPlaylist: expandPlaylist,
        requestId: requestId,
      );
      if (!mounted || serial != _requestSerial) return;
      _result = result;
      _singleEdit = null;
      _batchEdit = null;
      _sources = [for (final entry in result.entries) entry.toMetaSource(originalTotal: result.originalTotal)];
      _resolveMetadata(result);
    } catch (error) {
      if (!mounted || serial != _requestSerial) return;
      _probeError = switch (error) {
        VideoBridgeException(code: 'CANCELED') => null,
        VideoBridgeException(code: 'TIMEOUT') => '解析超时，请检查网络连接后重试',
        VideoBridgeException(code: 'BUSY') => '解析引擎正在更新，请稍后重试',
        VideoBridgeException(:final message) => message,
        FormatException(:final message) => message,
        _ => '视频解析失败：$error',
      };
    } finally {
      if (mounted && serial == _requestSerial) setState(() => _activeRequestId = null);
    }
  }

  Future<void> _paste({bool probe = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) {
      snackyy(icon: Broken.info_circle, message: '剪贴板中没有文本');
      return;
    }
    _url.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    if (probe) await _probe();
  }

  void _resolveMetadata(VideoProbeResult result) {
    final metas = result.isPlaylist
        ? resolveBatch(_sources, LxBatchKind.videoParts, _batchEdit, defaultGroupName: result.title)
        : [resolveSingle(_sources.single, _singleEdit)];
    _metaByKey = {for (final (i, source) in _sources.indexed) source.identityKey: metas[i]};
  }

  VideoAudioPayload _payload(VideoEntryItem entry, [VideoAudioTrackOption? track]) => entry.toPayload(
    meta: _metaByKey[entry.identityKey]!,
    formatSelector: track?.formatId ?? VideoAudioPayload.autoFormatSelector,
    qualityLabel: track?.label ?? '自动最佳',
    estimatedBytes: track?.filesize,
  );

  Future<void> _enqueueEntries(List<VideoEntryItem> chosen, {required VideoProbeResult result, VideoAudioTrackOption? selectedTrack}) async {
    if (_enqueueing) return;
    final payloads = [for (final entry in chosen) _payload(entry, selectedTrack)];
    setState(() => _enqueueing = true);
    try {
      await _downloads.ensureLoaded();
      await _downloads.refreshExistingFiles();
      if (!mounted) return;
      final (:fresh, :onDisk, :inQueue) = _downloads.classifyVideoDuplicates(payloads);
      final alreadyQueued = payloads.length == 1 ? '已在下载队列中' : '所选条目均已在下载队列中';
      if (fresh.isEmpty && onDisk.isEmpty) {
        snackyy(icon: Broken.info_circle, message: alreadyQueued);
        return;
      }
      var action = LxDuplicateAction.downloadAll;
      if (onDisk.isNotEmpty) {
        action = await LxDuplicateConfirmDialog.show(
          freshCount: fresh.length,
          onDiskCount: onDisk.length,
          inQueueCount: inQueue.length,
          singleTrackName: payloads.length == 1 ? payloads.single.displayTitle : null,
        );
        if (!mounted || action == LxDuplicateAction.cancel) return;
      }
      final allowed = {...fresh, if (action == LxDuplicateAction.downloadAll) ...onDisk};
      final finalTargets = [
        for (final payload in payloads)
          if (allowed.contains(payload) && _downloads.latestTaskForIdentityKey(payload.identityKey, subfolderName: payload.meta.subDir)?.isActive != true) payload,
      ];
      if (finalTargets.isEmpty) {
        snackyy(icon: Broken.info_circle, message: alreadyQueued);
        return;
      }
      final options = _downloads.settingsNotifier.value;
      final batchId = result.isPlaylist && finalTargets.length > 1 && options.forceSonglistOrder ? const Uuid().v4() : null;
      _downloads.enqueueVideo(finalTargets, batchId: batchId);
      if (!mounted) return;
      snackyy(
        icon: Broken.document_download,
        message: '已加入下载队列（${finalTargets.length} 条）',
        button: SnackbarButton(text: '查看下载', function: _openDownloads),
      );
    } catch (error) {
      if (mounted) snackyy(icon: Broken.info_circle, message: '加入下载队列失败：$error', isError: true);
    } finally {
      if (mounted) setState(() => _enqueueing = false);
    }
  }

  static String _duration(int seconds) {
    String pad(int value) => value.toString().padLeft(2, '0');
    final hours = seconds ~/ 3600;
    return '${hours > 0 ? '$hours:' : ''}${pad(seconds ~/ 60 % 60)}:${pad(seconds % 60)}';
  }

  Widget _card(Widget child) => NContainer(
    margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    padding: const EdgeInsets.all(12),
    decoration: (colors) => BoxDecoration(color: colors.cardTheme, borderRadius: BorderRadius.circular(14.0.multipliedRadius)),
    child: child,
  );

  Widget _badge(String label) => NContainer(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: (colors) => BoxDecoration(color: colors.secondaryContainer, borderRadius: BorderRadius.circular(6.0.multipliedRadius)),
    child: NamidaText(label, style: const NText(.small, size: .s10), color: NColors.onSecondaryContainer),
  );

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return BackgroundWrapper(
      child: NDecoratedBox(
        decoration: (colors) => BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [(colors.accent ?? colors.primary).withOpacityExt(0.10), Colors.transparent],
          ),
        ),
        child: CustomScrollView(
          slivers: [
            SliverList.list(
              children: [
                _buildInput(),
                if (_activeRequestId != null)
                  const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator(semanticsLabel: '正在解析'))
                else if (_probeError case final error?)
                  _card(Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NamidaText(error, style: NText.small, color: NColors.error),
                      NamidaButton(text: '重试', icon: Broken.refresh, dense: true, onTap: () => _probe(expandPlaylist: _expandPlaylist)),
                    ],
                  ))
                else if (result == null)
                  _card(Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const NamidaText('从视频提取音频', style: NText.medium),
                      const SizedBox(height: 6),
                      const NamidaText('支持 B 站单 P、多 P 和短链，YouTube 视频、Shorts 和播放列表，以及 SoundCloud、Vimeo、NicoNico、X、抖音等站点。', style: NText.small),
                      const SizedBox(height: 6),
                      const NamidaText('优先无损提取原音轨，仅保存音频文件。', style: NText.small),
                      const SizedBox(height: 8),
                      NamidaButton(text: '从剪贴板粘贴并解析', icon: Broken.clipboard_text, dense: true, onTap: () => _paste(probe: true)),
                    ],
                  ))
                else ...[
                  if (result.expandablePlaylistUrl case final url?)
                    _card(CustomListTile(
                      title: '检测到所属播放列表',
                      trailingRaw: NamidaButton(
                        text: '展开全部列表',
                        dense: true,
                        enabled: !_enqueueing,
                        onTap: () {
                          _url.text = url;
                          _probe(expandPlaylist: true);
                        },
                      ),
                    )),
                  _buildHeader(result),
                  _buildAdvanced(result),
                  if (!result.isPlaylist) _buildSingle(result),
                ],
              ],
            ),
            if (result != null && result.isPlaylist)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverList.builder(itemCount: result.entries.length, itemBuilder: (_, index) => _buildEntry(result, result.entries[index])),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: Dimensions.globalBottomPaddingTotal)),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvanced(VideoProbeResult result) => _card(Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const NamidaText('进阶设置', style: NText.medium),
      if (result.isPlaylist)
        LxBatchMetaEditor(
          key: ObjectKey(result),
          sources: _sources,
          kind: LxBatchKind.videoParts,
          defaultGroupName: result.title,
          initialEdit: _batchEdit,
          embedded: true,
          onChanged: (edit) => setState(() {
            _batchEdit = edit;
            _resolveMetadata(result);
          }),
        )
      else
        LxSingleMetaEditor(
          key: ObjectKey(result),
          source: _sources.single,
          isVideo: true,
          initialEdit: _singleEdit,
          onChanged: (edit) => setState(() {
            _singleEdit = edit;
            _resolveMetadata(result);
          }),
        ),
    ],
  ));

  Widget _buildInput() => _card(ValueListenableBuilder<TextEditingValue>(
    valueListenable: _url,
    builder: (context, value, _) => Row(
      children: [
        Expanded(
          child: TextField(
            controller: _url,
            readOnly: _activeRequestId != null,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _probe(),
            style: NText.medium.of(context),
            decoration: const InputDecoration(
              hintText: '粘贴视频链接或分享文案（支持 B 站、YouTube 等）',
              hintMaxLines: 2,
              border: InputBorder.none,
              isDense: true,
            ),
          ),
        ),
        NamidaIconButton(
          icon: Broken.clipboard_text,
          tooltip: () => '粘贴',
          onPressed: _activeRequestId == null ? () => _paste() : null,
        ),
        if (value.text.isNotEmpty)
          NamidaIconButton(
            icon: Broken.close_circle,
            tooltip: () => '清空',
            onPressed: _enqueueing ? null : () {
              if (_activeRequestId != null) _cancelProbe();
              _url.clear();
              setState(() {
                _result = null;
                _probeError = null;
              });
            },
          ),
        NamidaButton(
          text: _activeRequestId == null ? '解析' : '取消',
          dense: true,
          enabled: _activeRequestId != null || (value.text.trim().isNotEmpty && !_enqueueing),
          onTap: _activeRequestId != null ? _cancelProbe : () => _probe(),
        ),
      ],
    ),
  ));

  Widget _buildHeader(VideoProbeResult result) => _card(Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          LxCoverThumb(url: result.thumbnailUrl, size: result.isPlaylist ? 96 : 76),
          const SizedBox(width: 12),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NamidaText(result.title, style: NText.medium, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (result.uploader.isNotEmpty) NamidaText(result.uploader, style: NText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                _badge(result.isPlaylist ? '${result.siteLabel} · 共 ${result.entries.length} 条' : result.siteLabel),
                if (!result.isPlaylist && result.durationSec != null) _badge(_duration(result.durationSec!)),
              ]),
            ],
          )),
        ],
      ),
      if (result.isPlaylist) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            NamidaButton(
              text: '全部下载',
              icon: Broken.document_download,
              dense: true,
              enabled: !_enqueueing,
              onTap: () => _enqueueEntries(result.entries, result: result),
            ),
            NamidaButton(
              text: '多选',
              icon: Broken.tick_square,
              dense: true,
              colors: _multiSelect ? NamidaButtonColors.selected : NamidaButtonColors.dimmed,
              onTap: _toggleMultiSelect,
            ),
          ],
        ),
        if (_multiSelect) _buildSelection(result),
      ],
    ],
  ));

  void _toggleMultiSelect() => setState(() {
    _multiSelect = !_multiSelect;
    _selected.clear();
  });

  Widget _buildSelection(VideoProbeResult result) {
    final all = _selected.length == result.entries.length;
    return Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        NamidaText('已选 ${_selected.length} 条', style: NText.small),
        NamidaButton(
          text: all ? '取消全选' : '全选',
          dense: true,
          onTap: () => setState(() {
            if (all) {
              _selected.clear();
            } else {
              _selected.addAll(result.entries);
            }
          }),
        ),
        NamidaButton(
          text: '下载(${_selected.length})',
          dense: true,
          enabled: !_enqueueing && _selected.isNotEmpty,
          onTap: () => _enqueueEntries(result.entries.where(_selected.contains).toList(), result: result),
        ),
        NamidaButton(text: '取消', dense: true, onTap: _toggleMultiSelect),
      ],
    );
  }

  Widget _buildSingle(VideoProbeResult result) {
    final payload = _payload(result.entries.single, _track);
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const NamidaText('音轨', style: NText.medium),
        if (result.audioTracks.isEmpty)
          _badge('自动最佳')
        else
          for (final option in <VideoAudioTrackOption?>[null, ...result.audioTracks])
            CustomListTile(
              title: option?.label ?? '自动最佳（优先 M4A / FLAC）',
              extraDense: true,
              icon: option == _track ? Broken.tick_circle : Broken.sound,
              onTap: () => setState(() => _track = option),
            ),
        const SizedBox(height: 8),
        AnimatedBuilder(
          animation: _trackChanges,
          builder: (context, _) {
            final task = _downloads.latestTaskForIdentityKey(payload.identityKey);
            final exists = _downloads.cachedExistingVideoPath(payload, subfolderName: payload.meta.subDir) != null;
            return Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (exists) _badge('本地已有'),
                if (task != null && task.isActive) ...[
                  NamidaText(_taskStatus(task), style: NText.small),
                  NamidaButton(text: '查看下载', dense: true, onTap: _openDownloads),
                ] else
                  NamidaButton(
                    text: '下载音频',
                    icon: Broken.document_download,
                    dense: true,
                    enabled: !_enqueueing,
                    onTap: () => _enqueueEntries(result.entries, result: result, selectedTrack: _track),
                  ),
              ],
            );
          },
        ),
      ],
    ));
  }

  Widget _buildEntry(VideoProbeResult result, VideoEntryItem entry) {
    final payload = _payload(entry);
    final current = entry.index == result.highlightPart;
    void toggle() => setState(() {
      if (!_selected.add(entry)) _selected.remove(entry);
    });
    return GestureDetector(
      onLongPress: () => setState(() {
        _multiSelect = true;
        _selected.add(entry);
      }),
      child: AnimatedBuilder(
        animation: _trackChanges,
        builder: (context, _) {
          final task = _downloads.latestTaskForIdentityKey(payload.identityKey, subfolderName: payload.meta.subDir);
          final completed = _downloads.cachedExistingVideoPath(payload, subfolderName: payload.meta.subDir) != null;
          final subtitle = [
            if (entry.uploader.isNotEmpty) entry.uploader,
            if (entry.durationSec case final seconds?) _duration(seconds),
            if (task != null && task.isActive) _taskStatus(task),
          ].join(' · ');
          return CustomListTile(
            title: '${entry.index}. ${entry.title}',
            subtitle: subtitle,
            bgColor: current ? NColorsData.of(context).primary.withOpacityExt(0.10) : null,
            onTap: _multiSelect ? toggle : null,
            trailingRaw: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (current) _badge('当前分 P'),
                if (_multiSelect)
                  NamidaIconButton(
                    icon: _selected.contains(entry) ? Broken.tick_circle : Icons.radio_button_unchecked,
                    tooltip: () => _selected.contains(entry) ? '取消选择' : '选择',
                    onPressed: toggle,
                  )
                else if (task != null && task.isActive)
                  IconButton(
                    tooltip: '查看下载',
                    onPressed: _openDownloads,
                    icon: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, value: task.progress)),
                  )
                else
                  NamidaIconButton(
                    icon: completed ? Broken.tick_circle : Broken.document_download,
                    tooltip: () => completed ? '本地已有，点击重新下载' : '下载音频',
                    onPressed: _enqueueing ? null : () => _enqueueEntries([entry], result: result),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _taskStatus(LxDownloadTask task) {
    final progress = task.progress;
    return [task.stageLabel, if (progress != null) '${(progress * 100).round()}%'].join(' · ');
  }
}
