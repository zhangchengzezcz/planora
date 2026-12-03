#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {
class WorkspaceLock {
 public:
  WorkspaceLock() {
    handle_ = CreateMutexW(nullptr, FALSE, L"Local\\Planora.Native.Desktop");
    opened_ = handle_ && GetLastError() != ERROR_ALREADY_EXISTS;
  }
  ~WorkspaceLock() { if (handle_) CloseHandle(handle_); }
  bool opened() const { return opened_; }
 private:
  HANDLE handle_ = nullptr;
  bool opened_ = false;
};
}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  WorkspaceLock lock;
  if (!lock.opened()) {
    const UINT activate_msg =
        RegisterWindowMessageW(L"Planora.Native.Desktop.Activate");
    HWND existing = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Planora");
    if (existing) {
      DWORD pid = 0;
      GetWindowThreadProcessId(existing, &pid);
      if (pid != 0) {
        AllowSetForegroundWindow(pid);
      }
      PostMessageW(existing, activate_msg, 0, 0);
    } else {
      PostMessageW(HWND_BROADCAST, activate_msg, 0, 0);
    }
    return EXIT_SUCCESS;
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(36, 36);
  Win32Window::Size size(1180, 790);
  if (!window.Create(L"Planora", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
