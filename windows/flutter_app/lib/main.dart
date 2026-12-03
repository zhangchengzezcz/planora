import 'dart:async';
import 'dart:io';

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
import 'managebac_sync.dart';
import 'onboarding.dart';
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
        body: Column(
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
      );
    } else if (_showingOnboarding) {
      rootHome = Scaffold(
        body: Column(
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
      );
    } else {
      rootHome = Desk(db: db, updatePreferences: () => setState(() {}));
    }

    return MaterialApp(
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
  bool selectingTasks = false, homeResultPercent = false;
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
  Color get panel => dark ? const Color(0xff2b2b2b) : const Color(0xfffdfdfd);
  Color get line => dark ? const Color(0xff424244) : const Color(0xffdedee1);
  Color get sidebar => dark ? const Color(0xff242526) : const Color(0xffefeff1);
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

  Future<void> _openSettingsModal({int initialTab = 0}) async {
    change(() {
      showAccountMenu = false;
      showHelpMenu = false;
    });
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => MacSettingsDialog(
        host: _settingsHost,
        initialTab: initialTab,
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
      _bellButton(),
      if (screen == Screen.courses && detail == null)
        glyphButton(
          Glyph.refresh,
          t('Sync ManageBac', '同步 ManageBac'),
          syncSchool,
          size: 16,
        ),
    ];

    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: colors.surface,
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
          Row(
            mainAxisSize: MainAxisSize.min,
            children: compactControls,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 720;
    final noSidebar = hidden && !narrow;
    final fullBleedAssistant = screen == Screen.assistant && detail == null;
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
          body: Column(
            children: [
              if (Platform.isWindows)
                _WindowCaption(
                  obsidian: screen == Screen.assistant && detail == null,
                  onRequestClose: () => unawaited(_handleWindowClose()),
                ),
              Expanded(
                child: Stack(
                  children: [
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
                                  color: fullBleedAssistant && dark
                                      ? const Color(0xff070709)
                                      : colors.surface,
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
            child: Align(
              alignment: compact ? Alignment.center : Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(left: compact ? 0 : 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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
                  ],
                ),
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
      Screen.attendance => scroll(school('attendance')),
      Screen.messages => messages(),
      Screen.assistant => Assistant(
        aiData,
        tasks: pending,
        userName: string(db.preferences, 'name'),
        onSettings: () => unawaited(_openSettingsModal(initialTab: 6)),
        onEdit: edit,
        topRightBell: _bellButton(circular: true),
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

  Widget scroll(Widget widget) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 18, 24, 27),
    child: widget,
  );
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
        .where(
          (r) =>
              r['remoteGradeText'] != null || r['remoteScorePossible'] != null,
        )
        .toList();
    final assessments = records(db.data, 'assessments');
    final resultSubjects = <String>{
      for (final a in assessments)
        if (string(a, 'subject').isNotEmpty) string(a, 'subject'),
      for (final r in remote)
        if (string(r, 'subject').isNotEmpty) string(r, 'subject'),
    }.toList()..sort();
    final filteredAssessments = assessments
        .where(
          (a) =>
              homeResultSubject.isEmpty ||
              string(a, 'subject') == homeResultSubject,
        )
        .take(6)
        .toList();
    final filteredRemote = remote
        .where(
          (r) =>
              homeResultSubject.isEmpty ||
              string(r, 'subject') == homeResultSubject,
        )
        .take(6)
        .toList();
    final attendanceRows = records(db.data, 'attendance');
    final subjects = <String, List<RecordData>>{};
    for (final row in activeRows) {
      final subject = string(row, 'subject');
      if (subject.isNotEmpty) (subjects[subject] ??= []).add(row);
    }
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
      if (remote.isNotEmpty || assessments.isNotEmpty)
        column([
          Row(
            children: [
              Expanded(child: text(t('ManageBac Results', 'ManageBac 成绩概览'), weight: FontWeight.w700)),
              if (resultSubjects.isNotEmpty)
                DropdownButton<String>(
                  value: resultSubjects.contains(homeResultSubject)
                      ? homeResultSubject
                      : '',
                  isDense: true,
                  icon: const Mark(Glyph.down, size: 13),
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: text(t('All Subjects', '全部科目'), size: 12),
                    ),
                    for (final s in resultSubjects)
                      DropdownMenuItem(value: s, child: text(s, size: 12)),
                  ],
                  onChanged: (v) =>
                      change(() => homeResultSubject = v ?? ''),
                ),
              const SizedBox(width: 8),
              LiquidSegmentedControl<bool>(
                value: homeResultPercent,
                values: const [false, true],
                label: (pct) => pct ? '%' : t('Score', '分值'),
                onChanged: (v) => change(() => homeResultPercent = v),
              ),
            ],
          ),
          plate(
            column([
              for (final grade in filteredAssessments)
                Builder(
                  builder: (_) {
                    final e = (grade['earnedScore'] as num?)?.toDouble();
                    final m = (grade['maximumScore'] as num?)?.toDouble();
                    final trail = homeResultPercent && e != null && m != null && m > 0
                        ? '${(e * 100 / m).round()}%'
                        : '${grade['earnedScore'] ?? '—'} / ${grade['maximumScore'] ?? '—'}';
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(string(grade, 'title')),
                      subtitle: Text(string(grade, 'subject')),
                      trailing: Text(trail, style: const TextStyle(fontWeight: FontWeight.w600)),
                    );
                  },
                ),
              for (final row in filteredRemote)
                Builder(
                  builder: (_) {
                    final e = (row['remoteScoreEarned'] as num?)?.toDouble();
                    final m = (row['remoteScorePossible'] as num?)?.toDouble();
                    final trail = homeResultPercent && e != null && m != null && m > 0
                        ? '${(e * 100 / m).round()}%'
                        : string(
                            row,
                            'remoteGradeText',
                            m == null ? '—' : '${e ?? '—'} / $m',
                          );
                    return taskTile(row, trailing: trail);
                  },
                ),
            ]),
          ),
        ]),
      if (attendanceRows.isNotEmpty)
        column([
          text(t('Attendance Summary', '出勤统计'), weight: FontWeight.w700),
          plate(
            Row(
              children: [
                const Mark(Glyph.attendance, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: text(
                    string(attendanceRows.first, 'summary').isNotEmpty
                        ? string(attendanceRows.first, 'summary')
                        : '${attendanceRows.length} ${t("recorded sessions", "条同步出勤记录")}',
                  ),
                ),
                TextButton(
                  onPressed: () => navigate(Screen.attendance),
                  child: Text(t('View All', '查看全部')),
                ),
              ],
            ),
          ),
        ]),
      if (subjects.isNotEmpty)
        column([
          text(t('Learning Progress', '学习进度'), weight: FontWeight.w700),
          plate(
            column([
              for (final item in subjects.entries) ...[
                Row(
                  children: [
                    Expanded(child: text(item.key)),
                    text(
                      '${(100 * item.value.where((r) => r['isCompleted'] == true).length / item.value.length).round()}%',
                    ),
                  ],
                ),
                progress(
                  item.value.where((r) => r['isCompleted'] == true).length /
                      item.value.length,
                ),
              ],
            ], gap: 7),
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
                      string(task, 'subject'),
                      size: 12,
                      color: colors.onSurfaceVariant,
                    ),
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
                  if (db.preferences['showsProgressPercentage'] != false)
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
    final start = month
        ? monday(monthAnchor)
        : shiftDay(monday(today), 7 * monthOrWeek);
    final grouped = <String, List<RecordData>>{};
    for (final row in activeRows) {
      final date = planned(row);
      if (date != null) (grouped[dayId(date)] ??= []).add(row);
    }
    final pick = grouped[dayId(chosen)] ?? [];
    return plate(
      column([
        Row(
          children: [
            Expanded(
              child: text(
                t('Calendar Preview', '日历预览'),
                weight: FontWeight.w700,
              ),
            ),
            LiquidPane(
              child: Row(
                children: [
                  segment(
                    t('Week', '周'),
                    !month,
                    () => change(() {
                      month = false;
                      monthOrWeek = 0;
                    }),
                  ),
                  segment(
                    t('Month', '月'),
                    month,
                    () => change(() {
                      month = true;
                      monthOrWeek = 0;
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            glyphButton(
              Glyph.left,
              t('Previous', '上一页'),
              () => change(() => monthOrWeek--),
            ),
            TextButton(
              onPressed: () => change(() {
                monthOrWeek = 0;
                chosen = today;
              }),
              child: Text(
                month
                    ? dateFormat('yMMMM').format(monthAnchor)
                    : '${dateFormat('MM/dd').format(start)} – ${dateFormat('MM/dd').format(shiftDay(start, 6))}',
              ),
            ),
            glyphButton(
              Glyph.right,
              t('Next', '下一页'),
              () => change(() => monthOrWeek++),
            ),
          ],
        ),
        for (var base = 0; base < (month ? 42 : 7); base += 7)
          Row(
            children: [
              for (var index = base; index < base + 7; index++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final day = shiftDay(start, index);
                      final count = (grouped[dayId(day)] ?? []).length;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Material(
                          color: day == chosen
                              ? colors.primary.withValues(alpha: .16)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            onTap: () => change(() => chosen = day),
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              height: base == 0 ? 54 : 36,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (base == 0)
                                    text(
                                      dateFormat('EEE').format(day),
                                      size: 10,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  text(
                                    '${day.day}',
                                    weight: FontWeight.w700,
                                    color:
                                        month && day.month != monthAnchor.month
                                        ? colors.onSurfaceVariant
                                        : null,
                                  ),
                                  if (count > 0)
                                    Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: colors.primary,
                                        shape: BoxShape.circle,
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
          ),
        if (pick.isNotEmpty)
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final row in pick.take(10))
                SizedBox(
                  width: 148,
                  child: plate(
                    column([
                      text(
                        string(row, 'title'),
                        maxLines: 2,
                        weight: FontWeight.w700,
                      ),
                      text(
                        string(row, 'subject'),
                        size: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ], gap: 5),
                    radius: 10,
                    padding: const EdgeInsets.all(9),
                    tap: () => showTask(row),
                  ),
                ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => navigate(Screen.week),
            child: Text(title(Screen.week)),
          ),
        ),
      ], gap: 9),
      radius: 27,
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LiquidSegmentedControl<int>(
                value: filter,
                values: const [0, 1, 2, 3, 4],
                label: (i) => filterTitles[i],
                onChanged: (i) => change(() => filter = i),
                capture: capture,
              ),
              const SizedBox(width: 4),
              for (var i = 0; i < sourceTitles.length; i++)
                segment(
                  sourceTitles[i],
                  taskSource == i,
                  () => change(() => taskSource = i),
                ),
              if (subjects.isNotEmpty)
                DropdownButton<String>(
                  value: subjects.contains(taskSubjectFilter)
                      ? taskSubjectFilter
                      : '',
                  isDense: true,
                  icon: const Mark(Glyph.down, size: 13),
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: text(t('All Subjects', '全部科目'), size: 12),
                    ),
                    for (final s in subjects)
                      DropdownMenuItem(value: s, child: text(s, size: 12)),
                  ],
                  onChanged: (v) => change(() => taskSubjectFilter = v ?? ''),
                ),
              DropdownButton<String>(
                value: const ['urgency', 'deadline', 'planned', 'created']
                        .contains(sortOrder)
                    ? sortOrder
                    : 'urgency',
                isDense: true,
                icon: const Mark(Glyph.down, size: 13),
                underline: const SizedBox.shrink(),
                items: [
                  DropdownMenuItem(
                    value: 'urgency',
                    child: text(t('Sort: Urgency', '排序：紧迫度'), size: 12),
                  ),
                  DropdownMenuItem(
                    value: 'deadline',
                    child: text(t('Sort: Deadline', '排序：截止日期'), size: 12),
                  ),
                  DropdownMenuItem(
                    value: 'planned',
                    child: text(t('Sort: Planned', '排序：计划日期'), size: 12),
                  ),
                  DropdownMenuItem(
                    value: 'created',
                    child: text(t('Sort: Created', '排序：创建时间'), size: 12),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) prefs({'taskSortOrder': v});
                },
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
          else
            Expanded(
              child: ListView.builder(
                itemCount: rows.length,
                itemExtent: compactDensity ? 31 : 37,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final rowId = string(row, 'id');
                  final isChecked = selectedTaskIds.contains(rowId);
                  final mbCompleted = row['remoteCompleted'] == true ||
                      (row['isCompleted'] == true &&
                          (row['source'] == 'managebac' ||
                              string(row, 'remoteIdentifier').isNotEmpty));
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
                            string(
                              row,
                              'remoteGradeText',
                              row['remoteScorePossible'] == null
                                  ? '—'
                                  : '${row['remoteScoreEarned'] ?? '—'} / ${row['remoteScorePossible']}',
                            ),
                            mbCompleted ? t('Completed', '已完成') : '—',
                            string(row, 'subject', '—'),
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
              if (selected != null && !selectingTasks)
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
  Widget courses() {
    if (selectedCourse != null) {
      final course = selectedCourse!;
      final courseName = string(
        course,
        'displayName',
        string(course, 'canonicalSubject'),
      );
      final units = records(
        db.data,
        'units',
      ).where((r) => r['courseID'] == course['id']).toList();
      final linkedTasks = activeRows
          .where((r) => string(r, 'subject') == courseName)
          .toList();
      return column([
        Row(
          children: [
            TextButton.icon(
              onPressed: () => change(() => selectedCourse = null),
              icon: const Mark(Glyph.left, size: 15),
              label: Text(t('All Courses', '全部课程')),
            ),
          ],
        ),
        text(courseName, size: 22, weight: FontWeight.w700),
        if ((course['teacherNames'] as List? ?? []).isNotEmpty)
          text(
            (course['teacherNames'] as List).whereType<String>().join(' · '),
            color: colors.onSurfaceVariant,
          ),
        if (units.isNotEmpty) ...[
          text(t('Units', '单元'), weight: FontWeight.w700),
          plate(
            column([
              for (final u in units)
                Row(
                  children: [
                    Mark(Glyph.book, size: 15, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(child: text(string(u, 'title'))),
                  ],
                ),
            ], gap: 8),
          ),
        ],
        if (linkedTasks.isNotEmpty) ...[
          text(t('Course Tasks', '课程关联任务'), weight: FontWeight.w700),
          groupCards(linkedTasks),
        ],
      ], gap: 14);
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
        school('schedule')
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
  Widget school(String key) {
    final rows = records(db.data, key);
    return column([
      if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.all(30),
          child: Center(
            child: text(
              key == 'attendance'
                  ? t('No Attendance Records', '暂无出勤记录')
                  : t('No Timetable Events', '暂无课表日程'),
            ),
          ),
        ),
      for (final item in rows.take(100))
        plate(
          column([
            text(
              string(
                item,
                'title',
                string(item, 'courseName', string(item, 'status')),
              ),
              weight: FontWeight.w700,
            ),
            text(
              string(
                item,
                'summary',
                string(
                  item,
                  'bodyPreview',
                  string(
                    item,
                    'note',
                    string(
                      item,
                      'periodText',
                      string(item, 'startDateText'),
                    ),
                  ),
                ),
              ),
              color: colors.onSurfaceVariant,
            ),
          ]),
        ),
    ]);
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
                  content: SizedBox(
                    width: 480,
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

class _WindowCaption extends StatefulWidget {
  final bool obsidian;
  final VoidCallback? onRequestClose;
  const _WindowCaption({this.obsidian = false, this.onRequestClose});

  @override
  State<_WindowCaption> createState() => _WindowCaptionState();
}

class _WindowCaptionState extends State<_WindowCaption>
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
    return ColoredBox(
      color: widget.obsidian && dark
          ? const Color(0xff040406)
          : Theme.of(context).colorScheme.surface,
      child: SizedBox(
        height: 26,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => act('drag'),
                onDoubleTap: () => act('maximize'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Image.asset('assets/planora.png', width: 14, height: 14),
                      const SizedBox(width: 6),
                      Text(
                        'Planora',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontSize: 11.5,
                              color: widget.obsidian && dark
                                  ? const Color(0xffededf0)
                                  : null,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            button(Glyph.minimize, tr(context, 'Minimize', '最小化'), 'minimize'),
            button(
              maximized ? Glyph.restore : Glyph.maximize,
              maximized
                  ? tr(context, 'Restore Window', '还原窗口')
                  : tr(context, 'Maximize', '最大化'),
              'maximize',
            ),
            button(Glyph.close, tr(context, 'Close', '关闭'), 'close'),
          ],
        ),
      ),
    );
  }

  Widget button(Glyph icon, String tooltip, String action) => SizedBox(
    width: 40,
    height: 26,
    child: IconButton(
      tooltip: tooltip,
      icon: Mark(icon, size: 13),
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const RoundedRectangleBorder(),
        highlightColor: action == 'close'
            ? Colors.red.withValues(alpha: .25)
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
    return AlertDialog(
      title: Text(
        string(widget.row, 'title').isEmpty
            ? t('New Task', '新建任务')
            : t('Edit Task', '编辑任务'),
      ),
      content: SizedBox(
        width: 555,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field(t('Title', '标题'), title),
              field(t('Subject', '科目'), subject),
              DropdownButtonFormField<String>(
                initialValue: types.containsKey(kind) ? kind : 'custom',
                icon: const Mark(Glyph.down, size: 13),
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
                  icon: const Mark(Glyph.down, size: 13),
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
                icon: const Mark(Glyph.down, size: 13),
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
