import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/main.dart';
import 'package:planora/onboarding.dart';
import 'package:planora/workspace.dart';

void main() {
  for (final brightness in [Brightness.light, Brightness.dark]) {
    for (final liquidGlass in [true, false]) {
      testWidgets(
        'Mobile shell renders iOS-identical 5-tab layout in ${brightness.name} mode (glass=$liquidGlass)',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final db = Workspace(Directory.systemTemp, Workspace.emptyBackup(), {
            'language': 'en',
            'theme': brightness == Brightness.dark ? 'dark' : 'light',
            'liquidGlass': liquidGlass,
            'name': 'Alex',
          });

          await tester.pumpWidget(Planora(db));
          await tester.pumpAndSettle();

          // Bottom 5 tabs match iOS MainAppView: Home, Tasks, +, Courses, AI
          expect(find.text('Home'), findsAtLeastNWidgets(1));
          expect(find.text('Tasks'), findsAtLeastNWidgets(1));
          expect(find.text('Courses'), findsAtLeastNWidgets(1));
          expect(find.text('AI'), findsAtLeastNWidgets(1));
          expect(find.byTooltip('New Task'), findsOneWidget);
          // Switch tabs cleanly without layout overflow
          await tester.tap(find.text('Tasks').last);
          await tester.pumpAndSettle();
          expect(find.text('Tasks'), findsAtLeastNWidgets(2));

          await tester.tap(find.text('Courses').last);
          await tester.pumpAndSettle();
          expect(find.byTooltip('Sync ManageBac'), findsOneWidget);

          await tester.tap(find.text('AI').last);
          await tester.pumpAndSettle();

          // Tapping prominent '+' opens TaskEditor
          await tester.tap(find.byTooltip('New Task'));
          await tester.pumpAndSettle();
          expect(find.text('Manual Priority'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('Narrow 360x780 phone renders Tasks cards and Welcome/Settings without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final backup = {
      'version': 1,
      'tasks': [
        {
          'id': 't-mob-1',
          'title': 'IB Physics Extended Essay Draft & Microgrid Simulation',
          'subject': 'Physics HL',
          'priority': 2,
          'deadline': DateTime.now().add(const Duration(days: 2)).toIso8601String(),
          'plannedDate': DateTime.now().toIso8601String(),
          'percentageProgress': 0.65,
          'isCompleted': false,
          'source': 'managebac',
          'remoteResult': '7 (94%)',
        },
      ],
      'courses': [
        {
          'id': 'c-1',
          'displayName': 'Physics HL',
          'canonicalSubject': 'Physics HL',
          'teacherNames': ['Dr. Chen'],
        },
      ],
      'units': [],
      'assessments': [],
      'schedule': [],
      'attendance': [],
      'messages': [],
    };
    final db = Workspace(Directory.systemTemp, backup, {
      'language': 'en',
      'theme': 'light',
      'liquidGlass': true,
      'name': 'Mitty',
    });

    await tester.pumpWidget(Planora(db));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Tasks card layout replaces crushed desktop multi-column table
    await tester.tap(find.text('Tasks').last);
    await tester.pumpAndSettle();
    expect(find.text('IB Physics Extended Essay Draft & Microgrid Simulation'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Settings modal renders cleanly on 360px phone
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Liquid Glass'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    // Welcome screen fits cleanly on 360x780 without clipping/overflow
    await tester.pumpWidget(
      MaterialApp(
        home: PlanoraWelcomeScreen(
          isUpgrade: false,
          onContinue: () {},
          onDecline: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
