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
    expect(ascii.contains('/Filter /FlateDecode'), isTrue);
    expect(ascii.contains('/Filter /DCTDecode'), isTrue);
    expect(ascii.contains('xref'), isTrue);
    expect(ascii.trimRight().endsWith('%%EOF'), isTrue);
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
}
