bool isSameLocalDate(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

bool restoreSlotMatchesDuration(int slotMinutes, int durationMs) =>
    slotMinutes == 0 || (slotMinutes > 0 && durationMs >= slotMinutes * 60 * 1000);

bool shouldRestoreLastPosition({
  required int lastPositionMs,
  required int? lastPositionUpdatedAtMs,
  required int durationMs,
  required int todaySlotMinutes,
  required int permanentSlotMinutes,
  required DateTime now,
}) {
  if (lastPositionMs <= 0) return false;
  final isToday = lastPositionUpdatedAtMs != null && isSameLocalDate(DateTime.fromMillisecondsSinceEpoch(lastPositionUpdatedAtMs), now);
  return (isToday && restoreSlotMatchesDuration(todaySlotMinutes, durationMs)) || restoreSlotMatchesDuration(permanentSlotMinutes, durationMs);
}
