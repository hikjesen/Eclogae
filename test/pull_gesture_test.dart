import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/base/pull_refresh_core.dart';

void main() {
  late PullGesture gesture;

  bool move(double dy, {double dx = 0, bool atTop = true, int pointer = 1}) =>
      gesture.onPointerMove(pointer: pointer, dx: dx, dy: dy, isAtTop: atTop);

  setUp(() => gesture = PullGesture());
  tearDown(() => gesture.cancelPointer());

  test('a 50-degree diagonal measured from vertical triggers at 80 dp of downward travel', () {
    final dx = 8 * math.tan(50 * math.pi / 180);
    expect(move(4, dx: dx / 2), isFalse);
    expect(gesture.isPulling, isFalse);
    expect(move(4, dx: dx / 2), isFalse);
    expect(gesture.isPulling, isTrue);
    expect(gesture.distance, 8);
    for (var i = 0; i < 8; i++) {
      expect(move(8, dx: dx), isFalse);
    }
    expect(move(8, dx: dx), isTrue);
    expect(gesture.distance, 80);
    expect(gesture.finishPointer(), isTrue);
    expect(gesture.distance, 0);
    expect(gesture.phase, PullGesturePhase.refreshing);
    expect(PullGesture.anyPulling, isFalse);
  });

  test('a horizontal direction lock lasts until release', () {
    expect(move(8, dx: -12), isFalse);
    expect(move(150), isFalse);
    expect(gesture.isPulling, isFalse);
    expect(PullGesture.anyPulling, isFalse);
    expect(gesture.finishPointer(), isFalse);
    expect(move(80), isTrue);
  });

  test('a vertically locked pointer can reach the top mid-drag', () {
    expect(move(30, atTop: false), isFalse);
    expect(move(70, dx: 150, atTop: false), isFalse);
    expect(gesture.distance, 0);
    expect(gesture.isPulling, isFalse);
    expect(move(79), isFalse);
    expect(gesture.distance, 79);
    expect(move(1), isTrue);
    expect(gesture.finishPointer(), isTrue);
  });

  test('threshold haptics re-arm strictly below 85 percent', () {
    expect(move(80), isTrue);
    expect(move(4), isFalse);
    expect(move(-12), isFalse);
    expect(move(12), isFalse);
    expect(move(-16), isFalse); // Exactly 0.85.
    expect(move(12), isFalse);
    expect(move(-13), isFalse);
    expect(move(13), isTrue);
    expect(move(-1), isFalse);
    expect(gesture.finishPointer(), isFalse); // Release uses current travel.
  });

  test('overpull starts at 80 dp and approaches another 30 dp exponentially', () {
    move(40);
    expect(gesture.displacement, 40);
    move(40);
    expect(gesture.displacement, 80);
    move(60);
    expect(gesture.displacement, closeTo(80 + 30 * (1 - math.exp(-1)), 1e-10));
    move(600);
    expect(gesture.displacement, inExclusiveRange(109.99, 110));
    move(-1000);
    expect(gesture.distance, 0);
    expect(gesture.isPulling, isFalse);
    expect(PullGesture.anyPulling, isFalse);
  });

  test('a second pointer cannot move, finish or cancel the first pull', () {
    gesture.onPointerDown(1);
    gesture.onPointerDown(2);
    expect(move(80, pointer: 2), isFalse);
    expect(gesture.distance, 0);
    expect(move(80), isTrue);
    expect(gesture.finishPointer(pointer: 2, forceProceed: true), isFalse);
    gesture.cancelPointer(2);
    expect(gesture.distance, 80);
    expect(PullGesture.anyPulling, isTrue);
    expect(gesture.finishPointer(pointer: 1), isTrue);
    expect(PullGesture.anyPulling, isFalse);
  });

  test('a forced refresh at zero ignores moves and further releases until it ends', () {
    expect(gesture.finishPointer(forceProceed: true), isTrue);
    gesture.onPointerDown(2);
    expect(move(100, pointer: 2), isFalse);
    expect(gesture.progress, 0);
    expect(gesture.finishPointer(forceProceed: true), isFalse);
    gesture.cancelPointer();
    expect(gesture.isRefreshing, isTrue);
    gesture.endRefresh();
    expect(gesture.phase, PullGesturePhase.idle);
    expect(move(80), isTrue);
    expect(gesture.finishPointer(), isTrue);
  });

  test('cancelling one of two pulling surfaces preserves the shared flag', () {
    final other = PullGesture();
    addTearDown(other.cancelPointer);
    move(20);
    other.onPointerMove(pointer: 2, dx: 0, dy: 20, isAtTop: true);
    gesture.cancelPointer();
    expect(gesture.isPulling, isFalse);
    expect(PullGesture.anyPulling, isTrue);
    other.cancelPointer();
    expect(PullGesture.anyPulling, isFalse);
  });
}
