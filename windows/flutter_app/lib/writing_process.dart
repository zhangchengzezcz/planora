import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'glyphs.dart';
import 'planora_widgets.dart';
import 'workspace.dart';
import 'writing_process_storyboard.dart';

const List<int> kWritingProcessIntervals = [30, 60, 120, 300];
const List<double> kWritingVideoSecondsPerFrame = [0.5, 1.0, 1.5, 2.0];

(int width, int height) evenVideoDimensions(
  int sourceWidth,
  int sourceHeight,
  int maxWidth,
) {
  final sw = math.max(64, sourceWidth);
  final sh = math.max(64, sourceHeight);
  final capW = math.max(64, maxWidth & ~1);
  var w = sw;
  var h = sh;
  if (sw > capW) {
    final ratio = capW / sw;
    w = capW;
    h = (sh * ratio).round();
  }
  w = math.max(64, w & ~1);
  h = math.max(64, h & ~1);
  return (w, h);
}

int clampWritingInterval(int seconds) {
  if (kWritingProcessIntervals.contains(seconds)) return seconds;
  return kWritingProcessIntervals.reduce(
    (a, b) => (a - seconds).abs() <= (b - seconds).abs() ? a : b,
  );
}

enum WritingFrameFilter { all, selected, excluded }

enum WritingVideoResolution {
  hd1080(1920, '1080p (1920px)'),
  hd720(1280, '720p (1280px)');

  final int maxWidth;
  final String label;
  const WritingVideoResolution(this.maxWidth, this.label);
}

class WritingDisplayOption {
  final String id;
  final String name;
  final int width;
  final int height;
  final bool isPrimary;

  const WritingDisplayOption({
    required this.id,
    required this.name,
    required this.width,
    required this.height,
    required this.isPrimary,
  });

  factory WritingDisplayOption.fromMap(Map<Object?, Object?> map) =>
      WritingDisplayOption(
        id: map['id']?.toString() ?? '',
        name: map['name']?.toString() ?? 'Display',
        width: (map['width'] as num?)?.toInt() ?? 1920,
        height: (map['height'] as num?)?.toInt() ?? 1080,
        isPrimary: map['isPrimary'] == true,
      );
}

class WritingFrame {
  final String id;
  final String fileName;
  final DateTime capturedAt;
  final int width;
  final int height;
  final int byteSize;
  bool isIncluded;
  String note;
  final String? displayName;

  WritingFrame({
    required this.id,
    required this.fileName,
    required this.capturedAt,
    required this.width,
    required this.height,
    required this.byteSize,
    this.isIncluded = true,
    this.note = '',
    this.displayName,
  });

  factory WritingFrame.fromJson(Map<String, dynamic> json) => WritingFrame(
    id: json['id']?.toString() ?? uuid(),
    fileName: json['fileName']?.toString() ?? '',
    capturedAt:
        DateTime.tryParse(json['capturedAt']?.toString() ?? '')?.toLocal() ??
        DateTime.now(),
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
    byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
    isIncluded: json['isIncluded'] != false,
    note: json['note']?.toString() ?? '',
    displayName: json['displayName']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'fileName': fileName,
    'capturedAt': capturedAt.toUtc().toIso8601String(),
    'width': width,
    'height': height,
    'byteSize': byteSize,
    'isIncluded': isIncluded,
    'note': note,
    if (displayName != null) 'displayName': displayName,
  };
}

class WritingProject {
  final String id;
  String title;
  String? linkedTaskId;
  String? linkedTaskTitle;
  final DateTime createdAt;
  DateTime updatedAt;
  int intervalSeconds;
  int totalActiveSeconds;
  final List<WritingFrame> frames;
  final List<DateTime> deletedTimestamps;
  int inputKeyPresses;
  int inputMouseClicks;
  int inputMouseScrolls;
  int inputMouseDistancePx;
  int inputTrackedSeconds;
  bool keyboardTelemetryAuthorized;
  Map<String, int> appUsageSeconds;
  bool appUsageTrackingAuthorized;

  WritingProject({
    required this.id,
    required this.title,
    this.linkedTaskId,
    this.linkedTaskTitle,
    required this.createdAt,
    required this.updatedAt,
    int intervalSeconds = 60,
    this.totalActiveSeconds = 0,
    List<WritingFrame>? frames,
    List<DateTime>? deletedTimestamps,
    this.inputKeyPresses = 0,
    this.inputMouseClicks = 0,
    this.inputMouseScrolls = 0,
    this.inputMouseDistancePx = 0,
    this.inputTrackedSeconds = 0,
    bool keyboardTelemetryAuthorized = false,
    Map<String, int>? appUsageSeconds,
    bool appUsageTrackingAuthorized = false,
  }) : intervalSeconds = clampWritingInterval(intervalSeconds),
       frames = frames ?? <WritingFrame>[],
       deletedTimestamps = deletedTimestamps ?? <DateTime>[],
       keyboardTelemetryAuthorized =
           keyboardTelemetryAuthorized || inputKeyPresses > 0,
       appUsageSeconds = sanitizeWritingAppUsage(appUsageSeconds ?? const {}),
       appUsageTrackingAuthorized =
           appUsageTrackingAuthorized ||
           sanitizeWritingAppUsage(appUsageSeconds ?? const {}).isNotEmpty;

