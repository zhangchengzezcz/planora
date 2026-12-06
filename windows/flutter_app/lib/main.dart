import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'assistant.dart';
import 'glass.dart';
import 'glyphs.dart';
import 'local_ai.dart';
import 'mac_settings.dart';
import 'managebac.dart';
import 'rainy_glass.dart';
import 'managebac_sync.dart';
import 'onboarding.dart';
import 'planora_widgets.dart';
import 'task_schedule.dart';
import 'windows_reminders.dart';
import 'windows_updater.dart';
import 'workspace.dart';
import 'writing_process.dart';

String tr(BuildContext context, String en, String zh) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final profile = Platform.environment['PLANORA_QA_DATA'];
    final workspace = await Workspace.open(
      directory: profile == null ? null : Directory(profile),
    );
    runApp(Planora(workspace));
  } catch (error) {
    runApp(
      MaterialApp(
        home: Scaffold(body: Center(child: SelectableText('Planora\n$error'))),
      ),
    );
  }
}

class Planora extends StatefulWidget {
  final Workspace workspace;
  const Planora(this.workspace, {super.key});
  @override
  State<Planora> createState() => _Planora();
}

class _Planora extends State<Planora> {
  static Color accentSeed(String key, bool dark) => switch (key) {
    'emerald' => dark ? const Color(0xff3ed1a8) : const Color(0xff1ea885),
    'amber' => dark ? const Color(0xfff0ad4e) : const Color(0xffd98a1c),
    'indigo' => dark ? const Color(0xff8e8cff) : const Color(0xff5e5ce6),
    'coral' => dark ? const Color(0xffff758b) : const Color(0xffe54d66),
    'graphite' => dark ? const Color(0xff9aa4b2) : const Color(0xff57606a),
    _ => dark ? const Color(0xff74adff) : const Color(0xff0675df),
  };

  ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? const Color(0xff1e1e1e) : const Color(0xfff5f5f5);
    final ink = dark ? const Color(0xfff0f0f2) : const Color(0xff202124);
    final accent = accentSeed(
      string(widget.workspace.preferences, 'accent', 'ocean'),
      dark,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: Platform.isWindows ? 'Segoe UI' : null,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
          .copyWith(
            primary: accent,
            onSurface: ink,
            surface: surface,
            onSurfaceVariant: dark
                ? const Color(0xffababaf)
                : const Color(0xff5b5b61),
          ),
      scaffoldBackgroundColor: surface,
      visualDensity: VisualDensity.compact,
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      ),
      splashFactory: NoSplash.splashFactory,
      hoverColor: dark ? Colors.white10 : Colors.black.withValues(alpha: .045),
    );
  }

  late bool _showingWelcome =
      Platform.environment['PLANORA_QA_SHOW_WELCOME'] == '1' ||
      (!Platform.environment.containsKey('FLUTTER_TEST') &&
          shouldShowWelcomeScreen(widget.workspace.preferences));
  late bool _showingOnboarding =
      Platform.environment['PLANORA_QA_SHOW_ONBOARDING'] == '1' ||
      (!Platform.environment.containsKey('FLUTTER_TEST') &&
          shouldShowOnboardingFlow(widget.workspace.preferences));

  @override
  Widget build(BuildContext context) {
    final db = widget.workspace;
    final selected = db.language;
    final hasAcceptedBefore =
        ((db.preferences['acceptedPrivacyRevision'] as num?)?.toInt() ?? 0) >=
            kPrivacyRevision ||
        string(db.preferences, 'name').trim().isNotEmpty;

    Widget rootHome;
    if (_showingWelcome) {
      rootHome = Scaffold(
        body: SafeArea(
          top: Platform.isAndroid || Platform.isIOS,
          bottom: Platform.isAndroid || Platform.isIOS,
          child: Column(
            children: [
              if (Platform.isWindows) const _WindowCaption(),
              Expanded(
                child: PlanoraWelcomeScreen(
                  isUpgrade: hasAcceptedBefore,
                  onContinue: () async {
                    await db.savePrefs({
                      'acceptedPrivacyRevision': kPrivacyRevision,
                      'lastSeenWhatsNewVersion': kWindowsAppVersion,
                    });
                    if (mounted) setState(() => _showingWelcome = false);
                  },
                  onDecline: () => exit(0),
                ),
              ),
            ],
          ),
        ),
      );
    } else if (_showingOnboarding) {
      rootHome = Scaffold(
        body: SafeArea(
          top: Platform.isAndroid || Platform.isIOS,
          bottom: Platform.isAndroid || Platform.isIOS,
          child: Column(
            children: [
              if (Platform.isWindows) const _WindowCaption(),
              Expanded(
                child: PlanoraOnboardingFlow(
                  db: db,
                  onFinished: () => setState(() => _showingOnboarding = false),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      rootHome = Desk(db: db, updatePreferences: () => setState(() {}));
    }

    return LiquidGlassScope(
      enabled: db.preferences['liquidGlass'] != false,
      child: MaterialApp(
        title: 'Planora',
        debugShowCheckedModeBanner: false,
        theme: theme(Brightness.light),
        darkTheme: theme(Brightness.dark),
        themeMode: db.theme == 'dark'
            ? ThemeMode.dark
            : db.theme == 'light'
            ? ThemeMode.light
            : ThemeMode.system,
        locale: selected == 'zh'
            ? const Locale('zh', 'CN')
            : selected == 'en'
            ? const Locale('en')
            : null,
        supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
        localeListResolutionCallback: (preferred, supported) {
          for (final locale in preferred ?? const <Locale>[]) {
            if (locale.languageCode == 'zh') return const Locale('zh', 'CN');
            if (locale.languageCode == 'en') return const Locale('en');
          }
          return const Locale('en');
        },
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: rootHome,
      ),
    );
  }
}

enum Screen {
  home,
  tasks,
  courses,
  attendance,
  messages,
  today,
  week,
  assistant,
  writingProcess,
  profile,
  settings,
}

const glyphFor = {
  Screen.home: Glyph.home,
  Screen.tasks: Glyph.tasks,
  Screen.courses: Glyph.courses,
  Screen.attendance: Glyph.attendance,
  Screen.messages: Glyph.mail,
  Screen.today: Glyph.sun,
  Screen.week: Glyph.calendar,
  Screen.assistant: Glyph.sparkles,
  Screen.writingProcess: Glyph.record,
  Screen.profile: Glyph.profile,
  Screen.settings: Glyph.settings,
};

class Desk extends StatefulWidget {
  final Workspace db;
  final VoidCallback updatePreferences;
  const Desk({super.key, required this.db, required this.updatePreferences});
  @override
  State<Desk> createState() => _Desk();
}

class _Desk extends State<Desk> with WidgetsBindingObserver {
  Screen screen = Screen.home;
  final capture = GlassCapture(band: 82);
  final search = TextEditingController();
  final searchFocus = FocusNode();
  bool hidden = false, saving = false, month = false, fetchingTaskInstructions = false;
  int monthOrWeek = 0, filter = 0, taskSource = 0, settingsTab = 0;
  bool selectingTasks = false, showAllHomeResults = false;
  GradeDisplayMode homeResultMode = GradeDisplayMode.numbers;
  GradeDisplayMode courseGradeMode = GradeDisplayMode.numbers;
  bool showPriorityBreakdown = false, showAccountMenu = false, showHelpMenu = false;
  String homeResultSubject = '', taskSubjectFilter = '';
  final Set<String> selectedTaskIds = <String>{};
  List<RecordData>? deletedUndoTasks;
  DateTime chosen = dayOnly(DateTime.now());
  RecordData? detail, selected, selectedCourse;
  Screen? returnScreenBeforeTask;
  late final WindowsLocalAiManager localAi;
  late final AiData aiData;
  late final WindowsReminders backgroundReminders;
  late final WritingProcessController writingProcess;
  bool nativeReminders = false;
  bool schoolSyncOpen = false;
  Timer? reminderTimer;
  final shownReminders = <(Object?, Object?, DateTime)>{};
  Workspace get db => widget.db;
  String t(String en, String zh) => tr(context, en, zh);
  ColorScheme get colors => Theme.of(context).colorScheme;
  bool get dark => Theme.of(context).brightness == Brightness.dark;
  RainyGlassState get rainyState =>
      RainyGlassState.fromPreferences(db.preferences);
  bool get rainyActive => rainyState.isActiveToday;
  Color get panel => rainyActive
      ? (dark ? const Color(0xcc1a222d) : const Color(0xdbf7faf9))
      : (dark ? const Color(0xff2b2b2b) : const Color(0xfffdfdfd));
  Color get line => rainyActive
      ? (dark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.10))
      : (dark ? const Color(0xff424244) : const Color(0xffdedee1));
  Color get sidebar => rainyActive
      ? (dark ? const Color(0xb0151c26) : const Color(0xc2eef4f2))
      : (dark ? const Color(0xff242526) : const Color(0xffefeff1));
  DateTime get today => dayOnly(DateTime.now());
  DateTime monday(DateTime date) => shiftDay(date, 1 - date.weekday);
  List<RecordData> get pending => db.sorted(
    db.tasks.where((task) => active(task) && task['isCompleted'] != true),
  );
  DateFormat dateFormat([String skeleton = 'MMMd']) => DateFormat(
    skeleton,
    Localizations.localeOf(context).toLanguageTag().replaceAll('-', '_'),
  );

  @override
  void initState() {
    super.initState();
    localAi = WindowsLocalAiManager(db);
    aiData = AiData(db, localAi: localAi);
    backgroundReminders = WindowsReminders(db);
    writingProcess = WritingProcessController(db.folder);
    unawaited(writingProcess.initialize());
    WidgetsBinding.instance.addObserver(this);
    capture.load();
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      unawaited(localAi.initialize());
      const MethodChannel('planora/window').setMethodCallHandler((call) async {
        if (call.method == 'trayAction' && mounted) {
          switch (call.arguments) {
            case 'openMain':
              change(() {});
            case 'askAi':
              change(() {
                screen = Screen.assistant;
                detail = null;
                returnScreenBeforeTask = null;
              });
            case 'newTask':
              unawaited(edit());
          }
        }
      });
      unawaited(_syncCloseToTrayPreference());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      refreshReminders();
      unawaited(_syncDwmDarkMode());
    });
  }

  bool? _lastDwmDark;
  Future<void> _syncDwmDarkMode() async {
    if (!mounted || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_lastDwmDark == isDark) return;
    _lastDwmDark = isDark;
    try {
      await const MethodChannel(
        'planora/window',
      ).invokeMethod<bool>('setWindowDarkMode', isDark);
    } on MissingPluginException {
      // Ignore in non-runner environments
    } on PlatformException {
      // Ignore older Windows builds without DWM attribute support
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_syncDwmDarkMode());
  }

  Future<void> _syncCloseToTrayPreference() async {
    final trayMode = string(db.preferences, 'closeBehavior', 'quit') == 'tray';
    try {
      await const MethodChannel(
        'planora/window',
      ).invokeMethod<bool>('setCloseToTray', trayMode);
    } on MissingPluginException {
      // Non-Windows desktop runner
    } on PlatformException {
      // Ignore caption sync failures
    }
  }

  @override
  void didChangeMetrics() => capture.request();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) scheduleReminders();
  }

  void scheduleReminders() {
    if (!mounted) return;
    reminderTimer?.cancel();
    if (nativeReminders) return;
    final now = DateTime.now();
    final recent = now.subtract(const Duration(minutes: 1));
    shownReminders.removeWhere((item) => item.$3.isBefore(recent));
    DateTime? upcoming;
    final ready = <String>{};
    for (final task in db.tasks) {
      if (!active(task) || task['isCompleted'] == true) continue;
      for (final reminder in taskReminders(task)) {
        final date = reminderDate(task, reminder);
        if (date == null || date.isBefore(recent)) continue;
        if (date.isAfter(now)) {
          if (upcoming == null || date.isBefore(upcoming)) upcoming = date;
        } else if (shownReminders.add((task['id'], reminder['id'], date))) {
          ready.add(string(task, 'title'));
        }
      }
    }
    if (ready.isNotEmpty) {
      final names = ready.take(3).join(' · ');
      notice(t('Task reminder: $names', '任务提醒：$names'));
    }
    if (upcoming != null) {
      final wait = upcoming.difference(now);
      reminderTimer = Timer(
        wait < const Duration(minutes: 1) ? wait : const Duration(minutes: 1),
        scheduleReminders,
      );
    }
  }

  Future<void> refreshReminders() async {
    if (!mounted) return;
    try {
      nativeReminders = await backgroundReminders.refresh();
    } catch (_) {
      nativeReminders = false;
      notice(
        t(
          'Windows could not schedule reminders. Keep Planora open to receive them.',
          'Windows 无法安排后台提醒。请保持 Planora 打开以接收提醒。',
        ),
      );
    }
    scheduleReminders();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(localAi.disposeManager());
    aiData.dispose();
    search.dispose();
    searchFocus.dispose();
    capture.dispose();
    writingProcess.dispose();
    reminderTimer?.cancel();
    super.dispose();
  }

  String title(Screen screen) => switch (screen) {
    Screen.home => t('Home', '首页'),
    Screen.tasks => t('Tasks', '任务'),
    Screen.courses => t('Courses', '课程'),
    Screen.attendance => t('Attendance', '出勤'),
    Screen.messages => t('Messages', '消息'),
    Screen.today => t('Today', '今天'),
    Screen.week => t('This Week', '本周'),
    Screen.assistant => 'Planora AI',
    Screen.writingProcess => t('Writing Process', '写作过程'),
    Screen.profile => t('Profile', '个人资料'),
    Screen.settings => t('Settings', '设置'),
  };
  void change(VoidCallback action) {
    if (!mounted) return;
    setState(action);
    capture.request();
  }

  void navigate(Screen next) => change(() {
    showAccountMenu = false;
    showHelpMenu = false;
    screen = next;
    detail = null;
    selected = null;
    returnScreenBeforeTask = null;
    if (next != Screen.tasks) search.clear();
  });

  MacSettingsHost get _settingsHost => MacSettingsHost(
    db: db,
    aiData: aiData,
    localAi: localAi,
    savePrefs: (patch) async {
      await prefs(patch);
      if (patch.containsKey('closeBehavior')) {
        await _syncCloseToTrayPreference();
      }
    },
    onRestoreRecovery: () async {
      final n = await db.restoreImportRecovery();
      await refreshReminders();
      change(() {});
      notice(
        t(
          'Restored $n tasks from recovery backup.',
          '已从导入前恢复点还原 $n 项任务。',
        ),
      );
    },
    onImportBackup: importBackup,
    onExportBackup: exportBackup,
    onSyncManageBac: syncSchool,
    onCheckUpdate: _checkGitHubUpdate,
    onShowWhatsNew: _showWhatsNewDialog,
    onShowAgreement: _showAgreement,
    accentColorFor: _Planora.accentSeed,
    onChanged: () => change(() {}),
  );

  Future<void> _openSettingsModal({int? initialTab}) async {
    change(() {
      showAccountMenu = false;
      showHelpMenu = false;
    });
    if (!mounted) return;
    final width = MediaQuery.sizeOf(context).width;
    if ((Platform.isAndroid || Platform.isIOS) && width < 600) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => IphoneMobileSettingsView(
            host: _settingsHost,
            initialTab: initialTab,
          ),
        ),
      );
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => MacSettingsDialog(
        host: _settingsHost,
        initialTab: initialTab ?? 0,
      ),
    );
  }

  Future<void> _openHelpCenter(String? category) async {
    change(() {
      showAccountMenu = false;
      showHelpMenu = false;
    });
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => MacHelpCenterDialog(
        initialCategory: category,
        onOpenWhatsNew: _showWhatsNewDialog,
      ),
    );
  }

  Future<void> _handleWindowClose() async {
    final behavior = string(db.preferences, 'closeBehavior', 'ask');
    if (behavior == 'tray') {
      try {
        await const MethodChannel('planora/window').invokeMethod('hideToTray');
      } catch (_) {}
      return;
    }
    if (behavior == 'quit') {
      try {
        await const MethodChannel('planora/window').invokeMethod('quitApp');
      } catch (_) {
        exit(0);
      }
      return;
    }
    if (!mounted) return;
    var remember = false;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(t('Close Planora', '关闭 Planora')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t(
                  'Would you like to minimize Planora to the system tray or quit?',
                  '你希望最小化到系统托盘，还是直接退出 Planora？',
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: remember,
                onChanged: (v) => setDialogState(() => remember = v ?? false),
                title: Text(t('Remember my choice', '记住我的选择')),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('Cancel', '取消')),
            ),
            FilledButton.tonal(
              onPressed: () => Navigator.pop(ctx, 'tray'),
              child: Text(t('Minimize to Tray', '最小化到托盘')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'quit'),
              child: Text(t('Quit Planora', '退出 Planora')),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (remember) {
      await prefs({'closeBehavior': choice});
      await _syncCloseToTrayPreference();
    }
    if (choice == 'tray') {
      try {
        await const MethodChannel('planora/window').invokeMethod('hideToTray');
      } catch (_) {}
    } else {
      try {
        await const MethodChannel('planora/window').invokeMethod('quitApp');
      } catch (_) {
        exit(0);
      }
    }
  }
  void showTask(RecordData task) => change(() {
    if (detail == null) returnScreenBeforeTask = screen;
    screen = Screen.tasks;
    detail = task;
    selected = task;
  });
  Widget glyphButton(
    Glyph glyph,
    String tooltip,
    VoidCallback? action, {
    double size = 19,
  }) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      child: InkResponse(
        onTap: action,
        radius: 18,
        child: SizedBox(
          width: 36,
          height: 34,
          child: Center(child: Mark(glyph, size: size)),
        ),
      ),
    ),
  );
  Widget text(
    String value, {
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color? color,
    int? maxLines,
  }) => Text(
    value,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    style: TextStyle(fontSize: size, fontWeight: weight, color: color),
  );

  Widget _bellButton({bool circular = false}) {
    final hasUnread = records(
      db.data,
      'messages',
    ).any((m) => db.messageUnread(m));
    final bell = Stack(
      clipBehavior: Clip.none,
      children: [
        circular
            ? Tooltip(
                message: t('Messages', '消息'),
                child: InkWell(
                  onTap: () => navigate(Screen.messages),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dark ? const Color(0xff16171b) : Colors.white,
                      border: Border.all(
                        color: dark
                            ? Colors.white.withValues(alpha: .12)
                            : Colors.black.withValues(alpha: .10),
                      ),
                    ),
                    child: const Center(child: Mark(Glyph.bell, size: 15)),
                  ),
                ),
              )
            : glyphButton(
                Glyph.bell,
                t('Messages', '消息'),
                () => navigate(Screen.messages),
                size: 16,
              ),
        if (hasUnread)
          Positioned(
            top: circular ? 5 : 7,
            right: circular ? 6 : 8,
            child: Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
    return bell;
  }

  Widget _buildDetailHeader(bool noSidebar) {
    final compactControls = <Widget>[
      if (screen == Screen.tasks && selected != null) ...[
        glyphButton(
          Glyph.edit,
          t('Edit Task', '编辑任务'),
          () => edit(selected),
          size: 16,
        ),
        glyphButton(
          Glyph.pin,
          selected!['isPinned'] == true
              ? t('Unpin Task', '取消置顶')
              : t('Pin Task', '置顶任务'),
          () => save({
            ...selected!,
            'isPinned': selected!['isPinned'] != true,
          }, returnToList: detail == null),
          size: 16,
        ),
      ],
      if (screen == Screen.courses && detail == null)
        glyphButton(
          Glyph.refresh,
          t('Sync ManageBac', '同步 ManageBac'),
          syncSchool,
          size: 16,
        ),
      _bellButton(),
    ];

    return Container(
      height: 46,
      padding: EdgeInsets.only(left: 16, right: Platform.isWindows ? 0 : 16),
      decoration: BoxDecoration(
        color: rainyActive
            ? (dark ? const Color(0x88131a24) : const Color(0xacf2f6f5))
            : colors.surface,
        border: Border(bottom: BorderSide(color: line, width: 0.7)),
      ),
      child: Row(
        children: [
          if (noSidebar)
            glyphButton(
              Glyph.sidebar,
              t('Show Sidebar', '显示侧栏'),
              () => change(() => hidden = false),
            ),
          if (detail != null)
            glyphButton(
              Glyph.left,
              t('Back', '返回'),
              () => change(() {
                if (returnScreenBeforeTask != null) {
                  screen = returnScreenBeforeTask!;
                  returnScreenBeforeTask = null;
                }
                detail = null;
              }),
            ),
          if (selectedCourse != null && screen == Screen.courses && detail == null)
            glyphButton(
              Glyph.left,
              t('Back', '返回'),
              () => change(() => selectedCourse = null),
            ),
          if (noSidebar ||
              detail != null ||
              (selectedCourse != null && screen == Screen.courses))
            const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) =>
                  const MethodChannel('planora/window').invokeMethod('drag'),
              onDoubleTap: () =>
                  const MethodChannel('planora/window').invokeMethod('maximize'),
              child: Align(
                alignment: Alignment.centerLeft,
                child: text(
                  detail != null
                      ? t('Task Details', '任务详情')
                      : (selectedCourse != null && screen == Screen.courses
                            ? string(selectedCourse!, 'displayName', title(screen))
                            : title(screen)),
                  size: 15,
                  weight: FontWeight.w600,
                  maxLines: 1,
                ),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: compactControls,
          ),
          if (Platform.isWindows) ...[
            const SizedBox(width: 4),
            Container(width: 1, height: 18, color: line),
            _WindowControls(
              onRequestClose: () => unawaited(_handleWindowClose()),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileHeader(bool fullBleedAssistant) {
    final compactTasks = Platform.isAndroid ||
        Platform.isIOS ||
        MediaQuery.sizeOf(context).width < 700;
    final isPrimary = detail == null &&
        !(selectedCourse != null && screen == Screen.courses) &&
        (screen == Screen.home ||
            screen == Screen.tasks ||
            screen == Screen.courses ||
            screen == Screen.assistant);
    return Container(
      color: rainyActive
          ? (dark ? const Color(0x99121922) : const Color(0xb8f3f7f6))
          : (fullBleedAssistant && dark
              ? const Color(0xff070709)
              : colors.surface),
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: line, width: 0.6)),
          ),
          child: Row(
            children: [
              if (detail != null)
                glyphButton(
                  Glyph.left,
                  t('Back', '返回'),
                  () => change(() {
                    if (returnScreenBeforeTask != null) {
                      screen = returnScreenBeforeTask!;
                      returnScreenBeforeTask = null;
                    }
                    detail = null;
                  }),
                )
              else if (selectedCourse != null && screen == Screen.courses)
                glyphButton(
                  Glyph.left,
                  t('Back', '返回'),
                  () => change(() => selectedCourse = null),
                )
              else if (!isPrimary)
                glyphButton(
                  Glyph.left,
                  t('Back', '返回'),
                  () => navigate(Screen.home),
                ),
              Expanded(
                child: text(
                  detail != null
                      ? t('Task Details', '任务详情')
                      : (selectedCourse != null && screen == Screen.courses
                            ? string(selectedCourse!, 'displayName', title(screen))
                            : title(screen)),
                  size: 17,
                  weight: FontWeight.w700,
                  maxLines: 1,
                ),
              ),
              if (!compactTasks && screen == Screen.tasks && selected != null) ...[
                glyphButton(
                  Glyph.edit,
                  t('Edit Task', '编辑任务'),
                  () => edit(selected),
                  size: 16,
                ),
                glyphButton(
                  Glyph.pin,
                  selected!['isPinned'] == true
                      ? t('Unpin Task', '取消置顶')
                      : t('Pin Task', '置顶任务'),
                  () => save({
                    ...selected!,
                    'isPinned': selected!['isPinned'] != true,
                  }, returnToList: detail == null),
                  size: 16,
                ),
              ],
              if (screen == Screen.courses && detail == null)
                glyphButton(
                  Glyph.refresh,
                  t('Sync ManageBac', '同步 ManageBac'),
                  syncSchool,
                  size: 16,
                ),
              _bellButton(),
              glyphButton(
                Glyph.settings,
                t('Settings', '设置'),
                () => unawaited(_openSettingsModal()),
                size: 17,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileTabBar() {
    final activeColor = planoraDeepGreen(context);
    final inactiveColor = colors.onSurfaceVariant;
    final barBg = dark ? const Color(0xff18191d) : const Color(0xfffafafb);

    Widget tabItem(Glyph icon, String label, Screen target) {
      final isSelected = screen == target && detail == null;
      final fg = isSelected ? activeColor : inactiveColor;
      return Expanded(
        child: InkWell(
          onTap: () {
            if (target == Screen.courses) {
              change(() {
                screen = Screen.courses;
                detail = null;
                selectedCourse = null;
              });
            } else {
              navigate(target);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Mark(icon, size: 20, color: fg),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final glassOn = LiquidGlassScope.isEnabled(context);
    final tabRow = Row(
      children: [
        tabItem(Glyph.home, t('Home', '首页'), Screen.home),
        tabItem(Glyph.tasks, t('Tasks', '任务'), Screen.tasks),
        Expanded(
          child: Center(
            child: Tooltip(
              message: t('New Task', '新建任务'),
              child: Material(
                color: activeColor,
                shape: const CircleBorder(),
                elevation: glassOn ? 4 : 2,
                child: InkWell(
                  onTap: () => edit(),
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Mark(
                        Glyph.plus,
                        size: 20,
                        color: dark ? Colors.black : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        tabItem(Glyph.courses, t('Courses', '课程'), Screen.courses),
        tabItem(Glyph.sparkles, 'AI', Screen.assistant),
      ],
    );

    if (!glassOn) {
      return Container(
        decoration: BoxDecoration(
          color: barBg,
          border: Border(top: BorderSide(color: line, width: 0.6)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(height: 60, child: tabRow),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: LiquidGlassSurface(
          radius: 30,
          blurSigma: 24,
          highlightAlpha: 0.36,
          tint: dark
              ? const Color(0xff141c28).withValues(alpha: .30)
              : Colors.white.withValues(alpha: .36),
          child: SizedBox(height: 60, child: tabRow),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final mobileShell = Platform.isAndroid || Platform.isIOS || width < 600;
    final narrow = width < 720;
    final noSidebar = hidden && !narrow;
    final fullBleedAssistant = screen == Screen.assistant && detail == null;
    if (mobileShell) {
      return Scaffold(
        extendBody: LiquidGlassScope.isEnabled(context),
        backgroundColor: rainyActive
            ? Colors.transparent
            : (fullBleedAssistant && dark
                ? const Color(0xff070709)
                : colors.surface),
        body: Stack(
          children: [
            if (rainyActive)
              Positioned.fill(
                child: RainyFogBackdrop(
                  intensity: rainyState.effectiveIntensity,
                ),
              ),
            Column(
              children: [
                _buildMobileHeader(fullBleedAssistant),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey((screen, detail != null)),
                    child: content(),
                  ),
                ),
              ],
            ),
            if (deletedUndoTasks != null && deletedUndoTasks!.isNotEmpty)
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: LiquidPane(
                  capture: capture,
                  radius: 14,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: text(
                          t(
                            'Deleted ${deletedUndoTasks!.length} task(s)',
                            '已删除 ${deletedUndoTasks!.length} 项任务',
                          ),
                          size: 13.5,
                          weight: FontWeight.w600,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final restoreList = [
                            for (final item in deletedUndoTasks!)
                              {...item, 'deletedDate': null},
                          ];
                          await db.updateTasks(restoreList);
                          await refreshReminders();
                          change(() => deletedUndoTasks = null);
                        },
                        child: Text(t('Undo', '撤销')),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: _buildMobileTabBar(),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            edit(),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          change(() => hidden = false);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => searchFocus.requestFocus(),
          );
        },
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            unawaited(_openSettingsModal()),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (showAccountMenu || showHelpMenu) {
            change(() {
              showAccountMenu = false;
              showHelpMenu = false;
            });
          } else if (detail != null) {
            change(() => detail = null);
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: rainyActive ? Colors.transparent : null,
          body: Stack(
            children: [
              if (rainyActive)
                Positioned.fill(
                  child: RainyFogBackdrop(
                    intensity: rainyState.effectiveIntensity,
                  ),
                ),
              Row(
                children: [
                  if (!noSidebar)
                    SizedBox(
                      width: narrow ? 53 : 220,
                      child: buildSidebar(narrow),
                    ),
                  if (!noSidebar)
                    VerticalDivider(width: 1, thickness: 1, color: line),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Material(
                            color: rainyActive
                                ? Colors.transparent
                                : (fullBleedAssistant && dark
                                    ? const Color(0xff070709)
                                    : colors.surface),
                            child: Column(
                              children: [
                                if (!fullBleedAssistant)
                                  _buildDetailHeader(noSidebar),
                                Expanded(
                                  child: KeyedSubtree(
                                    key: ValueKey((
                                      screen,
                                      detail != null,
                                    )),
                                    child: content(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (deletedUndoTasks != null &&
                            deletedUndoTasks!.isNotEmpty)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 18,
                            child: Center(
                              child: LiquidPane(
                                capture: capture,
                                radius: 999,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    text(
                                      t(
                                        'Deleted ${deletedUndoTasks!.length} task(s)',
                                        '已删除 ${deletedUndoTasks!.length} 项任务',
                                      ),
                                      size: 13,
                                    ),
                                    const SizedBox(width: 10),
                                    TextButton(
                                      onPressed: () async {
                                        final restoreList = [
                                          for (final item
                                              in deletedUndoTasks!)
                                            {...item, 'deletedDate': null},
                                        ];
                                        await db.updateTasks(restoreList);
                                        await refreshReminders();
                                        change(() => deletedUndoTasks = null);
                                      },
                                      child: Text(t('Undo', '撤销')),
                                    ),
                                    IconButton(
                                      icon: const Mark(Glyph.close, size: 13),
                                      onPressed: () => change(
                                        () => deletedUndoTasks = null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (showAccountMenu || showHelpMenu) ...[
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => change(() {
                      showAccountMenu = false;
                      showHelpMenu = false;
                    }),
                  ),
                ),
                Positioned(
                  left: 8,
                  bottom: 54,
                  width: 204,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: showAccountMenu
                        ? MacAccountMenu(
                            key: const ValueKey('account_menu'),
                            db: db,
                            onOpenProfile: () => navigate(Screen.profile),
                            onOpenSettings: () =>
                                unawaited(_openSettingsModal()),
                          )
                        : MacHelpMenu(
                            key: const ValueKey('help_menu'),
                            onSelectCategory: (cat) =>
                                unawaited(_openHelpCenter(cat)),
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget buildSidebar(bool compact) {
    final groups = <List<Screen>>[
      [
        Screen.home,
        Screen.tasks,
        Screen.courses,
        Screen.attendance,
        Screen.messages,
      ],
      [Screen.today, Screen.week, Screen.assistant, Screen.writingProcess],
    ];
    final pinned = pending.where((x) => x['isPinned'] == true).take(7).toList();
    return Material(
      color: sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 46,
            child: Padding(
              padding: EdgeInsets.only(left: compact ? 0 : 10),
              child: Row(
                children: [
                  if (compact) const Spacer(),
                  if (!compact)
                    glyphButton(
                      Glyph.sidebar,
                      t('Hide Sidebar', '隐藏侧栏'),
                      () => change(() => hidden = true),
                    ),
                  glyphButton(
                    Glyph.plus,
                    t('New Task', '新建任务'),
                    () => edit(),
                    size: 21,
                  ),
                  if (compact)
                    const Spacer()
                  else
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onPanStart: (_) =>
                            const MethodChannel('planora/window')
                                .invokeMethod('drag'),
                        onDoubleTap: () => const MethodChannel('planora/window')
                            .invokeMethod('maximize'),
                        child: const SizedBox.expand(),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!compact) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: text('Planora', size: 23, weight: FontWeight.w700),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: LiquidPane(
                radius: 14,
                child: SizedBox(
                  height: 26,
                  child: TextField(
                    controller: search,
                    focusNode: searchFocus,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 13),
                    onChanged: (_) => change(() {
                      screen = Screen.tasks;
                      detail = null;
                      selected = null;
                    }),
                    decoration: InputDecoration(
                      hintText: t('Search Tasks', '输入关键词搜索任务'),
                      border: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: const EdgeInsets.only(top: 4),
                      prefixIconConstraints: const BoxConstraints.tightFor(
                        width: 25,
                        height: 25,
                      ),
                      prefixIcon: Center(
                        child: Mark(
                          Glyph.search,
                          size: 15,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              children: [
                for (var i = 0; i < groups.length; i++) ...[
                  if (i == 1 && !compact)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(5, 16, 0, 5),
                      child: text(
                        t('Planning', '计划'),
                        size: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  for (final item in groups[i])
                    navRow(
                      glyphFor[item]!,
                      title(item),
                      screen == item,
                      compact,
                      () => navigate(item),
                      trailingBadge: item == Screen.writingProcess
                          ? ListenableBuilder(
                              listenable: writingProcess,
                              builder: (_, _) {
                                if (!writingProcess.isActive || compact) {
                                  return const SizedBox.shrink();
                                }
                                return Container(
                                  width: 7,
                                  height: 7,
                                  margin: const EdgeInsets.only(right: 8),
                                  decoration: BoxDecoration(
                                    color: writingProcess.isRecording
                                        ? const Color(0xFFE53935)
                                        : const Color(0xFFFB8C00),
                                    shape: BoxShape.circle,
                                  ),
                                );
                              },
                            )
                          : null,
                    ),
                ],
                if (pinned.isNotEmpty && !compact) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(5, 16, 0, 5),
                    child: text(
                      t('Pinned Tasks', '置顶任务'),
                      size: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  for (final row in pinned)
                    navRow(
                      Glyph.pin,
                      string(row, 'title'),
                      false,
                      compact,
                      () => showTask(row),
                    ),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: line),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => change(() {
                      showAccountMenu = !showAccountMenu;
                      showHelpMenu = false;
                    }),
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          ProfileAvatar(db: db, size: 28),
                          if (!compact) ...[
                            const SizedBox(width: 7),
                            Expanded(
                              child: text(
                                string(
                                  db.preferences,
                                  'name',
                                  t('Profile', '个人资料'),
                                ),
                                maxLines: 1,
                                weight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (!compact)
                  glyphButton(
                    Glyph.help,
                    t('Help and Feedback', '帮助与反馈'),
                    () => change(() {
                      showHelpMenu = !showHelpMenu;
                      showAccountMenu = false;
                    }),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget navRow(
    Glyph icon,
    String label,
    bool current,
    bool compact,
    VoidCallback onTap, {
    Widget? trailingBadge,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 1),
    child: Material(
      color: current
          ? (dark ? const Color(0xff333436) : const Color(0xffdedfe2))
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Tooltip(
          message: compact ? label : '',
          child: SizedBox(
            height: 32,
            child: Row(
              children: [
                SizedBox(
                  width: compact ? 35 : 35,
                  child: Center(
                    child: Mark(icon, size: 21, color: colors.primary),
                  ),
                ),
                if (!compact)
                  Expanded(
                    child: text(
                      label,
                      maxLines: 1,
                      color: current
                          ? colors.onSurface
                          : colors.onSurfaceVariant,
                    ),
                  ),
                if (!compact && trailingBadge != null) trailingBadge,
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget content() {
    if (detail != null) return scroll(taskDetail(detail!));
    return switch (screen) {
      Screen.home => scroll(home()),
      Screen.tasks => taskTable(),
      Screen.today || Screen.week => scroll(planner()),
      Screen.courses => scroll(courses()),
      Screen.attendance => scroll(attendanceView()),
      Screen.messages => messages(),
      Screen.assistant => Assistant(
        aiData,
        tasks: pending,
        userName: string(db.preferences, 'name'),
        onSettings: () => unawaited(_openSettingsModal(initialTab: 6)),
        onEdit: edit,
        topRightBell: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _bellButton(circular: true),
            if (Platform.isWindows) ...[
              const SizedBox(width: 6),
              _WindowControls(
                obsidian: true,
                onRequestClose: () => unawaited(_handleWindowClose()),
              ),
            ],
          ],
        ),
        onApplySchedule: (updates) async {
          if (updates.isEmpty) return;
          await db.updateTasks(updates);
          await refreshReminders();
          change(() {});
          notice(
            t(
              'Applied schedule to ${updates.length} tasks.',
              '已将排期应用到 ${updates.length} 项任务。',
            ),
          );
        },
      ),
      Screen.writingProcess => WritingProcessView(
        controller: writingProcess,
        activeTasks: pending,
      ),
      Screen.profile => scroll(
        MacProfileView(
          host: _settingsHost,
          capture: capture,
          onOpenSettings: () => unawaited(_openSettingsModal()),
        ),
      ),
      Screen.settings => scroll(settings()),
    };
  }

  Widget scroll(Widget widget) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        compact ? 14 : 24,
        compact ? 14 : 18,
        compact ? 14 : 24,
        27,
      ),
      child: widget,
    );
  }
  Widget plate(
    Widget child, {
    double radius = 22,
    EdgeInsets padding = const EdgeInsets.all(17),
    VoidCallback? tap,
  }) => Material(
    color: panel,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: line, width: .8),
    ),
    clipBehavior: Clip.antiAlias,
    child: tap == null
        ? Padding(padding: padding, child: child)
        : InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(radius),
            hoverColor: dark
                ? Colors.white.withValues(alpha: .07)
                : Colors.black.withValues(alpha: .055),
            highlightColor: dark
                ? Colors.white.withValues(alpha: .10)
                : Colors.black.withValues(alpha: .09),
            child: Padding(padding: padding, child: child),
          ),
  );
  Widget column(List<Widget> children, {double gap = 10}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) SizedBox(height: gap),
        children[i],
      ],
    ],
  );
  Widget progress(double ratio) => ClipRRect(
    borderRadius: BorderRadius.circular(5),
    child: LinearProgressIndicator(
      value: ratio.clamp(0, 1),
      minHeight: 7,
      backgroundColor: line,
      color: colors.primary,
    ),
  );
  String formatted(DateTime? time) =>
      time == null ? '—' : dateFormat().format(time);

  Widget home() {
    final open = pending;
    final start = monday(today);
    final withDates = open.where((row) => planned(row) != null);
    final todayRows = withDates
        .where((r) => dayOnly(planned(r)!) == today)
        .length;
    final weekRows = withDates.where((r) {
      final d = planned(r)!;
      return !d.isBefore(start) && d.isBefore(shiftDay(start, 7));
    }).length;
    Widget shortcut(Screen item, int count) => Expanded(
      child: plate(
        column([
          Mark(
            glyphFor[item]!,
            size: 17,
            color: item == Screen.today
                ? const Color(0xffdc9b36)
                : colors.primary,
          ),
          text(title(item), size: 15, weight: FontWeight.w700),
          text(
            '$count ${t('items', '项')}',
            size: 12,
            color: colors.onSurfaceVariant,
          ),
        ], gap: 5),
        radius: 20,
        padding: const EdgeInsets.all(14),
        tap: () => navigate(item),
      ),
    );
    final name = string(db.preferences, 'name');
    final focus = open.firstOrNull;
    final upcoming = open
        .skip(1)
        .where((r) => r['tracksProgress'] != false)
        .take(2)
        .toList();
    final dates = open
        .skip(1)
        .where((r) => r['tracksProgress'] == false)
        .take(2)
        .toList();
    final remote = activeRows
        .where((r) => isManageBacTask(r) && manageBacAssessmentSummary(r) != null)
        .toList();
    final assessments = records(db.data, 'assessments');
    final allGradeEntries = <GradeEntry>[
      for (final a in assessments) ?GradeEntry.fromAssessment(a),
      for (final r in remote) ?GradeEntry.fromTask(r),
    ]..sort((a, b) => b.date.compareTo(a.date));
    final resultSubjects = <String>{
      for (final e in allGradeEntries)
        if (e.subject.trim().isNotEmpty) e.subject.trim(),
    }.toList()..sort();
    final filteredResults = allGradeEntries
        .where(
          (e) =>
              homeResultSubject.isEmpty || e.subject.trim() == homeResultSubject,
        )
        .toList();
    final scheduleEvents = records(db.data, 'schedule');
    final attendanceOverview = records(db.data, 'attendance').firstOrNull;
    final attSummary = AttendanceSummaryData.compute(
      scheduleEvents,
      overview: attendanceOverview,
    );
    final subjects = <String, List<RecordData>>{};
    for (final row in activeRows) {
      final subject = string(row, 'subject');
      if (subject.isNotEmpty) (subjects[subject] ??= []).add(row);
    }
    final weekTasks = activeRows.where((r) {
      final d = planned(r);
      return d != null && !d.isBefore(start) && d.isBefore(shiftDay(start, 7));
    }).toList();
    final weekDone = weekTasks.where((r) => r['isCompleted'] == true).length;
    final completedThisWeek = activeRows.where((r) {
      if (r['isCompleted'] != true) return false;
      final d = taskDate(r, 'completedDate') ?? planned(r);
      return d == null || (!d.isBefore(start) && d.isBefore(shiftDay(start, 7)));
    }).length;
    final mostActiveSubject = subjects.entries.isEmpty
        ? '—'
        : shortSubjectName(
            (subjects.entries.toList()
                  ..sort((a, b) => b.value.length.compareTo(a.value.length)))
                .first
                .key,
          );
    final next7End = shiftDay(today, 7);
    final upcoming7Count = open.where((r) {
      final d = planned(r);
      return d != null && !d.isBefore(today) && d.isBefore(next7End);
    }).length;
    final overdueCount = open.where((r) {
      final d = taskDate(r, 'deadline');
      return d != null && dayOnly(d).isBefore(today);
    }).length;
    final workloadLabel = upcoming7Count <= 3
        ? t('Low', '低')
        : (upcoming7Count <= 7 ? t('Moderate', '适中') : t('High', '高'));
    final workloadTint = upcoming7Count <= 3
        ? kPlanoraGreen
        : (upcoming7Count <= 7 ? const Color(0xffe08a1e) : const Color(0xffe55353));
    final cur = string(db.preferences, 'curriculum', 'IB').toUpperCase();
    return column([
      Row(
        children: [
          Expanded(
            child: text(
              name.isEmpty ? 'Planora' : '${t('Hello, ', '你好，')}$name',
              size: 26,
              weight: FontWeight.w700,
            ),
          ),
          LiquidPane(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
            child: TextButton(
              onPressed: () async {
                final next = cur == 'IB' ? 'IGCSE' : 'IB';
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(t('Switch Curriculum?', '切换课程体系？')),
                    content: Text(
                      t(
                        'Switch active curriculum from $cur to $next? Your personal tasks will stay intact.',
                        '确认将当前课程体系从 $cur 切换为 $next？已有个人任务将完整保留。',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(t('Cancel', '取消')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(t('Switch', '切换')),
                      ),
                    ],
                  ),
                );
                if (confirm == true) await prefs({'curriculum': next});
              },
              child: Row(
                children: [
                  text(
                    cur,
                    size: 13,
                    weight: FontWeight.w700,
                    color: const Color(0xff32a88b),
                  ),
                  const SizedBox(width: 6),
                  const Mark(Glyph.down, size: 14, color: Color(0xff32a88b)),
                ],
              ),
            ),
          ),
        ],
      ),
      Row(
        children: [
          shortcut(Screen.today, todayRows),
          const SizedBox(width: 12),
          shortcut(Screen.week, weekRows),
        ],
      ),
      if (focus != null)
        focusCard(focus)
      else
        plate(
          column([
            text(
              db.tasks.isEmpty
                  ? t('No Tasks Yet', '暂无任务')
                  : t('All Tasks Completed', '所有任务已完成'),
              size: 17,
              weight: FontWeight.w700,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => edit(),
                icon: const Mark(Glyph.plus, size: 15),
                label: Text(t('New Task', '新建任务')),
              ),
            ),
          ]),
        ),
      if (upcoming.isNotEmpty)
        column([
          text(t('Upcoming Tasks', '即将到来的任务'), weight: FontWeight.w700),
          groupCards(upcoming),
        ]),
      if (dates.isNotEmpty)
        column([
          text(t('Dates and Events', '日期与活动'), weight: FontWeight.w700),
          groupCards(dates),
        ]),
      calendar(),
      if (allGradeEntries.isNotEmpty)
        column([
          Row(
            children: [
              Expanded(
                child: text(
                  t('ManageBac Result', 'ManageBac 成绩'),
                  size: 16,
                  weight: FontWeight.w700,
                ),
              ),
              if (resultSubjects.isNotEmpty)
                PlanoraDropdown<String>(
                  value: resultSubjects.contains(homeResultSubject)
                      ? homeResultSubject
                      : '',
                  items: [
                    ('', t('All Subjects', '全部科目')),
                    for (final s in resultSubjects) (s, shortSubjectName(s)),
                  ],
                  onChanged: (v) => change(() {
                    homeResultSubject = v;
                    showAllHomeResults = false;
                  }),
                ),
            ],
          ),
          Row(
            children: [
              const Spacer(),
              LiquidSegmentedControl<GradeDisplayMode>(
                value: homeResultMode,
                values: const [GradeDisplayMode.numbers, GradeDisplayMode.bars],
                label: (m) => m == GradeDisplayMode.numbers
                    ? t('Numbers', '列表')
                    : t('Bar Chart', '柱状图'),
                tooltipBuilder: (m) => m == GradeDisplayMode.numbers
                    ? t('Numbers', '分数列表')
                    : t('Bar Chart', '柱状图'),
                childBuilder: (m, active) => Mark(
                  m == GradeDisplayMode.numbers ? Glyph.listNumber : Glyph.chartBar,
                  size: 15,
                  color: active ? colors.onSurface : colors.onSurfaceVariant,
                ),
                onChanged: (m) => change(() => homeResultMode = m),
              ),
            ],
          ),
          if (homeResultMode == GradeDisplayMode.bars)
            plate(
              GradeChartView(
                entries: filteredResults,
                mode: GradeDisplayMode.bars,
              ),
              padding: const EdgeInsets.all(14),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0;
                    i <
                        (showAllHomeResults
                            ? filteredResults.length
                            : filteredResults.take(3).length);
                    i++) ...[
                  if (i > 0) Divider(height: 1, color: line),
                  Builder(
                    builder: (_) {
                      final entry = filteredResults[i];
                      final scoreOnly = entry.earned != null
                          ? '${formatScoreNumber(entry.earned!)}${entry.possible != null ? ' / ${formatScoreNumber(entry.possible!)}' : ''}'
                          : entry.result;
                      final rowChild = Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              shortSubjectName(entry.subject),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              t('ManageBac Result', 'ManageBac 成绩'),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 24,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.end,
                              children: [
                                if (entry.gradeText.isNotEmpty)
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t('Grade', '等级'),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        entry.gradeText,
                                        style: TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w800,
                                          color: entry.tint,
                                          height: 1.05,
                                        ),
                                      ),
                                    ],
                                  ),
                                if (entry.earned != null || entry.gradeText.isEmpty)
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t('Score', '分数'),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.baseline,
                                        textBaseline: TextBaseline.alphabetic,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            entry.earned != null
                                                ? formatScoreNumber(entry.earned!)
                                                : scoreOnly,
                                            style: TextStyle(
                                              fontSize: 25,
                                              fontWeight: FontWeight.w800,
                                              color: entry.tint,
                                              height: 1.05,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                          if (entry.earned != null &&
                                              entry.possible != null)
                                            Text(
                                              ' / ${formatScoreNumber(entry.possible!)}',
                                              style: TextStyle(
                                                fontSize: 15,
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            if (entry.taskRecord != null &&
                                isManageBacCompleted(entry.taskRecord!)) ...[
                              const SizedBox(height: 10),
                              manageBacCompletedBadge(context),
                            ],
                          ],
                        ),
                      );
                      if (entry.taskRecord == null) return rowChild;
                      return InkWell(
                        onTap: () => showTask(entry.taskRecord!),
                        borderRadius: BorderRadius.circular(10),
                        child: rowChild,
                      );
                    },
                  ),
                ],
                if (filteredResults.length > 3)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () =>
                          change(() => showAllHomeResults = !showAllHomeResults),
                      icon: Mark(
                        showAllHomeResults ? Glyph.up : Glyph.down,
                        size: 13,
                        color: colors.primary,
                      ),
                      label: Text(
                        showAllHomeResults
                            ? t('Show Less', '收起')
                            : t('View All', '查看全部'),
                      ),
                    ),
                  ),
              ],
            ),
        ]),
      if (scheduleEvents.isNotEmpty || attendanceOverview != null)
        column([
          text(t('Attendance', '出勤情况'), size: 16, weight: FontWeight.w700),
          plate(
            column([
              Row(
                children: [
                  Expanded(
                    child: text(
                      t('Last 7 Days', '最近 7 天'),
                      size: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => navigate(Screen.attendance),
                    icon: Text(t('View All', '查看全部')),
                    label: Mark(Glyph.right, size: 13, color: colors.primary),
                  ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    attSummary.rate == null
                        ? '—'
                        : '${(attSummary.rate! * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                  text(
                    t('Attendance Rate', '出勤率'),
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              if (attSummary.rate != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: attSummary.rate!,
                    minHeight: 7,
                    color: kPlanoraGreen,
                    backgroundColor: line,
                  ),
                ),
              Wrap(
                spacing: 22,
                runSpacing: 10,
                children: [
                  for (final stat in [
                    (t('Present', '出勤'), attSummary.present, Glyph.checkCircle, kPlanoraGreen),
                    (t('Late', '迟到'), attSummary.late, Glyph.clock, const Color(0xffe08a1e)),
                    (t('Absent', '缺勤'), attSummary.absent, Glyph.alertCircle, const Color(0xffe55353)),
                    (t('Unrecorded', '未记录'), attSummary.unrecorded, Glyph.minusCircle, colors.onSurfaceVariant),
                  ])
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Mark(stat.$3, size: 13, color: stat.$4),
                            const SizedBox(width: 5),
                            Text(
                              stat.$1,
                              style: TextStyle(fontSize: 12, color: stat.$4),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${stat.$2}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ], gap: 10),
          ),
        ]),
      if (subjects.isNotEmpty)
        column([
          text(t('Learning Progress', '学习进度'), size: 16, weight: FontWeight.w700),
          plate(
            column([
              text(
                t('Subject Progress', '科目进度'),
                size: 12,
                color: colors.onSurfaceVariant,
                weight: FontWeight.w600,
              ),
              for (final item in (subjects.entries.toList()
                    ..sort((a, b) => shortSubjectName(a.key).compareTo(shortSubjectName(b.key))))) ...[
                Builder(
                  builder: (_) {
                    final tint = subjectTint(item.key);
                    final pct = item.value.where((r) => r['isCompleted'] == true).length /
                        item.value.length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                shortSubjectName(item.key),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${(100 * pct).round()}%',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: tint,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 7,
                            color: tint,
                            backgroundColor: dark
                                ? Colors.white.withValues(alpha: .08)
                                : Colors.black.withValues(alpha: .06),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
              Divider(height: 16, color: line),
              text(
                t('Task Completion', '任务完成'),
                size: 12,
                color: colors.onSurfaceVariant,
                weight: FontWeight.w600,
              ),
              Row(
                children: [
                  Expanded(
                    child: text(t('This Week', '本周'), weight: FontWeight.w600),
                  ),
                  Text(
                    '$weekDone / ${weekTasks.length} ${t("tasks", "项任务")}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: kPlanoraGreen,
                    ),
                  ),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: weekTasks.isEmpty ? 0 : weekDone / weekTasks.length,
                  minHeight: 7,
                  color: kPlanoraGreen,
                  backgroundColor: dark
                      ? Colors.white.withValues(alpha: .08)
                      : Colors.black.withValues(alpha: .06),
                ),
              ),
              Divider(height: 16, color: line),
              LayoutBuilder(
                builder: (context, c) {
                  final cards = [
                    (
                      t('Completed This Week', '本周完成'),
                      '$completedThisWeek',
                      Glyph.checkCircle,
                      kPlanoraGreen,
                    ),
                    (
                      t('Most Active Subject', '最活跃科目'),
                      mostActiveSubject,
                      Glyph.book,
                      const Color(0xff3b82f6),
                    ),
                    (
                      t('Upcoming Workload', '未来任务负载'),
                      '$workloadLabel · $upcoming7Count ${t("tasks", "项")}',
                      Glyph.calendarClock,
                      workloadTint,
                    ),
                    (
                      t('Overdue', '已逾期'),
                      '$overdueCount',
                      Glyph.alertCircle,
                      overdueCount > 0 ? const Color(0xffe55353) : kPlanoraGreen,
                    ),
                  ];
                  Widget insightCard((String, String, Glyph, Color) item) =>
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: item.$4.withValues(alpha: dark ? .15 : .09),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Mark(item.$3, size: 16, color: item.$4),
                            const SizedBox(height: 8),
                            Text(
                              item.$2,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item.$1,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: insightCard(cards[0])),
                          const SizedBox(width: 12),
                          Expanded(child: insightCard(cards[1])),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: insightCard(cards[2])),
                          const SizedBox(width: 12),
                          Expanded(child: insightCard(cards[3])),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ], gap: 10),
            padding: const EdgeInsets.all(18),
          ),
        ]),
    ], gap: 18);
  }

  Iterable<RecordData> get activeRows => db.tasks.where(active);
  Widget priorityBadge(RecordData task) {
    final level = db.priority(task, today);
    final color = [
      const Color(0xff3fa788),
      colors.primary,
      const Color(0xffee6266),
    ][level];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: text(
          [t('Low', '低'), t('Medium', '中'), t('!  High', '!  高')][level],
          size: 11,
          weight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  double fraction(RecordData task) =>
      ((task['percentageProgress'] as num? ?? 0).toDouble().clamp(0.0, 1.0));
  Widget focusCard(RecordData task) => plate(
    column([
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: column([
              text(
                t('Current Focus', '当前重点'),
                color: colors.primary,
                size: 12,
                weight: FontWeight.w700,
              ),
              text(string(task, 'title'), size: 19, weight: FontWeight.w700),
              text(string(task, 'subject'), color: colors.onSurfaceVariant),
            ], gap: 4),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              priorityBadge(task),
              const SizedBox(height: 8),
              CircleAvatar(
                radius: 18,
                backgroundColor: colors.primary.withValues(alpha: .12),
                child: Mark(Glyph.right, color: colors.primary),
              ),
            ],
          ),
        ],
      ),
      text(
        t('Complete your next milestone.', '完成你的下一个里程碑。'),
        size: 12,
        color: colors.onSurfaceVariant,
      ),
      Row(
        children: [
          Expanded(
            child: column([
              text(
                t('Deadline', '截止日期'),
                size: 11,
                color: colors.onSurfaceVariant,
                weight: FontWeight.w700,
              ),
              text(
                formatted(taskDate(task, 'deadline')),
                size: 13,
                weight: FontWeight.w700,
              ),
            ], gap: 4),
          ),
          Expanded(
            child: column([
              text(
                t('Progress', '进度'),
                size: 11,
                color: colors.onSurfaceVariant,
                weight: FontWeight.w700,
              ),
              text(
                '${(fraction(task) * 100).round()}%',
                size: 13,
                color: colors.primary,
                weight: FontWeight.w700,
              ),
            ], gap: 4),
          ),
        ],
      ),
      progress(fraction(task)),
    ], gap: 16),
    radius: 27,
    padding: const EdgeInsets.all(20),
    tap: () => showTask(task),
  );
  Widget groupCards(List<RecordData> list) => plate(
    column([
      for (var i = 0; i < list.length; i++) ...[
        if (i > 0) Divider(height: 1, color: line),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: taskTile(list[i], rich: true),
        ),
      ],
    ], gap: 6),
    radius: 27,
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
  );

  Widget taskTile(RecordData task, {String? trailing, bool rich = false}) =>
      InkWell(
        onTap: () => showTask(task),
        borderRadius: BorderRadius.circular(12),
        hoverColor: dark
            ? Colors.white.withValues(alpha: .07)
            : Colors.black.withValues(alpha: .055),
        highlightColor: dark
            ? Colors.white.withValues(alpha: .10)
            : Colors.black.withValues(alpha: .09),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 10,
            vertical: rich ? 9 : 6,
          ),
          child: column([
            Row(
              children: [
                Container(
                  width: rich ? 42 : 26,
                  height: rich ? 42 : 26,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: rich
                        ? colors.primary.withValues(alpha: .12)
                        : Colors.transparent,
                  ),
                  child: Center(
                    child: Mark(Glyph.extract, size: 18, color: colors.primary),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: column([
                    text(string(task, 'title'), weight: FontWeight.w700),
                    text(
                      shortSubjectName(string(task, 'subject')),
                      size: 12,
                      color: colors.onSurfaceVariant,
                    ),
                    if (isManageBacTask(task))
                      manageBacTaskBadges(context, task, compact: true),
                  ], gap: 3),
                ),
                if (rich)
                  priorityBadge(task)
                else
                  text(
                    trailing ?? formatted(planned(task)),
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                const SizedBox(width: 7),
                Mark(Glyph.right, size: 15, color: colors.onSurfaceVariant),
              ],
            ),
            if (rich)
              Row(
                children: [
                  Mark(
                    Glyph.calendar,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 7),
                  text(
                    formatted(taskDate(task, 'deadline')),
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                  const Spacer(),
                  if (task['isCompleted'] != true &&
                      db.preferences['showsProgressPercentage'] != false)
                    text(
                      '${(fraction(task) * 100).round()}%',
                      size: 12,
                      color: colors.primary,
                    ),
                ],
              ),
            if (rich &&
                db.preferences['showsNotes'] != false &&
                string(task, 'notes').trim().isNotEmpty)
              text(
                string(task, 'notes').trim(),
                size: 11.5,
                maxLines: 1,
                color: colors.onSurfaceVariant,
              ),
          ], gap: 9),
        ),
      );
  Widget calendar() {
    final monthAnchor = DateTime(today.year, today.month + monthOrWeek);
    final weekStart = shiftDay(monday(today), 7 * monthOrWeek);
    final grouped = <String, List<RecordData>>{};
    for (final row in activeRows) {
      final date = planned(row);
      if (date != null) (grouped[dayId(date)] ??= []).add(row);
    }
    for (final list in grouped.values) {
      list.sort((a, b) {
        final da = planned(a) ?? DateTime(2200);
        final dbDate = planned(b) ?? DateTime(2200);
        return da.compareTo(dbDate);
      });
    }

    Widget weekView() {
      final days = [for (var i = 0; i < 7; i++) shiftDay(weekStart, i)];
      Widget dayCol(DateTime day) {
        final list = grouped[dayId(day)] ?? const <RecordData>[];
        final isToday = day == today;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${day.day} ${dateFormat('EEE').format(day)}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isToday ? colors.primary : colors.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            if (list.isEmpty)
              Text(
                t('No tasks', '无安排'),
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              )
            else
              for (final task in list) ...[
                Builder(
                  builder: (_) {
                    final tint = subjectTint(string(task, 'subject'));
                    final dt = planned(task);
                    final mbDone = isManageBacCompleted(task);
                    final done = task['isCompleted'] == true || mbDone;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: tint.withValues(alpha: dark ? .18 : .09),
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => showTask(task),
                          borderRadius: BorderRadius.circular(10),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  string(task, 'title'),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  shortSubjectName(string(task, 'subject')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                if (dt != null) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    DateFormat('HH:mm').format(dt),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tint,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                                if (done) ...[
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      Mark(
                                        mbDone
                                            ? Glyph.checkSeal
                                            : Glyph.checkCircle,
                                        size: 12,
                                        color: kPlanoraGreen,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          mbDone
                                              ? t('ManageBac · Done', 'ManageBac · 已完成')
                                              : t('Completed', '已完成'),
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: kPlanoraGreen,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkWell(
                onTap: () => change(() => monthOrWeek--),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Mark(Glyph.left, size: 13, color: colors.onPrimary),
                ),
              ),
              InkWell(
                onTap: () => change(() => monthOrWeek = 0),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Mark(Glyph.calendar, size: 13, color: colors.onPrimary),
                      const SizedBox(width: 6),
                      Text(
                        '${dateFormat('MM/dd').format(weekStart)} – ${dateFormat('MM/dd').format(shiftDay(weekStart, 6))}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: colors.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                onTap: () => change(() => monthOrWeek++),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Mark(Glyph.right, size: 13, color: colors.onPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (_, constraints) {
              if (constraints.maxWidth >= 700) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < days.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: dayCol(days[i])),
                    ],
                  ],
                );
              }
              return column([for (final d in days) dayCol(d)], gap: 12);
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => change(() => monthOrWeek = 0),
              child: Text(t('This Week', '本周')),
            ),
          ),
        ],
      );
    }

    Widget monthView() {
      final monthTaskCount = activeRows.where((r) {
        final d = planned(r);
        return d != null &&
            d.year == monthAnchor.year &&
            d.month == monthAnchor.month;
      }).length;
      final daysInMonth = DateTime(monthAnchor.year, monthAnchor.month + 1, 0).day;
      final leadingBlanks = DateTime(monthAnchor.year, monthAnchor.month, 1).weekday - 1;
      final totalCells = leadingBlanks + daysInMonth;
      final rowCount = (totalCells / 7).ceil();
      final activeDay = (chosen.year == monthAnchor.year &&
              chosen.month == monthAnchor.month)
          ? chosen
          : (today.year == monthAnchor.year && today.month == monthAnchor.month
                ? today
                : DateTime(monthAnchor.year, monthAnchor.month, 1));
      final pick = grouped[dayId(activeDay)] ?? const <RecordData>[];

      Widget navCircle(Glyph icon, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dark
                  ? Colors.white.withValues(alpha: .08)
                  : Colors.black.withValues(alpha: .05),
              border: Border.all(color: line),
            ),
            child: Center(child: Mark(icon, size: 13)),
          ),
        ),
      );

      final gridWidget = Column(
        children: [
          Row(
            children: [
              for (var w = 0; w < 7; w++)
                Expanded(
                  child: Center(
                    child: Text(
                      [
                        t('Mon', '一'),
                        t('Tue', '二'),
                        t('Wed', '三'),
                        t('Thu', '四'),
                        t('Fri', '五'),
                        t('Sat', '六'),
                        t('Sun', '日'),
                      ][w],
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (var rowIdx = 0; rowIdx < rowCount; rowIdx++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var col = 0; col < 7; col++)
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          final idx = rowIdx * 7 + col;
                          final dayNum = idx - leadingBlanks + 1;
                          if (dayNum < 1 || dayNum > daysInMonth) {
                            return const SizedBox(height: 38);
                          }
                          final day = DateTime(
                            monthAnchor.year,
                            monthAnchor.month,
                            dayNum,
                          );
                          final dayTasks = grouped[dayId(day)] ?? const [];
                          final selectedDay = day == activeDay;
                          final isToday = day == today;
                          return InkWell(
                            onTap: () => change(() => chosen = day),
                            borderRadius: BorderRadius.circular(999),
                            child: SizedBox(
                              height: 38,
                              child: Center(
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: selectedDay
                                        ? kPlanoraGreen
                                        : (isToday
                                              ? kPlanoraGreen.withValues(alpha: .16)
                                              : Colors.transparent),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '$dayNum',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: selectedDay
                                              ? Colors.white
                                              : (isToday
                                                    ? kPlanoraGreen
                                                    : colors.onSurface),
                                        ),
                                      ),
                                      if (dayTasks.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (final t in dayTasks.take(3))
                                              Container(
                                                width: 4,
                                                height: 4,
                                                margin: const EdgeInsets.symmetric(
                                                  horizontal: 1,
                                                ),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: selectedDay
                                                      ? Colors.white
                                                      : subjectTint(
                                                          string(t, 'subject'),
                                                        ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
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
              ),
            ),
        ],
      );

      final selectedDayPanel = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: text(
                  dateFormat('MMMd').format(activeDay),
                  weight: FontWeight.w700,
                ),
              ),
              text(
                '${pick.length} ${t("items", "项")}',
                size: 12,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (pick.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: text(
                t('No deadlines on this day.', '这一天没有任务安排。'),
                size: 12.5,
                color: colors.onSurfaceVariant,
              ),
            )
          else
            for (var i = 0; i < pick.length; i++) ...[
              if (i > 0) Divider(height: 1, color: line),
              Builder(
                builder: (_) {
                  final row = pick[i];
                  final mbDone = isManageBacCompleted(row);
                  final done = row['isCompleted'] == true || mbDone;
                  return InkWell(
                    onTap: () => showTask(row),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 4,
                      ),
                      child: Row(
                        children: [
                          Mark(
                            done ? Glyph.checkCircle : Glyph.extract,
                            size: 17,
                            color: done ? kPlanoraGreen : colors.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  string(row, 'title'),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  shortSubjectName(string(row, 'subject')),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                                if (isManageBacTask(row))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: manageBacTaskBadges(
                                      context,
                                      row,
                                      showScore: false,
                                      compact: true,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          priorityBadge(row),
                          const SizedBox(width: 8),
                          Mark(
                            Glyph.right,
                            size: 13,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
        ],
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text(
                      dateFormat('yMMMM').format(monthAnchor),
                      size: 16,
                      weight: FontWeight.w700,
                    ),
                    text(
                      '$monthTaskCount ${t("items", "项")}',
                      size: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => change(() {
                  monthOrWeek = 0;
                  chosen = today;
                }),
                child: Text(
                  t('Today', '今天'),
                  style: const TextStyle(
                    color: kPlanoraGreen,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              navCircle(
                Glyph.left,
                t('Previous Month', '上个月'),
                () => change(() => monthOrWeek--),
              ),
              const SizedBox(width: 6),
              navCircle(
                Glyph.right,
                t('Next Month', '下个月'),
                () => change(() => monthOrWeek++),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, constraints) {
              if (constraints.maxWidth >= 660) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 340, child: gridWidget),
                      VerticalDivider(width: 28, color: line),
                      Expanded(child: selectedDayPanel),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  gridWidget,
                  Divider(height: 24, color: line),
                  selectedDayPanel,
                ],
              );
            },
          ),
        ],
      );
    }

    return plate(
      column([
        Wrap(
          spacing: 14,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            text(
              t('Calendar Preview', '日历预览'),
              size: 16,
              weight: FontWeight.w700,
            ),
            LiquidSegmentedControl<bool>(
              value: month,
              values: const [false, true],
              label: (m) => m ? t('Month', '月') : t('Week', '周'),
              onChanged: (m) => change(() {
                month = m;
                monthOrWeek = 0;
              }),
            ),
          ],
        ),
        const SizedBox(height: 6),
        month ? monthView() : weekView(),
      ], gap: 10),
      radius: 24,
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 14 : 20),
    );
  }

  Widget segment(String label, bool selected, VoidCallback tapped) => Material(
    color: selected
        ? colors.primary.withValues(alpha: .14)
        : Colors.transparent,
    borderRadius: BorderRadius.circular(24),
    child: InkWell(
      onTap: tapped,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: text(label, size: 12),
      ),
    ),
  );

  Widget taskTable() {
    final term = search.text.trim().toLowerCase();
    final subjects = <String>{
      for (final r in db.tasks)
        if (string(r, 'subject').trim().isNotEmpty) string(r, 'subject').trim(),
    }.toList()..sort();
    final sortOrder = string(db.preferences, 'taskSortOrder', 'urgency');
    final compactDensity =
        string(db.preferences, 'taskDensity', 'standard') == 'compact';
    final showsCompletedTasks = db.preferences['showsCompletedTasks'] != false;
    final rows = db.sortedWithOrder(
      db.tasks.where((r) {
        if (filter == 4) {
          if (r['deletedDate'] == null) return false;
        } else if (filter == 3) {
          if (r['deletedDate'] != null || r['archivedDate'] == null) {
            return false;
          }
        } else if (!active(r) ||
            (!showsCompletedTasks &&
                filter != 2 &&
                r['isCompleted'] == true) ||
            (term.isEmpty &&
                filter != 1 &&
                ((filter == 2) != (r['isCompleted'] == true)))) {
          return false;
        }
        final isManageBac =
            r['source'] == 'managebac' ||
            string(r, 'remoteIdentifier').isNotEmpty;
        if (taskSource == 1 && isManageBac) return false;
        if (taskSource == 2 && !isManageBac) return false;
        if (taskSubjectFilter.isNotEmpty &&
            string(r, 'subject').trim() != taskSubjectFilter) {
          return false;
        }
        return term.isEmpty ||
            [
              'title',
              'subject',
              'notes',
              'detail',
              'remoteInstructions',
            ].any((key) => string(r, key).toLowerCase().contains(term));
      }),
      sortOrder,
    );
    final selectedRows = [
      for (final row in rows)
        if (selectedTaskIds.contains(string(row, 'id'))) row,
    ];
    final headers = [
      t('Task', '任务'),
      'ManageBac ${t('Result', '成绩')}',
      'ManageBac ${t('Status', '状态')}',
      t('Subject', '科目'),
      t('Planned Date', '计划日期'),
      t('Deadline', '截止日期'),
      t('Priority', '优先级'),
    ];
    final filterTitles = [
      t('Open', '未完成'),
      t('All', '全部'),
      t('Completed', '已完成'),
      t('Archived', '已归档'),
      t('Recently Deleted', '最近删除'),
    ];
    final sourceTitles = [
      t('All Sources', '全部来源'),
      t('Personal', '个人'),
      'ManageBac',
    ];
    Widget cells(List<String> values, {bool head = false, Widget? leading}) =>
        Row(
          children: [
            ?leading,
            for (var i = 0; i < values.length; i++)
              Expanded(
                flex: [28, 15, 13, 14, 11, 11, 8][i],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: text(
                    values[i],
                    size: head ? 11 : 13,
                    maxLines: 1,
                    weight: i == 0 && !head ? FontWeight.w600 : FontWeight.w500,
                    color: head ? colors.onSurfaceVariant : null,
                  ),
                ),
              ),
          ],
        );
    final compactTasks = Platform.isAndroid ||
        Platform.isIOS ||
        MediaQuery.sizeOf(context).width < 700;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compactTasks ? 12 : 16,
        compactTasks ? 10 : 12,
        compactTasks ? 12 : 16,
        12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: LiquidSegmentedControl<int>(
                  value: filter,
                  values: const [0, 1, 2, 3, 4],
                  label: (i) => filterTitles[i],
                  onChanged: (i) => change(() => filter = i),
                  capture: capture,
                ),
              ),
              const SizedBox(width: 4),
              for (var i = 0; i < sourceTitles.length; i++)
                segment(
                  sourceTitles[i],
                  taskSource == i,
                  () => change(() => taskSource = i),
                ),
              if (subjects.isNotEmpty)
                PlanoraDropdown<String>(
                  value: subjects.contains(taskSubjectFilter)
                      ? taskSubjectFilter
                      : '',
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  fontSize: 12,
                  items: [
                    ('', t('All Subjects', '全部科目')),
                    for (final s in subjects) (s, shortSubjectName(s)),
                  ],
                  onChanged: (v) => change(() => taskSubjectFilter = v),
                ),
              PlanoraDropdown<String>(
                value: const ['urgency', 'deadline', 'planned', 'created']
                        .contains(sortOrder)
                    ? sortOrder
                    : 'urgency',
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                fontSize: 12,
                items: [
                  ('urgency', t('Sort: Urgency', '排序：紧迫度')),
                  ('deadline', t('Sort: Deadline', '排序：截止日期')),
                  ('planned', t('Sort: Planned', '排序：计划日期')),
                  ('created', t('Sort: Created', '排序：创建时间')),
                ],
                onChanged: (v) => prefs({'taskSortOrder': v}),
              ),
              const SizedBox(width: 4),
              segment(
                selectingTasks ? t('Done', '完成多选') : t('Select', '多选'),
                selectingTasks,
                () => change(() {
                  selectingTasks = !selectingTasks;
                  if (!selectingTasks) selectedTaskIds.clear();
                }),
              ),
              if (selectingTasks) ...[
                TextButton.icon(
                  onPressed: rows.isEmpty
                      ? null
                      : () => change(() {
                          final allSelected =
                              selectedRows.length == rows.length;
                          if (allSelected) {
                            selectedTaskIds.clear();
                          } else {
                            selectedTaskIds
                              ..clear()
                              ..addAll(rows.map((r) => string(r, 'id')));
                          }
                        }),
                  icon: const Mark(Glyph.selectAll, size: 15),
                  label: Text(
                    selectedRows.length == rows.length && rows.isNotEmpty
                        ? t('Deselect All', '取消全选')
                        : t('Select All', '全选'),
                  ),
                ),
                TextButton.icon(
                  onPressed: selectedRows.isEmpty
                      ? null
                      : () => _bulkTaskAction(selectedRows),
                  icon: const Mark(Glyph.edit, size: 15),
                  label: Text(
                    '${t('Bulk Actions', '批量操作')} (${selectedRows.length})',
                  ),
                ),
                TextButton.icon(
                  onPressed: selectedRows.isEmpty
                      ? null
                      : () => _exportSelectedTasksJson(selectedRows),
                  icon: const Mark(Glyph.share, size: 15),
                  label: Text(t('Export Selected JSON', '导出选中 JSON')),
                ),
              ],
            ],
          ),
          const SizedBox(height: 7),
          if (!compactTasks) ...[
            Divider(height: 1, color: line),
            SizedBox(
              height: 31,
              child: cells(
                headers,
                head: true,
                leading: selectingTasks ? const SizedBox(width: 40) : null,
              ),
            ),
            Divider(height: 1, color: line),
          ],
          if (rows.isEmpty)
            Expanded(
              child: Center(
                child: column([
                  const SizedBox(height: 45),
                  const Mark(Glyph.tasks, size: 28),
                  Center(
                    child: text(
                      t('No Tasks Yet', '暂无任务'),
                      weight: FontWeight.w600,
                    ),
                  ),
                ], gap: 12),
              ),
            )
          else if (compactTasks)
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.only(top: 6, bottom: 16),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final rowId = string(row, 'id');
                  final isChecked = selectedTaskIds.contains(rowId);
                  void toggleSelection() => change(() {
                    if (isChecked) {
                      selectedTaskIds.remove(rowId);
                    } else {
                      selectedTaskIds.add(rowId);
                    }
                  });
                  return plate(
                    Row(
                      children: [
                        if (selectingTasks)
                          Checkbox(
                            value: isChecked,
                            onChanged: (_) => toggleSelection(),
                          ),
                        Expanded(
                          child: selectingTasks
                              ? GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: toggleSelection,
                                  child: IgnorePointer(
                                    child: taskTile(row, rich: true),
                                  ),
                                )
                              : taskTile(row, rich: true),
                        ),
                      ],
                    ),
                    radius: 18,
                    padding: EdgeInsets.symmetric(
                      horizontal: selectingTasks ? 6 : 4,
                      vertical: compactDensity ? 4 : 6,
                    ),
                  );
                },
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemExtent: compactDensity ? 31 : 37,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final rowId = string(row, 'id');
                  final isChecked = selectedTaskIds.contains(rowId);
                  final mbCompleted = isManageBacCompleted(row);
                  final scoreSummary = manageBacAssessmentSummary(row) ?? '—';
                  return Material(
                    color:
                        (selectingTasks && isChecked) ||
                            (!selectingTasks && selected?['id'] == row['id'])
                        ? colors.primary.withValues(alpha: .15)
                        : index.isEven
                        ? panel
                        : colors.surface,
                    child: GestureDetector(
                      onSecondaryTapDown: (d) =>
                          _showTaskContextMenu(d.globalPosition, row),
                      child: InkWell(
                        onTap: () => change(() {
                          if (selectingTasks) {
                            if (isChecked) {
                              selectedTaskIds.remove(rowId);
                            } else {
                              selectedTaskIds.add(rowId);
                            }
                          } else {
                            selected = row;
                          }
                        }),
                        onDoubleTap: () => showTask(row),
                        child: cells(
                          [
                            string(row, 'title'),
                            scoreSummary,
                            mbCompleted ? t('ManageBac · Done', 'ManageBac · 已完成') : '—',
                            shortSubjectName(string(row, 'subject', '—')),
                            formatted(taskDate(row, 'plannedDate')),
                            formatted(taskDate(row, 'deadline')),
                            [
                              t('Low', '低'),
                              t('Medium', '中'),
                              t('High', '高'),
                            ][db.priority(row, today)],
                          ],
                          leading: selectingTasks
                              ? SizedBox(
                                  width: 40,
                                  child: Checkbox(
                                    value: isChecked,
                                    onChanged: (_) => change(() {
                                      if (isChecked) {
                                        selectedTaskIds.remove(rowId);
                                      } else {
                                        selectedTaskIds.add(rowId);
                                      }
                                    }),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          Row(
            children: [
              text(
                selectingTasks
                    ? '${selectedRows.length} / ${rows.length} ${t('selected', '项已选')}'
                    : '${rows.length} ${t('tasks', '项任务')}',
                size: 11,
                color: colors.onSurfaceVariant,
              ),
              const Spacer(),
              if (!compactTasks && selected != null && !selectingTasks)
                TextButton(
                  onPressed: () => showTask(selected!),
                  child: Text(t('Open Details', '打开详情')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget planner() {
    final open = pending;
    final groups = <String, List<RecordData>>{};
    if (screen == Screen.today) {
      groups[t('Overdue', '已逾期')] = open
          .where((row) => taskDate(row, 'deadline')?.isBefore(today) == true)
          .toList();
      groups[t('Due Today', '今天截止')] = open
          .where(
            (row) =>
                taskDate(row, 'deadline') != null &&
                dayOnly(taskDate(row, 'deadline')!) == today,
          )
          .toList();
      groups[t('Planned Today', '今天计划')] = open
          .where(
            (row) =>
                taskDate(row, 'plannedDate') != null &&
                dayOnly(taskDate(row, 'plannedDate')!) == today &&
                (taskDate(row, 'deadline') == null ||
                    dayOnly(taskDate(row, 'deadline')!) != today),
          )
          .toList();
    } else {
      for (var i = 0; i < 7; i++) {
        final day = shiftDay(monday(today), i);
        groups[dateFormat('EEEE, MMM d').format(day)] = open
            .where(
              (row) => planned(row) != null && dayOnly(planned(row)!) == day,
            )
            .toList();
      }
    }
    return column([
      if (groups.values.every((x) => x.isEmpty))
        Padding(
          padding: const EdgeInsets.only(top: 36),
          child: Center(
            child: text(
              screen == Screen.today
                  ? t('Nothing Planned Today', '今天没有计划')
                  : t('No Tasks This Week', '本周没有任务'),
              size: 16,
            ),
          ),
        ),
      for (final entry in groups.entries.where((e) => e.value.isNotEmpty))
        column([
          text(
            entry.key,
            size: 13,
            color: colors.onSurfaceVariant,
            weight: FontWeight.w700,
          ),
          for (final row in entry.value.take(100)) taskTile(row),
        ], gap: 4),
    ], gap: 20);
  }

  Widget taskDetail(RecordData row) {
    final instructions = string(row, 'remoteInstructions').trim();
    final canFetch = _canFetchInstructions(row);
    final detailText = string(row, 'detail').trim();
    final notesText = string(row, 'notes').trim();
    final examScope = string(row, 'examScope').trim();
    final isCompleted = row['isCompleted'] == true;
    final reminderDates = [
      for (final reminder in taskReminders(row))
        if (reminderDate(row, reminder) case final DateTime date) date,
    ];
    final frequency = taskFrequency(row);

    Widget detailRow(Glyph icon, String label, String value, {Color? tint}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: (tint ?? colors.primary).withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: Mark(icon, size: 15, color: tint ?? colors.primary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: text(label, size: 13.5, color: colors.onSurfaceVariant),
              ),
              text(value, size: 13.5, weight: FontWeight.w600),
            ],
          ),
        );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: column([
          // macOS-style Task Detail Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Center(
                  child: Mark(Glyph.tasks, size: 24, color: colors.primary),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      string(row, 'title'),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      string(row, 'subject'),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              priorityBadge(row),
            ],
          ),

          // Compact Action Strip
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () => edit(row),
                icon: const Mark(Glyph.edit, size: 14),
                label: Text(t('Edit', '编辑')),
              ),
              OutlinedButton.icon(
                onPressed: () => save({...row, 'isPinned': row['isPinned'] != true}),
                icon: Mark(
                  row['isPinned'] == true ? Glyph.unpin : Glyph.pin,
                  size: 14,
                ),
                label: Text(
                  row['isPinned'] == true ? t('Unpin', '取消置顶') : t('Pin', '置顶'),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _copyTaskMarkdown(row),
                icon: const Mark(Glyph.copy, size: 14),
                label: Text(t('Copy MD', '复制 MD')),
              ),
              OutlinedButton.icon(
                onPressed: () => _exportTaskMarkdown(row),
                icon: const Mark(Glyph.share, size: 14),
                label: Text(t('Export .md', '导出 .md')),
              ),
              if (row['deletedDate'] == null)
                TextButton(
                  onPressed: () => save({
                    ...row,
                    'archivedDate': row['archivedDate'] == null
                        ? iso(DateTime.now())
                        : null,
                  }),
                  child: Text(
                    row['archivedDate'] == null
                        ? t('Archive', '归档')
                        : t('Unarchive', '取消归档'),
                  ),
                ),
              TextButton(
                onPressed: () => deleteTask(row),
                child: Text(
                  row['deletedDate'] == null
                      ? t('Delete', '删除')
                      : t('Restore', '恢复'),
                  style: TextStyle(
                    color: row['deletedDate'] == null ? colors.error : null,
                  ),
                ),
              ),
              if (row['deletedDate'] != null)
                TextButton(
                  onPressed: () => _permanentlyDelete([row]),
                  child: Text(
                    t('Delete Permanently', '永久删除'),
                    style: TextStyle(color: colors.error),
                  ),
                ),
            ],
          ),

          // Topmost Card: Teacher Instructions (教师原文置顶) + Task Details
          if (instructions.isNotEmpty || canFetch || detailText.isNotEmpty)
            plate(
              radius: 16,
              padding: const EdgeInsets.all(18),
              column([
                if (instructions.isNotEmpty || canFetch) ...[
                  Row(
                    children: [
                      Mark(Glyph.book, size: 16, color: colors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: text(
                          t('Teacher Instructions', '教师原文'),
                          size: 15,
                          weight: FontWeight.w700,
                        ),
                      ),
                      if (canFetch)
                        TextButton.icon(
                          onPressed: fetchingTaskInstructions
                              ? null
                              : () => unawaited(_fetchSingleTaskInstructions(row)),
                          icon: fetchingTaskInstructions
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Mark(Glyph.refresh, size: 13),
                          label: Text(
                            instructions.isEmpty
                                ? t('Fetch Instructions', '获取教师原文')
                                : t('Refresh', '刷新教师原文'),
                          ),
                        ),
                    ],
                  ),
                  SelectableText(
                    instructions.isEmpty
                        ? t(
                            'No teacher instructions loaded yet. Click "Fetch Instructions" to load from ManageBac.',
                            '尚未读取教师原文，点击右上角「获取教师原文」即可从 ManageBac 单独获取（支持已完成与历史任务）。',
                          )
                        : instructions,
                    style: const TextStyle(fontSize: 13.5, height: 1.5),
                  ),
                ],
                if (detailText.isNotEmpty) ...[
                  if (instructions.isNotEmpty || canFetch)
                    Divider(height: 12, color: line),
                  text(
                    t('Task Details', '任务说明'),
                    size: 15,
                    weight: FontWeight.w700,
                  ),
                  SelectableText(
                    detailText,
                    style: const TextStyle(fontSize: 13.5, height: 1.5),
                  ),
                ],
              ], gap: 10),
            ),

          // Overview Panel (macOS grouped layout)
          plate(
            radius: 16,
            padding: EdgeInsets.zero,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                detailRow(
                  Glyph.calendar,
                  t('Deadline', '截止日期'),
                  formatted(taskDate(row, 'deadline')),
                ),
                Divider(height: 1, indent: 56, color: line),
                detailRow(
                  Glyph.calendarClock,
                  t('Planned Date', '计划日期'),
                  formatted(taskDate(row, 'plannedDate')),
                  tint: const Color(0xff1ea885),
                ),
                if (frequency != null) ...[
                  Divider(height: 1, indent: 56, color: line),
                  detailRow(
                    Glyph.refresh,
                    t('Repeat', '重复'),
                    repeatOptions(context)[frequency] ?? frequency,
                  ),
                ],
                for (final rDate in reminderDates) ...[
                  Divider(height: 1, indent: 56, color: line),
                  detailRow(
                    Glyph.bell,
                    t('Reminder', '提醒'),
                    '${formatted(rDate)} ${TimeOfDay.fromDateTime(rDate).format(context)}',
                  ),
                ],
                if (!isCompleted) ...[
                  Divider(height: 1, indent: 56, color: line),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            text(
                              t('Progress', '进度'),
                              size: 13.5,
                              color: colors.onSurfaceVariant,
                            ),
                            const Spacer(),
                            text(
                              '${(fraction(row) * 100).round()}%',
                              size: 13.5,
                              weight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        progress(fraction(row)),
                      ],
                    ),
                  ),
                ],
                if (isManageBacTask(row) &&
                    (manageBacAssessmentSummary(row) != null ||
                        isManageBacCompleted(row))) ...[
                  Divider(height: 1, indent: 56, color: line),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: manageBacTaskBadges(context, row),
                  ),
                ],
              ],
            ),
          ),

          // Full-bleed rounded Priority Assessment Card (entire rounded surface darkens on hover/tap)
          plate(
            radius: 16,
            padding: EdgeInsets.zero,
            tap: () =>
                change(() => showPriorityBreakdown = !showPriorityBreakdown),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Mark(Glyph.brain, size: 16, color: colors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: text(
                          t(
                            'AI & Local Assessment',
                            'AI 与本地规则优先级评估',
                          ),
                          weight: FontWeight.w700,
                        ),
                      ),
                      Mark(
                        showPriorityBreakdown ? Glyph.down : Glyph.right,
                        size: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
                if (showPriorityBreakdown) ...[
                  Divider(height: 1, color: line),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    child: column([
                      for (final item in db.priorityBreakdown(
                        row,
                        today,
                        chinese:
                            Localizations.localeOf(context).languageCode ==
                            'zh',
                      ))
                        Row(
                          children: [
                            Expanded(
                              child: text(
                                item.$1,
                                size: 12.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            text(item.$2, size: 12.5, weight: FontWeight.w600),
                          ],
                        ),
                    ], gap: 6),
                  ),
                ],
              ],
            ),
          ),

          if (notesText.isNotEmpty)
            plate(
              radius: 16,
              padding: const EdgeInsets.all(18),
              column([
                text(t('Personal Notes', '个人笔记'), weight: FontWeight.w700),
                SelectableText(notesText),
              ], gap: 8),
            ),

          if (examScope.isNotEmpty)
            plate(
              radius: 16,
              padding: const EdgeInsets.all(18),
              column([
                text(t('Exam Scope', '考试范围'), weight: FontWeight.w700),
                SelectableText(examScope),
              ], gap: 8),
            ),

          if (records(row, 'subtasks').isNotEmpty)
            plate(
              radius: 16,
              padding: const EdgeInsets.all(16),
              column([
                text(t('Steps', '步骤'), weight: FontWeight.w700),
                for (final step in records(row, 'subtasks'))
                  CheckboxListTile(
                    value: step['isCompleted'] == true,
                    title: Text(string(step, 'title')),
                    onChanged: (v) => save({
                      ...row,
                      'subtasks': [
                        for (final other in records(row, 'subtasks'))
                          if (other['id'] == step['id'])
                            {...other, 'isCompleted': v}
                          else
                            other,
                      ],
                    }),
                  ),
              ]),
            ),

          // Prominent Bottom Completion Button with Double Confirmation & Auto-Exit
          if (row['deletedDate'] == null)
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: () => unawaited(_confirmToggleCompletion(row)),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: Mark(
                  isCompleted ? Glyph.refresh : Glyph.check,
                  size: 16,
                  color: colors.onPrimary,
                ),
                label: Text(
                  isCompleted
                      ? t('Mark Incomplete', '标记为未完成')
                      : t('Mark Complete', '标记为已完成'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ], gap: 14),
      ),
    );
  }

  Future<void> _confirmToggleCompletion(RecordData row) async {
    final willComplete = row['isCompleted'] != true;
    final incompleteSubtasks = records(
      row,
      'subtasks',
    ).where((s) => s['isCompleted'] != true).length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          willComplete
              ? t('Mark Complete?', '确认完成此任务？')
              : t('Mark Incomplete?', '确认重新打开此任务？'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(string(row, 'title')),
            if (willComplete && incompleteSubtasks > 0) ...[
              const SizedBox(height: 8),
              Text(
                t(
                  'There are still $incompleteSubtasks unfinished subtasks.',
                  '仍有 $incompleteSubtasks 个子步骤尚未勾选完成。',
                ),
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(dialog).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(
              willComplete ? t('Mark Complete', '确认完成') : t('Reopen', '确认'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await save({
      ...row,
      'isCompleted': willComplete,
      'completedDate': willComplete ? iso(DateTime.now()) : null,
    }, returnToList: true);
  }

  bool _canFetchInstructions(RecordData row) {
    final host = string(db.preferences, 'manageBacSchool').trim();
    final url = string(row, 'externalURLString').trim();
    if (url.isEmpty) return false;
    return manageBacTaskDetailUrl(url, host) != null ||
        string(row, 'externalSourceRawValue') == 'manageBac' ||
        string(row, 'source') == 'managebac';
  }

  Future<void> _fetchSingleTaskInstructions(RecordData row) async {
    if (fetchingTaskInstructions || saving) return;
    change(() => fetchingTaskInstructions = true);
    try {
      final fetched = await readManageBacTaskInstructions(
        context,
        db: db,
        task: row,
      );
      if (!mounted) return;
      if (fetched == null || fetched.trim().isEmpty) {
        notice(
          t(
            'No teacher instructions were found on this ManageBac task.',
            '该 ManageBac 任务页面暂无可读取的教师原文。',
          ),
        );
        return;
      }
      final updated = {...row, 'remoteInstructions': fetched.trim()};
      await db.updateTasks([updated]);
      change(() {
        detail = updated;
        selected = updated;
      });
      notice(
        t('Teacher instructions loaded.', '已从 ManageBac 获取最新教师原文。'),
      );
    } catch (e) {
      notice(e.toString());
    } finally {
      if (mounted) change(() => fetchingTaskInstructions = false);
    }
  }

  Future<void> save(
    RecordData row, {
    bool returnToList = false,
    List<RecordData>? series,
  }) async {
    if (saving) return;
    saving = true;
    try {
      await db.updateTasks(series ?? [row]);
      await refreshReminders();
      change(() {
        screen = returnToList
            ? (returnScreenBeforeTask ?? Screen.tasks)
            : Screen.tasks;
        if (returnToList) returnScreenBeforeTask = null;
        detail = returnToList ? null : row;
        selected = returnToList ? null : row;
      });
    } catch (e) {
      notice(e.toString());
    } finally {
      saving = false;
    }
  }

  void notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> edit([RecordData? original]) async {
    final result = await showDialog<List<RecordData>>(
      context: context,
      builder: (context) =>
          TaskEditor(original ?? newTask(), isNew: original == null),
    );
    if (result == null || !mounted) return;
    if (original == null || original['recurrenceSeriesID'] == null) {
      await save(result.first, series: result);
      return;
    }
    final scope = await chooseSeriesScope();
    if (scope == null || !mounted) return;
    await save(
      result.first,
      series: editSeries(db.tasks, original, result.first, scope),
    );
  }

  Future<SeriesScope?> chooseSeriesScope({bool deleting = false}) =>
      showDialog<SeriesScope>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text(
            deleting
                ? t('Delete Repeating Task', '删除重复任务')
                : t('Edit Repeating Task', '编辑重复任务'),
          ),
          children: [
            for (final (scope, label) in [
              (SeriesScope.occurrence, t('This Occurrence', '仅此一次')),
              (SeriesScope.future, t('This and Future Occurrences', '此次及之后')),
              (SeriesScope.entire, t('Entire Series', '整个系列')),
            ])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, scope),
                child: Text(label),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog),
              child: Text(t('Cancel', '取消')),
            ),
          ],
        ),
      );

  Future<void> _showTaskContextMenu(Offset pos, RecordData row) async {
    final res = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx + 1, pos.dy + 1),
      items: [
        PopupMenuItem(value: 'open', child: Text(t('Open Details', '打开详情'))),
        PopupMenuItem(
          value: 'complete',
          child: Text(
            row['isCompleted'] == true ? t('Reopen', '重新打开') : t('Complete', '完成'),
          ),
        ),
        PopupMenuItem(
          value: 'pin',
          child: Text(
            row['isPinned'] == true ? t('Unpin', '取消置顶') : t('Pin', '置顶'),
          ),
        ),
        PopupMenuItem(
          value: 'archive',
          child: Text(
            row['archivedDate'] == null ? t('Archive', '归档') : t('Unarchive', '取消归档'),
          ),
        ),
        PopupMenuItem(value: 'md', child: Text(t('Copy Markdown', '复制 Markdown'))),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            row['deletedDate'] == null ? t('Delete', '删除') : t('Restore', '恢复'),
          ),
        ),
      ],
    );
    if (res == null || !mounted) return;
    switch (res) {
      case 'open':
        showTask(row);
      case 'complete':
        await save({
          ...row,
          'isCompleted': row['isCompleted'] != true,
          'completedDate': row['isCompleted'] == true ? null : iso(DateTime.now()),
        }, returnToList: true);
      case 'pin':
        await save({...row, 'isPinned': row['isPinned'] != true}, returnToList: true);
      case 'archive':
        await save({
          ...row,
          'archivedDate': row['archivedDate'] == null ? iso(DateTime.now()) : null,
        }, returnToList: true);
      case 'md':
        await _copyTaskMarkdown(row);
      case 'delete':
        await deleteTask(row);
    }
  }

  Future<void> _permanentlyDelete(List<RecordData> rowsToRemove) async {
    if (rowsToRemove.isEmpty) return;
    final ids = rowsToRemove.map((r) => r['id']).toSet();
    await db.deleteTasksPermanently(ids);
    await refreshReminders();
    change(() {
      detail = null;
      selected = null;
    });
    notice(t('Permanently deleted.', '已永久删除。'));
  }

  Future<void> deleteTask(RecordData row) async {
    if (row['deletedDate'] != null) {
      await save({...row, 'deletedDate': null}, returnToList: true);
      return;
    }
    final scope = row['recurrenceSeriesID'] == null
        ? SeriesScope.occurrence
        : await chooseSeriesScope(deleting: true);
    if (scope == null || !mounted) return;
    final stamp = iso(DateTime.now());
    final edits = [
      for (final item in seriesMembers(db.tasks, row, scope))
        {...item, 'deletedDate': stamp},
    ];
    deletedUndoTasks = edits;
    await save(
      {...row, 'deletedDate': stamp},
      series: edits,
      returnToList: true,
    );
  }

  bool timetable = false;

  Future<void> _openAddAssessmentDialog(
    String courseName,
    String? courseId,
  ) async {
    final titleCtl = TextEditingController();
    final earnedCtl = TextEditingController();
    final maxCtl = TextEditingController(text: '100');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Add Grade', '添加成绩')),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: t('Assessment Title', '考核标题'),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: earnedCtl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: t('Score Earned', '得分'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: maxCtl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: t('Max Score', '满分'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () {
              if (titleCtl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: Text(t('Save', '保存')),
          ),
        ],
      ),
    );
    if (saved == true && mounted) {
      final earned = double.tryParse(earnedCtl.text.trim()) ?? 0;
      final maxScore =
          (double.tryParse(maxCtl.text.trim()) ?? 100).clamp(0.01, 100000.0);
      await db.saveAssessment({
        'id': uuid(),
        'title': titleCtl.text.trim(),
        'subject': courseName,
        'courseID': courseId,
        'earnedScore': earned < 0 ? 0.0 : earned,
        'maximumScore': maxScore,
        'date': iso(DateTime.now()),
      });
      change(() {});
    }
    titleCtl.dispose();
    earnedCtl.dispose();
    maxCtl.dispose();
  }

  Widget courses() {
    if (selectedCourse != null) {
      final course = selectedCourse!;
      final courseId = string(course, 'id');
      final courseName = string(
        course,
        'displayName',
        string(course, 'canonicalSubject'),
      );
      final canonical = string(course, 'canonicalSubject', courseName);
      final courseOriginal = string(course, 'originalName');
      final units = records(
        db.data,
        'units',
      ).where((r) => r['courseID'] == course['id']).toList();
      final linkedTasks = activeRows.where((r) {
        if (string(r, 'courseID') == courseId && courseId.isNotEmpty) return true;
        final sub = string(r, 'subject').trim();
        return sub == courseName ||
            sub == canonical ||
            (courseOriginal.isNotEmpty && sub == courseOriginal) ||
            shortSubjectName(sub) == shortSubjectName(courseName);
      }).toList()
        ..sort((a, b) {
          final da = taskDate(a, 'deadline') ?? DateTime(2000);
          final dbD = taskDate(b, 'deadline') ?? DateTime(2000);
          return dbD.compareTo(da);
        });

      final manualGrades = records(db.data, 'assessments')
          .where(
            (a) =>
                string(a, 'courseID') == courseId ||
                string(a, 'subject') == courseName ||
                string(a, 'subject') == canonical ||
                shortSubjectName(string(a, 'subject')) ==
                    shortSubjectName(courseName),
          )
          .map(GradeEntry.fromAssessment)
          .whereType<GradeEntry>();
      final taskGrades = linkedTasks
          .map(GradeEntry.fromTask)
          .whereType<GradeEntry>();
      final gradeEntries = [...manualGrades, ...taskGrades]
        ..sort((a, b) => b.date.compareTo(a.date));
      final fractions = gradeEntries
          .map((e) => e.fraction)
          .whereType<double>()
          .toList();
      final avgPct = fractions.isEmpty
          ? null
          : (100.0 * fractions.reduce((a, b) => a + b) / fractions.length)
                .round();
      final teachersList = (course['teacherNames'] as List? ?? [])
          .whereType<String>()
          .toList();

      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: column([
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => change(() => selectedCourse = null),
                  icon: const Mark(Glyph.left, size: 15),
                  label: Text(t('All Courses', '全部课程')),
                ),
              ],
            ),
            text(shortSubjectName(courseName), size: 28, weight: FontWeight.w800),
            if (courseOriginal.isNotEmpty &&
                courseOriginal != shortSubjectName(courseName))
              text(courseOriginal, color: colors.onSurfaceVariant),
            Row(
              children: [
                text(
                  '${t('Tasks', '任务')}  ${linkedTasks.length}',
                  size: 13,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 22),
                text(
                  '${t('Units', '单元')}  ${units.length}',
                  size: 13,
                  color: colors.onSurfaceVariant,
                ),
                if (teachersList.isNotEmpty) ...[
                  const SizedBox(width: 22),
                  Expanded(
                    child: text(
                      teachersList.join(' · '),
                      size: 13,
                      color: colors.onSurfaceVariant,
                      maxLines: 1,
                    ),
                  ),
                ],
              ],
            ),
            if (units.isNotEmpty) ...[
              const SizedBox(height: 4),
              text(t('Units', '单元'), size: 15, weight: FontWeight.w700),
              Column(
                children: [
                  for (var i = 0; i < units.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: line),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          Mark(Glyph.book, size: 15, color: colors.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(child: text(string(units[i], 'title'))),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      text(t('Grades', '成绩'), size: 17, weight: FontWeight.w700),
                      const SizedBox(height: 2),
                      text(
                        avgPct != null
                            ? '${t('Current Average:', '当前平均：')} $avgPct%'
                            : t(
                                'Record results and follow the trend over time.',
                                '记录考核成绩并查看趋势变化。',
                              ),
                        size: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: t('Add Grade', '添加成绩'),
                  onPressed: () =>
                      unawaited(_openAddAssessmentDialog(courseName, courseId)),
                  icon: const Mark(Glyph.plus, size: 16),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: LiquidSegmentedControl<GradeDisplayMode>(
                value: courseGradeMode,
                values: GradeDisplayMode.values,
                label: (m) => m.name,
                tooltipBuilder: (m) => switch (m) {
                  GradeDisplayMode.numbers => t('Numbers', '数字列表'),
                  GradeDisplayMode.bars => t('Bar Chart', '柱状图'),
                  GradeDisplayMode.line => t('Line Chart', '折线图'),
                },
                childBuilder: (m, active) => Mark(
                  switch (m) {
                    GradeDisplayMode.numbers => Glyph.listNumber,
                    GradeDisplayMode.bars => Glyph.chartBar,
                    GradeDisplayMode.line => Glyph.chartLine,
                  },
                  size: 15,
                  color: active ? colors.onSurface : colors.onSurfaceVariant,
                ),
                onChanged: (m) => change(() => courseGradeMode = m),
              ),
            ),
            if (gradeEntries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: text(
                  t('No grades yet', '暂无成绩记录'),
                  color: colors.onSurfaceVariant,
                ),
              )
            else if (courseGradeMode != GradeDisplayMode.numbers)
              GradeChartView(entries: gradeEntries, mode: courseGradeMode)
            else
              Column(
                children: [
                  for (var i = 0; i < gradeEntries.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: line),
                    Builder(
                      builder: (_) {
                        final entry = gradeEntries[i];
                        final rowWidget = Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.title,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      dateFormat('MMMd').format(entry.date),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                entry.result,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: entry.tint,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                        if (entry.taskRecord == null) return rowWidget;
                        return InkWell(
                          onTap: () => showTask(entry.taskRecord!),
                          borderRadius: BorderRadius.circular(8),
                          child: rowWidget,
                        );
                      },
                    ),
                  ],
                ],
              ),
            const SizedBox(height: 6),
            text(t('Tasks', '任务'), size: 17, weight: FontWeight.w700),
            if (linkedTasks.isEmpty)
              paddingEmpty(t('No tasks', '暂无任务'))
            else
              Column(
                children: [
                  for (var i = 0; i < linkedTasks.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: line),
                    Builder(
                      builder: (_) {
                        final row = linkedTasks[i];
                        final due = planned(row);
                        return InkWell(
                          onTap: () => showTask(row),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                Mark(
                                  Glyph.extract,
                                  size: 16,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        string(row, 'title'),
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        shortSubjectName(string(row, 'subject')),
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      if (isManageBacTask(row))
                                        Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: manageBacTaskBadges(
                                            context,
                                            row,
                                            compact: true,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (due != null)
                                  Text(
                                    dateFormat('yMMMd').format(due),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
          ], gap: 14),
        ),
      );
    }
    final visibleCourses = records(
      db.data,
      'courses',
    ).where((r) => r['isArchived'] != true).toList();
    return column([
      Center(
        child: LiquidSegmentedControl<bool>(
          value: timetable,
          values: const [false, true],
          label: (isTt) => isTt ? t('Timetable', '课程表') : t('Courses', '课程'),
          onChanged: (v) => change(() => timetable = v),
        ),
      ),
      const SizedBox(height: 6),
      if (timetable)
        timetableView()
      else if (visibleCourses.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
          child: Center(
            child: Column(
              children: [
                Mark(Glyph.book, size: 32, color: colors.onSurfaceVariant),
                const SizedBox(height: 10),
                text(
                  t('No Imported Courses', '暂无导入课程'),
                  size: 16,
                  weight: FontWeight.w600,
                ),
                const SizedBox(height: 6),
                text(
                  t(
                    'Connect ManageBac and sync to read your student courses.',
                    '点击右上角同步图标连接 ManageBac，自动读取你的课程与课表。',
                  ),
                  size: 12.5,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: syncSchool,
                  child: Text(t('Connect & Sync ManageBac', '连接并同步 ManageBac')),
                ),
              ],
            ),
          ),
        )
      else
        Column(
          children: [
            for (var i = 0; i < visibleCourses.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 0.7, color: line),
              Builder(
                builder: (_) {
                  final course = visibleCourses[i];
                  final name = string(
                    course,
                    'displayName',
                    string(course, 'canonicalSubject'),
                  );
                  final teachers = (course['teacherNames'] as List? ?? [])
                      .whereType<String>()
                      .join('  ');
                  final original = string(course, 'originalName');
                  final subtitle = teachers.isNotEmpty
                      ? teachers
                      : (original != name ? original : '');
                  return InkWell(
                    onTap: () => change(() => selectedCourse = course),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 28,
                            child: Mark(
                              Glyph.book,
                              size: 17,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
    ], gap: 10);
  }

  Widget paddingEmpty(String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: text(label, color: colors.onSurfaceVariant),
  );

  /// Clean hairline-divided weekday timetable matching macOS Img 12 (no rounded cards).
  Widget timetableView() {
    final events = records(db.data, 'schedule');
    if (events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(36),
        child: Center(
          child: text(
            t('No Timetable Events', '暂无课表日程'),
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    final sorted = [...events]
      ..sort((a, b) =>
          string(a, 'startDateText').compareTo(string(b, 'startDateText')));
    final grouped = <int, List<RecordData>>{};
    for (final ev in sorted) {
      final dt = DateTime.tryParse(string(ev, 'startDateText'))?.toLocal();
      final wd = dt?.weekday ?? 1;
      (grouped[wd] ??= []).add(ev);
    }

    String weekdayLabel(int wd) {
      final zh = Localizations.localeOf(context).languageCode == 'zh';
      const zhNames = [
        '',
        '星期一',
        '星期二',
        '星期三',
        '星期四',
        '星期五',
        '星期六',
        '星期日',
      ];
      const enNames = [
        '',
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      return zh ? zhNames[wd] : enNames[wd];
    }

    String timePart(String raw) {
      final dt = DateTime.tryParse(raw)?.toLocal();
      if (dt != null) return DateFormat('HH:mm').format(dt);
      return raw;
    }

    return column([
      for (final wd in (grouped.keys.toList()..sort())) ...[
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: text(
            weekdayLabel(wd),
            size: 13.5,
            weight: FontWeight.w700,
          ),
        ),
        for (var i = 0; i < grouped[wd]!.length; i++) ...[
          if (i > 0) Divider(height: 1, color: line),
          Builder(
            builder: (_) {
              final ev = grouped[wd]![i];
              final startTxt = timePart(string(ev, 'startDateText'));
              final endTxt = timePart(string(ev, 'endDateText'));
              final teachers = (ev['teacherNames'] as List? ?? [])
                  .whereType<String>()
                  .join(', ');
              final loc = string(ev, 'location');
              final attStatus = string(ev, 'attendanceStatus');
              final statusLabel = switch (attStatus.toLowerCase()) {
                'present' => t('Present', '出勤'),
                'late' => t('Late', '迟到'),
                'absent' => t('Absent', '缺勤'),
                _ => '',
              };
              final meta = [
                if (teachers.isNotEmpty) teachers,
                if (loc.isNotEmpty) loc,
                if (statusLabel.isNotEmpty) statusLabel,
              ].join(' · ');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 56,
                      child: text(
                        startTxt,
                        size: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            string(ev, 'title'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (meta.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Mark(
                                  Glyph.profile,
                                  size: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    meta,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    text(endTxt, size: 12, color: colors.onSurfaceVariant),
                  ],
                ),
              );
            },
          ),
        ],
      ],
    ], gap: 4);
  }

  /// macOS-parity Attendance screen showing rate, status metrics, and synced lessons.
  Widget attendanceView() {
    final scheduleEvents = records(db.data, 'schedule');
    final overview = records(db.data, 'attendance').firstOrNull;
    if (scheduleEvents.isEmpty && overview == null) {
      return Padding(
        padding: const EdgeInsets.all(40),
        child: Center(
          child: Column(
            children: [
              Mark(Glyph.attendance, size: 32, color: colors.onSurfaceVariant),
              const SizedBox(height: 10),
              text(
                t('No Attendance Records', '暂无出勤记录'),
                size: 16,
                weight: FontWeight.w600,
              ),
              const SizedBox(height: 6),
              text(
                t(
                  'Sync ManageBac to read classroom attendance.',
                  '连接并同步 ManageBac 后即可查看每周出勤统计与课程记录。',
                ),
                size: 12.5,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: syncSchool,
                child: Text(t('Sync ManageBac', '同步 ManageBac')),
              ),
            ],
          ),
        ),
      );
    }

    final summary = AttendanceSummaryData.compute(
      scheduleEvents,
      overview: overview,
    );
    final byTitle = <String, List<RecordData>>{};
    for (final ev in scheduleEvents) {
      final key = string(ev, 'title', t('Class', '课程'));
      (byTitle[key] ??= []).add(ev);
    }

    (String, Glyph, Color) statusVisual(String raw) => switch (raw.toLowerCase()) {
      'present' => (t('Present', '出勤'), Glyph.checkCircle, kPlanoraGreen),
      'late' => (t('Late', '迟到'), Glyph.clock, const Color(0xffe08a1e)),
      'absent' => (t('Absent', '缺勤'), Glyph.alertCircle, const Color(0xffe55353)),
      _ => (
        t('Attendance Not Recorded', '未记录'),
        Glyph.minusCircle,
        colors.onSurfaceVariant,
      ),
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: column([
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                summary.rate == null
                    ? '—'
                    : '${(summary.rate! * 100).round()}%',
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 10),
              text(
                t('Attendance Rate', '出勤率'),
                size: 15,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
          if (summary.rate != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: summary.rate!,
                minHeight: 8,
                color: kPlanoraGreen,
                backgroundColor: line,
              ),
            ),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              for (final item in [
                (t('Present', '出勤'), summary.present, Glyph.checkCircle, kPlanoraGreen),
                (t('Late', '迟到'), summary.late, Glyph.clock, const Color(0xffe08a1e)),
                (t('Absent', '缺勤'), summary.absent, Glyph.alertCircle, const Color(0xffe55353)),
                (t('Unrecorded', '未记录'), summary.unrecorded, Glyph.minusCircle, colors.onSurfaceVariant),
              ])
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Mark(item.$3, size: 14, color: item.$4),
                        const SizedBox(width: 5),
                        Text(item.$1, style: TextStyle(fontSize: 12, color: item.$4)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.$2}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          text(
            t(
              'Attendance includes late arrivals; unrecorded lessons are excluded.',
              '出勤率包含迟到，未记录课程不计入分母。',
            ),
            size: 12,
            color: colors.onSurfaceVariant,
          ),
          Divider(height: 16, color: line),
          text(t('Class Attendance', '课程出勤明细'), size: 18, weight: FontWeight.w700),
          for (final entry in (byTitle.entries.toList()
                ..sort((a, b) => a.key.compareTo(b.key)))) ...[
            const SizedBox(height: 4),
            text(entry.key, size: 14.5, weight: FontWeight.w700),
            for (final ev in entry.value) ...[
              Builder(
                builder: (_) {
                  final dt = DateTime.tryParse(string(ev, 'startDateText'))?.toLocal();
                  final timeLabel = dt != null
                      ? dateFormat('MMMd EEE HH:mm').format(dt)
                      : string(ev, 'startDateText');
                  final vis = statusVisual(string(ev, 'attendanceStatus'));
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: text(timeLabel, color: colors.onSurfaceVariant),
                        ),
                        Mark(vis.$2, size: 14, color: vis.$3),
                        const SizedBox(width: 6),
                        Text(
                          vis.$1,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: vis.$3,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
            Divider(height: 12, color: line),
          ],
        ], gap: 12),
      ),
    );
  }

  Future<void> markRead(List<RecordData> rows) async {
    try {
      await db.markMessagesRead(rows);
      change(() {});
    } catch (error) {
      notice(error.toString());
    }
  }

  Widget messages() {
    final rows = records(db.data, 'messages');
    if (rows.isEmpty) return scroll(schoolEmptyMessages());
    final readIds = db.localMessageReadIds;
    final unread = rows
        .where(
          (r) =>
              db.messageUnread(r, readIds: readIds) &&
              Workspace.messageId(r).isNotEmpty,
        )
        .toList();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 27),
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: unread.isEmpty ? null : () => markRead(unread),
              child: Text(t('Mark All as Read', '全部标记为已读')),
            ),
          );
        }
        final item = rows[index - 1];
        final isUnread = db.messageUnread(item, readIds: readIds);
        final title = string(item, 'title', t('Message', '消息'));
        final sender = string(item, 'senderName');
        final date = string(
          item,
          'publishedDateText',
          string(item, 'publishedDate'),
        );
        final preview = string(item, 'bodyPreview');
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: plate(
            Row(
              children: [
                Mark(
                  Glyph.mail,
                  color: isUnread ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: column([
                    text(
                      title,
                      weight: isUnread ? FontWeight.w700 : FontWeight.w500,
                    ),
                    if (sender.isNotEmpty)
                      text(sender, color: colors.onSurfaceVariant),
                    if (preview.isNotEmpty)
                      text(
                        preview,
                        maxLines: 2,
                        color: colors.onSurfaceVariant,
                      ),
                  ], gap: 3),
                ),
                const SizedBox(width: 12),
                const Mark(Glyph.right, size: 15),
              ],
            ),
            tap: () {
              if (isUnread && Workspace.messageId(item).isNotEmpty) {
                unawaited(markRead([item]));
              }
              showDialog<void>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: Text(title),
                  content: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: SingleChildScrollView(
                      child: column([
                        if (sender.isNotEmpty)
                          text(sender, weight: FontWeight.w700),
                        if (date.isNotEmpty)
                          text(date, color: colors.onSurfaceVariant),
                        SelectableText(string(item, 'body', preview)),
                      ]),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: Text(t('Done', '完成')),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget schoolEmptyMessages() => Center(child: text(t('No Messages', '暂无消息')));

  Future<void> importBackup() async {
    try {
      final source = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Planora JSON', extensions: ['json']),
        ],
      );
      if (source == null || !mounted) return;
      if (await source.length() > 32 * 1024 * 1024) {
        throw const FormatException('Backup exceeds 32 MB.');
      }
      final backup = Workspace.decodeBackup(await source.readAsString());
      if (!mounted) return;
      final count = records(backup, 'tasks').length;
      final existingIds = db.tasks
          .map((r) => string(r, 'id').toLowerCase())
          .toSet();
      final dupes = records(backup, 'tasks')
          .where((r) => existingIds.contains(string(r, 'id').toLowerCase()))
          .length;
      final strategy = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: Text(t('Import Backup', '导入备份')),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Text(
                t(
                  'Found $count tasks ($dupes matching existing IDs). Choose how duplicates should be handled:',
                  '检测到 $count 项任务（其中 $dupes 项与现有 ID 匹配），请选择合并策略：',
                ),
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, 'skip'),
              child: Text(t('Skip Duplicates (Keep Existing)', '跳过重复（保留现有任务）')),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, 'overwrite'),
              child: Text(t('Overwrite Matching Tasks', '覆盖匹配任务')),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, 'as_new'),
              child: Text(t('Import All as New Tasks', '全部作为新任务导入')),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog),
              child: Text(t('Cancel', '取消')),
            ),
          ],
        ),
      );
      if (strategy != null) {
        await db.mergeWithStrategy(backup, strategy: strategy);
        await refreshReminders();
        change(() {});
        notice(t('Imported $count tasks ($strategy).', '已导入 $count 项任务。'));
      }
    } catch (e) {
      notice(e.toString());
    }
  }

  Future<void> exportBackup() async {
    try {
      final destination = await getSaveLocation(
        suggestedName: 'Planora-${dayId(today)}.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Planora JSON', extensions: ['json']),
        ],
      );
      if (destination != null) {
        await File(destination.path).writeAsString(db.export(), flush: true);
      }
    } catch (e) {
      notice(e.toString());
    }
  }

  Future<void> _copyTaskMarkdown(RecordData row) async {
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    final md = Workspace.buildTaskMarkdown(row, chinese: chinese);
    await Clipboard.setData(ClipboardData(text: md));
    notice(t('Copied task Markdown to clipboard.', '已复制任务 Markdown 到剪贴板。'));
  }

  Future<void> _exportTaskMarkdown(RecordData row) async {
    try {
      final chinese = Localizations.localeOf(context).languageCode == 'zh';
      final md = Workspace.buildTaskMarkdown(row, chinese: chinese);
      final rawTitle = string(
        row,
        'title',
        'Task',
      ).replaceAll(RegExp(r'[<>:"/\\|?*\r\n]+'), '-').trim();
      final safeTitle = rawTitle.isEmpty ? 'Task' : rawTitle;
      final destination = await getSaveLocation(
        suggestedName: '$safeTitle.md',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Markdown', extensions: ['md', 'markdown']),
        ],
      );
      if (destination != null) {
        await File(destination.path).writeAsString(md, flush: true);
        notice(t('Exported Markdown file.', '已导出 Markdown 文件。'));
      }
    } catch (e) {
      notice(e.toString());
    }
  }

  Future<void> _exportSelectedTasksJson(List<RecordData> selectedRows) async {
    if (selectedRows.isEmpty) return;
    try {
      final jsonText = Workspace.exportSelectedBackup(selectedRows);
      final destination = await getSaveLocation(
        suggestedName:
            'Planora-Selected-${selectedRows.length}-${dayId(today)}.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Planora JSON', extensions: ['json']),
        ],
      );
      if (destination != null) {
        await File(destination.path).writeAsString(jsonText, flush: true);
        notice(
          t(
            'Exported ${selectedRows.length} selected tasks to JSON.',
            '已导出 ${selectedRows.length} 项选中任务为 JSON。',
          ),
        );
      }
    } catch (e) {
      notice(e.toString());
    }
  }

  Future<void> _bulkTaskAction(List<RecordData> selectedRows) async {
    if (selectedRows.isEmpty) return;
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(
          t(
            'Bulk Actions (${selectedRows.length} tasks)',
            '批量操作（${selectedRows.length} 项任务）',
          ),
        ),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'complete'),
            child: Text(t('Mark Completed', '标记为已完成')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'reopen'),
            child: Text(t('Reopen Tasks', '重新打开任务')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'priority_high'),
            child: Text(t('Set Priority: High', '设优先级：高')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'priority_medium'),
            child: Text(t('Set Priority: Medium', '设优先级：中')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'priority_low'),
            child: Text(t('Set Priority: Low', '设优先级：低')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'plan_today'),
            child: Text(t('Set Planned Date: Today', '计划日期设为今天')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'export_json'),
            child: Text(t('Export Selected JSON', '导出选中 JSON')),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog, 'delete'),
            child: Text(
              t('Move to Recently Deleted', '移至最近删除'),
              style: TextStyle(color: Theme.of(dialog).colorScheme.error),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialog),
            child: Text(t('Cancel', '取消')),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'export_json') {
      await _exportSelectedTasksJson(selectedRows);
      return;
    }
    if (action == 'delete') {
      final stamp = iso(DateTime.now());
      final edits = [
        for (final row in selectedRows) {...row, 'deletedDate': stamp},
      ];
      deletedUndoTasks = edits;
      await db.updateTasks(edits);
      await refreshReminders();
      change(() {
        selectingTasks = false;
        selectedTaskIds.clear();
        selected = null;
        detail = null;
      });
      notice(
        t(
          'Moved ${selectedRows.length} tasks to Recently Deleted.',
          '已将 ${selectedRows.length} 项任务移至最近删除。',
        ),
      );
      return;
    }
    final nowIso = iso(DateTime.now());
    final updated = [
      for (final row in selectedRows)
        switch (action) {
          'complete' => {...row, 'isCompleted': true, 'completedDate': nowIso},
          'reopen' => {...row, 'isCompleted': false, 'completedDate': null},
          'priority_high' => {...row, 'importance': 2, 'manualPriority': 2},
          'priority_medium' => {...row, 'importance': 1, 'manualPriority': 1},
          'priority_low' => {...row, 'importance': 0, 'manualPriority': 0},
          'plan_today' => {
            ...row,
            'plannedDate': iso(today),
            'plannedDayIdentifier': dayId(today),
          },
          _ => row,
        },
    ];
    await db.updateTasks(updated);
    await refreshReminders();
    change(() {});
    notice(t('Updated ${updated.length} tasks.', '已更新 ${updated.length} 项任务。'));
  }

  Future<void> _showWhatsNewDialog({bool markSeen = false}) async {
    if (markSeen) {
      unawaited(db.savePrefs({'lastSeenWhatsNewVersion': kWindowsAppVersion}));
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          body: Column(
            children: [
              if (Platform.isWindows) const _WindowCaption(),
              Expanded(
                child: PlanoraWelcomeScreen(
                  isUpgrade: true,
                  onContinue: () => Navigator.pop(ctx),
                  onDecline: () => Navigator.pop(ctx),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget settings() {
    final tabs = [
      t('Account', '账户'),
      t('General', '通用'),
      t('Appearance', '外观'),
      t('Tasks', '任务'),
      t('Data', '数据'),
      'ManageBac',
      'Planora AI',
      t('Software Update', '软件更新'),
    ];
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: column([
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              LiquidSegmentedControl<int>(
                value: settingsTab,
                values: const [0, 1, 2, 3, 4, 5, 6, 7],
                label: (i) => tabs[i],
                onChanged: (i) => change(() => settingsTab = i),
                capture: capture,
              ),
            ],
          ),
          MacSettingsBody(
            host: _settingsHost,
            tab: settingsTab,
            onRefresh: () => change(() {}),
          ),
        ], gap: 16),
      ),
    );
  }

  Future<void> _showAgreement({required bool privacy}) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        privacy ? t('Privacy Policy', '隐私政策') : t('User Agreement', '用户协议'),
      ),
      content: SizedBox(
        width: 440,
        child: Text(
          privacy
              ? t(
                  'Planora stores your tasks, notes, ManageBac cache, and local AI weights on your Windows device. External API keys are encrypted via Windows DPAPI and only sent to the provider endpoint you configure.',
                  'Planora 将任务、笔记、ManageBac 数据与本地 AI 模型均保存在你的 Windows 本机设备。外部模型密钥通过 Windows DPAPI 加密保护，仅在你主动启用时发送给所选服务商。',
                )
              : t(
                  'Planora is an independent personal study planner. Automated priority and AI schedule suggestions are advisory; always verify assignment deadlines against your official school ManageBac page.',
                  'Planora 为个人学习规划助手，AI 给出的优先级与排期建议仅供参考，重要作业与考试 DDL 请以学校 ManageBac 官方页面为准。',
                ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(t('Close', '关闭')),
        ),
      ],
    ),
  );

  Future<void> _checkGitHubUpdate() async {
    final proxyMode = string(db.preferences, 'downloadProxyMode', 'automatic');
    final customUrl = string(db.preferences, 'downloadCustomProxyUrl');
    final result = await WindowsUpdateService.checkForUpdate(
      proxyMode: proxyMode,
      customProxyUrl: customUrl,
    );
    if (!mounted) return;
    await prefs({
      'lastUpdateCheck': DateFormat('MMMd HH:mm').format(DateTime.now()),
    });
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => WindowsUpdateDialog(db: db, initialResult: result),
    );
  }
  Future<void> prefs(RecordData patch) async {
    try {
      await db.savePrefs(patch);
      if (mounted) {
        widget.updatePreferences();
        change(() {});
      }
    } catch (e) {
      notice(e.toString());
    }
  }

  Future<void> syncSchool() async {
    if (!mounted || schoolSyncOpen) return;
    change(() => schoolSyncOpen = true);
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => ManageBacSettingsDialog(
          db: db,
          onWorkspaceUpdated: () {
            unawaited(refreshReminders());
            change(() {});
          },
        ),
      );
    } finally {
      if (mounted) change(() => schoolSyncOpen = false);
    }
  }
}

Map<String, String> repeatOptions(BuildContext context) => {
  'none': tr(context, 'Does Not Repeat', '不重复'),
  'daily': tr(context, 'Daily', '每天'),
  'weekly': tr(context, 'Weekly', '每周'),
  'biweekly': tr(context, 'Every Two Weeks', '每两周'),
  'monthly': tr(context, 'Monthly', '每月'),
};

class _WindowCaption extends StatelessWidget {
  const _WindowCaption();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) =>
                  const MethodChannel('planora/window').invokeMethod('drag'),
              onDoubleTap: () => const MethodChannel('planora/window')
                  .invokeMethod('maximize'),
              child: const SizedBox.expand(),
            ),
          ),
          const _WindowControls(),
        ],
      ),
    );
  }
}

class _WindowControls extends StatefulWidget {
  final bool obsidian;
  final VoidCallback? onRequestClose;
  const _WindowControls({this.obsidian = false, this.onRequestClose});

  @override
  State<_WindowControls> createState() => _WindowControlsState();
}

class _WindowControlsState extends State<_WindowControls>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('planora/window');
  bool maximized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    act('state');
  }

  @override
  void didChangeMetrics() => act('state');

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> act(String name) async {
    try {
      final state = await channel.invokeMethod<bool>(name);
      if (state != null && mounted && state != maximized) {
        setState(() => maximized = state);
      }
    } on MissingPluginException {
      // Desktop caption channel is unavailable in headless widget tests.
    } on PlatformException {
      // Ignore caption state query errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = widget.obsidian && dark
        ? const Color(0xffededf0)
        : Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Glyph.minimize, tr(context, 'Minimize', '最小化'), 'minimize', fg),
        button(
          maximized ? Glyph.restore : Glyph.maximize,
          maximized
              ? tr(context, 'Restore Window', '还原窗口')
              : tr(context, 'Maximize', '最大化'),
          'maximize',
          fg,
        ),
        button(Glyph.close, tr(context, 'Close', '关闭'), 'close', fg),
      ],
    );
  }

  Widget button(Glyph icon, String tooltip, String action, Color fg) =>
      SizedBox(
        width: 42,
        height: 46,
        child: IconButton(
          tooltip: tooltip,
          icon: Mark(icon, size: 13, color: fg),
          style: IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const RoundedRectangleBorder(),
            hoverColor: action == 'close'
                ? const Color(0xffd32f2f).withValues(alpha: .88)
                : null,
            highlightColor: action == 'close'
                ? const Color(0xffb71c1c)
                : null,
          ),
          onPressed: () {
            if (action == 'close' && widget.onRequestClose != null) {
              widget.onRequestClose!();
            } else {
              act(action);
            }
          },
        ),
      );
}

class TaskEditor extends StatefulWidget {
  final RecordData row;
  final bool isNew;
  const TaskEditor(this.row, {super.key, this.isNew = false});
  @override
  State<TaskEditor> createState() => _TaskEditor();
}

class _TaskEditor extends State<TaskEditor> {
  late final title = TextEditingController(text: string(widget.row, 'title'));
  late final subject = TextEditingController(
    text: string(widget.row, 'subject'),
  );
  late final description = TextEditingController(
    text: string(widget.row, 'detail'),
  );
  late final notes = TextEditingController(text: string(widget.row, 'notes'));
  late final custom = TextEditingController(
    text: string(widget.row, 'customTypeName'),
  );
  final stepTitle = TextEditingController();
  late final steps = records(widget.row, 'subtasks');
  late String kind = string(widget.row, 'typeRawValue', 'assignment');
  late DateTime? due = taskDate(widget.row, 'deadline');
  late DateTime? work = taskDate(widget.row, 'plannedDate');
  late final reminders = taskReminders(widget.row);
  bool editedReminders = false;
  String repeat = 'none';
  int repeatCount = 12;
  late TimeOfDay dueTime = TimeOfDay.fromDateTime(
    DateTime.tryParse(string(widget.row, 'deadline'))?.toLocal() ??
        DateTime(2026, 1, 1, 12),
  );
  late int priority = (widget.row['importance'] as num? ?? 1).toInt().clamp(
    0,
    2,
  );
  late double progress = (widget.row['percentageProgress'] as num? ?? 0)
      .toDouble()
      .clamp(0, 1);
  @override
  void dispose() {
    title.dispose();
    subject.dispose();
    description.dispose();
    notes.dispose();
    custom.dispose();
    stepTitle.dispose();
    super.dispose();
  }

  String t(String en, String zh) => tr(context, en, zh);
  Widget field(String label, TextEditingController value, {int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 11),
        child: TextField(
          controller: value,
          minLines: lines,
          maxLines: lines,
          autofocus: value == title,
          decoration: InputDecoration(labelText: label),
        ),
      );
  Future<void> date(bool isDeadline) async {
    final current = isDeadline ? due : work;
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (date != null && mounted) {
      setState(() {
        if (isDeadline) {
          due = date;
        } else {
          work = date;
        }
      });
    }
  }

  Future<void> addReminder() async {
    final now = DateTime.now();
    final initial = now.add(const Duration(hours: 1));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: now,
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    final when = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (!when.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(t('Choose a future reminder time.', '请选择未来的提醒时间。')),
        ),
      );
      return;
    }
    if (reminders.any((r) => reminderDate(widget.row, r) == when)) return;
    setState(() {
      editedReminders = true;
      reminders.add(customReminder(when));
    });
  }

  void submit() {
    if (title.text.trim().isEmpty || (repeat != 'none' && due == null)) return;
    final d = due;
    final w = work;
    final row = {
      ...widget.row,
      'title': title.text.trim(),
      'subject': subject.text.trim(),
      'typeRawValue': kind,
      'customTypeName': kind == 'custom' ? custom.text.trim() : null,
      'hasDeadline': d != null,
      'deadline': d == null
          ? null
          : iso(DateTime(d.year, d.month, d.day, dueTime.hour, dueTime.minute)),
      'deadlineDayIdentifier': d == null ? null : dayId(d),
      'plannedDate': w == null
          ? null
          : iso(DateTime(w.year, w.month, w.day, 12)),
      'plannedDayIdentifier': w == null ? null : dayId(w),
      'importance': priority,
      'percentageProgress': progress,
      'detail': description.text,
      'notes': notes.text,
      if (editedReminders) 'reminderData': encodeReminders(reminders),
      if (steps.isNotEmpty || widget.row['subtasks'] != null)
        'subtasks': [
          for (final (index, step) in steps.indexed)
            {...step, 'sortOrder': index},
        ],
    };
    Navigator.pop(
      context,
      repeat == 'none' ? [row] : createTaskSeries(row, repeat, repeatCount),
    );
  }

  void addStep() {
    final title = stepTitle.text.trim();
    if (title.isEmpty) return;
    setState(() {
      steps.add({
        'id': uuid(),
        'title': title,
        'isCompleted': false,
        'estimatedMinutes': 0,
        'createdDate': iso(DateTime.now()),
      });
      stepTitle.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final types = {
      'assignment': t('Assignment', '作业'),
      'practical': t('Practical', '实验'),
      'revision': t('Revision', '复习'),
      'ia': 'IA',
      'ee': 'EE',
      'tok': 'TOK',
      'cas': 'CAS',
      'exam': t('Exam', '考试'),
      'event': t('Event', '活动'),
      'custom': t('Custom', '自定义'),
    };
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final compact = viewportWidth < 600;
    final dialogWidth = (viewportWidth - (compact ? 80 : 120))
        .clamp(240.0, 555.0)
        .toDouble();
    return AlertDialog(
      insetPadding: compact
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      title: Text(
        string(widget.row, 'title').isEmpty
            ? t('New Task', '新建任务')
            : t('Edit Task', '编辑任务'),
      ),
      content: SizedBox(
        width: dialogWidth,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field(t('Title', '标题'), title),
              field(t('Subject', '科目'), subject),
              DropdownButtonFormField<String>(
                initialValue: types.containsKey(kind) ? kind : 'custom',
                borderRadius: BorderRadius.circular(10),
                icon: const Mark(Glyph.down, size: 12),
                decoration: InputDecoration(labelText: t('Type', '类型')),
                items: [
                  for (final e in types.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => kind = v ?? 'custom'),
              ),
              if (kind == 'custom')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: field(t('Custom Type Name', '自定义类型名称'), custom),
                ),
              Wrap(
                spacing: 2,
                children: [
                  TextButton(
                    onPressed: () => date(true),
                    child: Text(
                      '${t('Deadline', '截止日期')}: ${due == null ? '—' : dayId(due!)}',
                    ),
                  ),
                  if (due != null)
                    TextButton(
                      onPressed: () async {
                        final v = await showTimePicker(
                          context: context,
                          initialTime: dueTime,
                        );
                        if (v != null && mounted) setState(() => dueTime = v);
                      },
                      child: Text(dueTime.format(context)),
                    ),
                  if (due != null)
                    IconButton(
                      onPressed: () => setState(() {
                        due = null;
                        repeat = 'none';
                      }),
                      icon: const Mark(Glyph.close, size: 15),
                      tooltip: t('Clear Deadline', '清除截止日期'),
                    ),
                ],
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed: () => date(false),
                    child: Text(
                      '${t('Planned Date', '计划日期')}: ${work == null ? '—' : dayId(work!)}',
                    ),
                  ),
                  if (work != null)
                    IconButton(
                      onPressed: () => setState(() => work = null),
                      icon: const Mark(Glyph.close, size: 15),
                      tooltip: t('Clear Planned Date', '清除计划日期'),
                    ),
                ],
              ),
              if (widget.isNew && due != null) ...[
                DropdownButtonFormField<String>(
                  initialValue: repeat,
                  borderRadius: BorderRadius.circular(10),
                  icon: const Mark(Glyph.down, size: 12),
                  decoration: InputDecoration(labelText: t('Repeat', '重复')),
                  items: [
                    for (final entry in repeatOptions(context).entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => repeat = value ?? 'none'),
                ),
                if (repeat != 'none')
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Expanded(child: Text(t('Occurrences', '重复次数'))),
                        IconButton(
                          onPressed: repeatCount <= 2
                              ? null
                              : () => setState(() => repeatCount--),
                          icon: const Text(
                            '−',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                          ),
                          tooltip: t('Fewer Occurrences', '减少次数'),
                        ),
                        SizedBox(
                          width: 32,
                          child: Text(
                            '$repeatCount',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          onPressed: repeatCount >= 52
                              ? null
                              : () => setState(() => repeatCount++),
                          icon: const Mark(Glyph.plus, size: 16),
                          tooltip: t('More Occurrences', '增加次数'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
              ],
              for (final reminder in reminders)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Mark(Glyph.clock),
                  title: Text(switch (reminderDate(widget.row, reminder)) {
                    final DateTime date =>
                      '${MaterialLocalizations.of(context).formatCompactDate(date)} ${TimeOfDay.fromDateTime(date).format(context)}',
                    _ => t('Reminder from Backup', '备份中的提醒'),
                  }),
                  trailing: IconButton(
                    tooltip: t('Remove Reminder', '移除提醒'),
                    icon: const Mark(Glyph.close),
                    onPressed: () => setState(() {
                      editedReminders = true;
                      reminders.remove(reminder);
                    }),
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: reminders.length >= 10 ? null : addReminder,
                  icon: const Mark(Glyph.bell, size: 16),
                  label: Text(t('Add Reminder', '添加提醒')),
                ),
              ),
              DropdownButtonFormField<int>(
                initialValue: priority,
                borderRadius: BorderRadius.circular(10),
                icon: const Mark(Glyph.down, size: 12),
                decoration: InputDecoration(
                  labelText: t('Manual Priority', '手动优先级'),
                ),
                items: [
                  for (var i = 0; i < 3; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        [t('Low', '低'), t('Medium', '中'), t('High', '高')][i],
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => priority = v ?? 1),
              ),
              Slider(
                value: progress,
                divisions: 20,
                label: '${(progress * 100).round()}%',
                onChanged: (v) => setState(() => progress = v),
              ),
              field(t('Task Details', '任务说明'), description, lines: 3),
              field(t('Personal Notes', '个人笔记'), notes, lines: 3),
              for (final step in steps)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(string(step, 'title')),
                  trailing: IconButton(
                    tooltip: t('Remove Step', '移除步骤'),
                    icon: const Mark(Glyph.close, size: 15),
                    onPressed: () => setState(() => steps.remove(step)),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: stepTitle,
                      decoration: InputDecoration(
                        labelText: t('New Step', '新步骤'),
                      ),
                      onSubmitted: (_) => addStep(),
                    ),
                  ),
                  IconButton(
                    onPressed: addStep,
                    tooltip: t('Add Step', '添加步骤'),
                    icon: const Mark(Glyph.plus, size: 16),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Cancel', '取消')),
        ),
        FilledButton(onPressed: submit, child: Text(t('Save', '保存'))),
      ],
    );
  }
}
