import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planora/managebac.dart';
import 'package:planora/planora_widgets.dart';
import 'package:planora/workspace.dart';

const school = 'example.managebac.com';
const task = {
  'url': 'https://example.managebac.com/student/classes/12/core_tasks/34',
  'title': 'Physics revision',
  'instructions': 'Read chapter 6.\nAnswer questions 1 and 2.',
};

void main() {
  test('only opens official school HTTPS pages', () {
    expect(
      manageBacStudentPage(' https://$school/student/home ')?.toString(),
      'https://$school/student/tasks_and_deadlines',
    );
    expect(
      manageBacStudentPage('school.managebac.cn')?.host,
      'school.managebac.cn',
    );
    for (final address in [
      'http://$school',
      'https://$school:4430',
      'https://$school.evil.test',
      'https://student@$school',
      'signin.managebac.com',
    ]) {
      expect(manageBacStudentPage(address), isNull, reason: address);
    }
  });

  test('empty results require all three verified views', () {
    final payload = {
      'version': 2,
      'host': school,
      'views': ['upcoming'],
      'tasks': [],
    };
    expect(() => validateManageBac(payload, school), throwsFormatException);
    payload['views'] = ['upcoming', 'overdue', 'past'];
    expect(validateManageBac(payload, school).tasks, isEmpty);
    expect(
      () => validateManageBac(payload, 'other.managebac.com'),
      throwsFormatException,
    );
    payload.remove('version');
    expect(() => validateManageBac(payload, school), throwsFormatException);
  });

  test('accepts a school task with literal teacher instructions', () {
    final report = validateManageBac({
      'version': 2,
      'host': school,
      'views': ['upcoming'],
      'tasks': [task],
    }, school);
    expect(report.viewsRead, 1);
    expect(report.tasks.single['remoteInstructions'], task['instructions']);
  });

  test('ignores transient WebView2 abort/cancel errors during redirects', () {
    for (final (typeName, desc) in [
      ('WebResourceErrorType.CANCELLED', ''),
      ('WebResourceErrorType.UNKNOWN', 'ERR_ABORTED'),
      ('OPERATION_CANCELED', 'Operation was canceled'),
      ('CONNECTION_ABORTED', 'The connection was aborted'),
      ('UNKNOWN', 'frame_load_interrupted'),
    ]) {
      expect(
        isIgnorableWebViewError(errorTypeName: typeName, description: desc),
        isTrue,
        reason: '$typeName / $desc',
      );
    }

    for (final (typeName, desc) in [
      ('WebResourceErrorType.HOST_LOOKUP', 'Name not resolved'),
      ('WebResourceErrorType.TIMEOUT', 'Timed out waiting for response'),
    ]) {
      expect(
        isIgnorableWebViewError(errorTypeName: typeName, description: desc),
        isFalse,
        reason: '$typeName / $desc',
      );
    }
  });

  test('allows SSO navigations interactively and locks scraping to ManageBac', () {
    expect(
      shouldAllowManageBacNavigation(
        uri: Uri.parse('https://thirdparty.example/widget'),
        isForMainFrame: false,
        interactiveAuth: false,
      ),
      isTrue,
    );
    for (final sso in [
      Uri.parse('https://login.microsoftonline.com/common/oauth2/authorize'),
      Uri.parse('about:blank'),
      Uri.parse('javascript:void(0)'),
    ]) {
      expect(
        shouldAllowManageBacNavigation(
          uri: sso,
          isForMainFrame: true,
          interactiveAuth: true,
        ),
        isTrue,
        reason: sso.toString(),
      );
    }
    expect(
      shouldAllowManageBacNavigation(
        uri: Uri.parse('https://evil.example/phish'),
        isForMainFrame: true,
        interactiveAuth: false,
      ),
      isFalse,
    );
    expect(
      shouldAllowManageBacNavigation(
        uri: Uri.parse('https://$school/student/classes/my'),
        isForMainFrame: true,
        interactiveAuth: false,
      ),
      isTrue,
    );
  });

  test(
    'manageBacTaskDetailUrl accepts completed class/global task URLs and selectManageBacInstructionUrls skips completed/past tasks',
    () {
      expect(
        manageBacTaskDetailUrl(
          'https://$school/student/classes/19/tasks/88/',
          school,
        )?.toString(),
        'https://$school/student/classes/19/tasks/88',
      );
      expect(
        manageBacTaskDetailUrl(
          'https://$school/student/tasks/77?tab=desc',
          school,
        )?.toString(),
        'https://$school/student/tasks/77',
      );
      expect(
        manageBacTaskDetailUrl(
          'https://other.managebac.cn/student/tasks/77',
          school,
        ),
        isNull,
      );

      final urls = selectManageBacInstructionUrls(
        [
          {
            'externalURLString': 'https://$school/student/tasks/1',
            'isCompleted': false,
            'remoteStatus': 'upcoming',
            'deadline': '2026-12-10T10:00:00Z',
          },
          {
            'externalURLString': 'https://$school/student/tasks/2',
            'isCompleted': true,
            'remoteStatus': 'completed',
          },
          {
            'externalURLString': 'https://$school/student/tasks/3',
            'isCompleted': false,
            'remoteStatus': 'past',
          },
          {
            'externalURLString': 'https://$school/student/tasks/4',
            'isCompleted': false,
            'remoteStatus': 'upcoming',
            'remoteInstructions': 'Already cached',
          },
          {
            'externalURLString': 'https://$school/student/tasks/5',
            'isCompleted': false,
            'remoteStatus': 'overdue',
            'deadline': '2026-12-01T10:00:00Z',
          },
        ],
        school,
        mode: ManageBacSyncMode.full,
      );
      expect(urls, [
        'https://$school/student/tasks/1',
        'https://$school/student/tasks/5',
      ]);
    },
  );

  test('syncManageBacSnapshot stores messages with stable IDs and preserves read state', () async {
    final tmp = await Directory.systemTemp.createTemp('planora_msg_sync_');
    addTearDown(() => tmp.delete(recursive: true));
    final db = await Workspace.open(directory: tmp);

    await db.syncManageBacSnapshot(
      schoolHost: school,
      courses: const [],
      units: const [],
      tasks: const [],
      messages: const [
        {
          'remoteIdentifier': '9012',
          'title': 'EE Supervisor Meeting',
          'bodyPreview': 'Please bring your outline on Friday.',
          'senderName': 'Dr. Smith',
          'publishedDateText': '2026-12-03T10:00:00.000Z',
          'isUnread': true,
          'detailURL': 'https://$school/student/notifications/9012',
        },
      ],
      syncMode: 'full',
    );

    final firstMessages = records(db.data, 'messages');
    expect(firstMessages.length, 1);
    expect(
      Workspace.messageId(firstMessages.single),
      'managebac:$school:notification:9012',
    );
    expect(db.messageUnread(firstMessages.single), isTrue);

    await db.markMessagesRead(firstMessages);
    expect(db.messageUnread(firstMessages.single), isFalse);

    // Re-syncing keeps local read status even though message gets refreshed.
    await db.syncManageBacSnapshot(
      schoolHost: school,
      courses: const [],
      units: const [],
      tasks: const [],
      messages: const [
        {
          'remoteIdentifier': '9012',
          'title': 'EE Supervisor Meeting',
          'bodyPreview': 'Please bring your outline on Friday.',
          'senderName': 'Dr. Smith',
          'publishedDateText': '2026-12-03T10:00:00.000Z',
          'isUnread': true,
          'detailURL': 'https://$school/student/notifications/9012',
        },
      ],
      syncMode: 'full',
    );
    final resynced = records(db.data, 'messages');
    expect(resynced.length, 1);
    expect(db.messageUnread(resynced.single), isFalse);
  });

  test('AttendanceSummaryData, subjectTint, shortSubjectName and ManageBac badges match macOS rules', () {
    expect(shortSubjectName('HS Chinese PDP2 (Grade 10)'), 'Chinese');
    expect(shortSubjectName('HS GP PDP2 (Grade 10)'), 'Global Perspectives');
    expect(subjectTint('Physics'), const Color(0xFF0D948F));
    expect(subjectTint('Chemistry'), const Color(0xFFDB5E33));

    final summary = AttendanceSummaryData.compute([
      {'remoteIdentifier': 'a', 'attendanceStatus': 'present'},
      {'remoteIdentifier': 'b', 'attendanceStatus': 'late'},
      {'remoteIdentifier': 'c', 'attendanceStatus': 'absent'},
      {'remoteIdentifier': 'd', 'attendanceStatus': 'unrecorded'},
      {'remoteIdentifier': 'a', 'attendanceStatus': 'present'}, // duplicate ignored
    ]);
    expect(summary.present, 1);
    expect(summary.late, 1);
    expect(summary.absent, 1);
    expect(summary.unrecorded, 1);
    expect(summary.rate, closeTo(2 / 3, 0.001));

    const mbTask = {
      'externalSourceRawValue': 'manageBac',
      'remoteStatus': 'completed',
      'remoteGradeText': '7',
      'remoteScoreEarned': 51.0,
      'remoteScorePossible': 52.0,
    };
    expect(isManageBacTask(mbTask), isTrue);
    expect(isManageBacCompleted(mbTask), isTrue);
    expect(manageBacAssessmentSummary(mbTask), '7 · 51 / 52');
  });
}
