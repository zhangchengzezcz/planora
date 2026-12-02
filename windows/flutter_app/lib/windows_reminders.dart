import 'dart:convert';
import 'dart:io';

import 'task_schedule.dart';
import 'workspace.dart';

class WindowsReminders {
  WindowsReminders(this.db);
  final Workspace db;
  Future<void> _pending = Future<void>.value();

  Future<bool> refresh() {
    if (!Platform.isWindows) return Future.value(false);
    final result = _pending.then((_) => _register());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<bool> _register() async {
    final root = File(Platform.resolvedExecutable).parent;
    final script = File('${root.path}/reminders.ps1');
    if (!await script.exists()) return false;
    final now = DateTime.now();
    final queue = <RecordData>[];
    for (final row in db.tasks) {
      if (!active(row) || row['isCompleted'] == true) continue;
      for (final reminder in taskReminders(row)) {
        final date = reminderDate(row, reminder);
        if (date == null ||
            date.isBefore(now.subtract(const Duration(minutes: 1)))) {
          continue;
        }
        queue.add({
          'id': '${row['id']}:${reminder['id']}:${iso(date)}',
          'at': iso(date),
          'title': string(row, 'title').trim(),
        });
      }
    }
    queue.sort((a, b) => string(a, 'at').compareTo(string(b, 'at')));
    await db.folder.create(recursive: true);
    final output = File('${db.folder.path}/reminder-queue.json');
    final temp = File('${output.path}.${uuid()}.tmp');
    try {
      await temp.writeAsString(
        jsonEncode({'language': db.language, 'reminders': queue}),
        flush: true,
      );
      await temp.rename(output.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    final system = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    final command = '$system/System32/WindowsPowerShell/v1.0/powershell.exe';
    final process = await Process.run(command, [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      script.path,
      '-Mode',
      'Schedule',
      '-DataDirectory',
      db.folder.path,
    ]);
    if (process.exitCode != 0) {
      throw StateError(
        'Windows did not accept the background reminder schedule.',
      );
    }
    return true;
  }
}
