#include "flutter_window.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <regex>
#include <thread>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "writing_process_native.h"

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
  // Extend a 1px top sheet so DWM keeps native drop shadow and rounded
  // corners without leaking a translucent backdrop past the opaque client UI.
  const MARGINS margins{0, 0, 1, 0};
  DwmExtendFrameIntoClientArea(hwnd, &margins);
}
constexpr UINT kTrayCallbackMessage = WM_APP + 42;
constexpr UINT kVideoEncodeDoneMessage = WM_APP + 43;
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
  BringWindowToTop(hwnd);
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

  activate_message_ =
      RegisterWindowMessageW(L"Planora.Native.Desktop.Activate");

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
    } else if (call.method_name() == "listDisplays") {
      auto displays = writing_process::ListDisplays();
      flutter::EncodableList list;
      list.reserve(displays.size());
      for (const auto& d : displays) {
        flutter::EncodableMap entry;
        entry[flutter::EncodableValue("id")] = flutter::EncodableValue(d.id);
        entry[flutter::EncodableValue("name")] = flutter::EncodableValue(d.name);
        entry[flutter::EncodableValue("width")] = flutter::EncodableValue(d.width);
        entry[flutter::EncodableValue("height")] = flutter::EncodableValue(d.height);
        entry[flutter::EncodableValue("isPrimary")] =
            flutter::EncodableValue(d.is_primary);
        list.push_back(flutter::EncodableValue(std::move(entry)));
      }
      result->Success(flutter::EncodableValue(std::move(list)));
      return;
    } else if (call.method_name() == "captureFullScreen") {
      const auto* args =
          call.arguments()
              ? std::get_if<flutter::EncodableMap>(call.arguments())
              : nullptr;
      if (!args) {
        result->Error("invalid_args");
        return;
      }
      auto read_string = [&](const char* key) -> std::string {
        auto it = args->find(flutter::EncodableValue(key));
        if (it == args->end()) return "";
        const auto* s = std::get_if<std::string>(&it->second);
        return s ? *s : "";
      };
      auto read_int = [&](const char* key, int fallback) -> int {
        auto it = args->find(flutter::EncodableValue(key));
        if (it == args->end()) return fallback;
        if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
        if (const auto* v = std::get_if<int64_t>(&it->second)) {
          return static_cast<int>(*v);
        }
        return fallback;
      };

      std::string output_path = read_string("outputPath");
      if (output_path.empty()) {
        result->Error("invalid_output_path");
        return;
      }
      auto cap = writing_process::CaptureFullScreen(
          output_path, read_string("displayId"), read_int("maxWidth", 1920),
          read_int("quality", 82));
      flutter::EncodableMap reply;
      reply[flutter::EncodableValue("ok")] = flutter::EncodableValue(cap.ok);
      reply[flutter::EncodableValue("width")] =
          flutter::EncodableValue(cap.width);
      reply[flutter::EncodableValue("height")] =
          flutter::EncodableValue(cap.height);
      reply[flutter::EncodableValue("byteSize")] =
          flutter::EncodableValue(cap.byte_size);
      if (!cap.error.empty()) {
        reply[flutter::EncodableValue("error")] =
            flutter::EncodableValue(cap.error);
      }
      result->Success(flutter::EncodableValue(std::move(reply)));
      return;
    } else if (call.method_name() == "encodeRgbaToJpeg") {
      const auto* args =
          call.arguments()
              ? std::get_if<flutter::EncodableMap>(call.arguments())
              : nullptr;
      if (!args) {
        result->Error("invalid_args");
        return;
      }
      auto it_bytes = args->find(flutter::EncodableValue("bytes"));
      auto it_w = args->find(flutter::EncodableValue("width"));
      auto it_h = args->find(flutter::EncodableValue("height"));
      if (it_bytes == args->end() || it_w == args->end() || it_h == args->end()) {
        result->Error("invalid_args");
        return;
      }
      const auto* bytes = std::get_if<std::vector<uint8_t>>(&it_bytes->second);
      int w = std::get_if<int32_t>(&it_w->second) ? *std::get_if<int32_t>(&it_w->second) : 0;
      int h = std::get_if<int32_t>(&it_h->second) ? *std::get_if<int32_t>(&it_h->second) : 0;
      int quality = 88;
      auto it_q = args->find(flutter::EncodableValue("quality"));
      if (it_q != args->end() && std::get_if<int32_t>(&it_q->second)) {
        quality = *std::get_if<int32_t>(&it_q->second);
      }
      if (!bytes || w <= 0 || h <= 0) {
        result->Error("invalid_image");
        return;
      }
      std::string err;
      auto jpg = writing_process::EncodeRgbaToJpeg(*bytes, w, h, quality, &err);
      if (jpg.empty()) {
        result->Error("jpeg_encode_failed", err);
        return;
      }
      result->Success(flutter::EncodableValue(std::move(jpg)));
      return;
    } else if (call.method_name() == "encodeTimelapseVideo") {
      const auto* args =
          call.arguments()
              ? std::get_if<flutter::EncodableMap>(call.arguments())
              : nullptr;
      if (!args) {
        result->Error("invalid_args");
        return;
      }
      writing_process::VideoEncodeRequest req;
      if (auto it = args->find(flutter::EncodableValue("framePaths"));
          it != args->end()) {
        if (const auto* list =
                std::get_if<flutter::EncodableList>(&it->second)) {
          for (const auto& item : *list) {
            if (const auto* s = std::get_if<std::string>(&item)) {
              req.frame_paths.push_back(*s);
            }
          }
        }
      }
      if (auto it = args->find(flutter::EncodableValue("captions"));
          it != args->end()) {
        if (const auto* list =
                std::get_if<flutter::EncodableList>(&it->second)) {
          for (const auto& item : *list) {
            if (const auto* s = std::get_if<std::string>(&item)) {
              req.captions.push_back(*s);
            }
          }
        }
      }
      if (auto it = args->find(flutter::EncodableValue("outputPath"));
          it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) {
          req.output_path = *s;
        }
      }
      if (auto it = args->find(flutter::EncodableValue("maxWidth"));
          it != args->end()) {
        if (const auto* v = std::get_if<int32_t>(&it->second)) {
          req.max_width = *v;
        }
      }
      if (auto it = args->find(flutter::EncodableValue("secondsPerFrame"));
          it != args->end()) {
        if (const auto* v = std::get_if<double>(&it->second)) {
          req.seconds_per_frame = *v;
        }
      }
      if (auto it = args->find(flutter::EncodableValue("showWatermark"));
          it != args->end()) {
        if (const auto* v = std::get_if<bool>(&it->second)) {
          req.show_watermark = *v;
        }
      }
      if (req.frame_paths.empty() || req.output_path.empty()) {
        result->Error("invalid_args");
        return;
      }

      auto queue = video_queue_;
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_cb =
          std::move(result);
      std::thread([hwnd, queue, req = std::move(req),
                   cb = std::move(shared_cb)]() mutable {
        auto encoded = writing_process::EncodeTimelapseVideo(req);
        {
          std::lock_guard<std::mutex> lock(queue->mutex);
          if (!queue->alive) return;
          queue->items.push_back(PendingVideoResult{std::move(cb), std::move(encoded)});
        }
        PostMessage(hwnd, kVideoEncodeDoneMessage, 0, 0);
      }).detach();
      return;
    } else if (call.method_name() == "startInputTracking") {
      result->Success(
          flutter::EncodableValue(writing_process::StartInputTelemetry()));
      return;
    } else if (call.method_name() == "takeInputTrackingStats") {
      auto d = writing_process::TakeInputTelemetryDelta();
      flutter::EncodableMap reply;
      reply[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
      reply[flutter::EncodableValue("active")] = flutter::EncodableValue(d.active);
      reply[flutter::EncodableValue("keyPresses")] =
          flutter::EncodableValue(d.key_presses);
      reply[flutter::EncodableValue("mouseClicks")] =
          flutter::EncodableValue(d.mouse_clicks);
      reply[flutter::EncodableValue("mouseScrolls")] =
          flutter::EncodableValue(d.mouse_scrolls);
      reply[flutter::EncodableValue("mouseDistancePx")] =
          flutter::EncodableValue(d.mouse_distance_px);
      reply[flutter::EncodableValue("foregroundApp")] =
          flutter::EncodableValue(writing_process::GetForegroundAppName());
      result->Success(flutter::EncodableValue(std::move(reply)));
      return;
    } else if (call.method_name() == "getForegroundApp") {
      result->Success(
          flutter::EncodableValue(writing_process::GetForegroundAppName()));
      return;
    } else if (call.method_name() == "stopInputTracking") {
      auto d = writing_process::StopInputTelemetry();
      flutter::EncodableMap reply;
      reply[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
      reply[flutter::EncodableValue("active")] = flutter::EncodableValue(false);
      reply[flutter::EncodableValue("keyPresses")] =
          flutter::EncodableValue(d.key_presses);
      reply[flutter::EncodableValue("mouseClicks")] =
          flutter::EncodableValue(d.mouse_clicks);
      reply[flutter::EncodableValue("mouseScrolls")] =
          flutter::EncodableValue(d.mouse_scrolls);
      reply[flutter::EncodableValue("mouseDistancePx")] =
          flutter::EncodableValue(d.mouse_distance_px);
      result->Success(flutter::EncodableValue(std::move(reply)));
      return;
    } else if (call.method_name() == "revealInExplorer") {
      const auto* raw_path = call.arguments()
                                 ? std::get_if<std::string>(call.arguments())
                                 : nullptr;
      if (!raw_path || raw_path->empty()) {
        result->Error("invalid_path");
        return;
      }
      result->Success(flutter::EncodableValue(
          writing_process::RevealInExplorer(*raw_path)));
      return;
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
  writing_process::StopInputTelemetry();
  if (video_queue_) {
    std::lock_guard<std::mutex> lock(video_queue_->mutex);
    video_queue_->alive = false;
    video_queue_->items.clear();
  }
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

  if (activate_message_ != 0 && message == activate_message_) {
    RestoreAndFocusWindow(hwnd);
    if (window_channel_) {
      window_channel_->InvokeMethod(
          "trayAction", std::make_unique<flutter::EncodableValue>("openMain"));
    }
    return 0;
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
              std::make_unique<flutter::EncodableValue>("openMain"));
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
    case kVideoEncodeDoneMessage: {
      std::vector<PendingVideoResult> completed;
      if (video_queue_) {
        std::lock_guard<std::mutex> lock(video_queue_->mutex);
        completed.swap(video_queue_->items);
      }
      for (auto& item : completed) {
        if (!item.callback) continue;
        const auto& r = item.result;
        if (r.ok) {
          flutter::EncodableMap reply;
          reply[flutter::EncodableValue("ok")] = flutter::EncodableValue(true);
          reply[flutter::EncodableValue("outputPath")] =
              flutter::EncodableValue(r.output_path);
          reply[flutter::EncodableValue("codec")] =
              flutter::EncodableValue(r.codec);
          reply[flutter::EncodableValue("fallbackReason")] =
              flutter::EncodableValue(r.fallback_reason);
          reply[flutter::EncodableValue("frameCount")] =
              flutter::EncodableValue(r.frame_count);
          reply[flutter::EncodableValue("byteSize")] =
              flutter::EncodableValue(r.byte_size);
          reply[flutter::EncodableValue("durationSeconds")] =
              flutter::EncodableValue(r.duration_seconds);
          item.callback->Success(flutter::EncodableValue(std::move(reply)));
        } else {
          item.callback->Error("video_encode_failed", r.error);
        }
      }
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
