import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/assistant.dart';
import 'package:planora/main.dart';
import 'package:planora/task_schedule.dart';
import 'package:planora/workspace.dart';

void main() {
  test(
    'Monthly series preserves local wall time and clamps short months',
    () async {
      final due = DateTime(2028, 1, 31, 16, 45);
      final oneTime = customReminder(DateTime(2028, 1, 30, 10));
      final relative = {
        'id': uuid(),
        'timing': {
          'daysBefore': {'_0': 1},
        },
        'hour': 9,
        'minute': 30,
      };
      final rows = createTaskSeries(
        {
          ...newTask(),
          'title': 'Revision',
          'hasDeadline': true,
          'deadline': iso(due),
          'deadlineDayIdentifier': dayId(due),
          'plannedDayIdentifier': '2028-01-30',
          'reminderData': encodeReminders([oneTime, relative]),
          'subtasks': [
            {'id': uuid(), 'title': 'Check notes'},
          ],
        },
        'monthly',
        3,
      );
      expect(rows.map((row) => row['deadlineDayIdentifier']), [
        '2028-01-31',
        '2028-02-29',
        '2028-03-31',
      ]);
      expect(
        rows.map((row) => row['recurrenceSeriesID']).toSet(),
        hasLength(1),
      );
      expect(rows.map((row) => row['id']).toSet(), hasLength(3));
      expect(
        rows.map((row) => records(row, 'subtasks').single['id']).toSet(),
        hasLength(3),
      );
      expect(rows.map(taskFrequency), everyElement('monthly'));
      expect(DateTime.parse(rows[1]['deadline'] as String).toLocal().hour, 16);
      expect(taskDate(rows[1], 'plannedDate'), DateTime(2028, 2, 28));
      expect(reminderDate(rows.first, oneTime), DateTime(2028, 1, 30, 10));
      expect(taskReminders(rows[1]), hasLength(1));
      expect(reminderDate(rows[1], relative), DateTime(2028, 2, 28, 9, 30));
    },
  );

  test(
    'Read status persists across concurrent saves and updated imports',
    () async {
      final root = await Directory.systemTemp.createTemp('planora-workflows');
      addTearDown(() => root.delete(recursive: true));
      final db = await Workspace.open(directory: root);
      final unread = {
        'remoteIdentifier': 'message-1',
        'isUnread': true,
        'title': 'Lesson',
      };
      final backup = {
        ...Workspace.emptyBackup(),
        'messages': [unread],
      };
      await db.merge(backup);
      expect(db.messageUnread(unread), isTrue);
      await Future.wait([
        db.markMessagesRead([unread]),
        db.updateTask({...newTask(), 'title': 'Revision'}),
      ]);
      await db.merge({
        ...backup,
        'messages': [
          {...unread, 'title': 'Updated lesson'},
        ],
      });
      final reopened = await Workspace.open(directory: root);
      final refreshed = records(reopened.data, 'messages').single;
      expect(refreshed['title'], 'Updated lesson');
      expect(refreshed['isUnread'], isTrue);
      expect(reopened.messageUnread(refreshed), isFalse);
      expect(reopened.tasks.single['title'], 'Revision');
      final restored = await Directory.systemTemp.createTemp(
        'planora-workflows-restore',
      );
      addTearDown(() => restored.delete(recursive: true));
      final restoredDb = await Workspace.open(directory: restored);
      await restoredDb.merge(Workspace.decodeBackup(reopened.export()));
      expect(restoredDb.messageUnread(refreshed), isFalse);
    },
  );

  testWidgets('Messages expose cached original text and bulk local read', (
    tester,
  ) async {
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('planora-message-ui'),
      ))!;
    addTearDown(() => root.delete(recursive: true));
    final backup = Workspace.emptyBackup()
      ..['messages'] = [
        {
          'remoteIdentifier': '1',
          'title': 'School notice',
          'bodyPreview': 'Preview',
          'body': 'Full teacher notice',
          'isUnread': true,
        },
        {'remoteIdentifier': '2', 'title': 'Second notice', 'isUnread': true},
      ];
    final db = Workspace(root, backup, {'language': 'en'});
    await tester.pumpWidget(Planora(db));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('School notice'));
      for (var i = 0; i < 40 && !db.localMessageReadIds.contains('1'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Full teacher notice'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Mark All as Read'));
      for (var i = 0; i < 40 && !db.localMessageReadIds.contains('2'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();
    expect(db.localMessageReadIds, {'1', '2'});
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Mark All as Read'),
          )
          .onPressed,
      isNull,
    );
  });

  test('ReplyParser parses tables with <br>, math, code, lists and quotes', () {
    const sample = '''
> Study Note: review key definitions

| 科目 | 计划<br>时长 | 权重 |
| :--- | :---: | ---: |
| 数学 | 60m<br>错题 | 40% |
| 物理 | 45m | 30% |

\\[
E = mc^2
\\]

- First item
1. Ordered step

```json
{"ok": true}
```
''';
    final blocks = ReplyParser.parse(sample);
    expect(blocks.whereType<BlockquoteBlock>().single.text, contains('Study Note'));
    final table = blocks.whereType<TableBlock>().single.table;
    expect(table.headers, ['科目', '计划\n时长', '权重']);
    expect(table.rows.length, 2);
    expect(table.rows.first[1], '60m\n错题');
    expect(table.alignments, [
      TableAlign.leading,
      TableAlign.center,
      TableAlign.trailing,
    ]);
    expect(blocks.whereType<MathBlock>().single.formula, 'E = mc^2');
    expect(blocks.whereType<BulletListBlock>().single.items, ['First item']);
    expect(blocks.whereType<NumberedListBlock>().single.items, [
      ('1.', 'Ordered step'),
    ]);
    final code = blocks.whereType<CodeBlock>().single;
    expect(code.language, 'json');
    expect(code.text, '{"ok": true}');
  });

  test('WebQueryBuilder and WebSearchService clean and rank relevant results', () {
    final cleaned = WebQueryBuilder.cleanConversationalQuery(
      '请帮我查一下 IB Physics IA uncertainty propagation 吗？',
    );
    expect(cleaned, isNot(contains('请帮我查一下')));
    expect(cleaned, contains('Physics'));

    final ranked = WebSearchService.deduplicateAndRank(
      [
        const WebSource(
          title: 'Sign in required',
          url: 'https://example.com/login',
          snippet: 'Please sign in to continue reading this page.',
          provider: 'Bing',
        ),
        const WebSource(
          title: 'Unrelated topic',
          url: 'https://example.org/cooking',
          snippet: 'How to bake bread in a home oven quickly.',
          provider: 'Bing',
        ),
        const WebSource(
          title: 'Physics Uncertainty Propagation',
          url: 'https://en.wikipedia.org/wiki/Propagation_of_uncertainty',
          snippet:
              'Uncertainty propagation formulas for IB Physics IA experiments.',
          provider: 'Wikipedia',
        ),
      ],
      preferChinese: false,
      query: cleaned,
    );
    expect(ranked.length, 1);
    expect(ranked.first.provider, 'Wikipedia');
  });

  test('FullTasksContextBuilder keeps complete details without truncation', () {
    final longDetail = List.filled(18, 'Detailed rubric step 12345.').join(' ');
    final longTeacher = List.filled(16, 'Read chapter notes carefully.').join(' ');
    final jsonText = FullTasksContextBuilder.build([
      {
        ...newTask(),
        'title': 'IA Draft',
        'subject': 'Physics',
        'detail': longDetail,
        'remoteInstructions': longTeacher,
      },
    ]);
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    final tasks = (decoded['tasks'] as List).cast<Map<String, dynamic>>();
    expect(tasks.single['detail'], longDetail);
    expect(tasks.single['teacherInstructions'], longTeacher);
    expect(tasks.single['detail'].toString().length, greaterThan(220));
  });

  test('AiData updates single-profile model and thinking effort in place', () async {
    final root = await Directory.systemTemp.createTemp('planora_ai_profile_');
    addTearDown(() => root.delete(recursive: true));
    final db = Workspace(root, Workspace.emptyBackup(), {});
    final ai = AiData(db);
    await ai.upsertProfile(
      const AiProfile(
        id: 'ds-1',
        preset: 'DeepSeek',
        name: 'DeepSeek Primary',
        baseUrl: 'https://api.deepseek.com/v1',
        modelName: 'deepseek-chat',
        thinking: 'off',
      ),
    );
    await ai.updateActiveProfileModel('deepseek-reasoner');
    await ai.updateActiveProfileThinking('high');
    expect(ai.profiles().length, 1);
    expect(ai.activeProfile()?.modelName, 'deepseek-reasoner');
    expect(ai.activeProfile()?.thinking, 'high');
    ai.dispose();
  });

  test('Workspace builds task Markdown and roundtrips selected JSON v9 backup', () {
    final task = {
      ...newTask(),
      'title': 'Essay Outline',
      'subject': 'English',
      'deadline': '2026-12-10T10:00:00',
      'detail': 'Write 800-word thesis outline.',
      'remoteInstructions': 'Submit PDF on ManageBac.',
    };
    final md = Workspace.buildTaskMarkdown(task, chinese: true);
    expect(md, contains('# Essay Outline'));
    expect(md, contains('Submit PDF on ManageBac.'));
    expect(md, contains('Write 800-word thesis outline.'));

    final exported = Workspace.exportSelectedBackup([task]);
    final parsed = Workspace.decodeBackup(exported);
    expect(parsed['version'], 9);
    expect(records(parsed, 'tasks').length, 1);
    expect(records(parsed, 'tasks').single['title'], 'Essay Outline');
  });

  test('2.4.9 endpoint query preservation, OpenAI reasoning payload, table escaping, and priorityMode', () async {
    final az = endpoint('https://my-resource.openai.azure.com/openai/deployments/gpt4?api-version=2025-01-01');
    expect(az.path, '/openai/deployments/gpt4/chat/completions');
    expect(az.queryParameters['api-version'], '2025-01-01');

    final bare = endpoint('https://api.openai.com');
    expect(bare.path, '/v1/chat/completions');

    final o3Payload = AiData.buildChatPayload(
      messages: [role('user', 'Hi')],
      model: 'o3-mini',
      preset: 'OpenAI',
      structured: false,
      stream: true,
      effort: 'max',
      deepseek: false,
      isLocalOllama: false,
    );
    expect(o3Payload.containsKey('max_tokens'), isFalse);
    expect(o3Payload.containsKey('temperature'), isFalse);
    expect(o3Payload['max_completion_tokens'], isNonZero);
    expect(o3Payload['reasoning_effort'], 'high');

    final ollamaPayload = AiData.buildChatPayload(
      messages: [role('user', 'Hi')],
      model: 'qwen3:4b',
      preset: 'Ollama',
      structured: false,
      stream: true,
      effort: 'high',
      deepseek: false,
      isLocalOllama: true,
    );
    expect(ollamaPayload['think'], isTrue);

    expect(
      WebQueryBuilder.stripExplicitWebTrigger('/SEARCH IB Math HL').toLowerCase(),
      isNot(contains('/search')),
    );

    final blocks = ReplyParser.parse('''
<thought>hidden reasoning</thought>
````markdown
| ignored |
|---|
````
| Col A | Col B |
| :--- | ---: |
| `a | b` | One<br>Two |
''');
    final table = blocks.whereType<TableBlock>().single.table;
    expect(table.rows.single, ['`a | b`', 'One\nTwo']);
    expect(table.markdown, contains(r'\|'));
    expect(table.markdown, contains('<br>'));

    final root = await Directory.systemTemp.createTemp('planora_priority_mode_');
    addTearDown(() => root.delete(recursive: true));
    final db = Workspace(root, Workspace.emptyBackup(), {'priorityMode': 'manual'});
    expect(db.priority({'importance': 2}, DateTime.now()), 2);
    await db.updateTask({'id': 't1', 'title': 'Drop me'});
    await db.deleteTasksPermanently(['t1']);
    expect(db.tasks, isEmpty);
  });
}
