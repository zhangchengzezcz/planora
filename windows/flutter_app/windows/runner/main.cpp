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
    MessageBoxW(nullptr, L"Close the other Planora window first.\n"
                         L"\u8BF7\u5148\u5173\u95ED\u53E6\u4E00\u4E2A Planora \u7A97\u53E3\u3002",
                L"Planora", MB_OK | MB_ICONINFORMATION);
    return EXIT_FAILURE;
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
