import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import 'rainy_glass.dart';

typedef RecordData = Map<String, dynamic>;
const sections = ['tasks', 'courses', 'units', 'topics', 'assessments'];
const schoolSections = ['messages', 'schedule', 'attendance'];

DateTime dayOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);
DateTime shiftDay(DateTime value, int offset) =>
    DateTime(value.year, value.month, value.day + offset);
String dayId(DateTime value) => dayOnly(value).toIso8601String().split('T')[0];
String iso(DateTime value) =>
    '${value.toUtc().toIso8601String().split('.')[0]}Z';
String string(RecordData row, String key, [String fallback = '']) =>
    row[key] is String ? row[key] as String : fallback;
List<RecordData> records(RecordData value, String key) =>
    (value[key] as List? ?? []).whereType<RecordData>().toList(growable: true);
DateTime? taskDate(RecordData task, String field) =>
    DateTime.tryParse(
      string(
        task,
        field == 'plannedDate'
            ? 'plannedDayIdentifier'
            : '${field}DayIdentifier',
      ),
    ) ??
    DateTime.tryParse(string(task, field))?.toLocal();
DateTime? planned(RecordData task) =>
    taskDate(task, 'plannedDate') ?? taskDate(task, 'deadline');
bool active(RecordData task) =>
    task['deletedDate'] == null && task['archivedDate'] == null;

