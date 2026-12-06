import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/assistant.dart';
import 'package:planora/glass.dart';
import 'package:planora/local_ai.dart';
import 'package:planora/mac_settings.dart';
import 'package:planora/rainy_glass.dart';
import 'package:planora/workspace.dart';

void main() {
  test('WindowsGpuDetector classifies NVIDIA, AMD, Intel, and Virtual GPUs', () {
    const wmiSample = '''
[
  {"Name":"Microsoft Basic Display Adapter","PNPDeviceID":"ROOT\\\\BASICDISPLAY\\\\0000","AdapterRAM":0,"DriverVersion":"10.0"},
  {"Name":"Intel(R) Arc(TM) Graphics","PNPDeviceID":"PCI\\\\VEN_8086&DEV_7D55","AdapterRAM":2147483648,"DriverVersion":"31.0"},
  {"Name":"AMD Radeon RX 7800 XT","PNPDeviceID":"PCI\\\\VEN_1002&DEV_747E","AdapterRAM":4294967296,"DriverVersion":"24.1"},
  {"Name":"NVIDIA GeForce RTX 4060 Laptop GPU","PNPDeviceID":"PCI\\\\VEN_10DE&DEV_28A0","AdapterRAM":4293918720,"DriverVersion":"32.0"}
]
''';
    final parsed = WindowsGpuDetector.parseWmiJson(wmiSample);
    expect(parsed.length, 4);
    expect(parsed.first.vendor, GpuVendor.nvidia);
    expect(parsed.first.isVirtual, isFalse);
    expect(parsed.last.isVirtual, isTrue);

    final nvReport = WindowsHardwareReport(
      gpus: [parsed.first],
      systemRamBytes: 16 * 1073741824,
      cpuThreads: 16,
    );
    expect(WindowsGpuDetector.recommendedBackend(nvReport), AccelerationBackend.cuda);
    expect(
      WindowsGpuDetector.availableBackends(nvReport),
      containsAll([AccelerationBackend.cuda, AccelerationBackend.vulkan, AccelerationBackend.cpu]),
    );

    final amdGpu = parsed.firstWhere((g) => g.vendor == GpuVendor.amd);
    final amdReport = WindowsHardwareReport(
      gpus: [amdGpu],
      systemRamBytes: 16 * 1073741824,
      cpuThreads: 16,
    );
    expect(WindowsGpuDetector.recommendedBackend(amdReport), AccelerationBackend.vulkan);
    expect(
      WindowsGpuDetector.availableBackends(amdReport),
      contains(AccelerationBackend.rocm),
    );

    final intelGpu = parsed.firstWhere((g) => g.vendor == GpuVendor.intel);
    final intelReport = WindowsHardwareReport(
      gpus: [intelGpu],
      systemRamBytes: 16 * 1073741824,
      cpuThreads: 16,
    );
    expect(WindowsGpuDetector.recommendedBackend(intelReport), AccelerationBackend.vulkan);
    expect(
      WindowsGpuDetector.availableBackends(intelReport),
      contains(AccelerationBackend.sycl),
    );

    final virtualOnly = WindowsHardwareReport(
      gpus: [parsed.last],
      systemRamBytes: 8 * 1073741824,
      cpuThreads: 4,
    );
    expect(WindowsGpuDetector.recommendedBackend(virtualOnly), AccelerationBackend.cpu);

    expect(LocalAiTelemetry.defaultContextTokens, 32768);
    expect(providers['OpenAI']?.$2, 'gpt-6.2-sol');
    expect(providers['Gemini']?.$2, 'gemini-3.8-flash');
    expect(providers['DeepSeek']?.$2, 'deepseek-flash');
    expect(providers['Kimi']?.$2, 'kimi-k3');
    expect(providers['Z.AI / GLM']?.$2, 'glm-5');
    expect(AiData.isOpenAIReasoningModel('gpt-6.2-sol'), isTrue);

    expect(
      FullTasksContextBuilder.shouldIncludeTasks(
        '物理里的动量守恒和能量守恒有什么区别？',
        ContextMode.automatic,
        [{'title': 'Physics Lab', 'subject': '物理'}],
      ),
      isFalse,
    );
    expect(
      FullTasksContextBuilder.shouldIncludeTasks(
        '那第一个具体要做什么？',
        ContextMode.automatic,
        [{'title': 'Physics Lab', 'subject': '物理'}],
        history: [
          {'role': 'user', 'content': '我这周有什么任务？'},
          {'role': 'assistant', 'content': '你有 Physics Lab。'},
        ],
      ),
      isTrue,
    );
  });

  test('hasGgufMagicHeader and sha256File validate binary GGUF headers', () async {
    final dir = await Directory.systemTemp.createTemp('planora_gguf_test_');
    addTearDown(() => dir.delete(recursive: true));

    final good = File('${dir.path}/model.gguf');
    await good.writeAsBytes([0x47, 0x47, 0x55, 0x46, ...List.filled(64, 1)]);
    expect(await WindowsLocalAiManager.hasGgufMagicHeader(good), isTrue);

    final digest = await sha256File(good);
    expect(digest.length, 64);

    final bad = File('${dir.path}/bad.gguf');
    await bad.writeAsBytes(List.filled(64, 0));
    expect(await WindowsLocalAiManager.hasGgufMagicHeader(bad), isFalse);
  });

  test('Workspace mergeWithStrategy handles skip, overwrite, and as_new', () async {
    final dir = await Directory.systemTemp.createTemp('planora_merge_test_');
    addTearDown(() => dir.delete(recursive: true));

    final id1 = uuid();
    final id2 = uuid();
    final db = Workspace(
      dir,
      {
        ...Workspace.emptyBackup(),
        'tasks': [
          {...newTask(), 'id': id1, 'title': 'Original Title', 'importance': 1},
        ],
      },
      {},
    );
    final incoming = {
      ...Workspace.emptyBackup(),
      'tasks': [
        {...newTask(), 'id': id1, 'title': 'Updated Title', 'importance': 2},
        {...newTask(), 'id': id2, 'title': 'Second Task'},
      ],
    };

    await db.mergeWithStrategy(incoming, strategy: 'skip');
    expect(db.tasks.firstWhere((t) => t['id'] == id1)['title'], 'Original Title');
    expect(db.tasks.length, 2);

    await db.mergeWithStrategy(incoming, strategy: 'overwrite');
    expect(db.tasks.firstWhere((t) => t['id'] == id1)['title'], 'Updated Title');

    await db.mergeWithStrategy(incoming, strategy: 'as_new');
    expect(db.tasks.length, 4);

    final breakdown = db.priorityBreakdown(db.tasks.first, DateTime.now(), chinese: false);
    expect(breakdown.any((e) => e.$1 == 'Priority Mode'), isTrue);
  });

  testWidgets('LiquidSegmentedControl, ObsidianSurface & SiriObsidianVeil render cleanly', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                LiquidSegmentedControl<int>(
                  value: selected,
                  values: const [0, 1],
                  label: (v) => v == 0 ? 'Tab A' : 'Tab B',
                  onChanged: (v) => setState(() => selected = v),
                ),
                const SizedBox(
                  height: 80,
                  width: 300,
                  child: ObsidianSurface(child: Center(child: Text('Obsidian'))),
                ),
                const SizedBox(
                  height: 100,
                  width: 300,
                  child: SiriObsidianVeil(child: Center(child: Text('Quick'))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Tab B'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(find.text('Obsidian'), findsOneWidget);
    expect(find.text('Quick'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: LiquidGlassScope(
          enabled: false,
          child: Scaffold(
            body: Column(
              children: [
                LiquidPane(child: Text('FlatPane')),
                LiquidPill(active: true, child: Text('FlatPill')),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('FlatPane'), findsOneWidget);
    expect(find.text('FlatPill'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'MacSettingsDialog, MacAccountMenu, MacHelpMenu & MacProfileView render all tabs cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 790);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = Workspace(Directory.systemTemp, Workspace.emptyBackup(), {
        'language': 'zh',
        'theme': 'dark',
        'name': 'Planora QA',
        'curriculum': 'IB',
      });
      final localAi = WindowsLocalAiManager(db);
      final aiData = AiData(db, localAi: localAi);
      addTearDown(() async {
        await localAi.disposeManager();
        aiData.dispose();
      });

      final host = MacSettingsHost(
        db: db,
        aiData: aiData,
        localAi: localAi,
        savePrefs: (patch) async => db.preferences.addAll(patch),
        onRestoreRecovery: () async {},
        onImportBackup: () async {},
        onExportBackup: () async {},
        onSyncManageBac: () async {},
        onCheckUpdate: () async {},
        onShowWhatsNew: () async {},
        onShowAgreement: ({required bool privacy}) async {},
        accentColorFor: (_, _) => const Color(0xff0675df),
        onChanged: () {},
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  width: 220,
                  child: MacAccountMenu(
                    db: db,
                    onOpenProfile: () {},
                    onOpenSettings: () {},
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: MacHelpMenu(onSelectCategory: (_) {}),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: MacProfileView(host: host, onOpenSettings: () {}),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Help Center'), findsNothing);
      expect(find.text('帮助中心'), findsOneWidget);
      expect(find.text('IB · 学习空间'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('en'), Locale('zh', 'CN')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: Center(child: MacSettingsDialog(host: host)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in [
        '通用',
        '外观',
        '任务',
        '数据',
        'ManageBac',
        'Planora AI',
        '软件更新',
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(find.text('自动检查更新'), findsOneWidget);
      expect(find.text('多线程分段加速'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('LowGradeDetector triggers heavy rain on 1-2 and day-expires auto mode', () {
    final baseline = LowGradeDetector.evaluateUpdate(
      tasks: [
        {'remoteIdentifier': 'hist1', 'subject': 'History', 'remoteGradeText': '2/7', 'remoteScoreEarned': 2, 'remoteScorePossible': 7},
      ],
      previousSignatures: const {},
      hasBaseline: false,
    );
    expect(baseline.detection, isNull);

    final safe = LowGradeDetector.evaluateUpdate(
      tasks: [
        {'remoteIdentifier': 'a1', 'subject': 'Math', 'remoteGradeText': '6/7', 'remoteScoreEarned': 6, 'remoteScorePossible': 7},
        {'remoteIdentifier': 'a2', 'subject': 'Chem', 'remoteGradeText': '88%'},
        {'remoteIdentifier': 'zh1', 'subject': 'HS Chinese PDP2 (Grade 10)', 'remoteGradeText': '5', 'remoteScoreEarned': 3, 'remoteScorePossible': 5},
        {'remoteIdentifier': 'zh2', 'subject': 'HS Chinese PDP2 (Grade 10)', 'remoteScoreEarned': 3, 'remoteScorePossible': 5},
      ],
      previousSignatures: baseline.nextSignatures,
    );
    expect(safe.detection, isNull);

    final staleState = RainyGlassState.fromPreferences({
      'rainyGlassMode': 'auto',
      'rainyAutoDate': RainyGlassState.dayKey(),
      'rainyAutoIntensity': 'moderate',
      'rainyAutoSubject': 'HS Chinese PDP2 (Grade 10)',
      'rainyAutoScore': '5',
    });
    expect(staleState.isActiveToday, isFalse);

    final low4 = LowGradeDetector.evaluateUpdate(
      tasks: [
        {'remoteIdentifier': 'a1', 'subject': 'Math', 'remoteGradeText': '6/7', 'remoteScoreEarned': 6, 'remoteScorePossible': 7},
        {'remoteIdentifier': 'a3', 'subject': 'English', 'remoteGradeText': '4/7', 'remoteScoreEarned': 4, 'remoteScorePossible': 7},
      ],
      previousSignatures: safe.nextSignatures,
      randomPicker: () => RainIntensity.light,
    );
    expect(low4.detection, isNotNull);
    expect(low4.detection!.intensity, RainIntensity.light);
    expect(low4.detection!.subject, 'English');

    final repeated = LowGradeDetector.evaluateUpdate(
      tasks: [
        {'remoteIdentifier': 'a3', 'subject': 'English', 'remoteGradeText': '4/7', 'remoteScoreEarned': 4, 'remoteScorePossible': 7},
      ],
      previousSignatures: low4.nextSignatures,
    );
    expect(repeated.detection, isNull);

    final severe2 = LowGradeDetector.evaluateUpdate(
      tasks: [
        {'remoteIdentifier': 'a4', 'subject': 'Physics', 'remoteGradeText': '2/7', 'remoteScoreEarned': 2, 'remoteScorePossible': 7},
      ],
      previousSignatures: repeated.nextSignatures,
      randomPicker: () => RainIntensity.light,
    );
    expect(severe2.detection!.intensity, RainIntensity.heavy);

    final state = RainyGlassState.fromPreferences({
      'rainyGlassMode': 'auto',
      'rainyAutoDate': RainyGlassState.dayKey(DateTime(2026, 12, 6)),
      'rainyAutoIntensity': 'heavy',
    });
    expect(state.isActiveOn(DateTime(2026, 12, 6)), isTrue);
    expect(state.isActiveOn(DateTime(2026, 12, 7)), isFalse);
  });
}