  List<WritingFrame> get sortedFrames {
    final copy = [...frames];
    copy.sort((a, b) {
      final c = a.capturedAt.compareTo(b.capturedAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return copy;
  }

  List<WritingFrame> get selectedFrames =>
      sortedFrames.where((f) => f.isIncluded).toList();

  List<DateTime> get excludedTimestamps =>
      [for (final f in sortedFrames) if (!f.isIncluded) f.capturedAt];

  int get totalCapturedCount => frames.length + deletedTimestamps.length;

  List<DateTime> get allCapturedTimestamps =>
      [for (final f in frames) f.capturedAt, ...deletedTimestamps]..sort();

  int get totalBytes =>
      frames.fold(0, (sum, f) => sum + math.max(0, f.byteSize));

  bool get hasInputStats =>
      inputTrackedSeconds > 0 ||
      inputKeyPresses > 0 ||
      inputMouseClicks > 0 ||
      inputMouseScrolls > 0 ||
      inputMouseDistancePx > 0;

  String formattedInputStats({
    required bool chinese,
    int extraKeyPresses = 0,
    int extraMouseClicks = 0,
    int extraMouseScrolls = 0,
    int extraMouseDistancePx = 0,
    int extraTrackedSeconds = 0,
    bool includePrefix = true,
  }) => formatWritingInputStatsSummary(
    keyPresses: inputKeyPresses + math.max(0, extraKeyPresses),
    mouseClicks: inputMouseClicks + math.max(0, extraMouseClicks),
    mouseScrolls: inputMouseScrolls + math.max(0, extraMouseScrolls),
    mouseDistancePx: inputMouseDistancePx + math.max(0, extraMouseDistancePx),
    trackedSeconds: inputTrackedSeconds + math.max(0, extraTrackedSeconds),
    keyboardAuthorized:
        keyboardTelemetryAuthorized ||
        inputKeyPresses > 0 ||
        extraKeyPresses > 0,
    chinese: chinese,
    includePrefix: includePrefix,
  );

  Map<String, int> mergedAppUsage([Map<String, int> extra = const {}]) {
    final merged = Map<String, int>.from(appUsageSeconds);
    for (final entry in sanitizeWritingAppUsage(extra).entries) {
      merged[entry.key] = (merged[entry.key] ?? 0) + entry.value;
    }
    return merged;
  }

  String formattedAppUsageSummary({
    required bool chinese,
    Map<String, int> extraAppUsage = const {},
    bool includePrefix = true,
  }) => formatWritingAppUsageSummary(
    appUsageSeconds: mergedAppUsage(extraAppUsage),
    chinese: chinese,
    includePrefix: includePrefix,
  );

  factory WritingProject.fromJson(Map<String, dynamic> json) {
    final keys = math.max(0, (json['inputKeyPresses'] as num?)?.toInt() ?? 0);
    final rawAppUsage = json['appUsageSeconds'] is Map
        ? sanitizeWritingAppUsage(Map<Object?, Object?>.from(json['appUsageSeconds'] as Map))
        : <String, int>{};
    return WritingProject(
      id: json['id']?.toString() ?? uuid(),
      title: json['title']?.toString() ?? 'Untitled Essay',
      linkedTaskId: json['linkedTaskId']?.toString(),
      linkedTaskTitle: json['linkedTaskTitle']?.toString(),
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updatedAt']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      intervalSeconds: (json['intervalSeconds'] as num?)?.toInt() ?? 60,
      totalActiveSeconds: (json['totalActiveSeconds'] as num?)?.toInt() ?? 0,
      frames: (json['frames'] as List? ?? [])
          .whereType<Map>()
          .map((e) => WritingFrame.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      deletedTimestamps: (json['deletedTimestamps'] as List? ?? [])
          .map((e) => DateTime.tryParse(e?.toString() ?? '')?.toLocal())
          .whereType<DateTime>()
          .toList(),
      inputKeyPresses: keys,
      inputMouseClicks: math.max(
        0,
        (json['inputMouseClicks'] as num?)?.toInt() ?? 0,
      ),
      inputMouseScrolls: math.max(
        0,
        (json['inputMouseScrolls'] as num?)?.toInt() ?? 0,
      ),
      inputMouseDistancePx: math.max(
        0,
        (json['inputMouseDistancePx'] as num?)?.toInt() ?? 0,
      ),
      inputTrackedSeconds: math.max(
        0,
        (json['inputTrackedSeconds'] as num?)?.toInt() ?? 0,
      ),
      keyboardTelemetryAuthorized:
          json['keyboardTelemetryAuthorized'] == true || keys > 0,
      appUsageSeconds: rawAppUsage,
      appUsageTrackingAuthorized:
          json['appUsageTrackingAuthorized'] == true || rawAppUsage.isNotEmpty,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    if (linkedTaskId != null) 'linkedTaskId': linkedTaskId,
    if (linkedTaskTitle != null) 'linkedTaskTitle': linkedTaskTitle,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'intervalSeconds': intervalSeconds,
    'totalActiveSeconds': totalActiveSeconds,
    'frames': frames.map((f) => f.toJson()).toList(),
    if (deletedTimestamps.isNotEmpty)
      'deletedTimestamps':
          deletedTimestamps.map((d) => d.toUtc().toIso8601String()).toList(),
    if (inputKeyPresses > 0) 'inputKeyPresses': inputKeyPresses,
    if (inputMouseClicks > 0) 'inputMouseClicks': inputMouseClicks,
    if (inputMouseScrolls > 0) 'inputMouseScrolls': inputMouseScrolls,
    if (inputMouseDistancePx > 0) 'inputMouseDistancePx': inputMouseDistancePx,
    if (inputTrackedSeconds > 0) 'inputTrackedSeconds': inputTrackedSeconds,
    if (keyboardTelemetryAuthorized)
      'keyboardTelemetryAuthorized': keyboardTelemetryAuthorized,
    if (appUsageSeconds.isNotEmpty) 'appUsageSeconds': appUsageSeconds,
    if (appUsageTrackingAuthorized)
      'appUsageTrackingAuthorized': appUsageTrackingAuthorized,
  };
}

class WritingProcessStore {
  final Directory rootDirectory;
  WritingProcessStore(Directory workspaceFolder)
    : rootDirectory = Directory(
        '${workspaceFolder.path}${Platform.pathSeparator}writing_process',
      );

  Directory projectDir(String projectId) => Directory(
    '${rootDirectory.path}${Platform.pathSeparator}$projectId',
  );

  Directory framesDir(String projectId) => Directory(
    '${projectDir(projectId).path}${Platform.pathSeparator}frames',
  );

  File metadataFile(String projectId) =>
      File('${projectDir(projectId).path}${Platform.pathSeparator}project.json');

  File frameFile(String projectId, String fileName) {
    final safe = fileName.split(RegExp(r'[/\\]')).last;
    return File('${framesDir(projectId).path}${Platform.pathSeparator}$safe');
  }

  Future<List<WritingProject>> loadProjects() async {
    if (!await rootDirectory.exists()) return [];
    final out = <WritingProject>[];
    await for (final entity in rootDirectory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final file = File(
        '${entity.path}${Platform.pathSeparator}project.json',
      );
      if (!await file.exists()) continue;
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          out.add(WritingProject.fromJson(Map<String, dynamic>.from(decoded)));
        }
      } catch (_) {
        // Ignore corrupted metadata entry without dropping other projects.
      }
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Future<void> saveProject(WritingProject project) async {
    await framesDir(project.id).create(recursive: true);
    final file = metadataFile(project.id);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(project.toJson()),
      flush: true,
    );
    await tmp.rename(file.path);
  }

  Future<void> deleteProject(String projectId) async {
    final dir = projectDir(projectId);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<void> deleteFrameFile(String projectId, String fileName) async {
    final file = frameFile(projectId, fileName);
    if (await file.exists()) {
      await file.delete();
    }
  }

  static int selectAllFrames(WritingProject project) {
    var changed = 0;
    for (final frame in project.frames) {
      if (!frame.isIncluded) {
        frame.isIncluded = true;
        changed++;
      }
    }
    if (changed > 0) project.updatedAt = DateTime.now();
    return changed;
  }

  static int deselectAllFrames(WritingProject project) {
    var changed = 0;
    for (final frame in project.frames) {
      if (frame.isIncluded) {
        frame.isIncluded = false;
        changed++;
      }
    }
    if (changed > 0) project.updatedAt = DateTime.now();
    return changed;
  }

  static int invertSelection(WritingProject project) {
    for (final frame in project.frames) {
      frame.isIncluded = !frame.isIncluded;
    }
    if (project.frames.isNotEmpty) project.updatedAt = DateTime.now();
    return project.frames.length;
  }

  Future<int> removeExcludedFrames(WritingProject project) async {
    final excluded = project.frames.where((f) => !f.isIncluded).toList();
    if (excluded.isEmpty) return 0;
    for (final frame in excluded) {
      await deleteFrameFile(project.id, frame.fileName);
      project.deletedTimestamps.add(frame.capturedAt);
    }
    project.deletedTimestamps.sort();
    project.frames.removeWhere((f) => !f.isIncluded);
    project.updatedAt = DateTime.now();
    await saveProject(project);
    return excluded.length;
  }

  static String makeFrameFileName({DateTime? capturedAt, String? id}) {
    final ts = capturedAt ?? DateTime.now();
    final fmt = DateFormat('yyyyMMdd-HHmmss').format(ts);
    final shortId = (id ?? uuid()).substring(0, 8);
    return '$fmt-$shortId.jpg';
  }
}

class WritingVideoExportResult {
  final String outputPath;
  final String codec;
  final String fallbackReason;
  final int frameCount;
  final int byteSize;
  final double durationSeconds;

  const WritingVideoExportResult({
    required this.outputPath,
    required this.codec,
    required this.fallbackReason,
    required this.frameCount,
    required this.byteSize,
    required this.durationSeconds,
  });
}

class WritingProcessController extends ChangeNotifier {
  static const _channel = MethodChannel('planora/window');

  final WritingProcessStore store;
  final List<WritingProject> projects = [];
  final List<WritingDisplayOption> displays = [];

  String? activeProjectId;
  String? recordingProjectId;
  bool isRecording = false;
  bool isPaused = false;
  bool isCapturing = false;
  String? selectedDisplayId;
  int sessionElapsedSeconds = 0;
  int sessionKeyPresses = 0;
  int sessionMouseClicks = 0;
  int sessionMouseScrolls = 0;
  int sessionMouseDistancePx = 0;
  final Map<String, int> sessionAppUsageSeconds = <String, int>{};
  String? currentForegroundApp;
  int secondsUntilNextCapture = 0;
  DateTime? lastCaptureAt;
  String? lastError;

  Timer? _timer;
  bool _pollingInput = false;
  bool _disposed = false;

  WritingProcessController(Directory workspaceFolder)
    : store = WritingProcessStore(workspaceFolder);

  bool get isActive => isRecording || isPaused;

  WritingProject? get activeProject {
    if (projects.isEmpty) return null;
    if (activeProjectId == null) return projects.first;
    for (final p in projects) {
      if (p.id == activeProjectId) return p;
    }
    return projects.first;
  }

  Future<void> initialize() async {
    final loaded = await store.loadProjects();
    if (_disposed) return;
    projects
      ..clear()
      ..addAll(loaded);
    activeProjectId ??= projects.isNotEmpty ? projects.first.id : null;
    await refreshDisplays();
    _notify();
  }

  Future<void> refreshDisplays() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('listDisplays');
      if (_disposed) return;
      displays.clear();
      if (raw != null) {
        for (final item in raw) {
          if (item is Map) {
            displays.add(WritingDisplayOption.fromMap(item));
          }
        }
      }
      if (selectedDisplayId == null ||
          !displays.any((d) => d.id == selectedDisplayId)) {
        selectedDisplayId = displays.isNotEmpty ? displays.first.id : null;
      }
      _notify();
    } on MissingPluginException {
      // Headless unit test environment
    } on PlatformException catch (e) {
      lastError = e.message;
      _notify();
    }
  }

  Future<WritingProject> createProject({
    required String title,
    String? linkedTaskId,
    String? linkedTaskTitle,
    int intervalSeconds = 60,
  }) async {
    final now = DateTime.now();
    final trimmed = title.trim();
    final project = WritingProject(
      id: uuid(),
      title: trimmed.isEmpty ? 'Untitled Essay' : trimmed,
      linkedTaskId: linkedTaskId,
      linkedTaskTitle: linkedTaskTitle,
      createdAt: now,
      updatedAt: now,
      intervalSeconds: intervalSeconds,
    );
    projects.insert(0, project);
    activeProjectId = project.id;
    await store.saveProject(project);
    _notify();
    return project;
  }

  Future<void> renameProject(String projectId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final p = _findProject(projectId);
    if (p == null) return;
    p.title = trimmed;
    p.updatedAt = DateTime.now();
    await store.saveProject(p);
    _notify();
  }

  Future<void> updateInterval(String projectId, int intervalSeconds) async {
    final p = _findProject(projectId);
    if (p == null) return;
    p.intervalSeconds = clampWritingInterval(intervalSeconds);
    p.updatedAt = DateTime.now();
    if (recordingProjectId == projectId && isRecording) {
      secondsUntilNextCapture = math.min(
        math.max(1, secondsUntilNextCapture),
        p.intervalSeconds,
      );
    }
    await store.saveProject(p);
    _notify();
  }

  Future<void> deleteProject(String projectId) async {
    if (recordingProjectId == projectId) {
      await stopRecording();
    }
    projects.removeWhere((p) => p.id == projectId);
    await store.deleteProject(projectId);
    if (activeProjectId == projectId) {
      activeProjectId = projects.isNotEmpty ? projects.first.id : null;
    }
    _notify();
  }

  Future<void> toggleFrameIncluded(String projectId, String frameId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    for (final f in p.frames) {
      if (f.id == frameId) {
        f.isIncluded = !f.isIncluded;
        p.updatedAt = DateTime.now();
        await store.saveProject(p);
        _notify();
        return;
      }
    }
  }

  Future<void> updateFrameNote(
    String projectId,
    String frameId,
    String note,
  ) async {
    final p = _findProject(projectId);
    if (p == null) return;
    for (final f in p.frames) {
      if (f.id == frameId) {
        f.note = note;
        p.updatedAt = DateTime.now();
        await store.saveProject(p);
        _notify();
        return;
      }
    }
  }

  Future<void> selectAllFrames(String projectId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    if (WritingProcessStore.selectAllFrames(p) > 0) {
      await store.saveProject(p);
      _notify();
    }
  }

  Future<void> deselectAllFrames(String projectId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    if (WritingProcessStore.deselectAllFrames(p) > 0) {
      await store.saveProject(p);
      _notify();
    }
  }

  Future<void> invertFrameSelection(String projectId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    if (WritingProcessStore.invertSelection(p) > 0) {
      await store.saveProject(p);
      _notify();
    }
  }

  Future<void> deleteFrame(String projectId, String frameId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    final idx = p.frames.indexWhere((f) => f.id == frameId);
    if (idx < 0) return;
    final removed = p.frames.removeAt(idx);
    p.deletedTimestamps
      ..add(removed.capturedAt)
      ..sort();
    p.updatedAt = DateTime.now();
    await store.deleteFrameFile(projectId, removed.fileName);
    await store.saveProject(p);
    _notify();
  }

  Future<void> deleteExcludedFrames(String projectId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    final count = await store.removeExcludedFrames(p);
    if (count > 0) _notify();
  }

  Future<void> setAppUsageConsent(String projectId, bool authorized) async {
    final p = _findProject(projectId);
    if (p == null) return;
    if (p.appUsageTrackingAuthorized != authorized) {
      p.appUsageTrackingAuthorized = authorized;
      p.updatedAt = DateTime.now();
      await store.saveProject(p);
      _notify();
    }
  }

  Future<void> startRecording(String projectId) async {
    final p = _findProject(projectId);
    if (p == null) return;
    if (isActive && recordingProjectId != projectId) {
      await stopRecording();
    }
    if (displays.isEmpty) {
      await refreshDisplays();
    }
    activeProjectId = projectId;
    recordingProjectId = projectId;
    isRecording = true;
    isPaused = false;
    lastError = null;
    sessionElapsedSeconds = 0;
    _resetSessionInput();
    secondsUntilNextCapture = p.intervalSeconds;
    await _startInputTracking(p);
    _startTimer();
    _notify();
    await captureFrame(projectId);
  }

  Future<void> pauseRecording() async {
    if (!isRecording) return;
    _timer?.cancel();
    _timer = null;
    await _stopInputTrackingAndApply();
    await _flushElapsed();
    isRecording = false;
    isPaused = true;
    _notify();
  }

  void resumeRecording() {
    if (!isPaused || recordingProjectId == null) return;
    final p = _findProject(recordingProjectId!);
    if (secondsUntilNextCapture <= 0) {
      secondsUntilNextCapture = p?.intervalSeconds ?? 60;
    }
    isPaused = false;
    isRecording = true;
    if (p != null) unawaited(_startInputTracking(p));
    _startTimer();
    _notify();
  }

  Future<void> stopRecording() async {
    _timer?.cancel();
    _timer = null;
    await _stopInputTrackingAndApply();
    await _flushElapsed();
    isRecording = false;
    isPaused = false;
    recordingProjectId = null;
    sessionElapsedSeconds = 0;
    _resetSessionInput();
    secondsUntilNextCapture = 0;
    _notify();
  }

  Future<void> flushActiveSessionMetrics() async {
    if (isRecording) {
      await _pollInputStats(force: true);
    }
    await _flushElapsed();
  }

  Future<void> captureNow(String projectId) async {
    if (displays.isEmpty) {
      await refreshDisplays();
    }
    await captureFrame(projectId);
    if (isRecording && recordingProjectId == projectId) {
      final p = _findProject(projectId);
      secondsUntilNextCapture = p?.intervalSeconds ?? 60;
      _notify();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !isRecording || recordingProjectId == null) return;
      sessionElapsedSeconds++;
      secondsUntilNextCapture--;
      unawaited(_pollInputStats());
      if (secondsUntilNextCapture <= 0) {
        final pid = recordingProjectId!;
        final p = _findProject(pid);
        secondsUntilNextCapture = p?.intervalSeconds ?? 60;
        if (!isCapturing) {
          unawaited(captureFrame(pid));
        }
      }
      _notify();
    });
  }

  void _resetSessionInput() {
    sessionKeyPresses = 0;
    sessionMouseClicks = 0;
    sessionMouseScrolls = 0;
    sessionMouseDistancePx = 0;
    sessionAppUsageSeconds.clear();
    currentForegroundApp = null;
  }

  void _applyInputDeltaMap(Map<Object?, Object?>? raw) {
    if (raw == null) return;
    sessionKeyPresses += math.max(0, (raw['keyPresses'] as num?)?.toInt() ?? 0);
    sessionMouseClicks += math.max(
      0,
      (raw['mouseClicks'] as num?)?.toInt() ?? 0,
    );
    sessionMouseScrolls += math.max(
      0,
      (raw['mouseScrolls'] as num?)?.toInt() ?? 0,
    );
    sessionMouseDistancePx += math.max(
      0,
      (raw['mouseDistancePx'] as num?)?.toInt() ?? 0,
    );
    final pid = recordingProjectId;
    final p = pid == null ? null : _findProject(pid);
    if (p != null && p.appUsageTrackingAuthorized) {
      final fg = raw['foregroundApp']?.toString().trim() ?? '';
      if (fg.isNotEmpty) {
        currentForegroundApp = fg;
        sessionAppUsageSeconds[fg] = (sessionAppUsageSeconds[fg] ?? 0) + 1;
      }
    }
  }

  Future<void> _startInputTracking(WritingProject p) async {
    try {
      final ok = await _channel.invokeMethod<bool>('startInputTracking');
      if (ok == true) {
        p.keyboardTelemetryAuthorized = true;
      }
    } on MissingPluginException {
      // Headless widget tests
    } on PlatformException {
      // Ignore native hook unavailability
    }
  }

  Future<void> _pollInputStats({bool force = false}) async {
    if (_disposed || (_pollingInput && !force) || !isRecording) return;
    _pollingInput = true;
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'takeInputTrackingStats',
      );
      if (_disposed) return;
      _applyInputDeltaMap(raw);
      _notify();
    } on MissingPluginException {
      // Headless widget tests
    } on PlatformException {
      // Ignore transient poll errors
    } finally {
      _pollingInput = false;
    }
  }

  Future<void> _stopInputTrackingAndApply() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'stopInputTracking',
      );
      _applyInputDeltaMap(raw);
    } on MissingPluginException {
      // Headless widget tests
    } on PlatformException {
      // Ignore native teardown error
    }
  }

  Future<void> _flushElapsed() async {
    final pid = recordingProjectId;
    if (pid == null) return;
    final p = _findProject(pid);
    if (p == null) return;
    final hasDelta =
        sessionElapsedSeconds > 0 ||
        sessionKeyPresses > 0 ||
        sessionMouseClicks > 0 ||
        sessionMouseScrolls > 0 ||
        sessionMouseDistancePx > 0 ||
        sessionAppUsageSeconds.isNotEmpty;
    if (!hasDelta) return;
    if (sessionElapsedSeconds > 0) {
      p.totalActiveSeconds += sessionElapsedSeconds;
      p.inputTrackedSeconds += sessionElapsedSeconds;
      sessionElapsedSeconds = 0;
    }
    if (sessionKeyPresses > 0) {
      p.inputKeyPresses += sessionKeyPresses;
      p.keyboardTelemetryAuthorized = true;
      sessionKeyPresses = 0;
    }
    if (sessionMouseClicks > 0) {
      p.inputMouseClicks += sessionMouseClicks;
      sessionMouseClicks = 0;
    }
    if (sessionMouseScrolls > 0) {
      p.inputMouseScrolls += sessionMouseScrolls;
      sessionMouseScrolls = 0;
    }
    if (sessionMouseDistancePx > 0) {
      p.inputMouseDistancePx += sessionMouseDistancePx;
      sessionMouseDistancePx = 0;
    }
    if (sessionAppUsageSeconds.isNotEmpty) {
      for (final entry in sessionAppUsageSeconds.entries) {
        if (entry.value > 0) {
          p.appUsageSeconds[entry.key] =
              (p.appUsageSeconds[entry.key] ?? 0) + entry.value;
        }
      }
      p.appUsageTrackingAuthorized = true;
      sessionAppUsageSeconds.clear();
    }
    p.updatedAt = DateTime.now();
    await store.saveProject(p);
  }

  Future<void> captureFrame(String projectId) async {
    if (isCapturing || _disposed) return;
    final p = _findProject(projectId);
    if (p == null) return;
    isCapturing = true;
    _notify();
    try {
      await store.framesDir(projectId).create(recursive: true);
      final now = DateTime.now();
      final frameId = uuid();
      final fileName = WritingProcessStore.makeFrameFileName(
        capturedAt: now,
        id: frameId,
      );
      final targetFile = store.frameFile(projectId, fileName);
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'captureFullScreen',
        {
          'outputPath': targetFile.path,
          'displayId': selectedDisplayId ?? '',
          'maxWidth': 1920,
          'quality': 82,
        },
      );
      if (_disposed) return;
      if (res != null && res['ok'] == true) {
        final display = displays.where((d) => d.id == selectedDisplayId).firstOrNull;
        p.frames.add(
          WritingFrame(
            id: frameId,
            fileName: fileName,
            capturedAt: now,
            width: (res['width'] as num?)?.toInt() ?? 1920,
            height: (res['height'] as num?)?.toInt() ?? 1080,
            byteSize: (res['byteSize'] as num?)?.toInt() ?? 0,
            isIncluded: true,
            note: '',
            displayName: display?.name,
          ),
        );
        p.updatedAt = now;
        if (isRecording && recordingProjectId == projectId) {
          await _pollInputStats(force: true);
          await _flushElapsed();
        }
        lastCaptureAt = now;
        lastError = null;
        await store.saveProject(p);
      } else {
        lastError = res?['error']?.toString() ?? 'Screen capture failed.';
      }
    } on MissingPluginException {
      lastError = 'Screen capture channel is only available on Windows.';
    } on PlatformException catch (e) {
      lastError = e.message ?? e.code;
    } finally {
      isCapturing = false;
      _notify();
    }
  }

  Future<WritingVideoExportResult> exportVideo({
    required WritingProject project,
    required double secondsPerFrame,
    required WritingVideoResolution resolution,
    required bool showWatermark,
    required String outputPath,
  }) async {
    final selected = project.selectedFrames;
    if (selected.isEmpty) {
      throw StateError('No selected frames to export.');
    }
    final fmt = DateFormat('yyyy-MM-dd HH:mm:ss');
    final paths = <String>[];
    final captions = <String>[];
    for (var i = 0; i < selected.length; i++) {
      final f = selected[i];
      paths.add(store.frameFile(project.id, f.fileName).path);
      captions.add(
        '${project.title} · ${fmt.format(f.capturedAt)} · #${i + 1}/${selected.length}',
      );
    }
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'encodeTimelapseVideo',
      {
        'framePaths': paths,
        'captions': captions,
        'outputPath': outputPath,
        'maxWidth': resolution.maxWidth,
        'secondsPerFrame': secondsPerFrame,
        'showWatermark': showWatermark,
      },
    ).timeout(
      const Duration(seconds: 95),
      onTimeout: () => throw TimeoutException('Video encoding timed out after 95s.'),
    );
    if (res == null || res['ok'] != true) {
      throw StateError(res?['error']?.toString() ?? 'Video encoding failed.');
    }
    return WritingVideoExportResult(
      outputPath: res['outputPath']?.toString() ?? outputPath,
      codec: res['codec']?.toString() ?? 'H.265',
      fallbackReason: res['fallbackReason']?.toString() ?? '',
      frameCount: (res['frameCount'] as num?)?.toInt() ?? selected.length,
      byteSize: (res['byteSize'] as num?)?.toInt() ?? 0,
      durationSeconds:
          (res['durationSeconds'] as num?)?.toDouble() ??
          selected.length * secondsPerFrame,
    );
  }

  Future<WritingStoryboardExportResult> exportStoryboard({
    required WritingProject project,
    required WritingStoryboardOptions options,
    required String outputPath,
    void Function(double progress)? onProgress,
  }) async {
    final entries = project.selectedFrames
        .map(
          (f) => StoryboardFrameEntry(
            filePath: store.frameFile(project.id, f.fileName).path,
            capturedAt: f.capturedAt,
            note: f.note,
          ),
        )
        .toList();
    return exportWritingStoryboard(
      projectTitle: project.title,
      linkedTaskTitle: project.linkedTaskTitle,
      intervalSeconds: project.intervalSeconds,
      totalActiveSeconds: project.totalActiveSeconds,
      totalProjectFrames: project.totalCapturedCount,
      allProjectTimestamps: project.allCapturedTimestamps,
      selectedFrames: entries,
      excludedTimestamps: project.excludedTimestamps,
      deletedTimestamps: project.deletedTimestamps,
      inputKeyPresses: project.inputKeyPresses,
      inputMouseClicks: project.inputMouseClicks,
      inputMouseScrolls: project.inputMouseScrolls,
      inputMouseDistancePx: project.inputMouseDistancePx,
      inputTrackedSeconds: project.inputTrackedSeconds,
      keyboardTelemetryAuthorized: project.keyboardTelemetryAuthorized,
      appUsageSeconds: project.appUsageSeconds,
      options: options,
      outputPath: outputPath,
      channel: _channel,
      onProgress: onProgress,
    );
  }

  Future<void> revealInExplorer(String path) async {
    try {
      await _channel.invokeMethod<bool>('revealInExplorer', path);
    } on MissingPluginException {
      // Ignore outside desktop runner
    }
  }

  WritingProject? _findProject(String id) {
    for (final p in projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (isRecording) {
      unawaited(
        _channel.invokeMethod<dynamic>('stopInputTracking').catchError((_) {}),
      );
    }
    super.dispose();
  }
}

