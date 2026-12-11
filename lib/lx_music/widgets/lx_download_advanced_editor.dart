import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/core/ntheme.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

import '../download_meta_resolver.dart';
import '../lx_models.dart';

Widget _field(BuildContext context, String label, String? initialValue, ValueChanged<String> onChanged, {bool number = false, String? hint}) =>
    Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextFormField(
        initialValue: initialValue ?? '',
        style: NText.medium.of(context),
        keyboardType: number ? TextInputType.number : TextInputType.text,
        inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
        decoration: InputDecoration(
          labelText: label, hintText: hint, isDense: true, border: const OutlineInputBorder(),
          floatingLabelBehavior: FloatingLabelBehavior.always,
        ),
        onChanged: onChanged,
      ),
    );

class LxSingleMetaEditor extends StatefulWidget {
  const LxSingleMetaEditor({super.key, required this.source, required this.onChanged, this.isVideo = false, this.initialEdit});

  final MetaSource source;
  final ValueChanged<SingleMetaEdit> onChanged;
  final bool isVideo;
  final SingleMetaEdit? initialEdit;

  @override
  State<LxSingleMetaEditor> createState() => _LxSingleMetaEditorState();
}

class _LxSingleMetaEditorState extends State<LxSingleMetaEditor> {
  late String _title = widget.initialEdit?.title ?? widget.source.title;
  late String _artist = widget.initialEdit?.artist ?? widget.source.artist;
  late String _album = widget.initialEdit?.album ?? widget.source.album ?? '';
  late int? _number = widget.initialEdit?.trackNo ?? widget.source.originalIndex;

  void _emit() {
    final source = widget.source;
    String? changedText(String value, String? original) => value.trim() == (original ?? '').trim() ? null : value;
    widget.onChanged(SingleMetaEdit(
      title: changedText(_title, source.title),
      artist: changedText(_artist, source.artist),
      album: changedText(_album, source.album),
      trackNo: _number == source.originalIndex ? null : _number,
    ));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    _field(context, widget.isVideo ? '音频名称' : '歌曲名称', _title, (value) {
      _title = value;
      _emit();
    }),
    _field(context, widget.isVideo ? '艺术家 / UP主' : '艺术家', _artist, (value) {
      _artist = value;
      _emit();
    }),
    _field(context, '专辑名称（可选）', _album, (value) {
      _album = value;
      _emit();
    }),
    _field(context, '曲目号（可选）', _number?.toString(), (value) {
      _number = int.tryParse(value);
      _emit();
    }, number: true),
  ]);
}

class LxBatchMetaEditor extends StatefulWidget {
  const LxBatchMetaEditor({
    super.key, required this.sources, required this.kind, required this.onChanged,
    this.defaultGroupName, this.initialEdit, this.embedded = false,
  });

  final List<MetaSource> sources;
  final LxBatchKind kind;
  final String? defaultGroupName;
  final BatchMetaEdit? initialEdit;
  final ValueChanged<BatchMetaEdit> onChanged;
  final bool embedded;

  @override
  State<LxBatchMetaEditor> createState() => _LxBatchMetaEditorState();
}

class _LxBatchMetaEditorState extends State<LxBatchMetaEditor> {
  late String? _groupName;
  late bool _onlyFolder;
  String? _artist;
  String? _prefix;
  String? _suffix;
  int? _startNo;
  late Map<String, String> _titles;
  late Map<String, int> _numbers;
  late bool _expanded = widget.sources.length <= 12;
  int _resetVersion = 0;

  @override
  void initState() {
    super.initState();
    _load(widget.initialEdit);
  }

  void _load(BatchMetaEdit? edit) {
    _groupName = edit?.groupName ?? widget.defaultGroupName;
    _onlyFolder = edit?.onlyFolder ?? false;
    _artist = edit?.artist;
    _prefix = edit?.prefix;
    _suffix = edit?.suffix;
    _startNo = edit?.startNo;
    _titles = {...?edit?.titleByKey};
    _numbers = {...?edit?.trackNoByKey};
  }

  BatchMetaEdit get _edit => BatchMetaEdit(
    groupName: _groupName, onlyFolder: _onlyFolder, artist: _artist, prefix: _prefix, suffix: _suffix, startNo: _startNo,
    titleByKey: Map.unmodifiable(_titles), trackNoByKey: Map.unmodifiable(_numbers),
  );

  void _change(VoidCallback update) {
    setState(update);
    widget.onChanged(_edit);
  }

