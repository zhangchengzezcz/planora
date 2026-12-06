import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/writing_process.dart';
import 'package:planora/writing_process_storyboard.dart';

void main() {
  test('evenVideoDimensions rounds odd sizes to capped even bounds', () {
    final scaled = evenVideoDimensions(2880, 1800, 1920);
    expect(scaled.$1, 1920);
    expect(scaled.$2, 1200);
    expect(scaled.$1.isEven, isTrue);
    expect(scaled.$2.isEven, isTrue);

    final odd = evenVideoDimensions(1441, 901, 1920);
    expect(odd.$1.isEven, isTrue);
    expect(odd.$2.isEven, isTrue);
    expect(odd.$1 >= 64, isTrue);
    expect(odd.$2 >= 64, isTrue);

    final hd720 = evenVideoDimensions(2560, 1440, 1280);
    expect(hd720.$1, 1280);
    expect(hd720.$2, 720);
  });

  test('computeWritingInterruptions detects pauses and ignores steady cadence', () {
    final base = DateTime(2026, 12, 3, 18, 0);
    final steady = [
      base,
      base.add(const Duration(seconds: 60)),
      base.add(const Duration(seconds: 120)),
    ];
    final noBreaks = computeWritingInterruptions(steady, 60);
    expect(noBreaks.count, 0);
    expect(noBreaks.totalBreakSeconds, 0);

    final withBreak = [
      base,
      base.add(const Duration(seconds: 60)),
      base.add(const Duration(seconds: 420)),
    ];
    final summary = computeWritingInterruptions(withBreak, 60);
    expect(summary.count, 1);
    expect(summary.totalBreakSeconds, 300);
  });

  test('WritingProcessStore persists projects and mutates frame selection', () async {
    final tmp = await Directory.systemTemp.createTemp('planora_writing_test_');
    addTearDown(() => tmp.delete(recursive: true));

    final store = WritingProcessStore(tmp);
    final now = DateTime(2026, 12, 3, 18, 0);
    final project = WritingProject(
      id: 'proj-1',
      title: 'IB EE Chemistry',
      linkedTaskTitle: 'Extended Essay Draft',
      createdAt: now,
      updatedAt: now,
      intervalSeconds: 45, // clamps to 30 or 60
      totalActiveSeconds: 600,
      frames: [
        WritingFrame(
          id: 'f1',
          fileName: 'frame-1.jpg',
          capturedAt: now,
          width: 1920,
          height: 1080,
          byteSize: 2048,
          isIncluded: true,
          note: 'Outline',
        ),
        WritingFrame(
          id: 'f2',
          fileName: 'frame-2.jpg',
          capturedAt: now.add(const Duration(minutes: 1)),
          width: 1920,
          height: 1080,
          byteSize: 3072,
          isIncluded: false,
          note: 'Literature',
        ),
      ],
    );

    expect(kWritingProcessIntervals.contains(project.intervalSeconds), isTrue);
    await store.saveProject(project);
    await store.frameFile(project.id, 'frame-2.jpg').writeAsBytes([1, 2, 3]);

    final loaded = await store.loadProjects();
    expect(loaded.length, 1);
    expect(loaded[0].title, 'IB EE Chemistry');
    expect(loaded[0].frames.length, 2);

    expect(WritingProcessStore.invertSelection(project), 2);
    expect(project.frames[0].isIncluded, isFalse);
    expect(project.frames[1].isIncluded, isTrue);

    expect(WritingProcessStore.deselectAllFrames(project), 1);
    expect(project.selectedFrames, isEmpty);

    expect(WritingProcessStore.selectAllFrames(project), 2);
    expect(project.selectedFrames.length, 2);

    project.frames[1].isIncluded = false;
    final removed = await store.removeExcludedFrames(project);
    expect(removed, 1);
    expect(project.frames.length, 1);
    expect(await store.frameFile(project.id, 'frame-2.jpg').exists(), isFalse);
  });

  test('buildMultiPagePdf generates valid multi-page PDF structure', () {
    final rgbPage = Uint8List.fromList(List<int>.filled(8 * 8 * 3, 210));
    final fakeJpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

    final pdfBytes = buildMultiPagePdf([
      PdfPageImage(width: 8, height: 8, rgbBytes: rgbPage),
      PdfPageImage(width: 8, height: 8, jpegBytes: fakeJpg),
    ]);

    final ascii = latin1.decode(pdfBytes, allowInvalid: true);
    expect(ascii.startsWith('%PDF-1.4'), isTrue);
    expect(ascii.contains('/Count 2'), isTrue);
    expect(ascii.contains('/MediaBox [0 0 595 842]'), isTrue);
    expect(ascii.contains('/Filter /FlateDecode'), isTrue);
    expect(ascii.contains('/Filter /DCTDecode'), isTrue);
    expect(ascii.contains('xref'), isTrue);
    expect(ascii.trimRight().endsWith('%%EOF'), isTrue);
    expect(WritingStoryboardLayout.grid2x3.columns, 2);
    expect(WritingStoryboardLayout.grid2x3.rows, 3);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'WritingProcessView renders cleanly in ${brightness.name} mode',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final controller = WritingProcessController(
          Directory('${Directory.systemTemp.path}${Platform.pathSeparator}planora_wp_widget_unused'),
        );
        addTearDown(controller.dispose);
        final now = DateTime(2026, 12, 3, 18, 5);
        final project = WritingProject(
          id: 'proj-widget-${brightness.name}',
          title: 'TOK Essay Process',
          linkedTaskTitle: 'TOK Draft 1',
          createdAt: now,
          updatedAt: now,
          intervalSeconds: 60,
          frames: [
            WritingFrame(
              id: 'f1',
              fileName: 'missing.jpg',
              capturedAt: now,
              width: 1920,
              height: 1080,
              byteSize: 120000,
              isIncluded: true,
              note: 'Thesis statement',
            ),
          ],
        );
        controller.projects.add(project);
        controller.activeProjectId = project.id;

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: brightness,
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xff0675df),
                brightness: brightness,
              ),
            ),
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: WritingProcessView(
                controller: controller,
                activeTasks: const [],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('TOK Essay Process'), findsWidgets);
        expect(find.text('生成 H.265 视频'), findsOneWidget);
        expect(find.text('生成 Storyboard'), findsOneWidget);
        expect(find.text('#01'), findsOneWidget);
        expect(find.text('Thesis statement'), findsOneWidget);
      },
    );
  }

  test('deleting frames preserves deletedTimestamps audit trail and totalCapturedCount', () async {
    final tmp = await Directory.systemTemp.createTemp('planora_wp_audit_');
    addTearDown(() => tmp.delete(recursive: true));
    final controller = WritingProcessController(tmp);
    addTearDown(controller.dispose);

    final base = DateTime(2026, 12, 3, 20, 0);
    final p = WritingProject(
      id: 'proj-audit',
      title: 'EE Audit',
      createdAt: base,
      updatedAt: base,
      intervalSeconds: 60,
      frames: [
        WritingFrame(
          id: 'f1',
          fileName: 'f1.jpg',
          capturedAt: base,
          width: 1920,
          height: 1080,
          byteSize: 1000,
          isIncluded: true,
        ),
        WritingFrame(
          id: 'f2',
          fileName: 'f2.jpg',
          capturedAt: base.add(const Duration(minutes: 1)),
          width: 1920,
          height: 1080,
          byteSize: 1000,
          isIncluded: false,
        ),
        WritingFrame(
          id: 'f3',
          fileName: 'f3.jpg',
          capturedAt: base.add(const Duration(minutes: 2)),
          width: 1920,
          height: 1080,
          byteSize: 1000,
          isIncluded: true,
        ),
      ],
    );
    await controller.store.saveProject(p);
    await controller.initialize();
    expect(controller.projects.single.totalCapturedCount, 3);
    expect(controller.projects.single.excludedTimestamps.length, 1);

    await controller.deleteFrame('proj-audit', 'f2');
    final reloaded = await controller.store.loadProjects();
    expect(reloaded.single.frames.length, 2);
    expect(reloaded.single.deletedTimestamps.length, 1);
    expect(reloaded.single.deletedTimestamps.single, base.add(const Duration(minutes: 1)));
    expect(reloaded.single.totalCapturedCount, 3);
  });

  test('WritingProject preserves input telemetry and legacy compatibility', () {
    final now = DateTime(2026, 12, 4, 18, 0);
    final p = WritingProject(
      id: 'proj-input',
      title: 'Telemetry Check',
      createdAt: now,
      updatedAt: now,
      totalActiveSeconds: 300,
      inputKeyPresses: 1842,
      inputMouseClicks: 316,
      inputMouseScrolls: 84,
      inputMouseDistancePx: 42600,
      inputTrackedSeconds: 300,
      keyboardTelemetryAuthorized: true,
    );
    expect(p.hasInputStats, isTrue);
    final decoded = WritingProject.fromJson(p.toJson());
    expect(decoded.inputKeyPresses, 1842);
    expect(decoded.inputMouseClicks, 316);
    expect(decoded.inputMouseScrolls, 84);
    expect(decoded.inputMouseDistancePx, 42600);
    expect(decoded.inputTrackedSeconds, 300);
    expect(decoded.keyboardTelemetryAuthorized, isTrue);

    final en = decoded.formattedInputStats(chinese: false);
    expect(en.contains('Activity Stats (While Recording):'), isTrue);
    expect(en.contains('Keystrokes 1,842 (~368/min)'), isTrue);
    expect(en.contains('Clicks 316'), isTrue);
    expect(en.contains('Scrolls 84'), isTrue);
    expect(en.contains('Cursor travel 42.6k px'), isTrue);

    final zh = decoded.formattedInputStats(chinese: true);
    expect(zh.contains('工作期间操作统计：'), isTrue);
    expect(zh.contains('键盘敲击 1,842 次（约 368 次/分钟）'), isTrue);
    expect(zh.contains('鼠标点击 316 次'), isTrue);
    expect(zh.contains('滚轮滚动 84 次'), isTrue);
    expect(zh.contains('光标移动 42.6k px'), isTrue);

    final legacy = WritingProject.fromJson({
      'id': 'legacy-1',
      'title': 'Legacy Project',
      'createdAt': now.toUtc().toIso8601String(),
      'updatedAt': now.toUtc().toIso8601String(),
      'intervalSeconds': 60,
      'totalActiveSeconds': 60,
      'frames': [],
    });
    expect(legacy.hasInputStats, isFalse);
    expect(legacy.inputKeyPresses, 0);
    expect(legacy.appUsageSeconds, isEmpty);
    expect(legacy.appUsageTrackingAuthorized, isFalse);

    final withApps = WritingProject(
      id: 'proj-apps',
      title: 'App Usage Essay',
      createdAt: now,
      updatedAt: now,
      totalActiveSeconds: 900,
      appUsageSeconds: const {'Microsoft Word': 600, 'Google Chrome': 300},
      appUsageTrackingAuthorized: true,
    );
    final roundtrippedApps = WritingProject.fromJson(withApps.toJson());
    expect(roundtrippedApps.appUsageTrackingAuthorized, isTrue);
    expect(roundtrippedApps.appUsageSeconds['Microsoft Word'], 600);
    final appSummaryZh = roundtrippedApps.formattedAppUsageSummary(chinese: true);
    expect(appSummaryZh.contains('Microsoft Word'), isTrue);
    expect(appSummaryZh.contains('Google Chrome'), isTrue);
  });
}
