import 'workspace.dart';

const kManageBacSignInUrl = 'https://signin.managebac.com/';

final _schoolHost = RegExp(r'^[a-z0-9][a-z0-9-]*\.managebac\.(com|cn)$');
final _path = RegExp(r'^/student/classes/(\d+)/core_tasks/(\d+)/?$');
const manageBacViews = {'upcoming', 'overdue', 'past'};

bool isManageBacHost(String host) {
  final lower = host.trim().toLowerCase();
  return lower == 'managebac.com' ||
      lower.endsWith('.managebac.com') ||
      lower.endsWith('.managebac.cn');
}

/// Filters transient redirect/cancellation errors emitted by Edge WebView2
/// so SSO bounces and SPA route updates never disconnect the login window.
bool isIgnorableWebViewError({
  required String errorTypeName,
  required String description,
}) {
  final combined =
      '${errorTypeName.toLowerCase()} ${description.toLowerCase()}';
  const transientTokens = [
    'cancel',
    'aborted',
    'operation_canceled',
    'connection_aborted',
    'redirect',
    'frame_load_interrupted',
    'err_aborted',
  ];
  return transientTokens.any(combined.contains);
}

/// Allows SSO providers and helper frames during interactive login while
/// keeping post-login automated scraping strictly inside official ManageBac HTTPS.
bool shouldAllowManageBacNavigation({
  required Uri? uri,
  required bool isForMainFrame,
  required bool interactiveAuth,
}) {
  if (!isForMainFrame) return true;
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if (interactiveAuth) {
    return const {
      'https',
      'http',
      'about',
      'blob',
      'data',
      'javascript',
    }.contains(scheme);
  }
  return scheme == 'https' && isManageBacHost(uri.host);
}

Uri? manageBacSchoolHomeUrl(String host) {
  final clean = host.trim().toLowerCase();
  if (!isManageBacHost(clean) ||
      clean.startsWith('signin.') ||
      clean.isEmpty) {
    return null;
  }
  return Uri.https(clean, '/student/home');
}

