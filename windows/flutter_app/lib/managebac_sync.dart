import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'glyphs.dart';
import 'managebac.dart';
import 'workspace.dart';

enum ManageBacSyncPhase {
  idle,
  authenticating,
  verifying,
  loadingCourses,
  loadingUnits,
  loadingTasks,
  loadingTaskInstructions,
  loadingWorkspace,
  importing,
  completed,
  needsLogin,
  failed,
}

String _tr(BuildContext context, String en, String zh) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

Future<T?> showManageBacBrowser<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required bool barrierDismissible,
}) {
  if (!Platform.isAndroid) {
    return showDialog<T>(context: context, builder: builder,
        barrierDismissible: barrierDismissible);
  }
  // Do not composite the onboarding/settings screen behind a native WebView.
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<T>(
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => Scaffold(body: SafeArea(child: builder(context))),
  ));
}

/// Native Mac-parity ManageBac connection & silent sync dialog.
/// - Connect mode loads `https://signin.managebac.com/` without manual school domain entry.
/// - Quick/Full Sync mode keeps WebView2 hidden while cookies are valid and only
///   reveals login if the session expired.
class ManageBacConnectionFlowDialog extends StatefulWidget {
  final Workspace db;
  final ManageBacSyncMode syncMode;
  final String? initialSchoolHost;
  final VoidCallback onWorkspaceUpdated;
  final bool allowSkip;
  final VoidCallback? onSkip;

  const ManageBacConnectionFlowDialog({
    super.key,
    required this.db,
    this.syncMode = ManageBacSyncMode.full,
    this.initialSchoolHost,
    required this.onWorkspaceUpdated,
    this.allowSkip = false,
    this.onSkip,
  });

  @override
  State<ManageBacConnectionFlowDialog> createState() =>
      _ManageBacConnectionFlowDialogState();
}

