const _schedulePrefix = 'frequency_';

/// The fields of [current] a PATCH has to send to change a bill that has
/// [initial]. The server only understands a schedule as a whole, and a new
/// kind makes it read the schedule again, so either sends all of it.
Map<String, Object?> recurringChanges({
  required Map<String, Object?> initial,
  required Map<String, Object?> current,
}) {
  bool isChanged(String field) => current[field] != initial[field];
  bool isSchedule(String field) => field.startsWith(_schedulePrefix);

  final sendsSchedule =
      isChanged('bill_type') || current.keys.where(isSchedule).any(isChanged);

  return {
    for (final MapEntry(key: field, value: entered) in current.entries)
      if (isSchedule(field) ? sendsSchedule : isChanged(field)) field: entered,
  };
}
