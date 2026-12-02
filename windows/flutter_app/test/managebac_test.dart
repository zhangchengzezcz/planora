import 'package:flutter_test/flutter_test.dart';
import 'package:planora/managebac.dart';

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
}
