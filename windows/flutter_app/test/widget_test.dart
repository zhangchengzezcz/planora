import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/glyphs.dart';
import 'package:planora/main.dart';
import 'package:planora/workspace.dart';

void main() {
  test('JSON v9 preserves both task instructions fields', () async {
    final root = await Directory.systemTemp.createTemp('planora-flutter-test');
    addTearDown(() => root.delete(recursive: true));
    final db = await Workspace.open(directory: root);
    final task = {
      ...newTask(),
      'title': 'Physics',
      'detail': 'Local details',
      'remoteInstructions': 'Teacher notes',
    };
    await db.updateTask(task);
    await db.merge(Workspace.decodeBackup(db.export()));
    final reopened = await Workspace.open(directory: root);
    expect(reopened.tasks.single['detail'], 'Local details');
    expect(reopened.tasks.single['remoteInstructions'], 'Teacher notes');
    expect(reopened.tasks.single['id'], task['id']);
  });
  testWidgets(
    'Chinese Windows locale selects Chinese labels without an override',
    (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      tester.view.physicalSize = const Size(1180, 790);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = Workspace(Directory.systemTemp, Workspace.emptyBackup(), {
        'theme': 'dark',
        'name': 'Planora QA',
      });
      await tester.pumpWidget(Planora(db));
      await tester.pumpAndSettle();
      expect(find.text('首页'), findsAtLeastNWidgets(1));
      expect(find.text('你好，Planora QA'), findsOneWidget);
      expect(find.text('日历预览'), findsOneWidget);
      final shortcutIcon = find.byWidgetPredicate(
        (widget) =>
            widget is Mark && widget.glyph == Glyph.sun && widget.size == 17,
      );
      expect(
        tester.getSize(
          find.descendant(of: shortcutIcon, matching: find.byType(CustomPaint)),
        ),
        const Size.square(17),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Task list and task editor support a narrow desktop window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(820, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = Workspace(Directory.systemTemp, Workspace.emptyBackup(), {
      'language': 'en',
      'theme': 'light',
    });
    await tester.pumpWidget(Planora(db));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks').first);
    await tester.pumpAndSettle();
    expect(find.text('Recently Deleted'), findsOneWidget);
    await tester.tap(find.byTooltip('New Task').first);
    await tester.pumpAndSettle();
    expect(find.text('Manual Priority'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
