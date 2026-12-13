import 'dart:async';

import 'package:flutter/material.dart';

import 'package:eclogae/base/pull_refresh_core.dart';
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
import 'lx_preview_player.dart';
import 'widgets/lx_comment_tile.dart';

class LxCommentPage extends StatefulWidget with NamidaRouteWidget {
  const LxCommentPage({super.key, required this.target});

  final LxCommentTarget target;

  static final _activeStates = <_LxCommentPageState>[];
  static void openActiveSettings() => _activeStates.lastOrNull?._openSettingsDialog();
  static void scrollActiveToTop() => _activeStates.lastOrNull?._scrollActiveToTop();

  static Future<void> openForLxTrack(LxTrack track) => LxCommentPage(target: LxCommentTarget.fromLxTrack(track)).navigate();
  static Future<void> openForTrack(Track track) => LxCommentPage(target: _targetForTrack(track)).navigate();

  static LxCommentTarget _targetForTrack(Track track) {
    if (LxPreviewPlayer.isPreviewPath(track.path)) {
      final origin = LxPreviewPlayer.inst.trackForPath(track.path);
      if (origin != null) return LxCommentTarget.fromLxTrack(origin);
    }
    final ext = track.toTrackExt();
    return LxCommentTarget(title: ext.title, artist: ext.displayArtist(), album: ext.originalAlbum, durationMs: ext.durationMS, localPath: track.path);
  }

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
  late final controller = ScrollController(onDetach: (position) => offset = position.pixels);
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
  bool restoring = false;
  bool scrollingToTop = false;
  double offset = 0;
  double? pendingOffset;
  String? error;

  void dispose() => controller.dispose();
}

class _LxCommentPageState extends State<LxCommentPage> with SingleTickerProviderStateMixin {
  static const _platforms = [LxPlatform.wy, LxPlatform.tx, LxPlatform.kg, LxPlatform.kw, LxPlatform.mg];
  static const _labels = ['热门', '最新'];

  final _store = LxCommentMatchStore.inst;
  late final TabController _tabs;
  int _selectedIndex = 0;
  late Future<void> _resolution;
  late LxCommentTarget _target = widget.target;
  LxPlatform? _platform;
  LxTrack? _match;
  bool _resolving = true;
  bool _isManual = false;
  String? _matchError;
  int _generation = 0;
  List<_CommentFeed> _feeds = <_CommentFeed>[];

  bool get _isExactOrigin => _platform != null && _target.originTrack?.source == _platform;
  bool _isCurrent(int generation) => mounted && generation == _generation;

  @override
  void initState() {
    super.initState();
    LxCommentPage._activeStates.add(this);
    _tabs = TabController(length: 2, vsync: this)..addListener(_onTabChanged);
    _resolution = _resolve(_target, notify: false);
  }

