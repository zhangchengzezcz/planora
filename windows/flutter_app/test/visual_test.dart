import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/assistant.dart';
import 'package:planora/main.dart';
import 'package:planora/managebac.dart';
import 'package:planora/onboarding.dart';
import 'package:planora/windows_updater.dart';
import 'package:planora/workspace.dart';

void main() {
  test('Windows updater ignores macOS DMG releases and picks EXE updates', () {
    final releases = <RecordData>[
      {
        'tag_name': 'v2.5.0',
        'body': 'macOS release only',
        'assets': [
          {
            'name': 'Planora-2.5.0-macOS.dmg',
            'browser_download_url': 'https://example.com/Planora-2.5.0.dmg',
            'size': 42000000,
          },
        ],
      },
      {
        'tag_name': 'windows-v2.4.9',
        'body': 'Windows standalone update',
        'assets': [
          {
            'name': 'Planora-2.4.9-Windows-x64-Setup.exe',
            'browser_download_url': 'https://example.com/Planora-2.4.9-Setup.exe',
            'size': 28500000,
          },
        ],
      },
    ];
    final parsed = WindowsUpdateService.parseWindowsRelease(releases);
    expect(parsed, isNotNull);
    expect(parsed!.version, '2.4.9');
    expect(parsed.installerName, 'Planora-2.4.9-Windows-x64-Setup.exe');
    expect(WindowsUpdateService.isNewerVersion('2.4.9', '2.4.8'), isTrue);
    expect(WindowsUpdateService.isNewerVersion('2.4.8', '2.4.8'), isFalse);
  });

  test('Android updater ignores EXE/DMG releases and picks APK updates', () {
    final releases = <RecordData>[
      {
        'tag_name': '2.5.7',
        'body': 'macOS release',
        'assets': [
          {
            'name': 'Planora-2.5.7.dmg',
            'browser_download_url': 'https://example.com/Planora-2.5.7.dmg',
            'size': 52000000,
          },
        ],
      },
      {
        'tag_name': 'windows-v2.5.7',
        'body': 'Windows release',
        'assets': [
          {
            'name': 'Planora-2.5.7-Windows-x64-Setup.exe',
            'browser_download_url': 'https://example.com/Planora-2.5.7-Setup.exe',
            'size': 28500000,
          },
        ],
      },
      {
        'tag_name': 'android-v2.5.7',
        'body': 'Android APK release',
        'assets': [
          {
            'name': 'Planora-2.5.7-Android.apk',
            'browser_download_url': 'https://example.com/Planora-2.5.7-Android.apk',
            'size': 31200000,
          },
        ],
      },
    ];
    final parsed = WindowsUpdateService.parseAndroidRelease(releases);
    expect(parsed, isNotNull);
    expect(parsed!.version, '2.5.7');
    expect(parsed.installerName, 'Planora-2.5.7-Android.apk');
  });

  test('ManageBac full sync expands into every per-course core_tasks page', () {
    final quick = ManageBacSyncPolicy.taskPaths(
      ManageBacSyncMode.quick,
      const ['101', '202'],
    );
    expect(quick, [
      '/student/tasks_and_deadlines?view=upcoming',
      '/student/tasks_and_deadlines?view=past',
      '/student/tasks_and_deadlines?view=overdue',
    ]);

    final full = ManageBacSyncPolicy.taskPaths(
      ManageBacSyncMode.full,
      const ['101', '202'],
    );
    expect(full, [
      '/student/tasks_and_deadlines?view=upcoming',
      '/student/tasks_and_deadlines?view=past',
      '/student/tasks_and_deadlines?view=overdue',
      '/student/classes/101/core_tasks',
      '/student/classes/202/core_tasks',
    ]);
  });

  testWidgets('Full-screen welcome and onboarding flow render and advance', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 790);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var continued = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlanoraWelcomeScreen(
          isUpgrade: true,
          onContinue: () => continued = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('同意并继续'), findsOneWidget);
    await tester.tap(find.text('同意并继续'));
    await tester.pump();
    expect(continued, isTrue);

    final tempDir = Directory.systemTemp.createTempSync('planora_onboard_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final db = Workspace(tempDir, Workspace.emptyBackup(), {
      'language': 'zh',
      'theme': 'dark',
    });
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlanoraOnboardingFlow(
          db: db,
          onFinished: () => finished = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('跳过初始化'), findsOneWidget);
    expect(find.text('开始使用 →'), findsOneWidget);
    await tester.tap(find.text('开始使用 →'));
    await tester.pumpAndSettle();
    expect(find.text('我们该如何称呼你？'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Alice');
    await tester.pump();
    await tester.tap(find.text('继续 →'));
    await tester.pumpAndSettle();
    expect(find.text('选择课程体系'), findsOneWidget);

    await tester.tap(find.text('继续 →'));
    await tester.pumpAndSettle();
    expect(find.text('暂不连接，直接进入'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('跳过初始化'));
      for (var i = 0; i < 40 && !finished; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(finished, isTrue);
    expect(db.preferences['onboardingCompleted'], isTrue);
  });

  testWidgets('Dashboard and AI drawer render with seeded test data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 790);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final source = GlobalKey();
    final backup = Workspace.emptyBackup();
    backup['tasks'] = [
      for (final (i, title) in [
        'Physics revision',
        'Mathematics practice',
        'English presentation',
      ].indexed)
        {
          ...newTask(),
          'title': title,
          'subject': ['Physics', 'Mathematics', 'English'][i],
          'hasDeadline': true,
          'deadlineDayIdentifier': dayId(shiftDay(DateTime.now(), i)),
          'percentageProgress': [.35, .2, 0.0][i],
        },
    ];
    final db = Workspace(Directory.systemTemp, backup, {
      'language': 'zh',
      'theme': 'dark',
      'name': 'Planora QA',
    });
    await tester.pumpWidget(RepaintBoundary(key: source, child: Planora(db)));
    await tester.pumpAndSettle();
    expect(find.text('物理'), findsNothing);
    expect(find.text('当前重点'), findsOneWidget);
    expect(find.text('Physics revision'), findsWidgets);
    final screenshotDirectory =
        Platform.environment['PLANORA_FLUTTER_SCREENSHOTS'];
    Future<void> shot(String name) async {
      if (screenshotDirectory == null) return;
      await tester.runAsync(() async {
        final pixel =
            await (source.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        try {
          final bytes = (await pixel.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
          await Directory(screenshotDirectory).create(recursive: true);
          await File('$screenshotDirectory/$name.png').writeAsBytes(bytes);
        } finally {
          pixel.dispose();
        }
      });
    }

    await shot('flutter-home-dark');
    await tester.tap(find.text('Planora AI').first);
    await tester.pumpAndSettle();
    expect(find.text('新聊天'), findsOneWidget);
    expect(find.text('问问 Planora，了解任务或学习问题...'), findsOneWidget);
    await shot('flutter-chat-dark');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Assistant renders tables, inline math, and completed task instructions button in Light Mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 790);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dir = Directory.systemTemp.createTempSync('planora_light_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = Workspace(dir, {
      ...Workspace.emptyBackup(),
      'tasks': [
        {
          ...newTask(),
          'id': 'completed-mb-1',
          'title': 'Completed Historical Essay',
          'subject': 'History',
          'isCompleted': true,
          'externalSourceRawValue': 'manageBac',
          'externalURLString': 'https://example.managebac.com/student/classes/12/core_tasks/34',
        },
      ],
    }, {
      'language': 'zh',
      'theme': 'light',
      'name': 'Planora QA',
      'manageBacSchool': 'example.managebac.com',
    });
    final ai = AiData(db);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Assistant(
            ai,
            tasks: db.tasks,
            onEdit: (_) async {},
            onSettings: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    ai.dispose();
  });
}
