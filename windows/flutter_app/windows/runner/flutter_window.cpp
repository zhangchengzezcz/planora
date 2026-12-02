#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <regex>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif

namespace {

void ApplyWindows11Backdrop(HWND hwnd, bool dark) {
  if (!hwnd) return;
  const BOOL dark_value = dark ? TRUE : FALSE;
  DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &dark_value,
                        sizeof(dark_value));
  const DWORD corner = 2;  // DWMWCP_ROUND
  DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                        sizeof(corner));
  const DWORD mica = 2;  // DWMSBT_MAINWINDOW
  DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, &mica, sizeof(mica));
}
constexpr UINT kTrayCallbackMessage = WM_APP + 42;
constexpr UINT kTrayIconId = 1001;
constexpr UINT kMenuOpenMain = 41001;
constexpr UINT kMenuAskAi = 41002;
constexpr UINT kMenuNewTask = 41003;
constexpr UINT kMenuQuit = 41004;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::InstallTrayIcon() {
  if (tray_installed_) return;
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  tray_icon_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_icon_.hWnd = hwnd;
  tray_icon_.uID = kTrayIconId;
  tray_icon_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_icon_.uCallbackMessage = kTrayCallbackMessage;
  tray_icon_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcsncpy_s(tray_icon_.szTip, L"Planora", _TRUNCATE);
  tray_installed_ = Shell_NotifyIconW(NIM_ADD, &tray_icon_) != FALSE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_installed_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
  tray_installed_ = false;
}

void FlutterWindow::RestoreAndFocusWindow(HWND hwnd) {
  ShowWindow(hwnd, IsIconic(hwnd) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayContextMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kMenuOpenMain,
              L"\u6253\u5F00 Planora (Open Planora)");
  AppendMenuW(menu, MF_STRING, kMenuAskAi, L"\u95EE\u95EE AI (Ask AI)");
  AppendMenuW(menu, MF_STRING, kMenuNewTask,
              L"\u65B0\u5EFA\u4EFB\u52A1 (New Task)");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuQuit, L"\u9000\u51FA Planora (Quit)");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  UINT cmd = TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_RETURNCMD, pt.x, pt.y,
                            0, hwnd, nullptr);
  DestroyMenu(menu);

  if (cmd == kMenuQuit) {
    RemoveTrayIcon();
    PostQuitMessage(0);
    return;
  }
  if (!window_channel_) return;
  if (cmd == kMenuOpenMain) {
    RestoreAndFocusWindow(hwnd);
    window_channel_->InvokeMethod(
        "trayAction", std::make_unique<flutter::EncodableValue>("openMain"));
  } else if (cmd == kMenuAskAi) {
    RestoreAndFocusWindow(hwnd);
    window_channel_->InvokeMethod(
        "trayAction", std::make_unique<flutter::EncodableValue>("askAi"));
  } else if (cmd == kMenuNewTask) {
    RestoreAndFocusWindow(hwnd);
    window_channel_->InvokeMethod(
        "trayAction", std::make_unique<flutter::EncodableValue>("newTask"));
  }
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "planora/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HWND hwnd = GetHandle();
    if (call.method_name() == "openSchoolPage") {
      const auto* host = call.arguments()
                             ? std::get_if<std::string>(call.arguments())
                             : nullptr;
      static const std::regex school_host(
          R"([a-z0-9][a-z0-9-]*\.managebac\.(com|cn))");
      if (!host || !std::regex_match(*host, school_host)) {
        result->Error("invalid_school");
        return;
      }
      const auto url = "https://" + *host + "/student/tasks_and_deadlines";
      const auto opened = ShellExecuteA(hwnd, "open", url.c_str(), nullptr,
                                        nullptr, SW_SHOWNORMAL);
      result->Success(
          flutter::EncodableValue(reinterpret_cast<INT_PTR>(opened) > 32));
      return;
    } else if (call.method_name() == "openExternalUrl") {
      const auto* raw_url = call.arguments()
                                ? std::get_if<std::string>(call.arguments())
                                : nullptr;
      if (!raw_url ||
          (raw_url->rfind("https://", 0) != 0 &&
           raw_url->rfind("http://", 0) != 0)) {
        result->Error("invalid_url");
        return;
      }
      const auto opened = ShellExecuteA(hwnd, "open", raw_url->c_str(), nullptr,
                                        nullptr, SW_SHOWNORMAL);
      result->Success(
          flutter::EncodableValue(reinterpret_cast<INT_PTR>(opened) > 32));
      return;
    } else if (call.method_name() == "drag") {
      POINT cursor{};
      GetCursorPos(&cursor);
      ReleaseCapture();
      PostMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION,
                  MAKELPARAM(cursor.x, cursor.y));
    } else if (call.method_name() == "minimize") {
      ShowWindow(hwnd, SW_MINIMIZE);
    } else if (call.method_name() == "maximize") {
      ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
    } else if (call.method_name() == "hideToTray") {
      InstallTrayIcon();
      ShowWindow(hwnd, SW_HIDE);
    } else if (call.method_name() == "showWindow") {
      RestoreAndFocusWindow(hwnd);
    } else if (call.method_name() == "setWindowDarkMode") {
      const auto* val =
          call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      ApplyWindows11Backdrop(hwnd, val ? *val : true);
      result->Success(flutter::EncodableValue(true));
      return;
    } else if (call.method_name() == "setCloseToTray") {
      const auto* val =
          call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      close_to_tray_ = val ? *val : false;
      result->Success(flutter::EncodableValue(close_to_tray_));
      return;
    } else if (call.method_name() == "close") {
      if (close_to_tray_) {
        InstallTrayIcon();
        ShowWindow(hwnd, SW_HIDE);
      } else {
        PostMessage(hwnd, WM_CLOSE, 0, 0);
      }
    } else if (call.method_name() == "quitApp") {
      RemoveTrayIcon();
      PostQuitMessage(0);
    } else if (call.method_name() != "state") {
      result->NotImplemented();
      return;
    }
    result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
  });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  ApplyWindows11Backdrop(GetHandle(), true);
  InstallTrayIcon();

  flutter_controller_->engine()->SetNextFrameCallback(
      [&]() { this->Show(); });
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  Win32Window::OnDestroy();
}

LRESULT FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_CLOSE:
      if (close_to_tray_) {
        InstallTrayIcon();
        ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      break;
    case kTrayCallbackMessage:
      if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
        RestoreAndFocusWindow(hwnd);
        if (window_channel_) {
          window_channel_->InvokeMethod(
              "trayAction",
              std::make_unique<flutter::EncodableValue>("quickPanel"));
        }
        return 0;
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayContextMenu(hwnd);
        return 0;
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