  @override
  void dispose() {
    LxCommentPage._activeStates.remove(this);
    _disposeFeeds();
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    final index = _tabs.index;
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);
    final track = _match;
    if (track == null) return;
    unawaited(_store.saveTab(track, index));
    _initializeFeed(track, index);
  }

  void _cacheFeed(LxTrack track, int index, _CommentFeed feed) {
    if (!feed.loaded) return;
    _store.cacheFeed(track, index, LxCommentCachedFeed(items: feed.items, page: feed.page, total: feed.total, hasMore: feed.hasMore, offset: feed.offset));
  }

  void _savePosition(LxTrack track, int index, _CommentFeed feed, double offset, {int? page}) {
    feed.offset = offset;
    _cacheFeed(track, index, feed);
    unawaited(_store.saveScrollState(track, index, page: page ?? feed.page, offset: offset));
  }

  void _disposeFeeds() {
    final track = _match;
    for (var i = 0; i < _feeds.length; i++) {
      final feed = _feeds[i];
      if (track != null && feed.loaded && !feed.restoring && !feed.scrollingToTop) {
        final offset = feed.controller.hasClients ? feed.controller.offset : feed.offset;
        _savePosition(track, i, feed, offset, page: offset == 0 ? 1 : feed.page);
      }
      feed.dispose();
    }
  }

  void _resetFeeds() {
    _disposeFeeds();
    _feeds = [_CommentFeed(), _CommentFeed()];
  }

  void _restoreTab(LxTrack track) {
    final index = _store.savedTab(track) == 1 ? 1 : 0;
    if (_tabs.index == index) {
      _initializeFeed(track, index);
    } else {
      _tabs.index = index;
    }
  }

  Future<void> _initializeFeed(LxTrack track, int index) async {
    final feed = _feeds[index];
    if (feed.loaded || feed.loading) return;
    final cached = _store.cachedFeed(track, index);
    if (cached != null) {
      setState(() {
        feed.items.addAll(cached.items);
        feed.ids.addAll(cached.items.map((comment) => comment.id).where((id) => id.isNotEmpty));
        feed.page = cached.page;
        feed.total = cached.total;
        feed.hasMore = cached.hasMore;
        feed.loaded = true;
        feed.offset = cached.offset;
        if (cached.offset > 0) {
          feed.restoring = true;
          feed.pendingOffset = cached.offset;
        }
      });
      return;
    }
    final generation = _generation;
    final saved = _store.savedScrollState(track, index);
    feed.restoring = saved != null && saved.offset > 0;
    await _loadPage(index, 1);
    if (saved == null) return;
    while (_isCurrent(generation) && feed.restoring && feed.error == null && feed.hasMore && feed.page < saved.page.clamp(1, 10)) {
      final nextPage = feed.page + 1;
      await _loadPage(index, nextPage);
      if (feed.page < nextPage) break;
    }
    if (!_isCurrent(generation) || !feed.restoring) return;
    if (!feed.loaded) {
      feed.restoring = false;
      return;
    }
    setState(() => feed.pendingOffset = saved.offset);
  }

  void _restoreAfterLayout(LxTrack track, int index, _CommentFeed feed, double offset) {
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isCurrent(generation) || !feed.restoring || !feed.controller.hasClients) return;
      final position = feed.controller.position;
      feed.offset = offset.clamp(0.0, position.maxScrollExtent).toDouble();
      feed.controller.jumpTo(feed.offset);
      feed.pendingOffset = null;
      feed.restoring = false;
      _cacheFeed(track, index, feed);
    });
  }

  void _scrollActiveToTop() {
    final track = _match;
    if (track == null) return;
    final index = _tabs.index;
    final feed = _feeds[index];
    if (feed.scrollingToTop) return;
    feed.restoring = false;
    feed.pendingOffset = null;
    _savePosition(track, index, feed, 0, page: 1);
    if (feed.controller.hasClients && feed.controller.offset > 0) {
      feed.scrollingToTop = true;
      unawaited(feed.controller.animateTo(0, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic).whenComplete(() {
        feed.scrollingToTop = false;
      }));
    }
  }

  Future<void> _refresh(LxTrack track, int index) {
    final feed = _feeds[index];
    feed.restoring = false;
    feed.pendingOffset = null;
    feed.offset = 0;
    _store.clearCachedFeed(track, index);
    unawaited(_store.saveScrollState(track, index, page: 1, offset: 0));
    return _loadPage(index, 1);
  }

  Future<void> _resolve(LxCommentTarget target, {LxPlatform? platform, bool notify = true}) async {
    final generation = ++_generation;
    void resetState() {
      _resetFeeds();
      _target = target;
      _platform = platform;
      _resolving = true;
      _isManual = false;
      _matchError = null;
      _match = null;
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
      if (result.match case final track?) _restoreTab(track);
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
    _resolution = _resolve(_target, platform: platform);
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
    final track = selected;
    if (track == null || !_isCurrent(generation)) return;
    setState(() {
      _generation++;
      _resetFeeds();
      _match = track;
      _isManual = true;
      _resolving = false;
      _matchError = null;
    });
    _restoreTab(track);
  }

  Future<void> _loadPage(int index, int page) async {
    final track = _match;
    final feed = _feeds[index];
    final first = page == 1;
    if (track == null || (!first && (feed.loading || !feed.hasMore || feed.loadingMore))) return;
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
      if (!feed.restoring) _cacheFeed(track, index, feed);
    } catch (error) {
      if (!_isCurrent(generation) || request != feed.request) return;
      setState(() {
        feed.failedPage = page;
        feed.error = '获取${_labels[index]}评论失败：$error';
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
          _buildNowPlayingBanner(),
          Expanded(
            child: _match == null
                ? _buildMatchState()
                : TabBarView(
                    key: PageStorageKey(_generation),
                    controller: _tabs,
                    children: [for (var i = 0; i < _labels.length; i++) Builder(builder: (_) => _buildFeed(i))],
                  ),
          ),
        ],
      ),
    ),
  );

  Widget _buildHeader() {
    final platform = _platform;
    final subtitle = _resolving
        ? '正在匹配 ${platform?.label ?? ''}…'
        : [if (_target.artist.isNotEmpty) _target.artist, if (platform != null) platform.label, if (_isManual) '已手动匹配'].join(' · ');
    return NContainer(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: (colors) => BoxDecoration(color: colors.cardTheme, borderRadius: BorderRadius.circular(14.0.multipliedRadius)),
      child: Row(
        children: [
          Expanded(
            child: NamidaInkWell(
              onTap: _openSettingsDialog,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NamidaText(_target.title, style: NText.medium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  NamidaText(subtitle, style: const NText(.small, size: .s11), color: const NColors(.onSurface, opacity: 0.68), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          NContainer(
            padding: const EdgeInsets.all(2),
            decoration: (colors) => BoxDecoration(color: colors.onSurface.withOpacityExt(0.06), borderRadius: BorderRadius.circular(20.0.multipliedRadius)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _labels.length; i++)
                  _pill(
                    label: _feeds[i].loaded ? '${_labels[i]} ${formatLxCommentCount(_feeds[i].total)}' : _labels[i],
                    selected: _selectedIndex == i,
                    onTap: _match == null ? null : () => _tabs.animateTo(i),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill({required String label, required bool selected, required VoidCallback? onTap}) => Semantics(
    button: true,
    selected: selected,
    child: NamidaInkWell(
      borderRadius: 18,
      bgColor: selected ? NColors.secondaryContainer : null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      onTap: onTap,
      child: NamidaText(label, style: const NText(.small, size: .s12), color: selected ? NColors.onSecondaryContainer : NColors.onSurface),
    ),
  );

  Widget _buildNowPlayingBanner() => Obx((context) {
    final item = Player.inst.currentItem.valueR;
    if (item is! Selectable) return const SizedBox.shrink();
    final next = LxCommentPage._targetForTrack(item.track);
    if (_target.isSameSongAs(next)) return const SizedBox.shrink();
    return NamidaInkWell(
      onTap: () => _resolution = _resolve(next),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: NamidaText('切到当前播放 · ${next.title}', style: NText.small, color: NColors.primary, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  });

  Widget _buildMatchState() => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_resolving) ...[
            const _Spinner(),
            const SizedBox(height: 8),
            NamidaText('正在匹配 ${_platform?.label ?? ''} 曲目…', style: NText.small),
          ] else ...[
            NamidaText(_matchError ?? '未找到匹配曲目', style: NText.small, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                NamidaButton(text: '评论区设置', dense: true, onTap: _openSettingsDialog),
                NamidaButton(text: '重试', dense: true, onTap: () => _resolution = _resolve(_target, platform: _platform)),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  void _openSettingsDialog() {
    NamidaNavigator.inst.navigateDialog<void>(
      dialog: CustomBlurryDialog(
        title: '评论区设置',
        normalTitleStyle: true,
        icon: Broken.setting_2,
        actions: [NamidaButton(text: '关闭', dense: true, onTap: () => NamidaNavigator.inst.closeDialog())],
        child: FutureBuilder<void>(
          future: _resolution,
          builder: (context, _) {
            final active = _platform;
            final match = _match;
            final matchedLabel = match == null ? '未找到匹配曲目' : [match.name, match.singer].where((part) => part.isNotEmpty).join(' - ');
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NamidaText('评论平台', style: NText.medium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final platform in _platforms)
                      _pill(
                        label: platform.label,
                        selected: platform == active,
                        onTap: platform == active
                            ? null
                            : () {
                                NamidaNavigator.inst.closeDialog();
                                _switchPlatform(platform);
                              },
                      ),
                  ],
                ),
                if (active != null) ...[
                  const SizedBox(height: 16),
                  const NamidaText('当前曲目匹配', style: NText.medium),
                  const SizedBox(height: 6),
                  NamidaText(
                    _isExactOrigin
                        ? '当前来源：原曲直连（${active.label}）'
                        : _resolving
                        ? '正在匹配 ${active.label} 曲目…'
                        : '当前匹配：$matchedLabel${_isManual ? '（已记忆）' : ''}',
                    style: NText.small,
                  ),
                  if (!_isExactOrigin) ...[
                    const SizedBox(height: 8),
                    NamidaButton(
                      text: match == null ? '手动搜索匹配' : '切换匹配',
                      dense: true,
                      onTap: () async {
                        await NamidaNavigator.inst.closeDialog();
                        await _pickMatch();
                      },
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFeed(int index) {
    final track = _match!;
    final feed = _feeds[index];
    if (feed.pendingOffset case final offset?) _restoreAfterLayout(track, index, feed, offset);
    return EclogaeRefresh(
      onRefresh: () => _refresh(track, index),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0 || feed.restoring || feed.scrollingToTop || feed != _feeds[index]) return false;
          if (notification is ScrollEndNotification) _savePosition(track, index, feed, notification.metrics.pixels);
          if (feed.error != null || !feed.hasMore) return false;
          final towardEnd = switch (notification) {
            ScrollUpdateNotification(:final scrollDelta) => (scrollDelta ?? 0) > 0,
            OverscrollNotification(:final overscroll) => overscroll > 0,
            _ => false,
          };
          if (towardEnd && notification.metrics.extentAfter <= 280) _loadPage(index, feed.page + 1);
          return false;
        },
        child: ListView.builder(
          key: ValueKey((_generation, index)),
          controller: feed.controller,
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
          NamidaButton(text: '重试', dense: true, onTap: () => feed.failedPage == 1 ? _initializeFeed(_match!, index) : _loadPage(index, feed.failedPage)),
        ],
      );
    }
    if (feed.loading || feed.loadingMore || !feed.loaded) return const _Spinner();
    if (feed.items.isEmpty) return NamidaText('暂无${_labels[index]}评论', style: NText.small);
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
