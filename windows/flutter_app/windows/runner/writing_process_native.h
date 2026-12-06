#ifndef RUNNER_WRITING_PROCESS_NATIVE_H_
#define RUNNER_WRITING_PROCESS_NATIVE_H_

#include <cstdint>
#include <string>
#include <vector>

namespace writing_process {

struct DisplayInfo {
  std::string id;
  std::string name;
  int left = 0;
  int top = 0;
  int width = 0;
  int height = 0;
  bool is_primary = false;
};

struct CaptureResult {
  bool ok = false;
  int width = 0;
  int height = 0;
  int64_t byte_size = 0;
  std::string error;
};

struct VideoEncodeRequest {
  std::vector<std::string> frame_paths;
  std::vector<std::string> captions;
  std::string output_path;
  int max_width = 1920;
  double seconds_per_frame = 1.0;
  bool show_watermark = true;
};

struct VideoEncodeResult {
  bool ok = false;
  std::string output_path;
  std::string codec;
  std::string fallback_reason;
  int frame_count = 0;
  int64_t byte_size = 0;
  double duration_seconds = 0.0;
  std::string error;
};

std::vector<DisplayInfo> ListDisplays();

CaptureResult CaptureFullScreen(const std::string& output_path,
                                const std::string& display_id,
                                int max_width,
                                int quality);

std::vector<uint8_t> EncodeRgbaToJpeg(const std::vector<uint8_t>& rgba_bytes,
                                      int width,
                                      int height,
                                      int quality,
                                      std::string* error_out);

VideoEncodeResult EncodeTimelapseVideo(const VideoEncodeRequest& request);

bool RevealInExplorer(const std::string& file_path);

struct InputTelemetryDelta {
  int64_t key_presses = 0;
  int64_t mouse_clicks = 0;
  int64_t mouse_scrolls = 0;
  int64_t mouse_distance_px = 0;
  bool active = false;
};

bool StartInputTelemetry();
InputTelemetryDelta TakeInputTelemetryDelta();
InputTelemetryDelta StopInputTelemetry();
std::string GetForegroundAppName();

}  // namespace writing_process

#endif  // RUNNER_WRITING_PROCESS_NATIVE_H_