String uuid() {
  final rng = Random.secure();
  final bytes = List.generate(16, (_) => rng.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

RecordData newTask() => {
  'id': uuid(),
  'title': '',
  'subject': '',
  'typeRawValue': 'assignment',
  'hasDeadline': false,
  'tracksProgress': true,
  'progressKindRawValue': 'percentage',
  'percentageProgress': 0.0,
  'stageName': 'Not Started',
  'notes': '',
  'detail': '',
  'createdDate': iso(DateTime.now()),
  'isCompleted': false,
  'isPinned': false,
  'importance': 1,
  'needsRemoteReview': false,
  'recurrenceSequence': 0,
};

class Workspace {
  final Directory folder;
  RecordData data, preferences;
  Future<void> _workspaceWrite = Future<void>.value();
  Workspace(this.folder, this.data, this.preferences);
  List<RecordData> get tasks => records(data, 'tasks');
  String get language => string(preferences, 'language', 'system');
  String get theme => string(preferences, 'theme', 'system');
  static RecordData emptyBackup() => {
    'version': 9,
    'exportedAt': iso(DateTime.now()),
    for (final section in sections) section: <RecordData>[],
  };
  static Future<Workspace> open({Directory? directory}) async {
    Directory folder;
    if (directory != null) {
      folder = directory;
    } else if (Platform.isAndroid) {
      String? androidFiles;
      try {
        androidFiles = await const MethodChannel(
          'planora/android',
        ).invokeMethod<String>('getFilesDir');
      } on MissingPluginException {
        androidFiles = null;
      } on PlatformException {
        androidFiles = null;
      }
      final root = (androidFiles != null && androidFiles.trim().isNotEmpty)
          ? androidFiles
          : Directory.systemTemp.path;
      folder = Directory('$root/PlanoraData');
    } else {
      final base = Platform.isWindows
          ? Platform.environment['LOCALAPPDATA'] ??
                Platform.environment['USERPROFILE']
          : Platform.environment['HOME'];
      if (base == null) {
        throw StateError('The home directory could not be located.');
      }
      folder = Directory(
        Platform.isWindows
            ? '$base/Planora/Data'
            : '$base/Library/Application Support/PlanoraFlutter',
      );
    }
    Future<RecordData> read(String file, RecordData fallback) async {
      final f = File('${folder.path}/$file');
      if (await f.exists()) {
        return jsonDecode(await f.readAsString()) as RecordData;
      }
      final prior = File('${f.path}.previous');
      return await prior.exists()
          ? jsonDecode(await prior.readAsString()) as RecordData
          : fallback;
    }

    return Workspace(
      folder,
      await read('workspace.json', emptyBackup()),
      await read('preferences.json', {}),
    );
  }

  Future<void> _write(String name, RecordData content) async {
    await folder.create(recursive: true);
    final file = File('${folder.path}/$name');
    final temporary = File('${file.path}.${uuid()}.tmp');
    final previous = File('${file.path}.previous');
    await temporary.writeAsString(jsonEncode(content), flush: true);
    try {
      if (await file.exists()) await file.copy(previous.path);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<void> _mutate(RecordData Function() change, {bool backup = false}) {
    final write = _workspaceWrite.then((_) async {
      final replacement = change();
      if (backup) await _write('Import-Recovery.json', data);
      await _write('workspace.json', replacement);
      data = replacement;
    });
    _workspaceWrite = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return write;
  }

  Future<void> updateTask(RecordData task) => updateTasks([task]);

  Future<void> syncManageBacTasks(List<RecordData> imports) => _mutate(() {
    final next = tasks;
    final byKey = <String, int>{
      for (var i = 0; i < next.length; i++)
        if (next[i]['externalSourceRawValue'] == 'manageBac')
          'id:${next[i]['externalIdentifier']}': i,
      for (var i = 0; i < next.length; i++)
        if (next[i]['externalSourceRawValue'] == 'manageBac' &&
            next[i]['externalURLString'] != null)
          'url:${next[i]['externalURLString']}': i,
    };
    for (final row in imports) {
      final index =
          byKey['id:${row['externalIdentifier']}'] ??
          byKey['url:${row['externalURLString']}'];
      if (index == null) {
        next.add({...newTask(), ...row});
      } else {
        final old = next[index];
        next[index] = {
          ...old,
          ...row,
          'externalIdentifier':
              old['externalIdentifier'] ?? row['externalIdentifier'],
          if (string(row, 'subject').isEmpty) 'subject': old['subject'],
        };
      }
    }
    return {...data, 'tasks': next};
  });

  Future<({int imported, int updated})> syncManageBacSnapshot({
    required String schoolHost,
    required List<RecordData> courses,
    required List<RecordData> units,
    required List<RecordData> tasks,
    List<RecordData>? messages,
    List<RecordData>? schedule,
    RecordData? attendanceOverview,
    required String syncMode,
    List<String> skippedItems = const [],
  }) async {
    var importedCount = 0;
    var updatedCount = 0;

    final existingCourseByRemote = <String, RecordData>{
      for (final c in records(data, 'courses'))
        if (string(c, 'remoteIdentifier').isNotEmpty)
          string(c, 'remoteIdentifier'): c,
    };
    final courseIdMap = <String, String>{};
    final mergedCourses = <RecordData>[
      for (final c in records(data, 'courses'))
        if (string(c, 'externalSourceRawValue') != 'manageBac') c,
    ];

    for (final raw in courses) {
      final remoteId = string(raw, 'remoteIdentifier');
      final prev = existingCourseByRemote[remoteId];
      final localId = prev != null ? string(prev, 'id', uuid()) : uuid();
      courseIdMap[remoteId] = localId;
      final name = string(raw, 'name', 'Course');
      final teachers = (raw['teacherNames'] as List? ?? [])
          .whereType<String>()
          .toList();
      mergedCourses.add({
        ...?prev,
        'id': localId,
        'remoteIdentifier': remoteId,
        'displayName': prev != null
            ? string(prev, 'displayName', name)
            : name,
        'originalName': name,
        'canonicalSubject': name,
        'teacherNames': teachers,
        if (raw['detailURL'] != null) 'detailURL': raw['detailURL'],
        if (raw['programmeText'] != null) 'programmeText': raw['programmeText'],
        'externalSourceRawValue': 'manageBac',
        'isArchived': false,
      });
    }

    final mergedUnits = <RecordData>[
      for (final u in records(data, 'units'))
        if (string(u, 'externalSourceRawValue') != 'manageBac') u,
    ];
    for (final raw in units) {
      final courseRemoteId = string(raw, 'courseIdentifier');
      final localCourseId = courseIdMap[courseRemoteId];
      if (localCourseId == null) continue;
      mergedUnits.add({
        'id': uuid(),
        'courseID': localCourseId,
        'courseIdentifier': courseRemoteId,
        'remoteIdentifier': string(raw, 'remoteIdentifier'),
        'title': string(raw, 'title'),
        if (raw['detailURL'] != null) 'detailURL': raw['detailURL'],
        if (raw['officialProgress'] != null)
          'officialProgress': raw['officialProgress'],
        'externalSourceRawValue': 'manageBac',
        'isArchived': false,
      });
    }

    final courseTitleById = <String, String>{
      for (final raw in courses)
        string(raw, 'remoteIdentifier'): string(raw, 'name'),
    };
    final nextTasks = this.tasks;
    final byKey = <String, int>{
      for (var i = 0; i < nextTasks.length; i++)
        if (nextTasks[i]['externalSourceRawValue'] == 'manageBac') ...{
          if (string(nextTasks[i], 'externalIdentifier').isNotEmpty)
            'id:${nextTasks[i]['externalIdentifier']}': i,
          if (string(nextTasks[i], 'remoteIdentifier').isNotEmpty)
            'rid:${nextTasks[i]['remoteIdentifier']}': i,
          if (nextTasks[i]['externalURLString'] != null)
            'url:${nextTasks[i]['externalURLString']}': i,
        },
    };

    for (final raw in tasks) {
      final rid = string(raw, 'remoteIdentifier');
      final cid = string(raw, 'courseIdentifier');
      final idx =
          byKey['id:${raw['externalIdentifier']}'] ??
          (rid.isNotEmpty ? byKey['rid:$rid'] : null) ??
          byKey['url:${raw['externalURLString']}'];
      final enriched = <String, dynamic>{
        ...raw,
        if (cid.isNotEmpty && courseIdMap[cid] != null)
          'courseID': courseIdMap[cid],
        if (string(raw, 'subject').isEmpty && cid.isNotEmpty)
          'subject': courseTitleById[cid] ?? '',
      };
      if (idx == null) {
        nextTasks.add({...newTask(), ...enriched});
        importedCount++;
      } else {
        final old = nextTasks[idx];
        nextTasks[idx] = {
          ...old,
          ...enriched,
          'externalIdentifier':
              old['externalIdentifier'] ?? enriched['externalIdentifier'],
          if (string(enriched, 'subject').isEmpty) 'subject': old['subject'],
          if (string(enriched, 'remoteInstructions').isEmpty &&
              string(old, 'remoteInstructions').isNotEmpty)
            'remoteInstructions': old['remoteInstructions'],
        };
        updatedCount++;
      }
    }

    await _mutate(() {
      final updated = <String, dynamic>{
        ...data,
        'courses': mergedCourses,
        'units': mergedUnits,
        'tasks': nextTasks,
      };
      if (messages != null) {
        updated['messages'] = [
          for (final m in messages)
            {
              'id': uuid(),
              'externalSourceRawValue': 'manageBac',
              if (string(m, 'remoteIdentifier').isNotEmpty &&
                  string(m, 'externalIdentifier').isEmpty)
                'externalIdentifier':
                    'managebac:$schoolHost:notification:${string(m, 'remoteIdentifier')}',
              ...m,
            },
        ];
      }
      if (schedule != null) {
        final syncedStamp = iso(DateTime.now());
        updated['schedule'] = [
          for (final s in schedule)
            {
              'id': uuid(),
              'courseID': courseIdMap[string(s, 'courseIdentifier')],
              'lastSyncDate': syncedStamp,
              ...s,
            },
        ];
      }
      if (attendanceOverview != null) {
        final p = (attendanceOverview['present'] as num?)?.toInt() ??
            (attendanceOverview['presentCount'] as num?)?.toInt() ?? 0;
        final l = (attendanceOverview['late'] as num?)?.toInt() ??
            (attendanceOverview['lateCount'] as num?)?.toInt() ?? 0;
        final a = (attendanceOverview['absent'] as num?)?.toInt() ??
            (attendanceOverview['absentCount'] as num?)?.toInt() ?? 0;
        final u = (attendanceOverview['unrecorded'] as num?)?.toInt() ?? 0;
        final rec = p + l + a;
        final rate = (attendanceOverview['attendanceRate'] as num?)?.toDouble() ??
            (rec > 0 ? ((p + l) * 100.0 / rec) : null);
        final summary = string(attendanceOverview, 'summary').isNotEmpty
            ? string(attendanceOverview, 'summary')
            : '${rate != null ? "Attendance ${rate.round()}% · " : ""}Present $p · Late $l · Absent $a';
        updated['attendance'] = [
          {
            'id': uuid(),
            'title': 'Weekly Class Attendance',
            'present': p,
            'late': l,
            'absent': a,
            'unrecorded': u,
            'attendanceRate': rate,
            'summary': summary,
            ...attendanceOverview,
          },
        ];
      }
      return updated;
    });

    final prevSignatures =
        (preferences['rainyGradeSignatures'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), v),
        ) ??
        const <String, dynamic>{};
    final hasBaseline = preferences['rainyGradeBaselineSeededV2'] == true;
    final lowGradeEval = LowGradeDetector.evaluateUpdate(
      tasks: [
        for (final raw in tasks)
          {
            ...raw,
            if (string(raw, 'subject').isEmpty &&
                string(raw, 'courseIdentifier').isNotEmpty)
              'subject': courseTitleById[string(raw, 'courseIdentifier')] ?? '',
          },
      ],
      previousSignatures: prevSignatures,
      hasBaseline: hasBaseline,
    );
    final todayKey = RainyGlassState.dayKey();
    final existingAutoDate = preferences['rainyAutoDate']?.toString() ?? '';
    final existingAutoInt = preferences['rainyAutoIntensity']?.toString() ?? '';
    final detection = lowGradeEval.detection;

    final nowStamp =
        '${DateTime.now().month}/${DateTime.now().day} ${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}';
    await savePrefs({
      'manageBacSchool': schoolHost,
      'manageBacLastSync': nowStamp,
      if (syncMode == 'full') 'manageBacLastFullSync': nowStamp,
      'manageBacLastSyncMode': syncMode,
      'manageBacCourseCount': courses.length,
      'manageBacTaskCount': tasks.length,
      'manageBacSkippedItems': skippedItems,
      'rainyGradeSignatures': lowGradeEval.nextSignatures,
      'rainyGradeBaselineSeededV2': true,
      if (detection != null) ...{
        'rainyAutoDate': todayKey,
        'rainyAutoSubject': detection.subject,
        'rainyAutoScore': detection.scoreDisplay,
        if (detection.intensity == RainIntensity.heavy ||
            existingAutoDate != todayKey ||
            existingAutoInt.isEmpty)
          'rainyAutoIntensity': detection.intensity.wire,
      },
    });

    return (imported: importedCount, updated: updatedCount);
  }

  Future<void> disconnectManageBac() async {
    await savePrefs({
      'manageBacSchool': '',
      'manageBacLastSync': '',
      'manageBacLastFullSync': '',
      'manageBacLastSyncMode': 'quick',
      'manageBacCourseCount': 0,
      'manageBacTaskCount': 0,
      'manageBacSkippedItems': <String>[],
    });
  }

  Future<void> deleteTasksPermanently(Iterable<Object?> ids) {
    final targetIds = ids.toSet();
    if (targetIds.isEmpty) return Future<void>.value();
    return _mutate(() {
      final remaining = tasks
          .where((r) => !targetIds.contains(r['id']))
          .toList();
      return {...data, 'tasks': remaining};
    });
  }

  Future<void> updateTasks(List<RecordData> edits) => _mutate(() {
    final next = {for (final row in tasks) row['id']: row};
    for (final task in edits) {
      next[task['id']] = task;
    }
    return {...data, 'tasks': next.values.toList()};
  });

  Future<void> saveAssessment(RecordData row) => _mutate(() {
    final next = {
      for (final item in records(data, 'assessments')) item['id']: item,
      row['id']: row,
    };
    return {...data, 'assessments': next.values.toList()};
  });

  Future<void> deleteAssessment(Object? id) => _mutate(() {
    final list = records(data, 'assessments')
        .where((item) => item['id'] != id)
        .toList();
    return {...data, 'assessments': list};
  });

  static String messageId(RecordData row) => string(
    row,
    'externalIdentifier',
    string(row, 'remoteIdentifier', string(row, 'id')),
  );

  Set<String> get localMessageReadIds => records(
    data,
    'localMessageReads',
  ).map((row) => string(row, 'id')).toSet();

  bool messageUnread(RecordData row, {Set<String>? readIds}) =>
      row['isUnread'] == true &&
      row['locallyReadAt'] == null &&
      !(readIds ?? localMessageReadIds).contains(messageId(row));

  Future<void> markMessagesRead(List<RecordData> rows) => _mutate(() {
    final reads = {
      for (final row in records(data, 'localMessageReads'))
        string(row, 'id'): row,
    };
    final stamp = iso(DateTime.now());
    for (final row in rows) {
      final id = messageId(row);
      if (id.isNotEmpty) {
        reads.putIfAbsent(id, () => {'id': id, 'readAt': stamp});
      }
    }
    return {...data, 'localMessageReads': reads.values.toList()};
  });

  Future<void> savePrefs(RecordData patch) async {
    final next = {...preferences, ...patch};
    await _write('preferences.json', next);
    preferences = next;
  }

  String export() => const JsonEncoder.withIndent(
    '  ',
  ).convert({...data, 'exportedAt': iso(DateTime.now())});

  static String exportSelectedBackup(Iterable<RecordData> selectedTasks) =>
      const JsonEncoder.withIndent('  ').convert({
        'version': 9,
        'exportedAt': iso(DateTime.now()),
        'tasks': selectedTasks.toList(),
        'courses': <RecordData>[],
        'units': <RecordData>[],
        'topics': <RecordData>[],
        'assessments': <RecordData>[],
      });

  static String buildTaskMarkdown(RecordData task, {bool chinese = true}) {
    final title = string(task, 'title', chinese ? '未命名任务' : 'Untitled Task');
    final buf = StringBuffer('# $title\n\n');
    void addMeta(String enLabel, String zhLabel, String value) {
      if (value.trim().isEmpty) return;
      buf.writeln('- **${chinese ? zhLabel : enLabel}**: ${value.trim()}');
    }

    addMeta('Subject', '科目', string(task, 'subject'));
    addMeta('Type', '类型', string(task, 'typeRawValue', 'assignment'));
    final importance = (task['importance'] as num? ?? 1).toInt().clamp(0, 2);
    final priorityText = chinese
        ? ['低', '中', '高'][importance]
        : ['Low', 'Medium', 'High'][importance];
    addMeta('Priority', '优先级', priorityText);

    final deadline = taskDate(task, 'deadline');
    if (deadline != null) {
      addMeta(
        'Deadline (DDL)',
        '截止时间 (DDL)',
        '${dayId(deadline)} ${deadline.hour.toString().padLeft(2, '0')}:${deadline.minute.toString().padLeft(2, '0')}',
      );
    }
    final plan = taskDate(task, 'plannedDate');
    if (plan != null) {
      addMeta('Planned Date', '计划日期', dayId(plan));
    }
    final pct = ((task['percentageProgress'] as num? ?? 0) * 100)
        .round()
        .clamp(0, 100);
    final status = task['isCompleted'] == true
        ? (chinese ? '已完成' : 'Completed')
        : (chinese ? '进行中 ($pct%)' : 'Active ($pct%)');
    addMeta('Status', '状态', status);

    final grade = string(task, 'remoteGradeText');
    if (grade.isNotEmpty) {
      addMeta('ManageBac Result', 'ManageBac 成绩', grade);
    }

    for (final section in [
      ('detail', 'Task Description', '任务详情'),
      ('remoteInstructions', 'Teacher Instructions', '老师原文 / 任务要求'),
      ('examScope', 'Exam Scope', '考试范围'),
      ('notes', 'Notes', '个人笔记'),
    ]) {
      final body = string(task, section.$1).trim();
      if (body.isNotEmpty) {
        buf.writeln('\n## ${chinese ? section.$3 : section.$2}\n\n$body');
      }
    }
    return buf.toString();
  }
  static RecordData decodeBackup(String text) {
    final value = jsonDecode(text) as RecordData;
    if (value['version'] != 9 ||
        DateTime.tryParse(string(value, 'exportedAt')) == null) {
      throw const FormatException('Expected Planora JSON v9.');
    }
    final pattern = RegExp(
      r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
      caseSensitive: false,
    );
    for (final section in sections) {
      final rows =
          value[section] ??
          (section == 'topics' || section == 'assessments'
              ? <RecordData>[]
              : null);
      if (rows is! List) throw FormatException('Invalid collection: $section');
      final ids = <String>{};
      for (final row in rows) {
        if (row is! RecordData ||
            !pattern.hasMatch(string(row, 'id')) ||
            !ids.add(string(row, 'id').toLowerCase()) ||
            (section == 'tasks' &&
                (string(row, 'title').trim().isEmpty ||
                    DateTime.tryParse(string(row, 'createdDate')) == null))) {
          throw FormatException('Invalid or duplicate $section record.');
        }
      }
    }
    for (final section in [
      ...schoolSections,
      'localMessageReads',
    ].where(value.containsKey)) {
      final rows = value[section];
      final identities = <String>{};
      if (rows is! List ||
          rows.any(
            (row) =>
                row is! RecordData ||
                messageId(row).isEmpty ||
                !identities.add(messageId(row)) ||
                (section == 'localMessageReads' &&
                    (row['id'] != messageId(row) ||
                        DateTime.tryParse(string(row, 'readAt')) == null)),
          )) {
        throw FormatException('Invalid or duplicate $section record.');
      }
    }
    return value;
  }

  Future<void> merge(RecordData source) =>
      mergeWithStrategy(source, strategy: 'skip');

  Future<void> mergeWithStrategy(
    RecordData source, {
    String strategy = 'skip', // 'skip' | 'overwrite' | 'as_new'
  }) => _mutate(() {
    final next = {...data};
    for (final section in sections) {
      final existing = records(data, section);
      final incoming = records(source, section);
      if (strategy == 'as_new') {
        final clones = <RecordData>[
          for (final row in incoming) {...row, 'id': uuid()},
        ];
        next[section] = [...existing, ...clones];
      } else if (strategy == 'overwrite') {
        final byId = <String, RecordData>{
          for (final row in existing) string(row, 'id').toLowerCase(): row,
        };
        for (final row in incoming) {
          byId[string(row, 'id').toLowerCase()] = row;
        }
        next[section] = byId.values.toList();
      } else {
        final ids = existing
            .map((row) => string(row, 'id').toLowerCase())
            .toSet();
        next[section] = [
          ...existing,
          ...incoming.where((row) => ids.add(string(row, 'id').toLowerCase())),
        ];
      }
    }
    for (final section in schoolSections.where(source.containsKey)) {
      final byIdentity = {
        for (final row in records(data, section)) messageId(row): row,
        for (final row in records(source, section)) messageId(row): row,
      };
      next[section] = byIdentity.values.toList();
    }
    if (source.containsKey('localMessageReads')) {
      next['localMessageReads'] = {
        for (final row in records(source, 'localMessageReads')) row['id']: row,
        for (final row in records(data, 'localMessageReads')) row['id']: row,
      }.values.toList();
    }
    return next;
  }, backup: true);

  bool get hasImportRecovery =>
      File('${folder.path}/Import-Recovery.json').existsSync();

  Future<int> restoreImportRecovery() async {
    final recoveryFile = File('${folder.path}/Import-Recovery.json');
    if (!await recoveryFile.exists()) return 0;
    final restored = jsonDecode(await recoveryFile.readAsString()) as RecordData;
    await _mutate(() => restored);
    return records(restored, 'tasks').length;
  }

  int priority(RecordData task, DateTime now) {
    if ((preferences['priorityMode'] ?? preferences['priority']) == 'manual') {
      return (task['importance'] as num? ?? 1).toInt().clamp(0, 2);
    }
    final due = taskDate(task, 'deadline');
    if (due == null) return 0;
    final when = DateTime.utc(due.year, due.month, due.day);
    final today = DateTime.utc(now.year, now.month, now.day);
    final days = when.difference(today).inDays;
    return days <= 4 ||
            (days <= 10 && (task['estimatedMinutes'] as num? ?? 0) >= 180)
        ? 2
        : days <= 10
        ? 1
        : 0;
  }

  List<(String label, String detail)> priorityBreakdown(
    RecordData task,
    DateTime now, {
    bool chinese = true,
  }) {
    final modeManual =
        (preferences['priorityMode'] ?? preferences['priority']) == 'manual';
    final due = taskDate(task, 'deadline');
    final minutes = (task['estimatedMinutes'] as num? ?? 0).toInt();
    final importance = (task['importance'] as num? ?? 1).toInt().clamp(0, 2);
    final levelNames = chinese ? ['低', '中', '高'] : ['Low', 'Medium', 'High'];
    final items = <(String, String)>[];

    if (modeManual) {
      items.add((
        chinese ? '评估模式' : 'Priority Mode',
        chinese ? '手动固定 · ${levelNames[importance]}' : 'Manual · ${levelNames[importance]}',
      ));
    } else {
      items.add((
        chinese ? '评估模式' : 'Priority Mode',
        chinese ? '自动规则 + 本地规则引擎' : 'Automatic Rule Assessment',
      ));
    }
    if (due != null) {
      final when = DateTime.utc(due.year, due.month, due.day);
      final today = DateTime.utc(now.year, now.month, now.day);
      final days = when.difference(today).inDays;
      items.add((
        chinese ? '截止距今' : 'Deadline Window',
        days < 0
            ? (chinese ? '已逾期 ${-days} 天' : '${-days}d overdue')
            : days == 0
            ? (chinese ? '今天截止' : 'Due today')
            : (chinese ? '$days 天后截止' : 'Due in ${days}d'),
      ));
    } else {
      items.add((
        chinese ? '截止日期' : 'Deadline',
        chinese ? '未设置硬性 DDL' : 'No hard deadline set',
      ));
    }
    if (minutes > 0) {
      items.add((
        chinese ? '预计投入' : 'Estimated Effort',
        chinese ? '$minutes 分钟' : '$minutes min',
      ));
    }
    final progressPct =
        (((task['percentageProgress'] as num? ?? 0) * 100).round()).clamp(0, 100);
    items.add((
      chinese ? '当前完成度' : 'Progress',
      '$progressPct%',
    ));
    items.add((
      chinese ? '最终评估优先级' : 'Computed Priority',
      levelNames[priority(task, now)],
    ));
    return items;
  }

  List<RecordData> sorted(Iterable<RecordData> rows) => sortedWithOrder(
    rows,
    string(preferences, 'taskSortOrder', 'urgency'),
  );

  List<RecordData> sortedWithOrder(Iterable<RecordData> rows, String order) {
    final now = DateTime.now();
    final list = rows.toList();
    final dates = {
      for (final task in list)
        task['id']: planned(task)?.millisecondsSinceEpoch ?? 8640000000000000,
    };
    final deadlines = {
      for (final task in list)
        task['id']:
            taskDate(task, 'deadline')?.millisecondsSinceEpoch ??
            8640000000000000,
    };
    final priorities = {
      for (final task in list) task['id']: priority(task, now),
    };
    return list..sort((a, b) {
      final pinned =
          (b['isPinned'] == true ? 1 : 0) - (a['isPinned'] == true ? 1 : 0);
      if (pinned != 0) return pinned;
      return switch (order) {
        'deadline' => deadlines[a['id']]!.compareTo(deadlines[b['id']]!),
        'planned' => dates[a['id']]!.compareTo(dates[b['id']]!),
        'created' => string(b, 'createdDate').compareTo(string(a, 'createdDate')),
        _ => () {
          final urgency = priorities[b['id']]!.compareTo(priorities[a['id']]!);
          return urgency == 0
              ? dates[a['id']]!.compareTo(dates[b['id']]!)
              : urgency;
        }(),
      };
    });
  }
}

final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _Crypt =
    Int32 Function(
      Pointer<_Blob>,
      Pointer<Void>,
      Pointer<_Blob>,
      Pointer<Void>,
      Pointer<Void>,
      Uint32,
      Pointer<_Blob>,
    );
typedef _CryptDart =
    int Function(
      Pointer<_Blob>,
      Pointer<Void>,
      Pointer<_Blob>,
      Pointer<Void>,
      Pointer<Void>,
      int,
      Pointer<_Blob>,
    );

/// Uses the same DPAPI file and endpoint-bound entropy as the WPF edition.
class Vault {
  final Workspace workspace;
  Vault(this.workspace);
  File get _file => File('${workspace.folder.path}/provider-key.dat');
  File get _multiFile => File('${workspace.folder.path}/provider-keys.json');
  List<int> _crypt(List<int> bytes, String origin, bool encrypt) {
    if (!Platform.isWindows) {
      throw UnsupportedError('Windows DPAPI is required.');
    }
    final crypt = DynamicLibrary.open('crypt32.dll')
        .lookupFunction<_Crypt, _CryptDart>(
          encrypt ? 'CryptProtectData' : 'CryptUnprotectData',
        );
    final free = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>)
        >('LocalFree');
    final input = calloc<_Blob>(),
        entropy = calloc<_Blob>(),
        output = calloc<_Blob>();
    void fill(Pointer<_Blob> blob, List<int> values) {
      blob.ref.size = values.length;
      blob.ref.data = calloc<Uint8>(values.length);
      blob.ref.data.asTypedList(values.length).setAll(0, values);
    }

    try {
      fill(input, bytes);
      fill(entropy, utf8.encode(origin));
      if (crypt(input, nullptr, entropy, nullptr, nullptr, 1, output) == 0) {
        throw StateError('Windows DPAPI rejected the key.');
      }
      return output.ref.data.asTypedList(output.ref.size).toList();
    } finally {
      if (output.ref.data != nullptr) free(output.ref.data.cast<Void>());
      if (input.ref.data != nullptr) calloc.free(input.ref.data);
      if (entropy.ref.data != nullptr) calloc.free(entropy.ref.data);
      calloc.free(input);
      calloc.free(entropy);
      calloc.free(output);
    }
  }

  Future<String> read(String origin) async {
    if (await _multiFile.exists()) {
      try {
        final map = jsonDecode(await _multiFile.readAsString());
        if (map is Map && map[origin] is String) {
          return utf8.decode(
            _crypt(base64Decode(map[origin] as String), origin, false),
          );
        }
      } catch (_) {}
    }
    if (!await _file.exists()) return '';
    try {
      return utf8.decode(
        _crypt(base64Decode(await _file.readAsString()), origin, false),
      );
    } on StateError {
      return '';
    }
  }

  Future<void> save(String origin, String key) async {
    if (key.trim().isEmpty) return;
    final contents = base64Encode(
      _crypt(utf8.encode(key.trim()), origin, true),
    );
    await workspace.folder.create(recursive: true);
    final entries = <String, String>{};
    if (await _multiFile.exists()) {
      try {
        final existing = jsonDecode(await _multiFile.readAsString());
        if (existing is Map) {
          existing.forEach((k, v) {
            if (k is String && v is String) entries[k] = v;
          });
        }
      } catch (_) {}
    }
    entries[origin] = contents;
    final temp = File('${_multiFile.path}.${uuid()}.tmp');
    try {
      await temp.writeAsString(jsonEncode(entries), flush: true);
      await temp.rename(_multiFile.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
