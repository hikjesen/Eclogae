import 'dart:async';

import 'package:flutter/material.dart';

import 'package:eclogae/class/route.dart';
import 'package:eclogae/class/track.dart';
import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/controller/player_controller.dart';
import 'package:eclogae/core/dimensions.dart';
import 'package:eclogae/core/enums.dart';
import 'package:eclogae/core/extensions.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/core/ntheme.dart';
import 'package:eclogae/core/utils.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

import 'lx_bridge_service.dart';
import 'lx_comment_match_store.dart';
import 'lx_models.dart';
import 'widgets/lx_comment_tile.dart';

class LxCommentPage extends StatefulWidget with NamidaRouteWidget {
  const LxCommentPage({super.key, required this.target});

  final LxCommentTarget target;

  static Future<void> openForLxTrack(LxTrack track) => LxCommentPage(target: LxCommentTarget.fromLxTrack(track)).navigate();
  static Future<void> openForTrack(Track track) => LxCommentPage(target: LxCommentTarget.fromTrack(track)).navigate();

  @override
  RouteType get route => RouteType.YOUTUBE_HOME_SECTION;

  @override
  String get name => '评论';

  @override
  bool isSameRouteAs(NamidaRoute r) => r is LxCommentPage && target.isSameSongAs(r.target);

  @override
  State<LxCommentPage> createState() => _LxCommentPageState();
}

class _CommentFeed {
  final items = <LxComment>[];
  final ids = <String>{};
  int page = 0;
  int total = 0;
  int failedPage = 1;
  int request = 0;
  bool loading = false;
  bool loadingMore = false;
  bool hasMore = false;
  bool loaded = false;
  String? error;
}

class _LxCommentPageState extends State<LxCommentPage> with SingleTickerProviderStateMixin {
  static const _platforms = [LxPlatform.wy, LxPlatform.tx, LxPlatform.kg, LxPlatform.kw, LxPlatform.mg];
  static const _labels = ['热门评论', '最新评论'];

  final _store = LxCommentMatchStore.inst;
  late final TabController _tabs;
  late LxCommentTarget _target = widget.target;
  LxPlatform? _platform;
  LxTrack? _match;
  bool _resolving = true;
  bool _isManual = false;
  String? _matchError;
  int _generation = 0;
  List<_CommentFeed> _feeds = [_CommentFeed(), _CommentFeed()];