class _ManageBacConnectionFlowDialogState
    extends State<ManageBacConnectionFlowDialog> {
  final GlobalKey _webViewKey = GlobalKey();
  WebViewEnvironment? _env;
  InAppWebViewController? _controller;
  Timer? _probeTimer;
  Timer? _watchdog;

  late final bool _isConnect =
      widget.initialSchoolHost == null || widget.initialSchoolHost!.isEmpty;
  late ManageBacSyncPhase _phase =
      _isConnect ? ManageBacSyncPhase.authenticating : ManageBacSyncPhase.verifying;
  late final URLRequest _initialRequest = URLRequest(
    url: WebUri(_initialUri.toString()),
  );

  String? _schoolHost;
  String? _errorText;
  String? _inlineBanner;
  ManageBacSyncPhase? _recoveryPhase;
  int _pageLoadGeneration = 0;
  int _completedSteps = 0;
  bool _handlingPage = false;
  bool _needsAnotherPageCheck = false;
  bool _usedBatchTasks = false;
  bool _envReady = false;
  bool _closed = false;

  final List<RecordData> _courses = [];
  final List<RecordData> _units = [];
  final Map<String, RecordData> _tasksByRemoteId = {};
  final List<RecordData> _messages = [];
  bool _notificationsHydrated = false;
  final List<RecordData> _schedule = [];
  RecordData? _attendanceOverview;
  final List<String> _skippedItems = [];

  List<String> _taskPaths = const [];
  final List<int> _pendingTaskIndices = [];
  int _taskPathIndex = 0;
  late final List<String> _workspacePaths = ManageBacSyncPolicy.workspacePaths(
    widget.syncMode,
    messages: widget.db.preferences['manageBacSyncMessages'] != false,
    timetable: widget.db.preferences['manageBacSyncTimetable'] != false,
  );
  int _workspacePathIndex = 0;

  @override
  void initState() {
    super.initState();
    _initEnvironment();
  }

  @override
  void dispose() {
    _closed = true;
    _probeTimer?.cancel();
    _watchdog?.cancel();
    _env?.dispose();
    super.dispose();
  }

  Future<void> _initEnvironment() async {
    if (!Platform.isWindows && !Platform.isAndroid) {
      if (mounted) {
        setState(() {
          _phase = ManageBacSyncPhase.failed;
          _errorText = _tr(
            context,
            'ManageBac sync requires Windows WebView2 or Android WebView.',
            'ManageBac 同步仅支持 Windows WebView2 或 Android WebView。',
          );
        });
      }
      return;
    }
    if (Platform.isAndroid) {
      if (mounted && !_closed) {
        setState(() => _envReady = true);
      }
      return;
    }
    if (await WebViewEnvironment.getAvailableVersion() == null) {
      if (mounted) {
        setState(() {
          _phase = ManageBacSyncPhase.failed;
          _errorText = _tr(
            context,
            'Microsoft Edge WebView2 Runtime is required for ManageBac sign-in.',
            '需要安装 Microsoft Edge WebView2 运行时才能登录与同步 ManageBac。',
          );
        });
      }
      return;
    }
    final env = await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(
        userDataFolder:
            '${widget.db.folder.path}${Platform.pathSeparator}ManageBacWebView',
      ),
    );
    if (!mounted || _closed) {
      await env.dispose();
      return;
    }
    setState(() {
      _env = env;
      _envReady = true;
    });
  }

  Uri get _initialUri {
    if (_isConnect) return Uri.parse(kManageBacSignInUrl);
    return manageBacSchoolHomeUrl(widget.initialSchoolHost!) ??
        Uri.parse(kManageBacSignInUrl);
  }

  bool get _showsWebView =>
      _phase == ManageBacSyncPhase.authenticating ||
      _phase == ManageBacSyncPhase.needsLogin;

  Future<void> _loadUrl(
    Uri uri, {
    int timeoutSeconds = 22,
    bool useWatchdog = true,
  }) async {
    _pageLoadGeneration++;
    _needsAnotherPageCheck = false;
    final gen = _pageLoadGeneration;
    _watchdog?.cancel();
    if (useWatchdog && !_showsWebView) {
      _watchdog = Timer(Duration(seconds: timeoutSeconds), () {
        if (gen != _pageLoadGeneration) return;
        _handleTimeout();
      });
    }
    await _controller?.loadUrl(
      urlRequest: URLRequest(url: WebUri(uri.toString())),
    );
  }

  void _pauseWithError(String message) {
    if (!mounted || _closed) return;
    _recoveryPhase =
        (_phase == ManageBacSyncPhase.loadingTasks ||
            _phase == ManageBacSyncPhase.loadingWorkspace)
        ? _phase
        : null;
    setState(() {
      _phase = ManageBacSyncPhase.failed;
      _errorText = message;
    });
  }

  void _handleTimeout() {
    if (!mounted || _closed || _showsWebView) return;
    if (_phase == ManageBacSyncPhase.loadingTaskInstructions) {
      unawaited(_advanceToWorkspace());
      return;
    }
    _pauseWithError(
      _tr(
        context,
        'The ManageBac page took too long to respond.',
        'ManageBac 页面响应超时，请检查网络或代理后重试。',
      ),
    );
  }

  Future<bool> _isAuthenticatedStudentPage() async {
    final c = _controller;
    if (c == null) return false;
    try {
      final webUri = await c.getUrl();
      final uri = Uri.tryParse(webUri?.toString() ?? '');
      if (uri == null ||
          uri.scheme != 'https' ||
          !isManageBacHost(uri.host) ||
          uri.host.startsWith('signin.') ||
          !uri.path.startsWith('/student') ||
          uri.path.toLowerCase().contains('login') ||
          uri.path.toLowerCase().contains('sign_in')) {
        return false;
      }
      final res = await c.callAsyncJavaScript(
        functionBody:
            'return Boolean(document.readyState !== "loading" && location.pathname.startsWith("/student") && !document.querySelector(\'input[type="password"]\') && (document.querySelector("main") || document.querySelector(\'a[href*="/student/tasks_and_deadlines"]\') || document.querySelector(\'a[href*="/student/classes"]\')));',
      );
      return res?.value == true;
    } catch (_) {
      return false;
    }
  }

  void _scheduleAuthProbe() {
    _probeTimer?.cancel();
    if (!_showsWebView && _phase != ManageBacSyncPhase.verifying) return;
    _probeTimer = Timer(const Duration(milliseconds: 650), () async {
      if (!mounted || _closed) return;
      if (!_showsWebView && _phase != ManageBacSyncPhase.verifying) return;
      await _checkCurrentPage();
    });
  }

  Future<void> _checkCurrentPage() async {
    if (_handlingPage) {
      _needsAnotherPageCheck = true;
      return;
    }
    if (!mounted || _closed || _controller == null) return;
    _handlingPage = true;
    try {
      do {
        _needsAnotherPageCheck = false;
        final rawUrl = (await _controller?.getUrl())?.toString() ?? '';
        final uri = Uri.tryParse(rawUrl);
        if (uri == null) continue;

        if (_phase == ManageBacSyncPhase.authenticating ||
            _phase == ManageBacSyncPhase.verifying ||
            _phase == ManageBacSyncPhase.needsLogin) {
          if (await _isAuthenticatedStudentPage()) {
            _watchdog?.cancel();
            _probeTimer?.cancel();
            final host = uri.host.toLowerCase();
            if (widget.initialSchoolHost != null &&
                widget.initialSchoolHost!.isNotEmpty &&
                host != widget.initialSchoolHost!.toLowerCase()) {
              if (!mounted) return;
              _pauseWithError(
                _tr(
                  context,
                  'Signed in to a different ManageBac school ($host).',
                  '登录的学校域名（$host）与已绑定学校不一致。',
                ),
              );
              return;
            }
            setState(() {
              _schoolHost = host;
              _inlineBanner = null;
              _recoveryPhase = null;
              _completedSteps = 2;
              _phase = ManageBacSyncPhase.loadingCourses;
            });
            await _loadUrl(Uri.https(host, '/student/classes/my'));
            return;
          }
          // If silent sync redirected to sign-in or password screen, reveal login page.
          if (_phase == ManageBacSyncPhase.verifying &&
              (uri.host.contains('signin') ||
                  uri.path.toLowerCase().contains('login') ||
                  uri.path.toLowerCase().contains('sign_in'))) {
            _watchdog?.cancel();
            setState(() => _phase = ManageBacSyncPhase.authenticating);
          }
          continue;
        }

        if (_phase == ManageBacSyncPhase.loadingCourses) {
          if (!uri.path.startsWith('/student/classes')) continue;
          await _readCourses();
        } else if (_phase == ManageBacSyncPhase.loadingTasks) {
          if (_taskPathIndex < _taskPaths.length) {
            final expectedBase = _taskPaths[_taskPathIndex].split('?').first;
            if (!uri.path.startsWith(expectedBase)) continue;
          }
          await _readTasksPage(uri);
        } else if (_phase == ManageBacSyncPhase.loadingWorkspace) {
          if (_workspacePathIndex < _workspacePaths.length &&
              !uri.path.startsWith(_workspacePaths[_workspacePathIndex])) {
            continue;
          }
          await _readWorkspacePage(uri);
        }
      } while (_needsAnotherPageCheck && mounted && !_closed && _controller != null);
    } catch (e) {
      if (mounted && !_closed && !_showsWebView) {
        _pauseWithError(e.toString());
      }
    } finally {
      _handlingPage = false;
    }
  }

  void _mergeTaskRows(List<RecordData> rows, {String fallbackSubject = ''}) {
    for (final row in rows) {
      final norm = normalizeScrapedManageBacTask(
        row,
        _schoolHost!,
        fallbackSubject: fallbackSubject,
      );
      if (norm == null) continue;
      final key = string(norm, 'remoteIdentifier');
      final prev = _tasksByRemoteId[key];
      _tasksByRemoteId[key] = prev == null
          ? norm
          : {
              ...prev,
              ...norm,
              if (string(norm, 'subject').isEmpty) 'subject': prev['subject'],
              if (string(norm, 'remoteInstructions').isEmpty &&
                  string(prev, 'remoteInstructions').isNotEmpty)
                'remoteInstructions': prev['remoteInstructions'],
            };
    }
  }

  String _sourceViewForPath(String currentPath) => currentPath.contains('view=past')
      ? 'past'
      : currentPath.contains('view=overdue')
      ? 'overdue'
      : currentPath.contains('/core_tasks')
      ? 'course'
      : 'upcoming';

  String _fallbackSubjectForPath(String currentPath, String sourceView) =>
      sourceView == 'course'
      ? _courses
                .where(
                  (c) => currentPath.contains(
                    '/${string(c, 'remoteIdentifier')}/',
                  ),
                )
                .map((c) => string(c, 'name'))
                .firstOrNull ??
            ''
      : '';

  Future<void> _readCourses() async {
    _watchdog?.cancel();
    final res = await _controller!.callAsyncJavaScript(
      functionBody: _courseScript,
      arguments: {'pageBatchSize': Platform.isAndroid ? 1 : 10},
    );
    final raw = res?.value;
    if (!mounted || _closed) return;
    if (raw is! String) throw StateError('Unable to read courses.');
    final payload = jsonDecode(raw) as RecordData;
    _courses
      ..clear()
      ..addAll(records(payload, 'courses'));

    if (mounted) {
      setState(() {
        _completedSteps = 3;
        _phase = ManageBacSyncPhase.loadingUnits;
      });
    }

    // Fetch course details (units + teachers) using 6-way parallel same-origin fetch.
    _units.clear();
    if (_courses.isNotEmpty) {
      final courseArgs = jsonEncode([
        for (final c in _courses)
          if (string(c, 'detailURL').isNotEmpty)
            {
              'courseIdentifier': string(c, 'remoteIdentifier'),
              'detailURL': string(c, 'detailURL'),
            },
      ]);
      final detailRes = await _controller!.callAsyncJavaScript(
        functionBody: 'const courseRequests = $courseArgs;\n$_courseDetailsScript',
      );
      final detailRaw = detailRes?.value;
      if (detailRaw is String) {
        final list = (jsonDecode(detailRaw) as List).whereType<RecordData>();
        final byId = {
          for (final d in list) string(d, 'courseIdentifier'): d,
        };
        for (var i = 0; i < _courses.length; i++) {
          final cid = string(_courses[i], 'remoteIdentifier');
          final det = byId[cid];
          if (det == null) continue;
          final existingTeachers = (_courses[i]['teacherNames'] as List? ?? [])
              .whereType<String>()
              .toSet();
          final extraTeachers = (det['teacherNames'] as List? ?? [])
              .whereType<String>()
              .toSet();
          _courses[i] = {
            ..._courses[i],
            'teacherNames': {...existingTeachers, ...extraTeachers}.toList()
              ..sort(),
            if (_courses[i]['programmeText'] == null &&
                det['programmeText'] != null)
              'programmeText': det['programmeText'],
          };
          _units.addAll(records(det, 'units'));
        }
      }
    }

    _taskPaths = ManageBacSyncPolicy.taskPaths(
      widget.syncMode,
      [for (final c in _courses) string(c, 'remoteIdentifier')],
    );
    _pendingTaskIndices.clear();
    _usedBatchTasks = true;
    _taskPathIndex = 0;
    if (mounted) {
      setState(() {
        _completedSteps = 4;
        _phase = ManageBacSyncPhase.loadingTasks;
      });
    }

    // Batch-fetch all task pages via 6-way parallel same-origin fetch; fall back to
    // sequential WebView navigation only for pages that fail or need JS hydration.
    if (_taskPaths.isNotEmpty) {
      final taskReqs = [
        for (var i = 0; i < _taskPaths.length; i++)
          {
            'index': i,
            'path': _taskPaths[i],
            'sourceView': _sourceViewForPath(_taskPaths[i]),
          },
      ];
      final recognized = <int>{};
      try {
        final batchRes = await _controller!
            .callAsyncJavaScript(
              functionBody:
                  'const taskRequests = ${jsonEncode(taskReqs)};\n$_batchTasksScript',
            )
            .timeout(const Duration(seconds: 18));
        final batchRaw = batchRes?.value;
        if (batchRaw is String) {
          final items = (jsonDecode(batchRaw) as List).whereType<RecordData>();
          for (final item in items) {
            final idx = (item['index'] as num?)?.toInt();
            if (idx == null || item['pageRecognized'] != true) continue;
            if (idx < 0 || idx >= _taskPaths.length) continue;
            recognized.add(idx);
            final path = _taskPaths[idx];
            final sv = _sourceViewForPath(path);
            _mergeTaskRows(
              records(item, 'records'),
              fallbackSubject: _fallbackSubjectForPath(path, sv),
            );
          }
        }
      } catch (_) {}
      for (var i = 0; i < _taskPaths.length; i++) {
        if (!recognized.contains(i)) _pendingTaskIndices.add(i);
      }
    }

    if (_pendingTaskIndices.isEmpty) {
      await _readTaskInstructions();
    } else {
      _taskPathIndex = _pendingTaskIndices.removeAt(0);
      await _loadUrl(Uri.https(_schoolHost!, _taskPaths[_taskPathIndex]));
    }
  }

  Future<void> _readTasksPage(Uri currentUri) async {
    _watchdog?.cancel();
    if (_taskPathIndex < _taskPaths.length) {
      final currentPath = _taskPaths[_taskPathIndex];
      final sourceView = _sourceViewForPath(currentPath);
      final courseFallback = _fallbackSubjectForPath(currentPath, sourceView);
      final res = await _controller!.callAsyncJavaScript(
        functionBody:
            'const sourceView = ${jsonEncode(sourceView)};\n$_taskScript',
      );
      final raw = res?.value;
      if (raw is String) {
        final parsed = jsonDecode(raw) as RecordData;
        _mergeTaskRows(
          records(parsed, 'records'),
          fallbackSubject: courseFallback,
        );
      }
    }

    if (_usedBatchTasks) {
      if (_pendingTaskIndices.isNotEmpty) {
        _taskPathIndex = _pendingTaskIndices.removeAt(0);
        await _loadUrl(Uri.https(_schoolHost!, _taskPaths[_taskPathIndex]));
      } else {
        await _readTaskInstructions();
      }
      return;
    }
    _taskPathIndex++;
    if (_taskPathIndex < _taskPaths.length) {
      await _loadUrl(Uri.https(_schoolHost!, _taskPaths[_taskPathIndex]));
    } else {
      await _readTaskInstructions();
    }
  }

  Future<void> _readTaskInstructions() async {
    if (!mounted || _closed) return;
    _watchdog?.cancel();
    setState(() => _phase = ManageBacSyncPhase.loadingTaskInstructions);

    // Only fetch teacher instructions for INCOMPLETE tasks without cached text;
    // historical/completed tasks can be fetched on-demand when opened individually.
    final urls = selectManageBacInstructionUrls(
      _tasksByRemoteId.values,
      _schoolHost,
      mode: widget.syncMode,
    );

    if (urls.isNotEmpty) {
      final budget = widget.syncMode == ManageBacSyncMode.quick ? 5000 : 10000;
      try {
        final res = await _controller!
            .callAsyncJavaScript(
              functionBody:
                  'const taskURLs = ${jsonEncode(urls)};\nconst budgetMilliseconds = $budget;\n$_taskInstructionsBatchScript',
            )
            .timeout(Duration(milliseconds: budget + 3000));
        final raw = res?.value;
        if (raw is String) {
          final items = (jsonDecode(raw) as List).whereType<RecordData>();
          final byUrl = {
            for (final item in items)
              string(item, 'url'): string(item, 'instructions'),
          };
          for (final key in _tasksByRemoteId.keys.toList()) {
            final task = _tasksByRemoteId[key]!;
            final normalizedUrl =
                manageBacTaskDetailUrl(
                  string(task, 'externalURLString'),
                  _schoolHost,
                )?.toString() ??
                string(task, 'externalURLString');
            final inst =
                (byUrl[normalizedUrl] ??
                        byUrl[string(task, 'externalURLString')])
                    ?.trim() ??
                '';
            if (inst.isNotEmpty) {
              _tasksByRemoteId[key] = {...task, 'remoteInstructions': inst};
            }
          }
        }
      } catch (_) {
        // Teacher instruction slowness or failure must never fail the task sync.
      }
    }

    await _advanceToWorkspace();
  }

  Future<void> _advanceToWorkspace() async {
    if (!mounted || _closed) return;
    if (_phase == ManageBacSyncPhase.loadingWorkspace ||
        _phase == ManageBacSyncPhase.importing ||
        _phase == ManageBacSyncPhase.completed) {
      return;
    }
    _watchdog?.cancel();
    setState(() => _completedSteps = 5);
    _workspacePathIndex = 0;
    if (_workspacePaths.isEmpty) {
      await _finishImport();
      return;
    }
    setState(() => _phase = ManageBacSyncPhase.loadingWorkspace);
    await _loadUrl(
      Uri.https(_schoolHost!, _workspacePaths.first),
      timeoutSeconds: 35,
    );
  }

  Future<void> _readWorkspacePage(Uri uri) async {
    _watchdog?.cancel();
    try {
      if (uri.path.startsWith('/student/notifications')) {
        await _controller!.callAsyncJavaScript(
          functionBody: _notificationHistoryScript,
        );
      }
      final res = await _controller!.callAsyncJavaScript(
        functionBody:
            'const courseRecords = ${jsonEncode(_courses)};\n$_workspaceScript',
      );
      final raw = res?.value;
      if (raw is String) {
        final parsed = jsonDecode(raw) as RecordData;
        final loadedMessages = records(parsed, 'messages');
        _messages.addAll(loadedMessages);
        if (uri.path.startsWith('/student/notifications') &&
            (loadedMessages.isNotEmpty ||
                parsed['notificationsLoadedEmpty'] == true)) {
          _notificationsHydrated = true;
        }
        _schedule.addAll(records(parsed, 'schedule'));
        if (parsed['attendanceOverview'] is RecordData) {
          _attendanceOverview = parsed['attendanceOverview'] as RecordData;
        }
      }
    } catch (_) {
      final path = _workspacePaths[_workspacePathIndex];
      _skippedItems.add(path.contains('notifications') ? 'Messages' : 'Timetable');
    }

    _workspacePathIndex++;
    if (_workspacePathIndex < _workspacePaths.length) {
      await _loadUrl(
        Uri.https(_schoolHost!, _workspacePaths[_workspacePathIndex]),
        timeoutSeconds: 35,
      );
    } else {
      await _finishImport();
    }
  }

  Future<void> _finishImport() async {
    if (!mounted || _closed) return;
    setState(() {
      _completedSteps = 6;
      _phase = ManageBacSyncPhase.importing;
    });

    final syncMessages = _workspacePaths.contains('/student/notifications');
    final syncTimetable = _workspacePaths.contains('/student/timetables');
    await widget.db.syncManageBacSnapshot(
      schoolHost: _schoolHost!,
      courses: _courses,
      units: _units,
      tasks: _tasksByRemoteId.values.toList(),
      messages: syncMessages && (_messages.isNotEmpty || _notificationsHydrated)
          ? _messages
          : null,
      schedule: syncTimetable ? _schedule : null,
      attendanceOverview: syncTimetable ? _attendanceOverview : null,
      syncMode: widget.syncMode.id,
      skippedItems: _skippedItems,
    );
    widget.onWorkspaceUpdated();
    if (mounted) {
      setState(() {
        _completedSteps = 7;
        _phase = ManageBacSyncPhase.completed;
      });
    }
  }

  void _retry() {
    final recover = _recoveryPhase;
    setState(() {
      _errorText = null;
      _inlineBanner = null;
      _recoveryPhase = null;
      if (recover == ManageBacSyncPhase.loadingTasks &&
          _schoolHost != null &&
          _taskPathIndex < _taskPaths.length) {
        _phase = ManageBacSyncPhase.loadingTasks;
        unawaited(_loadUrl(Uri.https(_schoolHost!, _taskPaths[_taskPathIndex])));
      } else if (recover == ManageBacSyncPhase.loadingWorkspace &&
          _schoolHost != null &&
          _workspacePathIndex < _workspacePaths.length) {
        _phase = ManageBacSyncPhase.loadingWorkspace;
        unawaited(
          _loadUrl(
            Uri.https(_schoolHost!, _workspacePaths[_workspacePathIndex]),
            timeoutSeconds: 35,
          ),
        );
      } else if (_schoolHost == null) {
        _phase = ManageBacSyncPhase.authenticating;
        unawaited(_loadUrl(Uri.parse(kManageBacSignInUrl), useWatchdog: false));
      } else {
        _phase = ManageBacSyncPhase.verifying;
        unawaited(_loadUrl(manageBacSchoolHomeUrl(_schoolHost!)!));
      }
    });
  }

  void _skipFailedStep() {
    final recover = _recoveryPhase;
    if (recover == ManageBacSyncPhase.loadingTasks && _schoolHost != null) {
      if (_taskPathIndex < _taskPaths.length) {
        _skippedItems.add(_taskPaths[_taskPathIndex]);
      }
      setState(() {
        _errorText = null;
        _recoveryPhase = null;
        _phase = ManageBacSyncPhase.loadingTasks;
      });
      if (_usedBatchTasks) {
        if (_pendingTaskIndices.isNotEmpty) {
          _taskPathIndex = _pendingTaskIndices.removeAt(0);
          unawaited(_loadUrl(Uri.https(_schoolHost!, _taskPaths[_taskPathIndex])));
        } else {
          unawaited(_readTaskInstructions());
        }
        return;
      }
      _taskPathIndex++;
      if (_taskPathIndex < _taskPaths.length) {
        unawaited(_loadUrl(Uri.https(_schoolHost!, _taskPaths[_taskPathIndex])));
      } else {
        unawaited(_readTaskInstructions());
      }
      return;
    }
    if (recover == ManageBacSyncPhase.loadingWorkspace && _schoolHost != null) {
      if (_workspacePathIndex < _workspacePaths.length) {
        final path = _workspacePaths[_workspacePathIndex];
        _skippedItems.add(
          path.contains('notifications') ? 'Messages' : 'Timetable',
        );
      }
      setState(() {
        _errorText = null;
        _recoveryPhase = null;
        _phase = ManageBacSyncPhase.loadingWorkspace;
      });
      _workspacePathIndex++;
      if (_workspacePathIndex < _workspacePaths.length) {
        unawaited(
          _loadUrl(
            Uri.https(_schoolHost!, _workspacePaths[_workspacePathIndex]),
            timeoutSeconds: 35,
          ),
        );
      } else {
        unawaited(_finishImport());
      }
    }
  }

  void _handleSkipDialog() {
    _watchdog?.cancel();
    _probeTimer?.cancel();
    Navigator.pop(context, false);
    widget.onSkip?.call();
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => _tr(context, en, zh);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: dark ? const Color(0xff1e1f23) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: dark
              ? Colors.white.withValues(alpha: .12)
              : Colors.black.withValues(alpha: .10),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: _showsWebView ? 960 : 620,
        height: _showsWebView ? 680 : 520,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: dark
                        ? Colors.white.withValues(alpha: .08)
                        : Colors.black.withValues(alpha: .08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Mark(Glyph.courses, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _showsWebView
                          ? t('ManageBac Official Sign In', 'ManageBac 官方登录')
                          : t('ManageBac Sync', 'ManageBac 同步'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_showsWebView)
                    TextButton(
                      onPressed: () {
                        setState(() => _inlineBanner = null);
                        unawaited(_controller?.reload());
                      },
                      child: Text(t('Reload', '刷新')),
                    ),
                  if (_phase == ManageBacSyncPhase.failed &&
                      _recoveryPhase != null)
                    TextButton(
                      onPressed: _skipFailedStep,
                      child: Text(t('Skip Step', '跳过此项')),
                    ),
                  if (_phase == ManageBacSyncPhase.failed)
                    TextButton(
                      onPressed: _retry,
                      child: Text(t('Try Again', '重试')),
                    ),
                  if (widget.allowSkip && _phase != ManageBacSyncPhase.completed)
                    TextButton(
                      onPressed: _handleSkipDialog,
                      child: Text(t('Skip for Now', '跳过，稍后连接')),
                    ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      _phase == ManageBacSyncPhase.completed,
                    ),
                    child: Text(
                      _phase == ManageBacSyncPhase.completed
                          ? t('Done', '完成')
                          : t('Cancel', '取消'),
                    ),
                  ),
                ],
              ),
            ),
            if (_inlineBanner != null && _showsWebView)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: colors.errorContainer.withValues(alpha: dark ? .35 : .65),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _inlineBanner!,
                        style: TextStyle(fontSize: 12.5, color: colors.onSurface),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() => _inlineBanner = null);
                        unawaited(_controller?.reload());
                      },
                      child: Text(t('Reload', '刷新')),
                    ),
                    IconButton(
                      onPressed: () => setState(() => _inlineBanner = null),
                      icon: const Mark(Glyph.close, size: 13),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    if (_envReady)
                      Positioned(
                        left: Platform.isAndroid || _showsWebView
                            ? 0
                            : -(constraints.maxWidth + 4000),
                        top: 0,
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        child: InAppWebView(
                          key: _webViewKey,
                          webViewEnvironment: _env,
                          initialUrlRequest: _initialRequest,
                          initialSettings: InAppWebViewSettings(
                            useShouldOverrideUrlLoading: true,
                            isInspectable: false,
                            supportZoom: true,
                          ),
                          onWebViewCreated: (c) => _controller = c,
                          onCreateWindow: (c, action) async {
                            final scheme =
                                action.request.url?.scheme.toLowerCase() ?? '';
                            if (scheme == 'https' || scheme == 'http') {
                              await c.loadUrl(urlRequest: action.request);
                            }
                            return false;
                          },
                          shouldOverrideUrlLoading: (_, action) async {
                            final uri = Uri.tryParse(
                              action.request.url?.toString() ?? '',
                            );
                            final allowed = shouldAllowManageBacNavigation(
                              uri: uri,
                              isForMainFrame: action.isForMainFrame,
                              interactiveAuth: _showsWebView,
                            );
                            return allowed
                                ? NavigationActionPolicy.ALLOW
                                : NavigationActionPolicy.CANCEL;
                          },
                          onLoadStop: (_, _) {
                            _watchdog?.cancel();
                            if (_inlineBanner != null && mounted && !_closed) {
                              setState(() => _inlineBanner = null);
                            }
                            _scheduleAuthProbe();
                            unawaited(_checkCurrentPage());
                          },
                          onUpdateVisitedHistory: (_, _, _) =>
                              _scheduleAuthProbe(),
                          onReceivedError: (_, req, err) {
                            if (req.isForMainFrame != true ||
                                !mounted ||
                                _closed) {
                              return;
                            }
                            if (isIgnorableWebViewError(
                              errorTypeName: err.type.toString(),
                              description: err.description,
                            )) {
                              return;
                            }
                            if (_showsWebView) {
                              setState(() {
                                _inlineBanner = t(
                                  'Page load interrupted. You can continue signing in or reload.',
                                  '页面加载中断，可继续操作或点击右上角刷新。',
                                );
                              });
                              return;
                            }
                            _watchdog?.cancel();
                            _pauseWithError(
                              t(
                                'ManageBac could not be reached.',
                                '无法加载 ManageBac，请检查网络或代理设置。',
                              ),
                            );
                          },
                        ),
                      ),
                    if (!_showsWebView)
                      Positioned.fill(
                        child: Container(
                          color: dark ? const Color(0xff1e1f23) : Colors.white,
                          padding: const EdgeInsets.all(28),
                          child: _buildProgressView(t, colors, dark),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressView(
    String Function(String, String) t,
    ColorScheme colors,
    bool dark,
  ) {
    final steps = [
      t('Verify ManageBac session', '验证学校账号会话'),
      t('Read enrolled courses', '读取在修课程与教师'),
      t('Read course units', '读取课程单元'),
      t('Read upcoming, past & course tasks', '读取待办、逾期、历史与分科任务'),
      t('Fetch teacher instructions', '读取作业与考试教师原文'),
      t('Read messages, timetable & attendance', '同步消息、课表与出勤概览'),
      t('Save workspace snapshot', '写入本地学习空间'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _phase == ManageBacSyncPhase.completed
                    ? t('Sync Complete', '同步完成')
                    : _phase == ManageBacSyncPhase.failed
                    ? t('Sync Failed', '同步失败')
                    : t('Syncing with ManageBac…', '正在从 ManageBac 同步…'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '$_completedSteps / ${steps.length}',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(value: _completedSteps / steps.length),
        if (_errorText != null) ...[
          const SizedBox(height: 12),
          Text(_errorText!, style: TextStyle(color: colors.error)),
        ],
        const SizedBox(height: 18),
        if (_phase == ManageBacSyncPhase.completed) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: dark ? const Color(0xff27282c) : const Color(0xfff6f7f9),
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: .08)
                    : Colors.black.withValues(alpha: .07),
              ),
            ),
            child: Column(
              children: [
                _summaryRow(t('School', '学校'), _schoolHost ?? '—', colors),
                _summaryRow(t('Courses Read', '读取课程'), '${_courses.length}', colors),
                _summaryRow(t('Units Read', '读取单元'), '${_units.length}', colors),
                _summaryRow(
                  t('Tasks Read', '读取任务'),
                  '${_tasksByRemoteId.length}',
                  colors,
                ),
                _summaryRow(t('Messages Read', '读取消息'), '${_messages.length}', colors),
                _summaryRow(t('Lessons Read', '读取课表'), '${_schedule.length}', colors),
              ],
            ),
          ),
        ] else
          Expanded(
            child: ListView.separated(
              itemCount: steps.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final done = i < _completedSteps;
                final current = i == _completedSteps && _phase != ManageBacSyncPhase.failed;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      if (done)
                        Mark(Glyph.check, size: 15, color: const Color(0xff28a745))
                      else if (current)
                        SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.primary,
                          ),
                        )
                      else
                        Container(
                          width: 15,
                          height: 15,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.onSurfaceVariant),
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          steps[i],
                          style: TextStyle(
                            color: done || current
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _summaryRow(String label, String value, ColorScheme colors) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

/// Mac `ManageBacSettingsView` parity dialog (opened from Courses toolbar ↻ button).
class ManageBacSettingsDialog extends StatefulWidget {
  final Workspace db;
  final VoidCallback onWorkspaceUpdated;

  const ManageBacSettingsDialog({
    super.key,
    required this.db,
    required this.onWorkspaceUpdated,
  });

  @override
  State<ManageBacSettingsDialog> createState() =>
      _ManageBacSettingsDialogState();
}

class _ManageBacSettingsDialogState extends State<ManageBacSettingsDialog> {
  ManageBacSyncMode _mode = ManageBacSyncMode.quick;

  String _t(String en, String zh) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  Future<void> _launchFlow({ManageBacSyncMode? mode}) async {
    final snapshot = ManageBacConnectionSnapshot.fromPrefs(widget.db.preferences);
    await showManageBacBrowser<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManageBacConnectionFlowDialog(
        db: widget.db,
        syncMode: mode ?? ManageBacSyncMode.full,
        initialSchoolHost: snapshot?.schoolHost,
        onWorkspaceUpdated: widget.onWorkspaceUpdated,
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _disconnect() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_t('Disconnect ManageBac?', '断开 ManageBac 连接？')),
        content: Text(
          _t(
            'Your existing imported tasks and courses will stay. Saved ManageBac login cookies will be removed.',
            '已导入的课程与任务将保留，本地登录会话缓存将被清除。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(_t('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(_t('Disconnect', '断开连接')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await widget.db.disconnectManageBac();
    final webDir = Directory(
      '${widget.db.folder.path}${Platform.pathSeparator}ManageBacWebView',
    );
    if (await webDir.exists()) {
      try {
        await webDir.delete(recursive: true);
      } catch (_) {}
    }
    widget.onWorkspaceUpdated();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ManageBacConnectionSnapshot.fromPrefs(widget.db.preferences);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final syncMessages = widget.db.preferences['manageBacSyncMessages'] != false;
    final syncTimetable =
        widget.db.preferences['manageBacSyncTimetable'] != false;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      backgroundColor: dark ? const Color(0xff1e1f23) : const Color(0xfff4f4f6),
      child: SizedBox(
        width: 580,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'ManageBac',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(_t('Done', '完成')),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: dark ? const Color(0xff27282b) : Colors.white,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: dark
                        ? Colors.white.withValues(alpha: .09)
                        : Colors.black.withValues(alpha: .08),
                  ),
                ),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Mark(
                          snapshot == null ? Glyph.courses : Glyph.check,
                          size: 16,
                          color: snapshot == null
                              ? colors.primary
                              : const Color(0xff28a745),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            snapshot?.schoolHost ?? _t('Connection', '连接状态'),
                          ),
                        ),
                        Text(
                          snapshot == null
                              ? _t('Not Connected', '未连接')
                              : _t('Connected', '已连接'),
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                    if (snapshot != null) ...[
                      const Divider(height: 22),
                      Center(
                        child: LiquidSegmentedControl<ManageBacSyncMode>(
                          value: _mode,
                          values: ManageBacSyncMode.values,
                          label: (m) => m == ManageBacSyncMode.quick
                              ? _t('Quick Sync', '快速同步')
                              : _t('Full Sync', '完整同步'),
                          onChanged: (v) => setState(() => _mode = v),
                        ),
                      ),
                      if (_mode == ManageBacSyncMode.full) ...[
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_t('Messages', '消息通知')),
                          value: syncMessages,
                          onChanged: (v) async {
                            await widget.db.savePrefs({
                              'manageBacSyncMessages': v,
                            });
                            if (mounted) setState(() {});
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_t('Timetable', '课程表与出勤')),
                          value: syncTimetable,
                          onChanged: (v) async {
                            await widget.db.savePrefs({
                              'manageBacSyncTimetable': v,
                            });
                            if (mounted) setState(() {});
                          },
                        ),
                      ],
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        if (snapshot == null)
                          FilledButton(
                            onPressed: () => unawaited(_launchFlow()),
                            child: Text(_t('Connect Account', '登录连接账号')),
                          )
                        else ...[
                          FilledButton(
                            onPressed: () => unawaited(_launchFlow(mode: _mode)),
                            child: Text(
                              _mode == ManageBacSyncMode.quick
                                  ? _t('Quick Sync', '快速同步')
                                  : _t('Full Sync', '完整同步'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          TextButton(
                            onPressed: () => unawaited(_disconnect()),
                            child: Text(
                              _t('Disconnect', '断开连接'),
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (snapshot != null && snapshot.lastSync.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xff27282b) : Colors.white,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: dark
                          ? Colors.white.withValues(alpha: .09)
                          : Colors.black.withValues(alpha: .08),
                    ),
                  ),
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      _statRow(_t('Updated', '上次同步'), snapshot.lastSync, colors),
                      _statRow(
                        _t('Stored Courses', '已同步课程'),
                        '${snapshot.courseCount}',
                        colors,
                      ),
                      _statRow(
                        _t('Tasks Read', '读取任务'),
                        '${snapshot.taskCount}',
                        colors,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statRow(String label, String value, ColorScheme colors) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: TextStyle(color: colors.onSurfaceVariant)),
      ],
    ),
  );
}

/// Fetches teacher instructions on-demand for any single ManageBac task
/// (including completed and historical tasks) using the existing WebView2 session.
Future<String?> readManageBacTaskInstructions(
  BuildContext context, {
  required Workspace db,
  required RecordData task,
}) async {
  final host = string(db.preferences, 'manageBacSchool').trim();
  final rawUrl = string(task, 'externalURLString').trim();
  final target =
      manageBacTaskDetailUrl(rawUrl, host) ??
      Uri.tryParse(rawUrl);
  if (target == null || target.scheme.toLowerCase() != 'https') {
    throw StateError(
      _tr(
        context,
        'Missing ManageBac task URL.',
        '该任务缺少有效的 ManageBac 页面链接。',
      ),
    );
  }
  return showManageBacBrowser<String?>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _ManageBacInstructionReaderDialog(
      db: db,
      targetUrl: target,
      taskTitle: string(task, 'title'),
    ),
  );
}

class _ManageBacInstructionReaderDialog extends StatefulWidget {
  final Workspace db;
  final Uri targetUrl;
  final String taskTitle;

  const _ManageBacInstructionReaderDialog({
    required this.db,
    required this.targetUrl,
    required this.taskTitle,
  });

  @override
  State<_ManageBacInstructionReaderDialog> createState() =>
      _ManageBacInstructionReaderDialogState();
}

class _ManageBacInstructionReaderDialogState
    extends State<_ManageBacInstructionReaderDialog> {
  WebViewEnvironment? _env;
  InAppWebViewController? _controller;
  Timer? _timeout;
  bool _needsLogin = false;
  bool _envReady = false;
  bool _closed = false;
  bool _finished = false;
  bool _extracting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _closed = true;
    _timeout?.cancel();
    _env?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    if (!Platform.isWindows && !Platform.isAndroid) {
      if (mounted) {
        setState(() {
          _error = _tr(
            context,
            'Reading ManageBac task instructions requires Windows WebView2 or Android WebView.',
            '读取任务原文仅支持 Windows WebView2 或 Android WebView。',
          );
        });
      }
      return;
    }
    if (Platform.isAndroid) {
      if (mounted && !_closed) {
        _armTimeout();
        setState(() => _envReady = true);
      }
      return;
    }
    if (await WebViewEnvironment.getAvailableVersion() == null) {
      if (mounted) {
        setState(() {
          _error = _tr(
            context,
            'Microsoft Edge WebView2 Runtime is required to read task instructions.',
            '需要安装 Microsoft Edge WebView2 运行时才能读取任务原文。',
          );
        });
      }
      return;
    }
    final env = await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(
        userDataFolder:
            '${widget.db.folder.path}${Platform.pathSeparator}ManageBacWebView',
      ),
    );
    if (!mounted || _closed) {
      await env.dispose();
      return;
    }
    _armTimeout();
    setState(() {
      _env = env;
      _envReady = true;
    });
  }

  void _armTimeout() {
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 16), () {
      if (!mounted || _closed || _finished || _needsLogin) return;
      setState(() {
        _error = _tr(
          context,
          'Reading this ManageBac task timed out.',
          '读取该任务教师原文超时，请检查网络或代理后重试。',
        );
      });
    });
  }

  Future<void> _tryReadPage(Uri? uri) async {
    if (_closed || _finished || _extracting || _controller == null) return;
    if (uri != null) {
      final host = uri.host.toLowerCase();
      final lowerPath = uri.path.toLowerCase();
      if (host.startsWith('signin.') ||
          lowerPath.contains('login') ||
          lowerPath.contains('sign_in') ||
          !isManageBacHost(host)) {
        if (mounted && !_needsLogin) {
          _timeout?.cancel();
          setState(() => _needsLogin = true);
        }
        return;
      }
    }
    _extracting = true;
    try {
      final first = await _controller!.callAsyncJavaScript(
        functionBody: _singleTaskInstructionScript,
      );
      if (_closed || _finished) return;
      final val1 = first?.value;
      if (val1 is String && val1 == '__NEEDS_LOGIN__') {
        if (mounted) {
          _timeout?.cancel();
          setState(() => _needsLogin = true);
        }
        return;
      }
      var text = (val1 is String ? val1 : '').trim();
      if (text.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (_closed || _finished || _controller == null) return;
        final second = await _controller!.callAsyncJavaScript(
          functionBody: _singleTaskInstructionScript,
        );
        final val2 = second?.value;
        if (val2 is String && val2 != '__NEEDS_LOGIN__') {
          text = val2.trim();
        }
      }
      _timeout?.cancel();
      _finished = true;
      if (mounted) {
        Navigator.pop(context, text.isEmpty ? null : text);
      }
    } catch (e) {
      if (mounted && !_closed && !_needsLogin) {
        _timeout?.cancel();
        setState(() => _error = e.toString());
      }
    } finally {
      _extracting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => _tr(context, en, zh);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: dark ? const Color(0xff1e1f23) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: _needsLogin ? 920 : 460,
        height: _needsLogin ? 640 : 210,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: dark
                        ? Colors.white.withValues(alpha: .08)
                        : Colors.black.withValues(alpha: .08),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Mark(Glyph.courses, size: 17, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _needsLogin
                          ? t('Sign In to ManageBac', '登录 ManageBac 后继续获取')
                          : t('Fetching Teacher Instructions', '正在获取教师原文'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      _finished = true;
                      Navigator.pop(context);
                    },
                    child: Text(t('Cancel', '取消')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    if (_envReady)
                      Positioned(
                        left: Platform.isAndroid || _needsLogin ? 0 : -(constraints.maxWidth + 5000),
                        top: 0,
                        width: Platform.isAndroid || _needsLogin ? constraints.maxWidth : 1024,
                        height: Platform.isAndroid || _needsLogin ? constraints.maxHeight : 768,
                        child: InAppWebView(
                        webViewEnvironment: _env,
                        initialUrlRequest: URLRequest(
                          url: WebUri(widget.targetUrl.toString()),
                        ),
                        initialSettings: InAppWebViewSettings(
                          useShouldOverrideUrlLoading: true,
                          isInspectable: false,
                        ),
                        onWebViewCreated: (c) => _controller = c,
                        shouldOverrideUrlLoading: (_, action) async {
                          final uri = Uri.tryParse(
                            action.request.url?.toString() ?? '',
                          );
                          final allowed = shouldAllowManageBacNavigation(
                            uri: uri,
                            isForMainFrame: action.isForMainFrame,
                            interactiveAuth: true,
                          );
                          return allowed
                              ? NavigationActionPolicy.ALLOW
                              : NavigationActionPolicy.CANCEL;
                        },
                        onLoadStop: (_, webUri) {
                          final uri = Uri.tryParse(webUri?.toString() ?? '');
                          unawaited(_tryReadPage(uri));
                        },
                      ),
                    ),
                  if (!_needsLogin)
                    Positioned.fill(
                      child: Container(
                        color: dark ? const Color(0xff1e1f23) : Colors.white,
                        padding: const EdgeInsets.all(20),
                        child: _error != null
                            ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _error!,
                                    style: TextStyle(color: colors.error),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: () {
                                      setState(() => _error = null);
                                      _armTimeout();
                                      unawaited(
                                        _controller?.loadUrl(
                                          urlRequest: URLRequest(
                                            url: WebUri(
                                              widget.targetUrl.toString(),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                    child: Text(t('Retry', '重试')),
                                  ),
                                ],
                              )
                            : Row(
                                children: [
                                  const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      widget.taskTitle.isEmpty
                                          ? t(
                                              'Reading instructions from ManageBac…',
                                              '正在从 ManageBac 读取教师原文…',
                                            )
                                          : t(
                                              'Reading instructions for "${widget.taskTitle}"…',
                                              '正在读取「${widget.taskTitle}」的教师原文…',
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// MARK: - ManageBac Official DOM Scrapers (Ported 1:1 from macOS ManageBacWebSession)

const _courseScript = r'''
const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
const absolute = value => { try { return new URL(value, location.origin).href; } catch (_) { return ''; } };
const coursePath = /^\/student\/classes\/([^/?#]+)\/?$/;
const courseMap = new Map();

const courseContainer = link => {
  let node = link.parentElement;
  for (let depth = 0; node && depth < 8; depth += 1, node = node.parentElement) {
    const text = normalize(node.textContent);
    const links = Array.from(node.querySelectorAll('a[href]')).filter(item => {
      try { return coursePath.test(new URL(item.getAttribute('href'), location.origin).pathname); } catch (_) { return false; }
    });
    const courseIDs = new Set(links.map(item => new URL(item.getAttribute('href'), location.origin).pathname));
    if (courseIDs.size === 1 && /\bUnits?\b/i.test(text) && /\bTasks?\b/i.test(text) && text.length < 2500) return node;
  }
  return link.closest('article,li,tr,[class*=card]') || link.parentElement;
};

const readDocument = (doc, pageURL) => {
  if (doc.querySelector('input[type="password"]')) throw new Error('Course session expired');
  const content = doc.querySelector('main') || doc.body;
  for (const link of content.querySelectorAll('a[href]')) {
    if (link.closest('nav,aside,header')) continue;
    const href = link.getAttribute('href') || '';
    const url = (() => { try { return new URL(href, pageURL); } catch (_) { return null; } })();
    const match = url?.pathname.match(coursePath);
    if (!match || url.origin !== location.origin || ['all', 'my'].includes(match[1].toLowerCase())) continue;
    const name = normalize(link.textContent);
    if (!name || /^(classes|browse all classes|my classes)$/i.test(name)) continue;
    const container = courseContainer(link);
    const teacherNames = Array.from(container?.querySelectorAll('a[href^="javascript:void"],[class*=teacher],[data-role=teacher]') || [])
      .map(node => normalize(node.textContent))
      .filter(value => value && !/^(more information|classes?|units?|tasks?|updates?)$/i.test(value));
    const existing = courseMap.get(match[1]);
    courseMap.set(match[1], {
      remoteIdentifier: match[1],
      name: existing?.name?.startsWith('HS ') ? existing.name : name,
      teacherNames: [...new Set([...(existing?.teacherNames || []), ...teacherNames])],
      detailURL: url.href,
      programmeText: null
    });
  }
};

readDocument(document, location.href);
const paginationURLs = [...new Set(Array.from(document.querySelectorAll('a[href*="/student/classes/my?page="]'))
  .map(link => absolute(link.getAttribute('href')))
  .filter(url => url && new URL(url).origin === location.origin))];
const urls = paginationURLs.slice(0, 10);
for (let start = 0; start < urls.length; start += pageBatchSize) {
  const pages = await Promise.allSettled(urls.slice(start, start + pageBatchSize).map(async url => {
    const response = await fetch(url, { method: 'GET', credentials: 'same-origin', headers: { 'Accept': 'text/html' } });
    if (!response.ok) throw new Error('HTTP ' + response.status);
    return { html: await response.text(), url: response.url || url };
  }));
  for (const page of pages) {
    if (page.status !== 'fulfilled') continue;
    const doc = new DOMParser().parseFromString(page.value.html, 'text/html');
    readDocument(doc, page.value.url);
  }
}
const main = document.querySelector('main') || document.body;
const programmeText = normalize(main?.querySelector('[class*=programme],[class*=program],[class*=year-group],[data-testid*=programme],nav[aria-label*=breadcrumb]')?.textContent)
  || normalize(Array.from(courseMap.values()).map(course => course.name).join(' '))
  || null;
return JSON.stringify({ programmeText, courses: Array.from(courseMap.values()) });
''';

const _courseDetailsScript = r'''
const requests = Array.isArray(courseRequests) ? courseRequests : [];
const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
const absolute = (value, base) => { try { return new URL(value, base || location.origin).href; } catch (_) { return ''; } };
const unitPath = /\/(?:units?|unit[-_]?plans?|unit-planners?)\/([^/?#]+)/i;
const ignoredIDs = new Set(['all', 'active', 'archived', 'current', 'grid', 'index', 'my']);

const readPage = (html, pageURL, courseID) => {
  const doc = new DOMParser().parseFromString(html, 'text/html');
  const teacherSelectors = '[class*=teacher],[data-role=teacher],[data-testid*=teacher],[aria-label*=teacher],a[href*="/users/"],a[href*="/teachers/"]';
  const teacherNames = Array.from(doc.querySelectorAll(teacherSelectors))
    .map(node => normalize(node.textContent))
    .filter(value => value && value.length < 100);
  const units = [];
  const seen = new Set();
  const addUnit = (container, link, explicitID) => {
    const href = link?.getAttribute('href') || '';
    const detailURL = absolute(href, pageURL);
    const path = (() => { try { return new URL(detailURL).pathname; } catch (_) { return ''; } })();
    const match = path.match(unitPath);
    const remoteIdentifier = normalize(explicitID || match?.[1]);
    if (!remoteIdentifier || ignoredIDs.has(remoteIdentifier.toLowerCase()) || seen.has(remoteIdentifier)) return;
    const title = normalize(container?.querySelector('[data-testid*=title],h1,h2,h3,h4,h5,[class*=title],[class*=name]')?.textContent || link?.textContent);
    if (!title || /^(units?|tasks\s*&\s*units|view all)$/i.test(title)) return;
    seen.add(remoteIdentifier);
    const progressText = normalize(container?.querySelector('[class*=progress],[data-testid*=progress],[aria-label*=progress]')?.textContent);
    const progressMatch = progressText.match(/(\d+(?:\.\d+)?)\s*%/);
    units.push({
      remoteIdentifier,
      courseIdentifier: courseID,
      title,
      detailURL: detailURL || null,
      officialProgress: progressMatch ? Number(progressMatch[1]) / 100 : null
    });
  };
  for (const link of doc.querySelectorAll('a[href]')) {
    const detailURL = absolute(link.getAttribute('href'), pageURL);
    const path = (() => { try { return new URL(detailURL).pathname; } catch (_) { return ''; } })();
    if (!unitPath.test(path)) continue;
    const container = link.closest('[data-unit-id],[data-testid*=unit],article,li,tr,[class*=unit],[class*=card]') || link.parentElement;
    addUnit(container, link, container?.dataset?.unitId);
  }
  const programmeText = normalize(doc.querySelector('[class*=programme],[class*=program],[class*=year-group],[data-testid*=programme]')?.textContent) || null;
  return { programmeText, teacherNames: [...new Set(teacherNames)], units };
};

const results = new Array(requests.length);
let nextIndex = 0;
const worker = async () => {
  while (nextIndex < requests.length) {
    const current = nextIndex++;
    const request = requests[current];
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 5000);
    try {
      const response = await fetch(request.detailURL, {
        method: 'GET',
        credentials: 'same-origin',
        signal: controller.signal,
        headers: { 'Accept': 'text/html' }
      });
      if (!response.ok) {
        results[current] = { courseIdentifier: request.courseIdentifier, teacherNames: [], units: [] };
        continue;
      }
      const parsed = readPage(await response.text(), response.url || request.detailURL, request.courseIdentifier);
      results[current] = { courseIdentifier: request.courseIdentifier, ...parsed };
    } catch (_) {
      results[current] = { courseIdentifier: request.courseIdentifier, teacherNames: [], units: [] };
    } finally {
      clearTimeout(timeout);
    }
  }
};
await Promise.all(Array.from({ length: Math.max(1, Math.min(6, requests.length)) }, worker));
return JSON.stringify(results);
''';

const _taskParserCore = r'''
const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
const absolute = value => { try { return new URL(value, location.origin).href; } catch (_) { return ''; } };
const parseTasksDocument = (doc, pagePathname, currentSourceView) => {
  const main = doc.querySelector('main, #main-content');
  if (!main || doc.querySelector('input[type="password"]')) {
    return { records: [], pageRecognized: false };
  }
  const taskPath = /\/student\/classes\/([^/?#]+)\/core_tasks\/([^/?#]+)/i;
  const candidates = [];
  const seen = new Set();
  const isCourseTaskList = currentSourceView === 'course'
    && /\/student\/classes\/[^/]+\/core_tasks\/?$/.test(pagePathname);
  const sectionHeadings = isCourseTaskList
    ? Array.from(main.querySelectorAll('h2,h3,[role="heading"]')).filter(node =>
        !node.closest('.short-assignment,.f-task-tile,[data-task-id],article,tr,li,nav,aside'))
    : [];
  const isInCompletedSection = container => {
    if (!container) return false;
    let heading = null;
    for (const candidate of sectionHeadings) {
      if (container.contains(candidate)) continue;
      if (candidate.compareDocumentPosition(container) & Node.DOCUMENT_POSITION_FOLLOWING) heading = candidate;
    }
    return !!heading && /^completed(?:\s*\(\d+\))?$/i.test(normalize(heading.textContent));
  };

  const readableContainer = link => {
    const preferred = link.closest('.short-assignment,.f-task-tile,[data-task-id],[data-deadline-id],article,tr,li,[class*=task-card],[class*=deadline-card]');
    if (preferred) return preferred;
    let node = link.parentElement;
    for (let depth = 0; node && depth < 7; depth += 1, node = node.parentElement) {
      const links = Array.from(node.querySelectorAll('a[href]')).filter(item => taskPath.test(absolute(item.getAttribute('href'))));
      if (links.length === 1 && normalize(node.textContent).length < 1800) return node;
    }
    return link.parentElement;
  };

  const displayDate = container => {
    const explicit = container?.querySelector('time')?.getAttribute('datetime')
      || container?.querySelector('[data-deadline]')?.getAttribute('data-deadline')
      || container?.querySelector('[data-date]')?.getAttribute('data-date');
    if (explicit) return explicit;
    const parseCandidate = raw => {
      const text = normalize(raw).replace(/^(?:due|deadline)\s*[:\-]?\s*/i, '');
      const m = text.match(/\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2}),?\s+(?:(\d{4})\s*,?\s*)?(\d{1,2}:\d{2})(?:\s*(AM|PM))?/i);
      if (!m) return null;
      const now = new Date();
      let year = Number(m[3] || now.getFullYear());
      let d = new Date(`${m[1]} ${m[2]}, ${year} ${m[4]}${m[5] ? ' ' + m[5] : ''}`);
      if (!m[3] && !Number.isNaN(d.valueOf())) {
        const halfYear = 183 * 24 * 60 * 60 * 1000;
        if (currentSourceView === 'upcoming' && d.valueOf() < now.valueOf() - halfYear) year += 1;
        if ((currentSourceView === 'past' || currentSourceView === 'overdue') && d.valueOf() > now.valueOf() + halfYear) year -= 1;
        d = new Date(`${m[1]} ${m[2]}, ${year} ${m[4]}${m[5] ? ' ' + m[5] : ''}`);
      }
      return Number.isNaN(d.valueOf()) ? null : d.toISOString();
    };
    for (const node of (container?.querySelectorAll('.f-tile__description span,[class*=deadline] time,[class*=due] span,[class*=date] span') || [])) {
      const p = parseCandidate(node.textContent);
      if (p) return p;
    }
    return parseCandidate(container?.textContent);
  };

  for (const link of main.querySelectorAll('a[href]')) {
    const detailURL = absolute(link.getAttribute('href') || '');
    if (!detailURL || new URL(detailURL).origin !== location.origin || link.closest('nav,aside,header')) continue;
    const match = (() => { try { return new URL(detailURL).pathname.match(taskPath); } catch (_) { return null; } })();
    if (!match) continue;
    const title = normalize(link.textContent);
    if (!title || /^(tasks?|all tasks)$/i.test(title)) continue;
    const remoteIdentifier = `${match[1]}:${match[2]}`;
    if (seen.has(remoteIdentifier)) continue;
    seen.add(remoteIdentifier);
    const container = readableContainer(link);
    const classLink = Array.from(container?.querySelectorAll('a[href]') || []).find(item => {
      try { return new URL(item.getAttribute('href'), location.origin).pathname === `/student/classes/${match[1]}`; } catch (_) { return false; }
    });
    const unitLink = container?.querySelector('a[href*="/units/"]');
    const unitMatch = (() => { try { return new URL(unitLink?.getAttribute('href'), location.origin).pathname.match(/\/units\/([^/?#]+)/); } catch (_) { return null; } })();
    const results = Array.from(container?.querySelectorAll('.task-score,.f-task-score') || []);
    const gradeText = results.flatMap(r => Array.from(r.querySelectorAll('.grade,h1,h2,h3,h4,h5,h6,[class*=grade]'))).map(n => normalize(n.textContent)).find(t => t && !/^(N\/A|not assessed yet)$/i.test(t)) || null;
    const pointsMatch = results.flatMap(r => Array.from(r.querySelectorAll('.points,p,[class*=points],[class*=score-value]'))).map(n => normalize(n.textContent).match(/(-?\d+(?:\.\d+)?)\s*\/\s*(-?\d+(?:\.\d+)?)/)).find(Boolean);
    const binaryComplete = results.some(r => Array.from([r, ...r.querySelectorAll('span,div,p,strong')]).some(node =>
      !node.closest('a,button,h1,h2,h3,h4,h5,h6') && /^(complete|completed)$/i.test(normalize(node.textContent))
    )) || (results.length === 0 && Array.from(container?.querySelectorAll('span,div,p,strong') || []).some(node =>
      !node.children.length && !node.closest('a,button,h1,h2,h3,h4,h5,h6,[class*=comment]') && /^(complete|completed)$/i.test(normalize(node.textContent))
    ));
    const explicitIncomplete = currentSourceView === 'course' && results.some(r =>
      /^(incomplete|not submitted|missing)$/i.test(normalize(r.textContent)));
    const completed = binaryComplete || isInCompletedSection(container);
    const instructionsNode = container?.querySelector('[data-task-description],[data-task-instructions],.task-description,.assignment-description');
    const instructions = ((instructionsNode?.innerText ?? instructionsNode?.textContent) ?? '').trim();
    candidates.push({
      remoteIdentifier,
      title,
      subject: normalize(classLink?.textContent) || (currentSourceView === 'course' ? normalize(main.querySelector('h1')?.textContent) : ''),
      deadlineText: displayDate(container),
      detailURL,
      courseIdentifier: match[1],
      unitIdentifier: unitMatch?.[1] || null,
      remoteStatus: completed ? 'completed' : (explicitIncomplete ? 'incomplete' : currentSourceView),
      statusIsAuthoritative: currentSourceView === 'course' && (completed || explicitIncomplete),
      instructions: instructions && instructions.length <= 12000 ? instructions : null,
      remoteGradeText: gradeText,
      remoteScoreEarned: pointsMatch ? Number(pointsMatch[1]) : null,
      remoteScorePossible: pointsMatch ? Number(pointsMatch[2]) : null
    });
  }
  const text = normalize(main?.innerText || main?.textContent).toLowerCase();
  const emptyState = /no\s+(upcoming|past|overdue|tasks?)/.test(text);
  const coursePage = currentSourceView === 'course' && /\/student\/classes\/[^/]+\/core_tasks\/?$/.test(pagePathname)
    && Array.from(main.querySelectorAll('h2')).some(node => /^all tasks$/i.test(normalize(node.textContent)));
  return { records: candidates, pageRecognized: emptyState || candidates.length > 0 || coursePage };
};
''';

const _batchTasksScript = _taskParserCore + r'''
const requests = Array.isArray(taskRequests) ? taskRequests : [];
const results = new Array(requests.length);
let nextIndex = 0;
const worker = async () => {
  while (nextIndex < requests.length) {
    const current = nextIndex++;
    const item = requests[current];
    const fallback = { index: item.index, pageRecognized: false, records: [] };
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 5000);
    try {
      const target = new URL(item.path, location.origin);
      if (target.origin !== location.origin) {
        results[current] = fallback;
        continue;
      }
      const response = await fetch(target.href, {
        method: 'GET',
        credentials: 'same-origin',
        redirect: 'follow',
        signal: controller.signal,
        headers: { 'Accept': 'text/html,application/xhtml+xml' }
      });
      if (!response.ok) {
        results[current] = fallback;
        continue;
      }
      const finalURL = new URL(response.url || target.href, location.origin);
      if (finalURL.origin !== location.origin || !finalURL.pathname.startsWith('/student/')) {
        results[current] = fallback;
        continue;
      }
      const doc = new DOMParser().parseFromString(await response.text(), 'text/html');
      const parsed = parseTasksDocument(doc, finalURL.pathname, String(item.sourceView || '').toLowerCase());
      results[current] = { index: item.index, pageRecognized: parsed.pageRecognized, records: parsed.records };
    } catch (_) {
      results[current] = fallback;
    } finally {
      clearTimeout(timeout);
    }
  }
};
await Promise.all(Array.from({ length: Math.max(1, Math.min(6, requests.length)) }, worker));
return JSON.stringify(results);
''';

const _taskScript = _taskParserCore + r'''
const currentSourceView = String(sourceView || '').toLowerCase();
await new Promise(resolve => setTimeout(resolve, 300));
return JSON.stringify(parseTasksDocument(document, location.pathname, currentSourceView));
''';

const _instructionExtractorCore = r'''
const instructionMarkers = '[data-task-description],[data-task-instructions],.task-description,.task-instructions,.assignment-description,.f-task-description,.f-task-instructions,[data-testid="task-description"],[data-testid="task-instructions"]';
const readInstructions = doc => {
  if (doc.querySelector('input[type="password"]')) return null;
  const main = doc.querySelector('main,#main-content,[role="main"]') || doc.body || doc;
  if (!main) return null;
  const ignore = 'nav,aside,footer,form,script,style,template,button,input,[hidden],[aria-hidden="true"],.comments,.submission';
  const headings = 'h1,h2,h3,h4,h5,h6,dt,legend,[role="heading"]';
  const labels = /^(description|instructions|task description|task instructions|assignment description|任务说明|作业说明|任务描述|任務說明|作業說明|任務描述)\s*[:：]?$/i;
  const line = 'p,div,article,section,blockquote,dd,li,h1,h2,h3,h4,h5,h6';
  const readText = node => {
    if (node.nodeType === 3) return (node.nodeValue || '').replace(/\s+/g, ' ');
    if (node.nodeType !== 1 || node.matches(ignore)) return '';
    if (node.matches('br')) return '\n';
    const value = Array.from(node.childNodes, readText).join('');
    if (node.matches(headings) && labels.test(value.trim())) return '';
    return node.matches(line) ? '\n' + value + '\n' : value;
  };
  const text = nodes => nodes.map(readText).join('\n').split('\n')
    .map(value => value.trim()).filter(Boolean).join('\n').trim();
  const usable = value => value.length > 0 && value.length <= 12000 && !labels.test(value);
  for (const heading of main.querySelectorAll('.core-task-details > .h4')) {
    if (heading.closest(ignore) || !labels.test(heading.textContent.trim())) continue;
    const richText = heading.nextElementSibling?.querySelector('[data-controller~="rte-preview"]');
    if (!richText || richText.closest(ignore)) continue;
    const value = text([richText]);
    if (usable(value)) return value;
  }
  for (const node of main.querySelectorAll(instructionMarkers)) {
    if (node.closest(ignore)) continue;
    const value = text([node]);
    if (usable(value)) return value;
  }
  for (const heading of main.querySelectorAll(headings + ',.field-label,.control-label')) {
    if (heading.closest(ignore) || !labels.test(heading.textContent.trim())) continue;
    const blocks = [];
    for (let node = heading.nextElementSibling; node && blocks.length < 12; node = node.nextElementSibling) {
      if (!node.matches('p,div,dd,article,section,ul,ol,blockquote') ||
          node.matches(ignore) || node.querySelector(headings + ',form')) break;
      blocks.push(node);
      if (!node.matches('p,blockquote')) break;
    }
    const value = text(blocks);
    if (usable(value)) return value;
  }
  return null;
};
''';

const _singleTaskInstructionScript = _instructionExtractorCore + r'''
if (document.querySelector('input[type="password"]')) return '__NEEDS_LOGIN__';
return readInstructions(document) || '';
''';

const _taskInstructionsBatchScript = _instructionExtractorCore + r'''
const urls = Array.isArray(taskURLs) ? taskURLs.slice(0, 16) : [];
const results = [];
const controller = new AbortController();
const limit = setTimeout(() => controller.abort(), budgetMilliseconds || 10000);
let index = 0;
const worker = async () => {
  while (index < urls.length && !controller.signal.aborted) {
    const raw = urls[index++];
    let instructions = null;
    const request = new AbortController();
    const stopRequest = () => request.abort();
    controller.signal.addEventListener('abort', stopRequest, { once: true });
    const timeout = setTimeout(stopRequest, 3500);
    try {
      const options = { credentials: 'same-origin', redirect: 'manual',
                        signal: request.signal, headers: { Accept: 'text/html' } };
      let res = await fetch(raw, options);
      if (res.type === 'opaqueredirect') res = await fetch(raw + '/', options);
      if (res.ok && /text\/html/i.test(res.headers.get('content-type') || '')) {
        const html = await res.text();
        if (html.length <= 1500000) {
          const tpl = document.createElement('template');
          tpl.innerHTML = html;
          instructions = readInstructions(tpl.content);
        }
      }
    } catch (_) {
    } finally {
      clearTimeout(timeout);
      controller.signal.removeEventListener('abort', stopRequest);
      results.push({ url: raw, instructions });
    }
  }
};
try {
  await Promise.all(Array.from({ length: Math.max(1, Math.min(6, urls.length)) }, worker));
  return JSON.stringify(results);
} finally {
  clearTimeout(limit);
}
''';

const _notificationHistoryScript = r'''
const pause = ms => new Promise(r => setTimeout(r, ms));
const selector = 'a[href*="/notifications/"], a[href*="/student/notifications/"], .mn-item, [class*=notification-item], [data-testid*=notification]';
const started = Date.now();
while (Date.now() - started < 6000) {
  if (document.querySelector(selector)) break;
  await pause(200);
}
const pane = document.querySelector('.mn-timeline-wrapper') || document.querySelector('main, #main-content');
if (pane) {
  for (let i = 0; i < 6; i++) {
    const before = document.querySelectorAll(selector).length;
    if (typeof pane.scrollTop === 'number' && pane.scrollHeight > pane.clientHeight) {
      pane.scrollTop = pane.scrollHeight;
    } else {
      window.scrollTo(0, document.body.scrollHeight);
    }
    await pause(350);
    if (document.querySelectorAll(selector).length === before) break;
  }
}
return JSON.stringify(true);
''';

const _workspaceScript = r'''
const normalize = value => (value || '').replace(/\s+/g, ' ').trim();
const absolute = value => { try { return new URL(value, location.origin).href; } catch (_) { return ''; } };
const courses = typeof courseRecords !== 'undefined' && Array.isArray(courseRecords) ? courseRecords : [];
const messages = [];
const schedule = [];
let attendanceOverview = null;
let notificationsLoadedEmpty = false;
const path = location.pathname;

const nearestRow = (link, pattern, maxLength = 3000) => {
  const preferred = link.closest('.mn-item,article,li,tr,[data-testid*=notification],[class*=notification-item],[class*=notification-row]');
  if (preferred) return preferred;
  let node = link.parentElement;
  for (let depth = 0; node && depth < 8; depth += 1, node = node.parentElement) {
    const matchingLinks = Array.from(node.querySelectorAll('a[href]')).filter(item => pattern.test(absolute(item.getAttribute('href'))));
    const text = normalize(node.textContent);
    if (matchingLinks.length === 1 && text.length > 12 && text.length < maxLength) return node;
  }
  return link.parentElement;
};

const dateToISO = raw => {
  if (!raw) return null;
  const clean = normalize(raw);
  const withYear = /\b\d{4}\b/.test(clean) ? clean : `${clean}, ${new Date().getFullYear()}`;
  const parsed = new Date(withYear);
  return Number.isNaN(parsed.valueOf()) ? clean : parsed.toISOString();
};

if (path.startsWith('/student/notifications')) {
  const notificationPath = /\/(?:student\/)?notifications\/(\d+)/;
  const rowSelector = '.mn-item, [class*=notification-item], [class*=notification-row], [data-testid*=notification]';
  const hasContent = () =>
    Array.from(document.querySelectorAll('a[href]')).some(link => notificationPath.test(absolute(link.getAttribute('href')))) ||
    document.querySelectorAll(rowSelector).length > 0;
  if (!hasContent()) {
    await new Promise(resolve => {
      const started = Date.now();
      const timer = setInterval(() => {
        const bodyTxt = document.body?.innerText || '';
        const emptyHint = /no notifications|nothing here|暂无通知|暂无消息/i.test(bodyTxt) && !/loading/i.test(bodyTxt);
        if (hasContent() || emptyHint || Date.now() - started > 8000) {
          clearInterval(timer);
          resolve();
        }
      }, 200);
    });
  }

  const seen = new Set();
  for (const link of document.querySelectorAll('a[href]')) {
    const detailURL = absolute(link.getAttribute('href'));
    const match = (() => { try { return new URL(detailURL).pathname.match(notificationPath); } catch (_) { return null; } })();
    if (!match || new URL(detailURL).origin !== location.origin || seen.has(match[1])) continue;
    seen.add(match[1]);
    const row = nearestRow(link, notificationPath);
    const rowText = normalize(row?.textContent);
    if (!rowText) continue;
    const metadataNode = normalize(row?.querySelector('.author-name-secondary')?.textContent) || Array.from(row?.querySelectorAll('p,small,span,div') || [])
      .map(node => normalize(node.textContent))
      .find(value => value.split('·').length >= 3 && value.length < 300);
    const metadata = (metadataNode || '').split('·').map(normalize).filter(Boolean);
    const courseName = metadata[0] || '';
    const senderName = metadata[1] || '';
    const dateText = metadata[2] || normalize(row?.querySelector('time')?.textContent);
    const course = courses.find(item => courseName && normalize(item.name).toLowerCase() === courseName.toLowerCase());
    let title = normalize(row?.querySelector('.author-name strong,h1,h2,h3,h4,[class*=title]')?.textContent);
    if (!title || title === courseName) {
      const taskTitle = rowText.match(/^((?:New|Updated) Task:\s*.*?):\s+.+?\s+has just/i);
      const discussionTitle = rowText.match(/^(.*?):\s+.+?\s+has posted/i);
      title = normalize(taskTitle?.[1] || discussionTitle?.[1] || rowText.split(/(?<=[.!?])\s/)[0]) || rowText.slice(0, 80);
    }
    messages.push({
      remoteIdentifier: match[1],
      title,
      bodyPreview: rowText,
      senderName,
      publishedDateText: dateToISO(dateText) || dateText,
      isUnread: Boolean(row?.matches('.unread,[data-unread="true"]') || row?.querySelector('.unread,[data-unread="true"]')),
      courseIdentifier: course?.remoteIdentifier || null,
      detailURL
    });
  }

  // Fallback for newer notification DOM structures without explicit /student/notifications/<id> anchors
  if (messages.length === 0) {
    let idx = 0;
    for (const row of document.querySelectorAll(rowSelector)) {
      const rowText = normalize(row.textContent);
      if (!rowText || rowText.length < 4) continue;
      const anchor = row.querySelector('a[href]');
      const detailURL = anchor ? absolute(anchor.getAttribute('href')) : location.href;
      const explicitId = row.getAttribute('data-id') || row.getAttribute('id') || `dom-${idx++}`;
      if (seen.has(explicitId)) continue;
      seen.add(explicitId);
      const title = normalize(row.querySelector('.author-name strong,h1,h2,h3,h4,[class*=title],strong')?.textContent) || rowText.slice(0, 80);
      const timeText = normalize(row.querySelector('time')?.textContent);
      messages.push({
        remoteIdentifier: explicitId,
        title,
        bodyPreview: rowText,
        senderName: normalize(row.querySelector('.author-name-secondary')?.textContent),
        publishedDateText: dateToISO(timeText) || timeText,
        isUnread: Boolean(row.matches('.unread,[data-unread="true"]') || row.querySelector('.unread,[data-unread="true"]')),
        detailURL
      });
    }
  }

  if (messages.length === 0) {
    const bodyText = normalize(document.body?.innerText || '');
    notificationsLoadedEmpty = !/loading/i.test(bodyText) && bodyText.length > 0;
  }
}

if (path.startsWith('/student/timetables')) {
  let attendancePeriod = null;
  const findTable = () => Array.from(document.querySelectorAll('table')).find(item => /\bPeriod\b/i.test(item.innerText) && /\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\b/i.test(item.innerText));
  if (!findTable()) {
    await new Promise(resolve => {
      const started = Date.now();
      const timer = setInterval(() => {
        if (findTable() || Date.now() - started > 8000) { clearInterval(timer); resolve(); }
      }, 200);
    });
  }
  const table = findTable();
  if (table) {
    const rows = Array.from(table.querySelectorAll('tr') || []);
    const headerCells = Array.from(rows[0]?.querySelectorAll('th,td') || []);
    const rangeText = normalize(document.querySelector('input[aria-label*=date i],input[value*=" - "]')?.value || document.querySelector('input[value*=" - "]')?.value);
    const fallbackYear = Number(rangeText.match(/\b(20\d{2})\b/)?.[1] || new Date().getFullYear());
    const headers = headerCells.slice(1).map((cell, index) => {
      const raw = normalize(cell.textContent);
      const match = raw.match(/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2})/i);
      if (match) return `${match[1]} ${match[2]}, ${fallbackYear}`;
      const start = rangeText.match(/(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+(\d{1,2}),?\s+(20\d{2})/i);
      if (!start) return null;
      const date = new Date(`${start[1]} ${start[2]}, ${start[3]}`);
      date.setDate(date.getDate() + index);
      return date.toISOString().slice(0, 10);
    });
    const timePattern = /(\d{1,2}:\d{2}\s*(?:AM|PM))\s*-\s*(\d{1,2}:\d{2}\s*(?:AM|PM))/i;
    if (headers.length >= 5 && headers.every(Boolean)) {
      const start = new Date(`${headers[0]} 00:00:00`);
      if (!Number.isNaN(start.valueOf()) && start.getDay() === 1) {
        const end = new Date(start);
        end.setDate(end.getDate() + 7);
        attendancePeriod = { periodStart: start.toISOString(), periodEnd: end.toISOString() };
      }
    }
    const attendanceForCell = cell => {
      const containers = [cell, ...cell.querySelectorAll('div,a,section')].filter(node =>
        timePattern.test(normalize(node.textContent)) && node.getBoundingClientRect().height > 30);
      const statusPattern = /\b(present|late|absent|unrecorded|not[-_ ]recorded|tbd)\b/i;
      for (const node of containers) {
        const semantic = [node.getAttribute('data-attendance-status'), node.getAttribute('data-status'),
          node.getAttribute('aria-label'), node.getAttribute('title'), node.className].join(' ');
        const match = semantic.match(statusPattern);
        if (match) return /recorded|tbd/i.test(match[1]) ? 'unrecorded' : match[1].toLowerCase();
      }
      const colorStatus = value => {
        const colorSpace = /^color\((?:srgb|display-p3)\s/i;
        const normalized = colorSpace.test(value) ? value.replace(colorSpace, '') : value;
        const components = normalized?.match(/[\d.]+/g)?.map(Number);
        if (!components || components.length < 3 || (components.length > 3 && components[3] < 0.1)) return null;
        const scale = colorSpace.test(value) ? 255 : 1;
        const [r, g, b] = components.map(component => component * scale);
        const spread = Math.max(r, g, b) - Math.min(r, g, b);
        if (spread < 4) return null;
        if (g > r + 3 && g > b + 3) return 'present';
        if (r > b + 10 && g > b + 5 && Math.abs(r - g) < spread * 0.85) return 'late';
        if (r > g + 4 && r > b + 4 && Math.abs(g - b) < spread * 0.65) return 'absent';
        return null;
      };
      for (const node of containers.reverse()) {
        const style = getComputedStyle(node);
        const status = colorStatus(style.backgroundColor) || colorStatus(style.borderTopColor);
        if (status) return status;
      }
      return 'unrecorded';
    };
    const normalizedCourseName = value => normalize(value)
      .replace(/^HS\s+/i, '')
      .replace(/\s*\(Grade\s+\d+\)\s*$/i, '')
      .trim();
    const toISO = (day, time) => {
      if (!day || !time) return null;
      const parsed = new Date(`${day} ${time}`);
      return Number.isNaN(parsed.valueOf()) ? null : parsed.toISOString();
    };
    const seen = new Set();
    for (const row of rows.slice(1)) {
      const cells = Array.from(row.querySelectorAll('th,td'));
      const period = normalize(cells[0]?.textContent);
      if (!/^\d+$/.test(period)) continue;
      for (let index = 1; index < cells.length && index <= headers.length; index += 1) {
        const cell = cells[index];
        const cellText = normalize(cell?.textContent);
        const timeMatch = cellText.match(timePattern);
        if (!timeMatch) continue;
        let details = normalize(cellText.replace(timePattern, ''));
        const course = courses
          .map(item => ({ ...item, shortName: normalizedCourseName(item.name) }))
          .filter(item => item.shortName && details.toLowerCase().includes(item.shortName.toLowerCase()))
          .sort((a, b) => b.shortName.length - a.shortName.length)[0];
        const title = course?.shortName || normalize(details.replace(/\bGrade\s+\d+\b/i, '').replace(/^\d+\s+/, ''));
        const teachers = Array.from(new Set((course?.teacherNames || []).filter(name => details.toLowerCase().includes(normalize(name).toLowerCase()))));
        if (course) details = normalize(details.replace(new RegExp(course.shortName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'), ''));
        for (const teacher of teachers) details = normalize(details.replace(new RegExp(teacher.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i'), ''));
        details = normalize(details.replace(/\bGrade\s+\d+\b/i, '').replace(/^\d+\s+/, ''));
        const startDateText = toISO(headers[index - 1], timeMatch[1]);
        const endDateText = toISO(headers[index - 1], timeMatch[2]);
        if (!startDateText || !endDateText || !title) continue;
        const remoteIdentifier = [headers[index - 1], period, course?.remoteIdentifier || title, timeMatch[1]].join('|');
        if (seen.has(remoteIdentifier)) continue;
        seen.add(remoteIdentifier);
        schedule.push({
          remoteIdentifier,
          title,
          courseIdentifier: course?.remoteIdentifier || null,
          startDateText,
          endDateText,
          location: details || null,
          teacherNames: teachers,
          attendanceStatus: attendanceForCell(cell),
          detailURL: null
        });
      }
    }
  }

  // Primary Mac-parity extraction: Weekly Class Attendance panel on /student/timetables
  const attTitle = 'Weekly Class Attendance';
  const findAttHeading = () => Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6,strong,p,span,div'))
    .find(node => normalize(node.textContent) === attTitle && node.getBoundingClientRect().height > 0);
  if (!findAttHeading()) {
    const toggle = Array.from(document.querySelectorAll('button,[role="button"]')).find(node =>
      /^(details)(\s+details)?$/i.test(normalize(node.getAttribute('aria-label') || node.textContent)));
    if (toggle) {
      toggle.click();
      await new Promise(resolve => {
        const started = Date.now();
        const timer = setInterval(() => {
          if (findAttHeading() || Date.now() - started > 3000) { clearInterval(timer); resolve(); }
        }, 100);
      });
    }
  }
  const heading = findAttHeading();
  if (heading) {
    let node = heading;
    for (let depth = 0; depth < 5 && node; depth += 1, node = node.parentElement) {
      const text = normalize(node.innerText || node.textContent);
      const tail = text.slice(text.indexOf(attTitle) + attTitle.length, text.indexOf(attTitle) + attTitle.length + 260);
      const matches = Array.from(tail.matchAll(/(\d+)\s*(Present|Late|Absent|Unrecorded|Not Recorded|TBD)\b/gi));
      if (!matches.length) continue;
      attendanceOverview = { present: 0, late: 0, absent: 0, unrecorded: 0, ...(attendancePeriod || {}) };
      for (const match of matches) {
        const status = /tbd|recorded/i.test(match[2]) ? 'unrecorded' : match[2].toLowerCase();
        attendanceOverview[status] += Number(match[1]);
      }
      break;
    }
  }

  // Fallback: fetch /student/attendance if timetable did not expose Weekly Class Attendance
  if (!attendanceOverview) {
    try {
      const controller = new AbortController();
      const t = setTimeout(() => controller.abort(), 4000);
      const res = await fetch('/student/attendance', { credentials: 'same-origin', signal: controller.signal, headers: { Accept: 'text/html' } });
      clearTimeout(t);
      if (res.ok) {
        const doc = new DOMParser().parseFromString(await res.text(), 'text/html');
        if (!doc.querySelector('input[type="password"]')) {
          const bodyText = normalize((doc.querySelector('main, #main-content') || doc.body)?.textContent);
          if (bodyText) {
            const counts = { present: 0, late: 0, absent: 0, unrecorded: 0 };
            for (const m of bodyText.matchAll(/(\d+)\s*(Present|Late|Absent|Unrecorded|Not Recorded)\b/gi)) {
              const s = /recorded/i.test(m[2]) ? 'unrecorded' : m[2].toLowerCase();
              counts[s] = Math.max(counts[s], Number(m[1]));
            }
            const rateMatch = bodyText.match(/(?:attendance|出勤率?)\D{0,24}(\d{1,3}(?:\.\d+)?)\s*%/i);
            const total = counts.present + counts.late + counts.absent + counts.unrecorded;
            if (total > 0 || rateMatch) {
              attendanceOverview = {
                ...counts,
                ...(attendancePeriod || {}),
                attendanceRate: rateMatch ? Number(rateMatch[1]) : null
              };
            }
          }
        }
      }
    } catch (_) {}
  }
}
return JSON.stringify({ messages, schedule, attendanceOverview, notificationsLoadedEmpty });
''';
