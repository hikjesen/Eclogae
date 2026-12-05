import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:eclogae/core/ntheme.dart';

enum PullGesturePhase { idle, pulling, refreshing }

class PullGesture {
  static bool anyPulling = false;
  static int _pullingCount = 0;

  static const directionLockDistance = 12.0;
  static const verticalSlopeRatio = 0.8;
  static const triggerDistance = 80.0;
  static const hapticRearmProgress = 0.85;
  static const maxOverpullDisplacement = 30.0;

  int? _activePointer;
  bool? _lockedVertical;
  double _totalDx = 0;
  double _totalDy = 0;
  double _pendingTopDistance = 0;
  double _distance = 0;
  bool _thresholdCrossed = false;
  PullGesturePhase _phase = PullGesturePhase.idle;

  PullGesturePhase get phase => _phase;
  bool get isRefreshing => _phase == PullGesturePhase.refreshing;
  bool get isPulling => _phase == PullGesturePhase.pulling && _distance > 0;
  double get distance => _distance;
  double get progress => _distance / triggerDistance;
  double get displacement => _distance <= triggerDistance
      ? _distance
      : triggerDistance + maxOverpullDisplacement * (1.0 - math.exp(-(_distance - triggerDistance) / 60.0));

  bool acceptsPointer(int? pointer) => pointer == null || _activePointer == null || pointer == _activePointer;

  void onPointerDown(int pointer) {
    if (!isRefreshing) _activePointer ??= pointer;
  }

  bool onPointerMove({required int pointer, required double dx, required double dy, required bool isAtTop}) {
    if (isRefreshing || !acceptsPointer(pointer)) return false;
    _activePointer ??= pointer;
    if (_lockedVertical == false) return false;

    final wasPulling = isPulling;
    if (_lockedVertical == null) {
      _totalDx += dx;
      _totalDy += dy;
      // Keep the at-top part of the first 12 dp so event granularity doesn't change the threshold.
      _pendingTopDistance = isAtTop ? math.max(0.0, _pendingTopDistance + dy) : 0.0;
      if (_totalDx * _totalDx + _totalDy * _totalDy < directionLockDistance * directionLockDistance) return false;
      _lockedVertical = _totalDy > 0 && _totalDy >= verticalSlopeRatio * _totalDx.abs();
      if (_lockedVertical == false) return false;
      dy = _pendingTopDistance;
    }
    if (_phase == PullGesturePhase.idle) {
      if (!isAtTop) return false;
      _phase = PullGesturePhase.pulling;
    }
    _distance = math.max(0.0, _distance + dy);
    _updatePullingCount(wasPulling);
    if (progress < hapticRearmProgress) _thresholdCrossed = false;
    if (_thresholdCrossed || progress < 1.0) return false;
    _thresholdCrossed = true;
    return true;
  }

  void _updatePullingCount(bool wasPulling) {
    if (wasPulling == isPulling) return;
    _pullingCount += isPulling ? 1 : -1;
    anyPulling = _pullingCount > 0;
  }

  bool finishPointer({int? pointer, bool forceProceed = false}) {
    if (!acceptsPointer(pointer)) return false;
    final shouldRefresh = !isRefreshing && (forceProceed || progress >= 1.0);
    _resetDrag();
    if (shouldRefresh) _phase = PullGesturePhase.refreshing;
    return shouldRefresh;
  }

  void cancelPointer([int? pointer]) {
    if (acceptsPointer(pointer)) _resetDrag();
  }

  void _resetDrag() {
    final wasPulling = isPulling;
    _activePointer = null;
    _lockedVertical = null;
    _totalDx = 0;
    _totalDy = 0;
    _pendingTopDistance = 0;
    _distance = 0;
    _thresholdCrossed = false;
    if (!isRefreshing) _phase = PullGesturePhase.idle;
    _updatePullingCount(wasPulling);
  }

  void endRefresh() {
    if (isRefreshing) _phase = PullGesturePhase.idle;
  }
}

/// Drives only the overlay. A value of 1 is the resting refresh position.
class PullIndicatorController extends AnimationController {
  final gesture = PullGesture();