Uri? manageBacStudentPage(String input) {
  final address = input.trim();
  final uri = Uri.tryParse(
    address.contains('://') ? address : 'https://$address',
  );
  if (uri == null ||
      uri.scheme != 'https' ||
      !_schoolHost.hasMatch(uri.host) ||
      uri.host.startsWith('signin.') ||
      uri.hasPort ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return Uri.https(uri.host, '/student/tasks_and_deadlines');
}

enum ManageBacSyncMode {
  quick,
  full;

  String get id => name;

  static ManageBacSyncMode fromId(String? raw) =>
      raw == 'full' ? ManageBacSyncMode.full : ManageBacSyncMode.quick;
}

class ManageBacSyncPolicy {
  static List<String> taskPaths(
    ManageBacSyncMode mode,
    List<String> courseIds,
  ) {
    final global = [
      for (final view in ['upcoming', 'past', 'overdue'])
        '/student/tasks_and_deadlines?view=$view',
    ];
    if (mode != ManageBacSyncMode.full) return global;
    return [
      ...global,
      for (final id in courseIds) '/student/classes/$id/core_tasks',
    ];
  }

  static List<String> workspacePaths(
    ManageBacSyncMode mode, {
    bool messages = true,
    bool timetable = true,
  }) {
    final paths = <String>[];
    if (mode == ManageBacSyncMode.quick || messages) {
      paths.add('/student/notifications');
    }
    if (mode == ManageBacSyncMode.quick || timetable) {
      paths.add('/student/timetables');
    }
    return paths;
  }
}

class ManageBacConnectionSnapshot {
  final String schoolHost;
  final String lastSync;
  final String lastFullSync;
  final ManageBacSyncMode lastSyncMode;
  final int courseCount;
  final int taskCount;
  final List<String> skippedItems;

  const ManageBacConnectionSnapshot({
    required this.schoolHost,
    required this.lastSync,
    required this.lastFullSync,
    required this.lastSyncMode,
    required this.courseCount,
    required this.taskCount,
    required this.skippedItems,
  });

  static ManageBacConnectionSnapshot? fromPrefs(RecordData prefs) {
    final host = string(prefs, 'manageBacSchool').trim();
    if (host.isEmpty) return null;
    final skippedRaw = prefs['manageBacSkippedItems'];
    return ManageBacConnectionSnapshot(
      schoolHost: host,
      lastSync: string(prefs, 'manageBacLastSync'),
      lastFullSync: string(prefs, 'manageBacLastFullSync'),
      lastSyncMode: ManageBacSyncMode.fromId(
        string(prefs, 'manageBacLastSyncMode', 'full'),
      ),
      courseCount: (prefs['manageBacCourseCount'] as num?)?.toInt() ?? 0,
      taskCount: (prefs['manageBacTaskCount'] as num?)?.toInt() ?? 0,
      skippedItems: skippedRaw is List
          ? skippedRaw.whereType<String>().toList()
          : const [],
    );
  }
}

class ManageBacSyncSnapshot {
  final String schoolHost;
  final ManageBacSyncMode syncMode;
  final String? programmeText;
  final List<RecordData> courses;
  final List<RecordData> units;
  final List<RecordData> tasks;
  final List<RecordData>? messages;
  final List<RecordData>? schedule;
  final RecordData? attendanceOverview;
  final List<String> skippedItems;

  const ManageBacSyncSnapshot({
    required this.schoolHost,
    required this.syncMode,
    this.programmeText,
    required this.courses,
    required this.units,
    required this.tasks,
    this.messages,
    this.schedule,
    this.attendanceOverview,
    this.skippedItems = const [],
  });

  String? get detectedCurriculum {
    final combined = [
      programmeText ?? '',
      for (final c in courses) string(c, 'name'),
    ].join(' ').toLowerCase();
    if (combined.contains('igcse') || combined.contains('myp')) return 'IGCSE';
    if (combined.contains('diploma') ||
        combined.contains('ib dp') ||
        combined.contains('hl') ||
        combined.contains('sl') ||
        combined.contains('tok')) {
      return 'IB';
    }
    return null;
  }
}

class ManageBacReport {
  const ManageBacReport(this.tasks, this.viewsRead);
  final List<RecordData> tasks;
  final int viewsRead;
}

ManageBacReport validateManageBac(Object? value, String expectedHost) {
  if (value is! RecordData) throw const FormatException('Invalid school sync.');
  final host = string(value, 'host');
  final rows = value['tasks'];
  final views = value['views'];
  if (value['version'] != 2 ||
      host != expectedHost ||
      manageBacStudentPage(host) == null ||
      rows is! List ||
      rows.length > 1000 ||
      views is! List ||
      views.isEmpty ||
      !views.every(manageBacViews.contains) ||
      views.toSet().length != views.length ||
      (rows.isEmpty && views.length != manageBacViews.length)) {
    throw const FormatException('Invalid school sync.');
  }
  final seen = <String>{};
  return ManageBacReport([
    for (final row in rows)
      if (row is RecordData)
        _validateTask(row, host, seen)
      else
        throw const FormatException('Invalid school task.'),
  ], views.length);
}

RecordData _validateTask(RecordData row, String host, Set<String> seen) {
  final url = Uri.tryParse(string(row, 'url'));
  final path = url == null ? null : _path.firstMatch(url.path);
  final title = string(row, 'title').trim();
  final subject = string(row, 'subject').trim();
  final instructions = string(row, 'instructions').trim();
  if (url == null ||
      url.scheme != 'https' ||
      url.host != host ||
      url.hasPort ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      path == null ||
      title.isEmpty ||
      title.length > 500 ||
      subject.length > 500 ||
      instructions.length > 12000) {
    throw const FormatException('Invalid school task data.');
  }
  final key = '${path[1]}:${path[2]}';
  if (!seen.add(key)) throw const FormatException('Duplicate school task.');
  final due = DateTime.tryParse(string(row, 'deadline'));
  if (due != null && (due.year < 2000 || due.year > 2200)) {
    throw const FormatException('Invalid school deadline.');
  }
  return {
    'title': title,
    'subject': subject,
    'externalIdentifier': 'managebac:$host:$key',
    'externalURLString': url.toString(),
    'externalSourceRawValue': 'manageBac',
    'externalUpdatedAt': iso(DateTime.now()),
    if (due != null) ...{
      'hasDeadline': true,
      'deadline': iso(due),
      'deadlineDayIdentifier': dayId(due.toLocal()),
    },
    if (instructions.isNotEmpty) 'remoteInstructions': instructions,
  };
}

/// Normalizes a scraped ManageBac task payload from `ManageBacWebSession` scripts.
RecordData? normalizeScrapedManageBacTask(
  RecordData raw,
  String schoolHost, {
  String fallbackSubject = '',
}) {
  final title = string(raw, 'title').trim();
  final detailUrl = string(raw, 'detailURL').trim();
  final remoteId = string(raw, 'remoteIdentifier').trim();
  if (title.isEmpty || remoteId.isEmpty) return null;

  final dueRaw = string(raw, 'deadlineText').trim();
  final due = dueRaw.isEmpty ? null : DateTime.tryParse(dueRaw);
  final remoteStatus = string(raw, 'remoteStatus').toLowerCase();
  final isCompleted = remoteStatus == 'completed';
  final gradeText = string(raw, 'remoteGradeText').trim();
  final earned = (raw['remoteScoreEarned'] as num?)?.toDouble();
  final possible = (raw['remoteScorePossible'] as num?)?.toDouble();
  final instructions = string(raw, 'instructions').trim();
  final subject = string(raw, 'subject').trim();
  final courseId = string(raw, 'courseIdentifier').trim();
  final unitId = string(raw, 'unitIdentifier').trim();

  return {
    'title': title,
    'subject': subject.isNotEmpty ? subject : fallbackSubject,
    'externalIdentifier': 'managebac:$schoolHost:$remoteId',
    'remoteIdentifier': remoteId,
    if (courseId.isNotEmpty) 'courseIdentifier': courseId,
    if (unitId.isNotEmpty) 'unitIdentifier': unitId,
    if (detailUrl.isNotEmpty) 'externalURLString': detailUrl,
    'externalSourceRawValue': 'manageBac',
    'source': 'managebac',
    'externalUpdatedAt': iso(DateTime.now()),
    if (due != null) ...{
      'hasDeadline': true,
      'deadline': iso(due),
      'deadlineDayIdentifier': dayId(due.toLocal()),
    },
    if (raw['statusIsAuthoritative'] == true) 'isCompleted': isCompleted,
    if (gradeText.isNotEmpty) 'remoteGradeText': gradeText,
    if (earned != null) 'remoteScoreEarned': earned,
    if (possible != null) 'remoteScorePossible': possible,
    if (instructions.isNotEmpty) 'remoteInstructions': instructions,
  };
}
