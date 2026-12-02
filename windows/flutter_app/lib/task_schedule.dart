import 'dart:convert';
import 'dart:math' as math;

import 'workspace.dart';

final _foundationEpoch = DateTime.utc(2001).millisecondsSinceEpoch;

Object? _decode(Object? value) {
  if (value is! String) return null;
  try {
    return jsonDecode(utf8.decode(base64Decode(value)));
  } on FormatException {
    return null;
  }
}

String _encode(Object value) => base64Encode(utf8.encode(jsonEncode(value)));

List<RecordData> taskReminders(RecordData task) {
  final value = _decode(task['reminderData']);
  return value is List ? value.whereType<RecordData>().toList() : [];
}

String? taskFrequency(RecordData task) {
  final rule = _decode(task['recurrenceData']);
  return rule is RecordData ? string(rule, 'frequency') : null;
}

enum SeriesScope { occurrence, future, entire }

Iterable<RecordData> seriesMembers(
  Iterable<RecordData> tasks,
  RecordData original,
  SeriesScope scope,
) sync* {
  final id = original['recurrenceSeriesID'];
  final start = (original['recurrenceSequence'] as num?) ?? 0;
  for (final row in tasks) {
    if (row['id'] == original['id'] ||
        (id != null &&
            row['recurrenceSeriesID'] == id &&
            active(row) &&
            (scope == SeriesScope.entire ||
                (scope == SeriesScope.future &&
                    ((row['recurrenceSequence'] as num?) ?? 0) >= start)))) {
      yield row;
    }
  }
}

List<RecordData> editSeries(
  Iterable<RecordData> tasks,
  RecordData original,
  RecordData edited,
  SeriesScope scope,
) {
  if (scope == SeriesScope.occurrence) return [edited];
  final properties = [
    for (final field in [
      'title',
      'subject',
      'typeRawValue',
      'customTypeName',
      'importance',
      'detail',
      'notes',
    ])
      if (original[field] != edited[field]) field,
  ];
  return [
    for (final row in seriesMembers(tasks, original, scope))
      if (row['id'] == original['id'])
        edited
      else
        {
          ...row,
          for (final field in properties) field: edited[field],
          if (row['isCompleted'] != true)
            for (final field in ['deadline', 'plannedDate'])
              ..._shiftSchedule(row, original, edited, field),
        },
  ];
}

RecordData _shiftSchedule(
  RecordData row,
  RecordData original,
  RecordData edited,
  String field,
) {
  final dayField = field == 'deadline'
      ? 'deadlineDayIdentifier'
      : 'plannedDayIdentifier';
  if (original[field] == edited[field] &&
      original[dayField] == edited[dayField]) {
    return {};
  }
  final next = taskDate(edited, field);
  if (next == null) {
    return {
      field: null,
      dayField: null,
      if (field == 'deadline') 'hasDeadline': false,
    };
  }
  final occurrenceDay = taskDate(row, 'deadline') ?? taskDate(row, field);
  final baseDay = taskDate(original, 'deadline') ?? taskDate(original, field);
  final current = taskDate(row, field);
  final previous = taskDate(original, field);
  DateTime utcDay(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);
  final targetDay = current != null && previous != null
      ? shiftDay(current, utcDay(next).difference(utcDay(previous)).inDays)
      : occurrenceDay != null && baseDay != null
      ? shiftDay(next, utcDay(occurrenceDay).difference(utcDay(baseDay)).inDays)
      : null;
  if (targetDay == null) return {};
  final value = DateTime.tryParse(string(edited, field))?.toLocal() ?? next;
  return {
    field: iso(
      DateTime(
        targetDay.year,
        targetDay.month,
        targetDay.day,
        value.hour,
        value.minute,
      ),
    ),
    dayField: dayId(targetDay),
    if (field == 'deadline') 'hasDeadline': true,
  };
}

String? encodeReminders(List<RecordData> reminders) =>
    reminders.isEmpty ? null : _encode(reminders);

RecordData customReminder(DateTime date) => {
  'id': uuid(),
  'timing': {
    'custom': {'_0': (date.millisecondsSinceEpoch - _foundationEpoch) / 1000},
  },
  'hour': date.hour,
  'minute': date.minute,
};