  Widget _row(int index, DownloadMeta preview) {
    final source = widget.sources[index];
    final key = source.identityKey;
    return Column(
      key: ValueKey(key),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 76, child: _field(context, '曲目号', _numbers[key]?.toString(), (value) => _change(() {
            final number = int.tryParse(value);
            if (number == null || number <= 0) {
              _numbers.remove(key);
            } else {
              _numbers[key] = number;
            }
          }), number: true, hint: preview.trackNumber?.toString())),
          const SizedBox(width: 8),
          Expanded(child: _field(context, '曲目名称', _titles[key] ?? source.title, (value) => _change(() => _titles[key] = value))),
        ]),
        if ((_prefix ?? '').isNotEmpty || (_suffix ?? '').isNotEmpty)
          NamidaText(preview.title, style: NText.small, color: NColors.secondary),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final previews = _expanded ? resolveBatch(widget.sources, widget.kind, _edit, defaultGroupName: widget.defaultGroupName) : const <DownloadMeta>[];
    return Column(
      key: ValueKey(_resetVersion),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(
          context,
          switch (widget.kind) {
            LxBatchKind.videoParts => '合集 / 文件夹名称',
            LxBatchKind.album => '专辑 / 文件夹名称',
            LxBatchKind.playlist || LxBatchKind.multiSelect => '歌单 / 文件夹名称',
          },
          _groupName,
          (v) => _change(() => _groupName = v),
        ),
        CustomSwitchListTile(
          extraDense: true,
          title: '仅更改文件夹名',
          subtitle: '关闭时同时将上方名称写入所有曲目的专辑标签',
          value: _onlyFolder,
          onChanged: (current) => _change(() => _onlyFolder = !current),
        ),
        _field(context, '统一艺术家（留空保留原值）', _artist, (v) => _change(() => _artist = v)),
        Row(children: [
          Expanded(child: _field(context, '统一前缀', _prefix, (v) => _change(() => _prefix = v))),
          const SizedBox(width: 8),
          Expanded(child: _field(context, '统一后缀', _suffix, (v) => _change(() => _suffix = v))),
        ]),
        _field(context, '统一重排起始曲目号（留空保留原序号）', _startNo?.toString(), (v) => _change(() => _startNo = int.tryParse(v)), number: true),
        const SizedBox(height: 8),
        CustomListTile(
          title: '逐条编辑曲目名称与曲目号（${widget.sources.length} 首）',
          icon: _expanded ? Broken.arrow_up_2 : Broken.arrow_down_2,
          onTap: () => setState(() => _expanded = !_expanded),
        ),
        if (_expanded && previews.length > 12)
          SizedBox(
            height: MediaQuery.sizeOf(context).height * (widget.embedded ? 0.48 : 0.32),
            child: ListView.builder(primary: false, itemCount: previews.length, itemBuilder: (_, i) => _row(i, previews[i])),
          )
        else
          for (final (i, preview) in previews.indexed) _row(i, preview),
        NamidaButton(text: '恢复默认', icon: Broken.refresh, dense: true, onTap: () => _change(() {
          _load(null);
          _resetVersion++;
        })),
      ],
    );
  }
}

typedef LxAdvancedSelection = ({String quality, SingleMetaEdit? singleEdit, BatchMetaEdit? batchEdit});

class LxDownloadAdvancedDialog {
  static Future<LxAdvancedSelection?> show({
    required List<MetaSource> sources,
    LxBatchKind? batchKind,
    String? defaultGroupName,
    required LxDownloadSettings initialSettings,
    required String effectiveDir,
    required Future<void> Function(LxDownloadSettings) onSettingsChanged,
    LxTrack? singleTrack,
  }) async {
    var quality = initialSettings.lastSelectedQuality ?? initialSettings.preferredQuality;
    SingleMetaEdit? singleEdit;
    BatchMetaEdit? batchEdit = batchKind == null ? null : const BatchMetaEdit(onlyFolder: false);
    LxAdvancedSelection? result;
    var saving = false;
    String? saveError;
    await NamidaNavigator.inst.navigateDialog<void>(
      tapToDismiss: () => !saving,
      dialog: StatefulBuilder(builder: (context, setState) => AbsorbPointer(
        absorbing: saving,
        child: CustomBlurryDialog(
          title: '下载时的进阶设置',
          icon: Broken.setting_4,
          normalTitleStyle: true,
          actions: [
            const CancelButton(),
            NamidaButton(text: '开始下载', icon: Broken.document_download, enabled: !saving, onTap: () async {
              if (saving) return;
              final selection = (quality: quality, singleEdit: singleEdit, batchEdit: batchEdit);
              FocusScope.of(context).unfocus();
              setState(() => saving = true);
              try {
                await onSettingsChanged(initialSettings.copyWith(lastSelectedQuality: quality));
              } catch (error) {
                if (context.mounted) setState(() {
                  saving = false;
                  saveError = '保存下载设置失败：$error';
                });
                return;
              }
              if (!context.mounted || ModalRoute.isCurrentOf(context) != true) return;
              result = selection;
              await NamidaNavigator.inst.closeDialog();
            }),
          ],
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.72),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                NamidaText(singleTrack?.name ?? '已选 ${sources.length} 首歌曲', style: NText.medium),
                NamidaText('默认下载目录 · $effectiveDir', style: NText.small),
                Wrap(spacing: 6, children: [
                  for (final option in LxDownloadSettings.qualityOptions.reversed)
                    ChoiceChip(
                      label: Text(LxDownloadSettings.qualityLabel(option)),
                      selected: quality == option,
                      selectedColor: NColorsData.of(context).secondaryContainer,
                      onSelected: (_) => setState(() => quality = option),
                    ),
                ]),
                if (batchKind == null)
                  LxSingleMetaEditor(source: sources.single, onChanged: (value) => singleEdit = value)
                else
                  LxBatchMetaEditor(
                    sources: sources, kind: batchKind, defaultGroupName: defaultGroupName,
                    initialEdit: batchEdit, onChanged: (value) => batchEdit = value,
                  ),
                if (saving) const LinearProgressIndicator(minHeight: 2),
                if (saveError != null) NamidaText(saveError!, style: NText.small, color: NColors.error),
              ]),
            ),
          ),
        ),
      )),
    );
    return result;
  }
}