class WritingProcessView extends StatefulWidget {
  final WritingProcessController controller;
  final List<RecordData> activeTasks;

  const WritingProcessView({
    super.key,
    required this.controller,
    required this.activeTasks,
  });

  @override
  State<WritingProcessView> createState() => _WritingProcessViewState();
}

class _WritingProcessViewState extends State<WritingProcessView> {
  WritingFrameFilter _filter = WritingFrameFilter.all;
  final Set<String> _appUsageDecisionMade = <String>{};

  Future<void> _confirmAndStartRecording(WritingProject project) async {
    if (project.appUsageTrackingAuthorized ||
        _appUsageDecisionMade.contains(project.id)) {
      await c.startRecording(project.id);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Track Foreground App Usage & Time?', '开启应用使用时长统计？')),
        content: Text(
          t(
            'When enabled, Planora records only the active foreground application name and duration while EE recording is running (never window text or typed characters), and prints the breakdown on page 1 of your Storyboard. Keyboard and mouse counts stay recorded.',
            '开启后，EE 录屏期间将统计前台使用的应用名称与停留时长（不读取窗口文本或输入文字），并在导出的 Storyboard 开头自动写出；键盘与鼠标统计也会同步保留。请确认是否同意开启？',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('Cancel', '取消')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'without_apps'),
            child: Text(t('Record Without App Tracking', '仅录屏（不记录应用时长）')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'agree'),
            child: Text(t('Agree & Start Recording', '同意并开始录屏')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    _appUsageDecisionMade.add(project.id);
    await c.setAppUsageConsent(project.id, choice == 'agree');
    if (mounted) {
      await c.startRecording(project.id);
    }
  }

  String t(String en, String zh) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  WritingProcessController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final colors = Theme.of(context).colorScheme;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final dividerColor = dark
            ? Colors.white.withValues(alpha: .08)
            : Colors.black.withValues(alpha: .08);

        return Row(
          children: [
            SizedBox(
              width: 248,
              child: _buildProjectsSidebar(context, colors, dark),
            ),
            VerticalDivider(width: 1, thickness: 1, color: dividerColor),
            Expanded(child: _buildDetailPane(context, colors, dark)),
          ],
        );
      },
    );
  }