DateTime? reminderDate(RecordData task, RecordData reminder) {
  final timing = reminder['timing'];
  if (timing is! RecordData || timing.length != 1) return null;
  final entry = timing.entries.single;
  final value = entry.value is RecordData
      ? (entry.value as RecordData)['_0']
      : null;
  if (entry.key == 'custom' &&
      value is num &&
      value.isFinite &&
      value.abs() < 1e12) {
    return DateTime.fromMillisecondsSinceEpoch(
      _foundationEpoch + (value * 1000).round(),
    );
  }
  if (task['hasDeadline'] != true) return null;
  final due = taskDate(task, 'deadline');
  final hour = reminder['hour'], minute = reminder['minute'];
  if (due == null ||
      hour is! int ||
      hour < 0 ||
      hour > 23 ||
      minute is! int ||
      minute < 0 ||
      minute > 59) {
    return null;
  }
  final offset = switch (entry.key) {
    'atDeadline' => 0,
    'daysBefore' when value is int && value >= 0 && value <= 36500 => -value,
    'daysAfter' when value is int && value >= 0 && value <= 36500 => value,
    _ => null,
  };
  return offset == null
      ? null
      : DateTime(due.year, due.month, due.day + offset, hour, minute);
}

/// Finite series use the same on-disk rule and materialized records as Apple.
List<RecordData> createTaskSeries(
  RecordData seed,
  String frequency,
  int count,
) {
  final due = taskDate(seed, 'deadline');
  if (due == null ||
      !const {'daily', 'weekly', 'biweekly', 'monthly'}.contains(frequency) ||
      count < 2 ||
      count > 52 ||
      seed['recurrenceSeriesID'] != null ||
      seed['externalIdentifier'] != null) {
    throw ArgumentError('Invalid new recurring task.');
  }
  final dates = [
    for (var i = 0; i < count; i++)
      switch (frequency) {
        'monthly' => DateTime(
          due.year,
          due.month + i,
          math.min(due.day, DateTime(due.year, due.month + i + 1, 0).day),
        ),
        'biweekly' => shiftDay(due, i * 14),
        'weekly' => shiftDay(due, i * 7),
        _ => shiftDay(due, i),
      },
  ];
  final series = uuid();
  final rule = _encode({
    'frequency': frequency,
    'interval': 1,
    'customUnit': 'week',
    'weekdays': <int>[],
    'end': {
      'afterCount': {'_0': count},
    },
  });
  final dueTime = DateTime.tryParse(string(seed, 'deadline'))?.toLocal() ?? due;
  final planTime = DateTime.tryParse(string(seed, 'plannedDate'))?.toLocal();
  final planDay = taskDate(seed, 'plannedDate');
  final planOffset = planDay == null
      ? null
      : DateTime.utc(
          planDay.year,
          planDay.month,
          planDay.day,
        ).difference(DateTime.utc(due.year, due.month, due.day)).inDays;
  final reminders = taskReminders(seed)
      .where(
        (r) =>
            r['timing'] is RecordData &&
            !(r['timing'] as RecordData).containsKey('custom'),
      )
      .toList();
  return [
    for (final (i, date) in dates.indexed)
      {
        ...seed,
        if (i > 0) ...{
          'id': uuid(),
          'isCompleted': false,
          'completedDate': null,
          'percentageProgress': 0.0,
          'stageName': 'Not Started',
          'reminderData': encodeReminders(reminders),
          if (seed['subtasks'] is List)
            'subtasks': [
              for (final step in records(seed, 'subtasks'))
                {...step, 'id': uuid(), 'isCompleted': false},
            ],
          if (planOffset != null) ...{
            'plannedDate': iso(
              DateTime(
                date.year,
                date.month,
                date.day + planOffset,
                planTime?.hour ?? 12,
                planTime?.minute ?? 0,
              ),
            ),
            'plannedDayIdentifier': dayId(shiftDay(date, planOffset)),
          },
        },
        'deadline': iso(
          DateTime(
            date.year,
            date.month,
            date.day,
            dueTime.hour,
            dueTime.minute,
          ),
        ),
        'deadlineDayIdentifier': dayId(date),
        'recurrenceSeriesID': series,
        'recurrenceSequence': i,
        'recurrenceOccurrenceDate': iso(
          DateTime(
            date.year,
            date.month,
            date.day,
            dueTime.hour,
            dueTime.minute,
          ),
        ),
        'recurrenceData': rule,
      },
  ];
}