  PullIndicatorController({required super.vsync})
    : super(
        duration: const Duration(milliseconds: 150),
        upperBound: 1.0 + PullGesture.maxOverpullDisplacement / PullGesture.triggerDistance,
      );

  void onPointerMove(PointerMoveEvent event, {required bool isAtTop}) {
    final previous = gesture.distance;
    final delta = event.localDelta;
    if (gesture.onPointerMove(pointer: event.pointer, dx: delta.dx, dy: delta.dy, isAtTop: isAtTop)) {
      HapticFeedback.mediumImpact();
    }
    if (previous != gesture.distance) value = gesture.displacement / PullGesture.triggerDistance;
  }

  bool finishPointer({int? pointer, bool forceProceed = false}) {
    final wasPulling = gesture.isPulling;
    final shouldRefresh = gesture.finishPointer(pointer: pointer, forceProceed: forceProceed);
    if (shouldRefresh || (wasPulling && !gesture.isPulling)) _settle();
    return shouldRefresh;
  }

  void cancelPointer([int? pointer]) {
    final wasPulling = gesture.isPulling;
    gesture.cancelPointer(pointer);
    if (wasPulling && !gesture.isPulling) _settle();
  }

  void endRefresh() {
    gesture.endRefresh();
    _settle();
  }

  void _settle() {
    // The spin mode can change even when the indicator is already at its target.
    notifyListeners();
    animateTo(gesture.isRefreshing ? 1.0 : 0.0, duration: duration, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    gesture.cancelPointer();
    gesture.endRefresh();
    super.dispose();
  }
}

class PullRefreshIndicatorLayer extends StatelessWidget {
  final PullIndicatorController controller;

  const PullRefreshIndicatorLayer({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final progress = controller.value;
        final refreshing = controller.gesture.isRefreshing;
        if (progress == 0 && !refreshing) return const SizedBox.shrink();
        final colors = NColorsData.of(context);
        return IgnorePointer(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: Transform.translate(
              offset: Offset(0, -40.0 + progress * PullGesture.triggerDistance),
              child: Opacity(
                opacity: refreshing ? 1.0 : (progress / 0.4).clamp(0.0, 1.0),
                child: RepaintBoundary(
                  child: RefreshProgressIndicator(
                    value: refreshing ? null : progress.clamp(0.0, 1.0) * 0.8,
                    color: colors.primary,
                    backgroundColor: Color.alphaBlend(colors.cardTheme, colors.scaffold),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class EclogaeRefresh extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  final bool enabled;

  const EclogaeRefresh({super.key, required this.onRefresh, required this.child, this.enabled = true});

  @override
  State<EclogaeRefresh> createState() => _EclogaeRefreshState();
}

class _EclogaeRefreshState extends State<EclogaeRefresh> with SingleTickerProviderStateMixin {
  late final _indicator = PullIndicatorController(vsync: this);
  bool _isAtTop = true;

  @override
  void didUpdateWidget(EclogaeRefresh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) _indicator.cancelPointer();
  }

  Future<void> _onPointerUp(PointerUpEvent event) async {
    if (!_indicator.finishPointer(pointer: event.pointer)) return;
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) _indicator.endRefresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.enabled ? (event) => _indicator.gesture.onPointerDown(event.pointer) : null,
      onPointerMove: widget.enabled ? (event) => _indicator.onPointerMove(event, isAtTop: _isAtTop) : null,
      onPointerUp: widget.enabled ? _onPointerUp : null,
      onPointerCancel: (event) => _indicator.cancelPointer(event.pointer),
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          NotificationListener<Notification>(
            onNotification: (notification) {
              final ScrollMetrics? metrics = switch (notification) {
                ScrollNotification(:final depth, :final metrics) when depth == 0 => metrics,
                ScrollMetricsNotification(:final depth, :final metrics) when depth == 0 => metrics,
                _ => null,
              };
              if (metrics != null && metrics.axis == Axis.vertical) {
                _isAtTop = metrics.pixels <= metrics.minScrollExtent + 1.0;
              }
              return false;
            },
            child: widget.child,
          ),
          Positioned(left: 0, right: 0, top: 0, child: PullRefreshIndicatorLayer(controller: _indicator)),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }
}
