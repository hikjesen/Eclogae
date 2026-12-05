import 'dart:async';

import 'package:flutter/material.dart' hide SliverReorderableListState;

import 'package:eclogae/base/pull_refresh_core.dart';
import 'package:eclogae/packages/scroll_physics_modified.dart';
import 'package:eclogae/ui/widgets/custom_reorderable_list.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

typedef PullToRefreshCallback = FutureOr<void> Function();
const double _defaultMaxDistance = 128.0;

class PullToRefreshWidget extends StatelessWidget {
  final Widget child;
  final ScrollController controller;
  final PullToRefreshCallback onRefresh;
  final PullToRefreshMixin state;

  const PullToRefreshWidget({
    super.key,
    required this.child,
    required this.controller,
    required this.onRefresh,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) => state._indicator.gesture.onPointerDown(event.pointer),
      onPointerMove: (event) => state.onPointerMove(controller, event),
      onPointerUp: (event) {
        if (state._indicator.gesture.acceptsPointer(event.pointer)) state.onRefresh(onRefresh);
      },
      onPointerCancel: (event) => state._indicator.cancelPointer(event.pointer),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          child,
          state.pullToRefreshWidget,
        ],
      ),
    );
  }
}

class PullToRefresh extends StatefulWidget {
  final Widget child;
  final ScrollController controller;
  final PullToRefreshCallback onRefresh;
  final double maxDistance;
  final bool Function()? enablePullToRefresh;

  const PullToRefresh({
    super.key,
    required this.child,
    required this.controller,
    required this.onRefresh,
    this.maxDistance = _defaultMaxDistance,
    this.enablePullToRefresh,
  });

  @override
  State<PullToRefresh> createState() => _PullToRefreshState();
}

class _PullToRefreshState extends State<PullToRefresh> with TickerProviderStateMixin, PullToRefreshMixin {
  @override
  double get maxDistance => widget.maxDistance;

  @override
  bool get enablePullToRefresh => widget.enablePullToRefresh?.call() ?? true;

  @override
  Widget build(BuildContext context) {
    return PullToRefreshWidget(
      state: this,
      controller: widget.controller,
      onRefresh: widget.onRefresh,
      child: widget.child,
    );
  }
}

mixin PullToRefreshMixin<T extends StatefulWidget> on State<T> implements TickerProvider {
  static bool get isPulling => PullGesture.anyPulling;
  static set isPulling(bool value) => PullGesture.anyPulling = value;

  late final _indicator = PullIndicatorController(vsync: this);
  final turnsTween = Tween<double>(begin: 0.0, end: 1.0);
  AnimationController get animation => _indicator;
  AnimationController? get refreshAnimation => null;
  bool get enablePullToRefresh => true;
  double get pullNormalizer => 100.0;
  double get maxDistance => _defaultMaxDistance;

  void onPointerMove(ScrollController sc, PointerMoveEvent event) {
    if (!enablePullToRefresh || FadeDismissible.isDismissing || isScrollbarThumbDragging || SliverReorderableListState.isDragging) {
      _indicator.cancelPointer(event.pointer);
      return;
    }
    final isAtTop = sc.hasClients && sc.positions.first.pixels <= sc.positions.first.minScrollExtent + 1.0;
    _indicator.onPointerMove(event, isAtTop: isAtTop);
  }

  void onVerticalDragFinish() => _indicator.cancelPointer();

  Future<void> onRefresh(PullToRefreshCallback execute, {bool forceProceed = false}) async {
    if (!enablePullToRefresh) {
      onVerticalDragFinish();
      return;
    }
    if (forceProceed && _indicator.gesture.isRefreshing) {
      await execute();
      return;
    }
    if (!_indicator.finishPointer(forceProceed: forceProceed)) return;

    try {
      if (mounted) refreshAnimation?.repeat();
      await execute();
    } finally {
      final fling = mounted ? refreshAnimation?.fling() : null;
      if (fling != null) {
        // The library scan also drives this icon and can interrupt the fling.
        final settled = Completer<void>();
        fling.whenCompleteOrCancel(settled.complete);
        await settled.future;
      }
      if (mounted) {
        refreshAnimation?.stop();
        _indicator.endRefresh();
      }
    }
  }

  Widget get pullToRefreshWidget => Positioned(
    left: 0,
    right: 0,
    top: 0,
    child: PullRefreshIndicatorLayer(controller: _indicator),
  );

  @override
  void dispose() {
    if (_indicator.gesture.isRefreshing) refreshAnimation?.stop();
    _indicator.dispose();
    super.dispose();
  }
}
