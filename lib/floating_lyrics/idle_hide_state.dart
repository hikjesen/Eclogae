enum IdleTimerAction { none, start, cancel }

class IdleHideState {
  bool idleHidden = false;
  int? lastNonEmptyLineIndex;
  bool active = false;

  IdleTimerAction syncActive(bool active) {
    if (this.active == active && (active || !idleHidden)) return IdleTimerAction.none;
    this.active = active;
    idleHidden = false;
    return active ? IdleTimerAction.start : IdleTimerAction.cancel;
  }

  IdleTimerAction onLyricsLoaded() {
    lastNonEmptyLineIndex = null;
    idleHidden = false;
    return active ? IdleTimerAction.start : IdleTimerAction.cancel;
  }

  IdleTimerAction onResolvedLineIndex(int? nonEmptyLineIndex) {
    if (nonEmptyLineIndex == null || nonEmptyLineIndex == lastNonEmptyLineIndex) return IdleTimerAction.none;
    lastNonEmptyLineIndex = nonEmptyLineIndex;
    idleHidden = false;
    return active ? IdleTimerAction.start : IdleTimerAction.none;
  }

  IdleTimerAction onPlaybackResumed() {
    idleHidden = false;
    return active ? IdleTimerAction.start : IdleTimerAction.none;
  }

  IdleTimerAction onScreenOff() => IdleTimerAction.cancel;

  IdleTimerAction onScreenOn() => active && !idleHidden ? IdleTimerAction.start : IdleTimerAction.cancel;

  IdleTimerAction onTimeout() {
    if (active) idleHidden = true;
    return IdleTimerAction.none;
  }

  IdleTimerAction onDurationChanged() => active && !idleHidden ? IdleTimerAction.start : IdleTimerAction.none;
}
