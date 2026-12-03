#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <atomic>
#include <memory>
#include <mutex>
#include <vector>

#include "win32_window.h"
#include "writing_process_native.h"

// A window that hosts the Flutter desktop view and optional Win32 system tray.
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void InstallTrayIcon();
  void RemoveTrayIcon();
  void ShowTrayContextMenu(HWND hwnd);
  void RestoreAndFocusWindow(HWND hwnd);

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  NOTIFYICONDATAW tray_icon_{};
  bool tray_installed_ = false;
  bool close_to_tray_ = false;
  UINT activate_message_ = 0;

  struct PendingVideoResult {
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> callback;
    writing_process::VideoEncodeResult result;
  };
  struct VideoResultQueue {
    std::mutex mutex;
    bool alive = true;
    std::vector<PendingVideoResult> items;
  };
  std::shared_ptr<VideoResultQueue> video_queue_ =
      std::make_shared<VideoResultQueue>();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
