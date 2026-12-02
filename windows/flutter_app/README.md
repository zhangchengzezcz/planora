# Planora for Windows (Flutter)

Planora's Windows 11 desktop app uses the Flutter engine and a Win32 runner,
not a browser shell. The macOS app is the visual reference. The Windows runner
uses a custom title bar with standard window actions. The glass surface uses
a bounded scene capture and a refraction shader, inspired by FlClash's
capture-and-render approach. Icons are independent vector glyphs, not Apple's
SF Symbols; neither the glyphs nor the glass are pixel-identical to macOS.

## Build and test

On Windows, install Flutter 3.50.1, Visual Studio with Desktop development
with C++, and put `nuget.exe` on PATH. Flutter also needs Windows Developer
Mode or an elevated terminal for plugin symlinks. Build from a short path
such as `C:\\Planora` to avoid MSBuild's 260-character path limit.

```powershell
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build windows --release
```

The installer uses Inno Setup. See [packaging](packaging/) for the installer
definition and the isolated Windows smoke test.

The Windows UI language selects Simplified Chinese or English on first launch;
users can override it in settings. Apple task and course data can be moved
using a Planora JSON v9 backup. Finite task series can be edited by occurrence
or scope. The installer includes Windows scheduled notifications; if registration
fails, reminders fall back to the running app. Local model inference is excluded.
The automated AI tests do not contact an external provider.

Choose **Settings > ManageBac > Sign In and Sync** and enter your school's
ManageBac domain. Complete your school's sign-in in the Planora window, then
choose **Sync Student Tasks**. This uses Microsoft Edge WebView2 Runtime, not a
browser extension or your external browser. The session stays in the local
WebView2 profile; Planora does not read or export passwords or cookies.
Opening the site alone does not count as a sync. Planora reports the number of
task lists read and only reports zero tasks if all three lists are recognized.
It automatically reads up to 48 teacher-instruction pages per run.
School-specific SSO has not been verified with an authorized account. This is
not continuous sync and does not yet sync courses, messages, timetable or
attendance online.

To verify the embedded runtime without school data, build with
`--target test_driver/managebac_webview_probe.dart` and run the resulting
executable with `PLANORA_QA_DATA` set to an empty temporary folder. A passing
`webview-probe.json` confirms WebView2 executed the packaged parser and returned
the expected synthetic teacher description. Rebuild the normal target before
packaging the app.