  Widget _buildProjectsSidebar(
    BuildContext context,
    ColorScheme colors,
    bool dark,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('Writing Projects', '写作项目'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      t('EE & Essay Evidence', 'EE / 论文过程取证'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: () => unawaited(_showNewProjectDialog()),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                ),
                child: Mark(Glyph.plus, size: 16, color: colors.onPrimary),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: c.projects.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          t('No projects yet', '暂无写作项目'),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => unawaited(_showNewProjectDialog()),
                          child: Text(t('New Project', '新建项目')),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: c.projects.length,
                  itemBuilder: (context, index) {
                    final project = c.projects[index];
                    final selected = c.activeProject?.id == project.id;
                    final rec =
                        c.isRecording && c.recordingProjectId == project.id;
                    final paused =
                        c.isPaused && c.recordingProjectId == project.id;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Material(
                        color: selected
                            ? colors.primary.withValues(alpha: dark ? .18 : .11)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            setState(() => c.activeProjectId = project.id);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (rec || paused) ...[
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: rec
                                              ? const Color(0xFFE53935)
                                              : const Color(0xFFFB8C00),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Expanded(
                                      child: Text(
                                        project.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: Mark(
                                        Glyph.edit,
                                        size: 14,
                                        color: colors.onSurfaceVariant,
                                      ),
                                      tooltip: t('Rename', '重命名'),
                                      onPressed: () =>
                                          unawaited(_showRenameDialog(project)),
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                    ),
                                    IconButton(
                                      icon: Mark(
                                        Glyph.trash,
                                        size: 14,
                                        color: colors.error,
                                      ),
                                      tooltip: t('Delete', '删除'),
                                      onPressed: () =>
                                          unawaited(_confirmDelete(project)),
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                    ),
                                  ],
                                ),
                                if (project.linkedTaskTitle != null &&
                                    project.linkedTaskTitle!.isNotEmpty)
                                  Text(
                                    project.linkedTaskTitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colors.primary,
                                    ),
                                  ),
                                const SizedBox(height: 2),
                                Text(
                                  '${project.frames.length} ${t("shots", "张")} · ${project.intervalSeconds}s',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildDetailPane(
    BuildContext context,
    ColorScheme colors,
    bool dark,
  ) {
    final project = c.activeProject;
    if (project == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Mark(Glyph.record, size: 44, color: colors.primary),
                const SizedBox(height: 14),
                Text(
                  t('EE Writing Process Recorder', 'EE 写作过程录屏取证'),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  t(
                    'Automatically capture full-screen desktop snapshots every minute while you write, curate frames, and export compact H.265 video or an A4 Storyboard.',
                    '写论文时按分钟自动采集完整桌面截图（包含 Word、浏览器资料、PDF 文献等），自由勾选截图并导出省空间的高清 H.265 视频或 A4 Storyboard。',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: () => unawaited(_showNewProjectDialog()),
                  icon: Mark(Glyph.plus, size: 16, color: colors.onPrimary),
                  label: Text(t('Create First Project', '创建第一个写作项目')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final sorted = project.sortedFrames;
    final indexMap = <String, int>{
      for (var i = 0; i < sorted.length; i++) sorted[i].id: i + 1,
    };
    final visible = switch (_filter) {
      WritingFrameFilter.all => sorted,
      WritingFrameFilter.selected => sorted.where((f) => f.isIncluded).toList(),
      WritingFrameFilter.excluded => sorted.where((f) => !f.isIncluded).toList(),
    };
    final recThis = c.isRecording && c.recordingProjectId == project.id;
    final pausedThis = c.isPaused && c.recordingProjectId == project.id;
    final selectedCount = project.selectedFrames.length;
    final totalCount = project.frames.length;
    final excludedCount = totalCount - selectedCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (c.lastError != null && c.lastError!.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.error.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          c.lastError!,
                          style: TextStyle(color: colors.error, fontSize: 12.5),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => c.lastError = null),
                        child: Text(t('Dismiss', '关闭')),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                project.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (project.linkedTaskTitle != null &&
                                project.linkedTaskTitle!.isNotEmpty) ...[
                              const SizedBox(width: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: .12),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  project.linkedTaskTitle!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${t("Active", "有效写作")}: ${_formatDuration(project.totalActiveSeconds + (recThis ? c.sessionElapsedSeconds : 0))} · '
                          '${t("Disk", "占用")}: ${_formatBytes(project.totalBytes)}'
                          '${c.lastCaptureAt != null && (recThis || pausedThis) ? " · ${t("Last", "最近")}: ${DateFormat("HH:mm:ss").format(c.lastCaptureAt!)}" : ""}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (project.appUsageSeconds.isNotEmpty ||
                            (recThis &&
                                (project.appUsageTrackingAuthorized ||
                                    c.sessionAppUsageSeconds.isNotEmpty))) ...[
                          const SizedBox(height: 3),
                          Builder(
                            builder: (_) {
                              final zh =
                                  Localizations.localeOf(context).languageCode ==
                                  'zh';
                              final summary = project.formattedAppUsageSummary(
                                chinese: zh,
                                extraAppUsage: recThis
                                    ? c.sessionAppUsageSeconds
                                    : const {},
                                includePrefix: true,
                              );
                              return Text(
                                summary.isEmpty
                                    ? t(
                                        'App Usage & Time: Recording active window…',
                                        '应用使用时长：正在统计前台应用时长…',
                                      )
                                    : summary,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              );
                            },
                          ),
                        ],
                        if (project.hasInputStats || recThis || pausedThis) ...[
                          const SizedBox(height: 3),
                          Text(
                            project.formattedInputStats(
                              chinese:
                                  Localizations.localeOf(context).languageCode ==
                                  'zh',
                              extraKeyPresses: recThis ? c.sessionKeyPresses : 0,
                              extraMouseClicks: recThis ? c.sessionMouseClicks : 0,
                              extraMouseScrolls: recThis
                                  ? c.sessionMouseScrolls
                                  : 0,
                              extraMouseDistancePx: recThis
                                  ? c.sessionMouseDistancePx
                                  : 0,
                              extraTrackedSeconds: recThis
                                  ? c.sessionElapsedSeconds
                                  : 0,
                              includePrefix: false,
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (recThis)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE53935).withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFFE53935),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            t(
                              'Next shot in ${c.secondsUntilNextCapture}s',
                              '距下次截屏 ${c.secondsUntilNextCapture}s',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (pausedThis)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFB8C00).withValues(alpha: .15),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        t('Paused', '已暂停'),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (c.displays.isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: PlanoraDropdown<String>(
                        labelText: t('Display', '屏幕'),
                        value: c.selectedDisplayId ?? c.displays.first.id,
                        items: [
                          for (final d in c.displays)
                            (d.id, '${d.name} (${d.width}×${d.height})'),
                        ],
                        onChanged: (v) => setState(() => c.selectedDisplayId = v),
                      ),
                    ),
                  PlanoraDropdown<int>(
                    labelText: t('Interval', '频率'),
                    value: project.intervalSeconds,
                    items: [
                      for (final sec in kWritingProcessIntervals)
                        (sec, _intervalLabel(sec)),
                    ],
                    onChanged: (v) => unawaited(c.updateInterval(project.id, v)),
                  ),
                  OutlinedButton.icon(
                    onPressed: c.isCapturing
                        ? null
                        : () => unawaited(c.captureNow(project.id)),
                    icon: Mark(Glyph.record, size: 15, color: colors.onSurface),
                    label: Text(t('Capture Now', '立即补拍')),
                  ),
                  if (recThis) ...[
                    OutlinedButton(
                      onPressed: () => unawaited(c.pauseRecording()),
                      child: Text(t('Pause', '暂停')),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD32F2F),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => unawaited(c.stopRecording()),
                      child: Text(t('Stop', '结束录制')),
                    ),
                  ] else if (pausedThis) ...[
                    FilledButton(
                      onPressed: c.resumeRecording,
                      child: Text(t('Resume', '继续录制')),
                    ),
                    OutlinedButton(
                      onPressed: () => unawaited(c.stopRecording()),
                      child: Text(t('Stop', '结束录制')),
                    ),
                  ] else
                    FilledButton.icon(
                      onPressed: () => unawaited(_confirmAndStartRecording(project)),
                      icon: Mark(
                        Glyph.record,
                        size: 16,
                        color: colors.onPrimary,
                      ),
                      label: Text(t('Start Recording', '开始录屏采集')),
                    ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LiquidSegmentedControl<WritingFrameFilter>(
                value: _filter,
                values: WritingFrameFilter.values,
                label: (f) => switch (f) {
                  WritingFrameFilter.all => t('All', '全部'),
                  WritingFrameFilter.selected => t('Selected', '已选'),
                  WritingFrameFilter.excluded => t('Excluded', '未选'),
                },
                onChanged: (f) => setState(() => _filter = f),
              ),
              Text(
                t(
                  'Selected $selectedCount / $totalCount',
                  '已选 $selectedCount / 共 $totalCount 张',
                ),
                style: TextStyle(
                  fontSize: 12.5,
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton(
                onPressed: selectedCount == totalCount
                    ? null
                    : () => unawaited(c.selectAllFrames(project.id)),
                child: Text(t('Select All', '全选')),
              ),
              TextButton(
                onPressed: selectedCount == 0
                    ? null
                    : () => unawaited(c.deselectAllFrames(project.id)),
                child: Text(t('Deselect', '全不选')),
              ),
              TextButton(
                onPressed: totalCount == 0
                    ? null
                    : () => unawaited(c.invertFrameSelection(project.id)),
                child: Text(t('Invert', '反选')),
              ),
              if (excludedCount > 0)
                TextButton(
                  onPressed: () =>
                      unawaited(_confirmDeleteExcluded(project, excludedCount)),
                  style: TextButton.styleFrom(foregroundColor: colors.error),
                  child: Text(
                    t('Delete Excluded ($excludedCount)', '删除未选 ($excludedCount)'),
                    style: TextStyle(
                      color: colors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: selectedCount == 0
                    ? null
                    : () => unawaited(_showStoryboardDialog(project)),
                icon: Mark(
                  Glyph.courses,
                  size: 15,
                  color: selectedCount == 0
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
                label: Text(t('Generate Storyboard', '生成 Storyboard')),
              ),
              FilledButton.icon(
                onPressed: selectedCount == 0
                    ? null
                    : () => unawaited(_showVideoExportDialog(project)),
                icon: Mark(Glyph.film, size: 15, color: colors.onPrimary),
                label: Text(t('Generate H.265 Video', '生成 H.265 视频')),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    project.frames.isEmpty
                        ? t(
                            'No screenshots yet. Click "Start Recording" to capture your full screen every ${project.intervalSeconds}s.',
                            '暂无截图。点击「开始录屏采集」，将每 ${project.intervalSeconds} 秒自动截取完整桌面画面。',
                          )
                        : t('No screenshots match this filter.', '当前筛选下没有截图。'),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(18),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 270,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 1.24,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, idx) {
                    final frame = visible[idx];
                    final seq = indexMap[frame.id] ?? (idx + 1);
                    final file = c.store.frameFile(project.id, frame.fileName);
                    return _WritingFrameTile(
                      frame: frame,
                      sequenceNumber: seq,
                      imageFile: file,
                      onInspect: () =>
                          unawaited(_showLightbox(project, frame.id)),
                      onToggle: () => unawaited(
                        c.toggleFrameIncluded(project.id, frame.id),
                      ),
                      onDelete: () =>
                          unawaited(_confirmDeleteFrame(project, frame)),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showNewProjectDialog() async {
    final titleCtl = TextEditingController();
    String? taskId;
    var interval = 60;
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) => AlertDialog(
          title: Text(t('New Writing Project', '新建写作项目')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: t('Project Title', '项目名称'),
                    hintText: t(
                      'e.g. IB Extended Essay — Biology',
                      '例如：IB EE 生物论文过程记录',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                PlanoraDropdown<String?>(
                  expanded: true,
                  labelText: t('Link Task', '关联任务'),
                  value: taskId,
                  items: [
                    (null, t('None (Optional)', '不关联任务（可选）')),
                    for (final task in widget.activeTasks.take(40))
                      (string(task, 'id'), string(task, 'title')),
                  ],
                  onChanged: (v) => setDialogState(() => taskId = v),
                ),
                const SizedBox(height: 12),
                PlanoraDropdown<int>(
                  expanded: true,
                  labelText: t('Capture Interval', '截屏频率'),
                  value: interval,
                  items: [
                    for (final sec in kWritingProcessIntervals)
                      (sec, _intervalLabel(sec)),
                  ],
                  onChanged: (v) => setDialogState(() => interval = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(t('Cancel', '取消')),
            ),
            FilledButton(
              onPressed: () {
                final task = widget.activeTasks
                    .where((e) => string(e, 'id') == taskId)
                    .firstOrNull;
                unawaited(
                  c.createProject(
                    title: titleCtl.text,
                    linkedTaskId: taskId,
                    linkedTaskTitle: task == null ? null : string(task, 'title'),
                    intervalSeconds: interval,
                  ),
                );
                Navigator.of(dialog).pop();
              },
              child: Text(t('Create', '创建')),
            ),
          ],
        ),
      ),
    );
    titleCtl.dispose();
  }

  Future<void> _showRenameDialog(WritingProject project) async {
    final ctl = TextEditingController(text: project.title);
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(t('Rename Project', '重命名项目')),
        content: TextField(controller: ctl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () {
              unawaited(c.renameProject(project.id, ctl.text));
              Navigator.of(dialog).pop();
            },
            child: Text(t('Save', '保存')),
          ),
        ],
      ),
    );
    ctl.dispose();
  }

  Future<void> _confirmDelete(WritingProject project) async {
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(t('Delete Project?', '删除写作项目？')),
        content: Text(
          t(
            'This removes "${project.title}" and all ${project.frames.length} screenshots.',
            '将删除「${project.title}」及其全部 ${project.frames.length} 张截图。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              unawaited(c.deleteProject(project.id));
              Navigator.of(dialog).pop();
            },
            child: Text(t('Delete', '删除')),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDeleteFrame(
    WritingProject project,
    WritingFrame frame,
  ) async {
    final stamp = DateFormat('yyyy-MM-dd HH:mm:ss').format(frame.capturedAt);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(t('Delete Screenshot?', '确认删除此截图？')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(stamp, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
              t(
                'Deleting screenshots cannot be undone, and the deletion (count and timestamps) will still be recorded in exported Storyboards.',
                '删除截图后无法恢复，且删除记录（数量与对应时间点）仍会被保留并写入导出的 Storyboard。确定删除吗？',
              ),
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(dialog).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(t('Delete', '确认删除')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await c.deleteFrame(project.id, frame.id);
      return true;
    }
    return false;
  }

  Future<void> _confirmDeleteExcluded(
    WritingProject project,
    int count,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          t('Delete $count Unselected Screenshots?', '确认删除 $count 张未选截图？'),
        ),
        content: Text(
          t(
            'Deleting excluded screenshots frees disk space, but the omitted count and timestamps will still be recorded in exported Storyboards. Continue?',
            '删除未选截图将永久移除本地图片以释放空间，但被删除的数量与对应时间点仍会被保留并记录在导出的 Storyboard 中。确定删除吗？',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(t('Delete', '确认删除')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await c.deleteExcludedFrames(project.id);
    }
  }

  Future<void> _showLightbox(WritingProject project, String initialId) async {
    var currentId = initialId;
    final noteCtl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) {
          final sorted = project.sortedFrames;
          final idx = sorted.indexWhere((f) => f.id == currentId);
          if (idx < 0) return const SizedBox.shrink();
          final frame = sorted[idx];
          if (noteCtl.text != frame.note) {
            noteCtl.text = frame.note;
          }
          final file = c.store.frameFile(project.id, frame.fileName);

          return AlertDialog(
            title: Row(
              children: [
                Text('#${(idx + 1).toString().padLeft(2, '0')} / ${sorted.length}'),
                const SizedBox(width: 10),
                Text(
                  DateFormat('yyyy-MM-dd HH:mm:ss').format(frame.capturedAt),
                  style: Theme.of(dialog).textTheme.bodyMedium,
                ),
                const Spacer(),
                IconButton(
                  icon: Mark(Glyph.left, size: 16),
                  onPressed: idx == 0
                      ? null
                      : () => setDialogState(() => currentId = sorted[idx - 1].id),
                ),
                IconButton(
                  icon: Mark(Glyph.right, size: 16),
                  onPressed: idx + 1 >= sorted.length
                      ? null
                      : () => setDialogState(() => currentId = sorted[idx + 1].id),
                ),
              ],
            ),
            content: SizedBox(
              width: 820,
              height: 500,
              child: Column(
                children: [
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: const Color(0xFF101216),
                      child: file.existsSync()
                          ? Image.file(file, fit: BoxFit.contain)
                          : Center(
                              child: Text(
                                t('Missing screenshot file', '截图文件不存在'),
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Checkbox(
                        value: frame.isIncluded,
                        onChanged: (_) async {
                          await c.toggleFrameIncluded(project.id, frame.id);
                          setDialogState(() {});
                        },
                      ),
                      Text(t('Include', '选入导出')),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: noteCtl,
                          decoration: InputDecoration(
                            hintText: t('Milestone note...', '备注（如：列大纲、正文修改）...'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          await c.updateFrameNote(
                            project.id,
                            frame.id,
                            noteCtl.text,
                          );
                          setDialogState(() {});
                        },
                        child: Text(t('Save Note', '保存备注')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final nextId = idx + 1 < sorted.length
                      ? sorted[idx + 1].id
                      : (idx > 0 ? sorted[idx - 1].id : null);
                  final deleted = await _confirmDeleteFrame(project, frame);
                  if (!deleted) return;
                  if (nextId == null && dialog.mounted) {
                    Navigator.of(dialog).pop();
                  } else if (nextId != null && dialog.mounted) {
                    setDialogState(() => currentId = nextId);
                  }
                },
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(dialog).colorScheme.error,
                ),
                child: Text(
                  t('Delete Frame', '删除此图'),
                  style: TextStyle(
                    color: Theme.of(dialog).colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialog).pop(),
                child: Text(t('Done', '完成')),
              ),
            ],
          );
        },
      ),
    );
    noteCtl.dispose();
  }

  Future<void> _showVideoExportDialog(WritingProject project) async {
    var secondsPerFrame = 1.0;
    var resolution = WritingVideoResolution.hd1080;
    var watermark = true;
    var exporting = false;
    WritingVideoExportResult? result;
    String? error;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) {
          final count = project.selectedFrames.length;
          return AlertDialog(
            title: Text(t('Export H.265 Writing Video', '导出 H.265 写作过程视频')),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    t(
                      'Compact H.265 (HEVC) encoding preserves text clarity across $count selected frames.',
                      '采用省空间且文字清晰的 H.265 编码导出已勾选的 $count 张截图。',
                    ),
                  ),
                  const SizedBox(height: 12),
                  PlanoraDropdown<double>(
                    expanded: true,
                    labelText: t('Seconds per frame', '每张时长'),
                    value: secondsPerFrame,
                    items: [
                      for (final s in kWritingVideoSecondsPerFrame) (s, '${s}s'),
                    ],
                    onChanged: (v) {
                      if (!exporting) setDialogState(() => secondsPerFrame = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  PlanoraDropdown<WritingVideoResolution>(
                    expanded: true,
                    labelText: t('Resolution', '分辨率'),
                    value: resolution,
                    items: [
                      for (final r in WritingVideoResolution.values)
                        (r, r.label),
                    ],
                    onChanged: (v) {
                      if (!exporting) setDialogState(() => resolution = v);
                    },
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('Show timestamp watermark', '右下角显示时间戳水印')),
                    value: watermark,
                    onChanged: exporting
                        ? null
                        : (v) => setDialogState(() => watermark = v ?? true),
                  ),
                  if (exporting) const LinearProgressIndicator(),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(dialog).colorScheme.error,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  if (result != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2E7D32).withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t("Exported", "导出成功")} · ${result!.codec} · ${_formatBytes(result!.byteSize)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (result!.fallbackReason.isNotEmpty)
                            Text(
                              result!.fallbackReason,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          const SizedBox(height: 6),
                          OutlinedButton(
                            onPressed: () => unawaited(
                              c.revealInExplorer(result!.outputPath),
                            ),
                            child: Text(t('Show in Explorer', '在资源管理器中定位')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: exporting ? null : () => Navigator.of(dialog).pop(),
                child: Text(t('Close', '关闭')),
              ),
              FilledButton(
                onPressed: exporting
                    ? null
                    : () async {
                        final loc = await getSaveLocation(
                          suggestedName: '${_sanitizeStem(project.title)}-H265.mp4',
                          acceptedTypeGroups: const [
                            XTypeGroup(label: 'MP4 Video', extensions: ['mp4']),
                          ],
                        );
                        if (loc == null) return;
                        setDialogState(() {
                          exporting = true;
                          error = null;
                          result = null;
                        });
                        try {
                          final exported = await c.exportVideo(
                            project: project,
                            secondsPerFrame: secondsPerFrame,
                            resolution: resolution,
                            showWatermark: watermark,
                            outputPath: loc.path,
                          );
                          setDialogState(() => result = exported);
                        } catch (e) {
                          setDialogState(() => error = e.toString());
                        } finally {
                          setDialogState(() => exporting = false);
                        }
                      },
                child: Text(t('Choose File & Export', '选择保存位置并导出')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showStoryboardDialog(WritingProject project) async {
    await c.flushActiveSessionMetrics();
    if (!mounted) return;
    var format = WritingStoryboardFormat.pdf;
    var layout = WritingStoryboardLayout.grid2x3;
    var language = Localizations.localeOf(context).languageCode == 'zh'
        ? WritingExportLanguage.chinese
        : WritingExportLanguage.english;
    var exporting = false;
    double progress = 0;
    WritingStoryboardExportResult? result;
    String? error;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialogState) {
          return AlertDialog(
            title: Text(t('Generate Writing Storyboard', '生成写作过程 Storyboard')),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LiquidSegmentedControl<WritingStoryboardFormat>(
                    value: format,
                    values: WritingStoryboardFormat.values,
                    label: (f) => f.label,
                    onChanged: (f) {
                      if (!exporting) setDialogState(() => format = f);
                    },
                  ),
                  const SizedBox(height: 10),
                  LiquidSegmentedControl<WritingStoryboardLayout>(
                    value: layout,
                    values: WritingStoryboardLayout.values,
                    label: (l) => l.label,
                    onChanged: (l) {
                      if (!exporting) setDialogState(() => layout = l);
                    },
                  ),
                  const SizedBox(height: 10),
                  LiquidSegmentedControl<WritingExportLanguage>(
                    value: language,
                    values: WritingExportLanguage.values,
                    label: (lang) => lang.label,
                    onChanged: (lang) {
                      if (!exporting) setDialogState(() => language = lang);
                    },
                  ),
                  const SizedBox(height: 10),
                  Builder(
                    builder: (_) {
                      final selCount = project.selectedFrames.length;
                      final totCount = project.totalCapturedCount;
                      final pages = (selCount / layout.framesPerPage)
                          .ceil()
                          .clamp(1, 9999);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t(
                              '$selCount selected frames across $pages portrait A4 page(s), including keyboard & mouse activity stats when recorded.',
                              '共 $selCount 张已选截图，将排成 $pages 页 A4 竖版页面（含工作期间键鼠操作统计、时间戳与备注）。',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(dialog)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          if (selCount < totCount) ...[
                            const SizedBox(height: 4),
                            Text(
                              t(
                                'Note: Selected $selCount of $totCount captured frames. Unselected and deleted timestamps will be listed clearly in the Storyboard audit section.',
                                '提示：已选 $selCount / 共采集 $totCount 张。未选与已删除截图的时间点将在 Storyboard 顶部审计说明中明确标注。',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  if (exporting) LinearProgressIndicator(value: progress),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(dialog).colorScheme.error,
                        fontSize: 12.5,
                      ),
                    ),
                  if (result != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2E7D32).withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t("Storyboard Ready", "生成成功")} · ${result!.pageCount}p · ${_formatBytes(result!.byteSize)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          OutlinedButton(
                            onPressed: () => unawaited(
                              c.revealInExplorer(result!.primaryPath),
                            ),
                            child: Text(t('Show in Explorer', '在资源管理器中定位')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: exporting ? null : () => Navigator.of(dialog).pop(),
                child: Text(t('Close', '关闭')),
              ),
              FilledButton(
                onPressed: exporting
                    ? null
                    : () async {
                        final loc = await getSaveLocation(
                          suggestedName:
                              '${_sanitizeStem(project.title)}-Storyboard.${format.id}',
                          acceptedTypeGroups: [
                            XTypeGroup(
                              label: format.label,
                              extensions: [format.id],
                            ),
                          ],
                        );
                        if (loc == null) return;
                        setDialogState(() {
                          exporting = true;
                          progress = 0;
                          error = null;
                          result = null;
                        });
                        try {
                          final exported = await c.exportStoryboard(
                            project: project,
                            options: WritingStoryboardOptions(
                              format: format,
                              layout: layout,
                              language: language,
                            ),
                            outputPath: loc.path,
                            onProgress: (p) {
                              if (dialog.mounted) {
                                setDialogState(() => progress = p);
                              }
                            },
                          );
                          setDialogState(() => result = exported);
                        } catch (e) {
                          setDialogState(() => error = e.toString());
                        } finally {
                          setDialogState(() => exporting = false);
                        }
                      },
                child: Text(t('Choose File & Generate', '选择保存位置并生成')),
              ),
            ],
          );
        },
      ),
    );
  }

  String _intervalLabel(int seconds) => seconds < 60
      ? t('Every ${seconds}s', '每 $seconds 秒')
      : t('Every ${seconds ~/ 60} min', '每 ${seconds ~/ 60} 分钟');

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final hrs = mins ~/ 60;
    final remM = mins % 60;
    final remS = seconds % 60;
    if (hrs > 0) return '${hrs}h ${remM}m';
    if (mins > 0) return '${mins}m ${remS}s';
    return '${remS}s';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _sanitizeStem(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[/\\:?*"<>|]'), '-').trim();
    return cleaned.isEmpty ? 'Planora-Writing-Process' : cleaned;
  }
}

class _WritingFrameTile extends StatelessWidget {
  final WritingFrame frame;
  final int sequenceNumber;
  final File imageFile;
  final VoidCallback onInspect;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _WritingFrameTile({
    required this.frame,
    required this.sequenceNumber,
    required this.imageFile,
    required this.onInspect,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = dark ? const Color(0xff232428) : Colors.white;
    final border = frame.isIncluded
        ? colors.primary.withValues(alpha: .75)
        : (dark
              ? Colors.white.withValues(alpha: .10)
              : Colors.black.withValues(alpha: .10));

    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border, width: frame.isIncluded ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InkWell(
                      onTap: onInspect,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: .06),
                        child: Opacity(
                          opacity: frame.isIncluded ? 1.0 : 0.42,
                          child: imageFile.existsSync()
                              ? Image(
                                  image: ResizeImage(
                                    FileImage(imageFile),
                                    width: 520,
                                  ),
                                  fit: BoxFit.contain,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .72),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '#${sequenceNumber.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Tooltip(
                      message: frame.isIncluded ? 'Included' : 'Excluded',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onToggle,
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: frame.isIncluded
                                ? colors.primary
                                : Colors.black.withValues(alpha: .52),
                            border: Border.all(
                              color: Colors.white,
                              width: 1.6,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .28),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child: frame.isIncluded
                              ? const Center(
                                  child: Mark(
                                    Glyph.check,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    DateFormat('MM-dd HH:mm:ss').format(frame.capturedAt),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: Mark(
                    Glyph.trash,
                    size: 14,
                    color: colors.error,
                  ),
                  onPressed: onDelete,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(2),
                ),
              ],
            ),
            if (frame.note.trim().isNotEmpty)
              Text(
                frame.note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}