  bool get _isExactOrigin => _platform != null && _target.originTrack?.source == _platform;
  bool _isCurrent(int generation) => mounted && generation == _generation;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this)..addListener(_onTabChanged);
    _resolve(_target, notify: false);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    final index = _tabs.index;
    final feed = _feeds[index];
    if (_match != null && !feed.loaded && !feed.loading && feed.error == null) _loadPage(index, 1);
  }

  Future<void> _resolve(LxCommentTarget target, {LxPlatform? platform, bool notify = true}) async {
    final generation = ++_generation;
    void resetState() {
      _target = target;
      _platform = platform;
      _resolving = true;
      _isManual = false;
      _matchError = null;
      _match = null;
      _feeds = [_CommentFeed(), _CommentFeed()];
    }

    if (notify) {
      setState(resetState);
    } else {
      resetState();
    }
    try {
      if (platform == null) {
        await _store.ensureLoaded();
        if (!_isCurrent(generation)) return;
        platform = _store.defaultPlatformFor(target);
        setState(() => _platform = platform);
      }
      final result = await _store.resolveTrack(target, platform);
      if (!_isCurrent(generation)) return;
      setState(() {
        _resolving = false;
        _match = result.match;
        _isManual = result.isManual;
      });
      if (result.match != null) {
        _loadPage(0, 1);
        if (_tabs.index == 1) _loadPage(1, 1);
      }
    } catch (error) {
      if (!_isCurrent(generation)) return;
      setState(() {
        _resolving = false;
        _matchError = platform == null ? '读取匹配设置失败：$error' : '匹配失败：$error';
      });
    }
  }

  Future<void> _rememberPlatform(LxPlatform platform) async {
    try {
      await _store.setLastLocalPlatform(platform);
    } catch (error) {
      if (mounted) snackyy(icon: Broken.warning_2, message: '保存评论平台失败：$error', isError: true);
    }
  }

  void _switchPlatform(LxPlatform platform) {
    if (platform == _platform) return;
    if (_target.isLocal) unawaited(_rememberPlatform(platform));
    _resolve(_target, platform: platform);
  }

  Future<void> _pickMatch() async {
    final generation = _generation;
    final picker = GlobalKey<_MatchPickerState>();
    LxTrack? selected;
    await NamidaNavigator.inst.navigateDialog<void>(
      tapToDismiss: () => picker.currentState?._saving != true,
      dialog: _MatchPicker(
        key: picker,
        target: _target,
        platform: _platform!,
        active: _match,
        onSaved: (track) => selected = track,
      ),
    );
    if (selected == null || !_isCurrent(generation)) return;
    setState(() {
      _generation++;
      _match = selected;
      _isManual = true;
      _matchError = null;
      _feeds = [_CommentFeed(), _CommentFeed()];
    });
    _loadPage(0, 1);
    if (_tabs.index == 1) _loadPage(1, 1);
  }

  Future<void> _loadPage(int index, int page) async {
    final track = _match;
    final feed = _feeds[index];
    final first = page == 1;
    if (track == null || feed.loading || (!first && (!feed.hasMore || feed.loadingMore))) return;
    final generation = _generation;
    final request = ++feed.request;
    setState(() {
      feed.loading = first;
      feed.loadingMore = !first;
      feed.error = null;
    });
    final bridge = LxBridgeService.inst;
    try {
      final result = index == 0 ? await bridge.fetchHotComments(track: track, page: page) : await bridge.fetchNewComments(track: track, page: page);
      if (!_isCurrent(generation) || request != feed.request) return;
      setState(() {
        if (first) {
          feed.items.clear();
          feed.ids.clear();
        }
        feed.items.addAll(result.comments.where((comment) => comment.id.isEmpty || feed.ids.add(comment.id)));
        feed.page = result.page;
        feed.total = result.total;
        feed.hasMore = result.hasMore;
        feed.loaded = true;
        feed.loading = false;
        feed.loadingMore = false;
      });
    } catch (error) {
      if (!_isCurrent(generation) || request != feed.request) return;
      setState(() {
        feed.failedPage = page;
        feed.error = '获取${_labels[index]}失败：$error';
        feed.loading = false;
        feed.loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => BackgroundWrapper(
    child: NDecoratedBox(
      decoration: (colors) => BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [(colors.accent ?? colors.primary).withOpacityExt(0.10), Colors.transparent],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          _buildPlatforms(),
          if (!_isExactOrigin) _buildMatchStatus(),
          _buildTabs(context),
          Expanded(child: TabBarView(controller: _tabs, children: [for (var i = 0; i < _labels.length; i++) _buildFeed(i)])),
        ],
      ),
    ),
  );

  Widget _buildHeader() => NContainer(
    margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: (colors) => BoxDecoration(color: colors.cardTheme, borderRadius: BorderRadius.circular(14.0.multipliedRadius)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NamidaText(_target.title, style: NText.medium, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (_target.artist.isNotEmpty) NamidaText(_target.artist, style: NText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
        Obx((context) {
          final item = Player.inst.currentItem.valueR;
          if (item is! Selectable) return const SizedBox.shrink();
          final next = LxCommentTarget.fromTrack(item.track);
          if (_target.isSameSongAs(next)) return const SizedBox.shrink();
          return NamidaInkWell(
            onTap: () => _resolve(next),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const NIcon(Broken.musicnote, size: 15, color: NColors.primary),
                const SizedBox(width: 5),
                const NamidaText('切到当前播放', style: NText.small, color: NColors.primary),
                const SizedBox(width: 8),
                Expanded(child: NamidaText(next.title, style: NText.small, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ),
          );
        }),
      ],
    ),
  );

  Widget _buildPlatforms() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    child: Row(
      spacing: 4,
      children: [
        for (final platform in _platforms)
          Expanded(
            child: Semantics(
              button: true,
              selected: platform == _platform,
              child: NamidaInkWell(
                borderRadius: 18,
                bgColor: platform == _platform ? NColors.secondaryContainer : NColors.cardTheme,
                padding: const EdgeInsets.symmetric(vertical: 7),
                onTap: _platform == null ? null : () => _switchPlatform(platform),
                child: Center(child: NamidaText(platform.label, style: NText.small, color: platform == _platform ? NColors.onSecondaryContainer : NColors.onSurface)),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _buildMatchStatus() {
    final platform = _platform;
    final match = _match;
    final matchedLabel = match == null ? null : [match.name, match.singer].where((part) => part.isNotEmpty).join(' - ');
    final status = _resolving
        ? (platform == null ? '正在读取匹配设置…' : '正在匹配 ${platform.label} 曲目…')
        : _matchError ?? (matchedLabel == null ? '未找到匹配曲目' : '匹配：$matchedLabel');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      child: Row(
        children: [
          if (_resolving) const Padding(padding: EdgeInsetsDirectional.only(end: 8), child: _Spinner()),
          Expanded(child: NamidaText(status, style: NText.small, maxLines: 2, overflow: TextOverflow.ellipsis)),
          if (_isManual)
            NContainer(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: (colors) => BoxDecoration(color: colors.secondaryContainer, borderRadius: BorderRadius.circular(6.0.multipliedRadius)),
              child: const NamidaText('已记忆', style: NText.small, color: NColors.onSecondaryContainer),
            ),
          if (!_resolving && platform != null) NamidaButton(text: match == null ? '手动搜索匹配' : '切换匹配', dense: true, onTap: _pickMatch),
          if (!_resolving && match == null) NamidaButton(text: '重试', dense: true, onTap: () => _resolve(_target, platform: platform)),
        ],
      ),
    );
  }

  Widget _buildTabs(BuildContext context) {
    final colors = NColorsData.of(context);
    final radius = BorderRadius.circular(10.0.multipliedRadius);
    return NContainer(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      padding: const EdgeInsets.all(3),
      decoration: (colors) => BoxDecoration(color: colors.cardTheme, borderRadius: BorderRadius.circular(12.0.multipliedRadius)),
      child: TabBar(
        controller: _tabs,
        dividerHeight: 0,
        labelColor: colors.primary,
        unselectedLabelColor: colors.onSurface,
        labelStyle: NText.small.of(context),
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(color: colors.primary.withOpacityExt(0.16), borderRadius: radius),
        splashBorderRadius: radius,
        tabs: [
          for (var i = 0; i < _labels.length; i++)
            Tab(height: 36, text: _feeds[i].loaded ? '${_labels[i]} ${formatLxCommentCount(_feeds[i].total)}' : _labels[i]),
        ],
      ),
    );
  }

  Widget _buildFeed(int index) {
    if (_match == null) return const SizedBox.shrink();
    final feed = _feeds[index];
    return RefreshIndicator(
      onRefresh: () => _loadPage(index, 1),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0 || feed.error != null || !feed.hasMore) return false;
          final towardEnd = switch (notification) {
            ScrollUpdateNotification(:final scrollDelta) => (scrollDelta ?? 0) > 0,
            OverscrollNotification(:final overscroll) => overscroll > 0,
            _ => false,
          };
          if (towardEnd && notification.metrics.extentAfter <= 280) _loadPage(index, feed.page + 1);
          return false;
        },
        child: ListView.builder(
          key: PageStorageKey((_generation, index)),
          primary: false,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, Dimensions.globalBottomPaddingTotal),
          itemCount: feed.items.length + 1,
          itemBuilder: (context, i) {
            if (i < feed.items.length) {
              final comment = feed.items[i];
              return LxCommentTile(key: ValueKey(comment.id), comment: comment);
            }
            return Padding(padding: const EdgeInsets.all(12), child: Center(child: _buildFooter(index, feed)));
          },
        ),
      ),
    );
  }

  Widget _buildFooter(int index, _CommentFeed feed) {
    if (feed.error case final error?) {
      return Column(
        children: [
          NamidaText(error, style: NText.small, textAlign: TextAlign.center),
          NamidaButton(text: '重试', dense: true, onTap: () => _loadPage(index, feed.failedPage)),
        ],
      );
    }
    if (feed.loading || feed.loadingMore || !feed.loaded) return const _Spinner();
    if (feed.items.isEmpty) return NamidaText('暂无${_labels[index]}', style: NText.small);
    if (feed.hasMore) return NamidaButton(text: '加载更多', dense: true, onTap: () => _loadPage(index, feed.page + 1));
    return const NamidaText('已加载全部', style: NText.small, color: NColors(.onSurface, opacity: 0.68));
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}

class _MatchPicker extends StatefulWidget {
  const _MatchPicker({super.key, required this.target, required this.platform, required this.active, required this.onSaved});

  final LxCommentTarget target;
  final LxPlatform platform;
  final LxTrack? active;
  final ValueChanged<LxTrack> onSaved;

  @override
  State<_MatchPicker> createState() => _MatchPickerState();
}

class _MatchPickerState extends State<_MatchPicker> {
  final _store = LxCommentMatchStore.inst;
  late final _query = TextEditingController(text: widget.target.searchQuery);
  late Future<List<LxTrack>> _candidates = _store.fetchCandidates(widget.target, widget.platform);
  bool _saving = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() {
    FocusScope.of(context).unfocus();
    setState(() => _candidates = _store.fetchCandidates(widget.target, widget.platform, customKeyword: _query.text));
  }

  Future<void> _choose(LxTrack track) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _store.saveManualMatch(widget.target, track);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      snackyy(icon: Broken.warning_2, message: '保存匹配失败：$error', isError: true);
      return;
    }
    if (!mounted) return;
    widget.onSaved(track);
    NamidaNavigator.inst.closeDialog();
  }

  @override
  Widget build(BuildContext context) => CustomBlurryDialog(
    title: '匹配${widget.platform.label}曲目',
    normalTitleStyle: true,
    icon: Broken.search_normal,
    actions: [
      NamidaButton(text: '取消', dense: true, enabled: !_saving, onTap: () => NamidaNavigator.inst.closeDialog()),
    ],
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _query,
          enabled: !_saving,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            labelText: '歌曲或歌手',
            suffixIcon: IconButton(tooltip: '搜索', onPressed: _saving ? null : _search, icon: const Icon(Broken.search_normal)),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.32,
          child: FutureBuilder<List<LxTrack>>(
            future: _candidates,
            builder: (context, snapshot) {
              if (_saving || snapshot.connectionState != ConnectionState.done) return const Center(child: _Spinner());
              if (snapshot.hasError) {
                return ListView(
                  primary: false,
                  children: [
                    NamidaText('搜索失败：${snapshot.error}', style: NText.small),
                    NamidaButton(text: '重试', dense: true, onTap: _search),
                  ],
                );
              }
              final tracks = snapshot.requireData;
              if (tracks.isEmpty) return const Center(child: NamidaText('未找到匹配曲目', style: NText.small));
              return ListView.builder(
                primary: false,
                itemCount: tracks.length,
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  final active = track.uniqueKey == widget.active?.uniqueKey;
                  final details = [track.singer, track.albumName, track.interval].where((part) => part.isNotEmpty).join(' · ');
                  return Semantics(
                    button: true,
                    selected: active,
                    child: NamidaInkWell(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                      onTap: () => _choose(track),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                NamidaText(track.name, style: NText.medium, maxLines: 1, overflow: TextOverflow.ellipsis),
                                if (details.isNotEmpty) NamidaText(details, style: NText.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                              ],
                            ),
                          ),
                          if (active) const NIcon(Broken.tick_circle, size: 18, color: NColors.primary),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
