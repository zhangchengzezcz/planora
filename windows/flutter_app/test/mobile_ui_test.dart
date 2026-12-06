import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/main.dart';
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
}
