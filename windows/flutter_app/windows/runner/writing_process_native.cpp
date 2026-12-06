#include "writing_process_native.h"

#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
#include <shellapi.h>
#include <shlobj.h>

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <codecapi.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <memory>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace writing_process {
namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                   static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return L"";
  std::wstring out(needed, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), out.data(), needed);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  int needed = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                                   static_cast<int>(wide.size()), nullptr, 0,
                                   nullptr, nullptr);
  if (needed <= 0) return "";
  std::string out(needed, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(),
                      static_cast<int>(wide.size()), out.data(), needed,
                      nullptr, nullptr);
  return out;
}

class GdiplusSession {
 public:
  static bool EnsureStarted() {
    static std::once_flag flag;
    static bool ok = false;
    std::call_once(flag, []() {
      Gdiplus::GdiplusStartupInput input;
      ULONG_PTR token = 0;
      if (Gdiplus::GdiplusStartup(&token, &input, nullptr) == Gdiplus::Ok) {
        ok = true;
      }
    });
    return ok;
  }
};

struct ScopedCom {
  HRESULT hr = E_FAIL;
  ScopedCom() {
    hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  }
  ~ScopedCom() {
    if (SUCCEEDED(hr)) {
      CoUninitialize();
    }
  }
  bool ok() const {
    return SUCCEEDED(hr) || hr == RPC_E_CHANGED_MODE;
  }
};

struct ScopedMediaFoundation {
  bool started = false;
  ScopedMediaFoundation() {
    started = SUCCEEDED(MFStartup(MF_VERSION));
  }
  ~ScopedMediaFoundation() {
    if (started) {
      MFShutdown();
    }
  }
};

bool GetImageEncoderClsid(const WCHAR* mime_type, CLSID* clsid_out) {
  UINT count = 0;
  UINT size = 0;
  if (Gdiplus::GetImageEncodersSize(&count, &size) != Gdiplus::Ok || size == 0) {
    return false;
  }
  std::vector<uint8_t> buffer(size);
  auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(buffer.data());
  if (Gdiplus::GetImageEncoders(count, size, codecs) != Gdiplus::Ok) {
    return false;
  }
  for (UINT i = 0; i < count; ++i) {
    if (codecs[i].MimeType && wcscmp(codecs[i].MimeType, mime_type) == 0) {
      *clsid_out = codecs[i].Clsid;
      return true;
    }
  }
  return false;
}

std::pair<int, int> EvenDimensions(int source_w, int source_h, int max_width) {
  int sw = std::max(64, source_w);
  int sh = std::max(64, source_h);
  int cap_w = std::max(64, max_width & ~1);
  int w = sw;
  int h = sh;
  if (sw > cap_w) {
    double ratio = static_cast<double>(cap_w) / static_cast<double>(sw);
    w = cap_w;
    h = static_cast<int>(std::llround(static_cast<double>(sh) * ratio));
  }
  w = std::max(64, w & ~1);
  h = std::max(64, h & ~1);
  return {w, h};
}

BOOL CALLBACK EnumMonitorsCallback(HMONITOR monitor,
                                   HDC /*hdc*/,
                                   LPRECT /*rect*/,
                                   LPARAM lparam) {
  auto* out = reinterpret_cast<std::vector<DisplayInfo>*>(lparam);
  MONITORINFOEXW mi{};
  mi.cbSize = sizeof(mi);
  if (!GetMonitorInfoW(monitor, &mi)) {
    return TRUE;
  }
  DisplayInfo info;
  info.id = WideToUtf8(mi.szDevice);
  info.is_primary = (mi.dwFlags & MONITORINFOF_PRIMARY) != 0;
  info.left = mi.rcMonitor.left;
  info.top = mi.rcMonitor.top;
  info.width = static_cast<int>(mi.rcMonitor.right - mi.rcMonitor.left);
  info.height = static_cast<int>(mi.rcMonitor.bottom - mi.rcMonitor.top);

  std::wstring friendly;
  DISPLAY_DEVICEW dd{};
  dd.cb = sizeof(dd);
  if (EnumDisplayDevicesW(mi.szDevice, 0, &dd, 0) && dd.DeviceString[0] != L'\0') {
    friendly = dd.DeviceString;
  }
  if (friendly.empty()) {
    friendly = info.is_primary
                   ? L"Primary Display"
                   : (L"Display " + std::to_wstring(out->size() + 1));
  } else if (info.is_primary) {
    friendly += L" (Primary)";
  }
  info.name = WideToUtf8(friendly);
  out->push_back(std::move(info));
  return TRUE;
}

void DrawWatermarkPill(Gdiplus::Graphics& graphics,
                       int canvas_w,
                       int canvas_h,
                       const std::wstring& text) {
  if (text.empty()) return;
  float scale = std::max(0.75f, static_cast<float>(canvas_w) / 1920.0f);
  Gdiplus::FontFamily family(L"Segoe UI");
  Gdiplus::Font font(&family, 18.0f * scale, Gdiplus::FontStyleBold,
                     Gdiplus::UnitPixel);
  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentNear);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
  fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);

  Gdiplus::RectF layout(0, 0, static_cast<float>(canvas_w) * 0.85f, 64.0f * scale);
  Gdiplus::RectF measured;
  graphics.MeasureString(text.c_str(), -1, &font, layout, &fmt, &measured);

  float pad_x = 14.0f * scale;
  float pad_y = 8.0f * scale;
  float margin = 22.0f * scale;
  float pill_w = std::min(static_cast<float>(canvas_w) - margin * 2.0f,
                          measured.Width + pad_x * 2.0f);
  float pill_h = measured.Height + pad_y * 2.0f;
  float pill_x = static_cast<float>(canvas_w) - margin - pill_w;
  float pill_y = static_cast<float>(canvas_h) - margin - pill_h;
  float radius = 10.0f * scale;

  Gdiplus::GraphicsPath path;
  float d = radius * 2.0f;
  path.AddArc(pill_x, pill_y, d, d, 180, 90);
  path.AddArc(pill_x + pill_w - d, pill_y, d, d, 270, 90);
  path.AddArc(pill_x + pill_w - d, pill_y + pill_h - d, d, d, 0, 90);
  path.AddArc(pill_x, pill_y + pill_h - d, d, d, 90, 90);
  path.CloseFigure();

  Gdiplus::SolidBrush bg(Gdiplus::Color(180, 0, 0, 0));
  Gdiplus::Pen border(Gdiplus::Color(56, 255, 255, 255), 1.0f * scale);
  graphics.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
  graphics.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
  graphics.FillPath(&bg, &path);
  graphics.DrawPath(&border, &path);

  Gdiplus::SolidBrush white(Gdiplus::Color(255, 255, 255, 255));
  Gdiplus::RectF text_rect(pill_x + pad_x, pill_y, pill_w - pad_x * 2.0f, pill_h);
  graphics.DrawString(text.c_str(), -1, &font, text_rect, &fmt, &white);
}

bool RenderFrameBitmap(const std::wstring& image_path,
                       int target_w,
                       int target_h,
                       const std::wstring& watermark_text,
                       std::unique_ptr<Gdiplus::Bitmap>* out_bitmap,
                       std::string* error_out) {
  auto source = std::make_unique<Gdiplus::Bitmap>(image_path.c_str());
  if (!source || source->GetLastStatus() != Gdiplus::Ok ||
      source->GetWidth() == 0 || source->GetHeight() == 0) {
    if (error_out) {
      *error_out = "Failed to decode frame image: " + WideToUtf8(image_path);
    }
    return false;
  }

  auto canvas = std::make_unique<Gdiplus::Bitmap>(target_w, target_h,
                                                  PixelFormat32bppARGB);
  if (!canvas || canvas->GetLastStatus() != Gdiplus::Ok) {
    if (error_out) *error_out = "Unable to allocate frame canvas bitmap.";
    return false;
  }

  Gdiplus::Graphics g(canvas.get());
  g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
  g.Clear(Gdiplus::Color(255, 18, 19, 23));

  double sw = static_cast<double>(source->GetWidth());
  double sh = static_cast<double>(source->GetHeight());
  double scale = std::min(static_cast<double>(target_w) / sw,
                          static_cast<double>(target_h) / sh);
  float draw_w = static_cast<float>(sw * scale);
  float draw_h = static_cast<float>(sh * scale);
  float draw_x = (static_cast<float>(target_w) - draw_w) * 0.5f;
  float draw_y = (static_cast<float>(target_h) - draw_h) * 0.5f;

  g.DrawImage(source.get(), Gdiplus::RectF(draw_x, draw_y, draw_w, draw_h));
  if (!watermark_text.empty()) {
    DrawWatermarkPill(g, target_w, target_h, watermark_text);
  }

  *out_bitmap = std::move(canvas);
  return true;
}

bool BitmapToNv12(Gdiplus::Bitmap& bitmap,
                  int width,
                  int height,
                  std::vector<uint8_t>* nv12_out) {
  Gdiplus::Rect rect(0, 0, width, height);
  Gdiplus::BitmapData data{};
  if (bitmap.LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat32bppARGB,
                      &data) != Gdiplus::Ok) {
    return false;
  }

  const size_t y_size = static_cast<size_t>(width) * static_cast<size_t>(height);
  const size_t uv_size = y_size / 2;
  nv12_out->assign(y_size + uv_size, 0);

  const uint8_t* src_base = static_cast<const uint8_t*>(data.Scan0);
  const int stride = data.Stride;
  uint8_t* y_plane = nv12_out->data();
  uint8_t* uv_plane = nv12_out->data() + y_size;

  // BT.709 limited-range conversion (top-down row order)
  for (int y = 0; y < height; ++y) {
    const uint8_t* row = src_base + y * stride;
    uint8_t* y_row = y_plane + static_cast<size_t>(y) * width;
    for (int x = 0; x < width; ++x) {
      int b = row[x * 4 + 0];
      int g = row[x * 4 + 1];
      int r = row[x * 4 + 2];
      int luma = 16 + ((47 * r + 157 * g + 16 * b + 128) >> 8);
      y_row[x] = static_cast<uint8_t>(std::max(16, std::min(235, luma)));
    }
  }

  for (int y = 0; y < height; y += 2) {
    const uint8_t* row0 = src_base + y * stride;
    const uint8_t* row1 = src_base + (y + 1) * stride;
    uint8_t* uv_row = uv_plane + static_cast<size_t>(y / 2) * width;
    for (int x = 0; x < width; x += 2) {
      int r = (row0[x * 4 + 2] + row0[(x + 1) * 4 + 2] + row1[x * 4 + 2] +
               row1[(x + 1) * 4 + 2] + 2) >>
              2;
      int g = (row0[x * 4 + 1] + row0[(x + 1) * 4 + 1] + row1[x * 4 + 1] +
               row1[(x + 1) * 4 + 1] + 2) >>
              2;
      int b = (row0[x * 4 + 0] + row0[(x + 1) * 4 + 0] + row1[x * 4 + 0] +
               row1[(x + 1) * 4 + 0] + 2) >>
              2;
      int u = 128 + ((-26 * r - 86 * g + 112 * b + 128) >> 8);
      int v = 128 + ((112 * r - 102 * g - 10 * b + 128) >> 8);
      uv_row[x] = static_cast<uint8_t>(std::max(16, std::min(240, u)));
      uv_row[x + 1] = static_cast<uint8_t>(std::max(16, std::min(240, v)));
    }
  }

  bitmap.UnlockBits(&data);
  return true;
}

template <typename T>
class ComPtr {
 public:
  ComPtr() = default;
  ~ComPtr() { Reset(); }
  ComPtr(const ComPtr&) = delete;
  ComPtr& operator=(const ComPtr&) = delete;

  void Reset() {
    if (ptr_) {
      ptr_->Release();
      ptr_ = nullptr;
    }
  }
  T** operator&() {
    Reset();
    return &ptr_;
  }
  T* get() const { return ptr_; }
  T* operator->() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }

 private:
  T* ptr_ = nullptr;
};

bool HasSyncEncoderMft(const GUID& subtype) {
  MFT_REGISTER_TYPE_INFO output_type{MFMediaType_Video, subtype};
  IMFActivate** activates = nullptr;
  UINT32 count = 0;
  HRESULT hr = MFTEnumEx(
      MFT_CATEGORY_VIDEO_ENCODER,
      MFT_ENUM_FLAG_SYNCMFT | MFT_ENUM_FLAG_LOCALMFT |
          MFT_ENUM_FLAG_SORTANDFILTER,
      nullptr, &output_type, &activates, &count);
  bool found = SUCCEEDED(hr) && count > 0;
  if (activates) {
    for (UINT32 i = 0; i < count; ++i) {
      if (activates[i]) activates[i]->Release();
    }
    CoTaskMemFree(activates);
  }
  return found;
}

std::string FormatHrError(const char* stage, HRESULT hr) {
  std::ostringstream oss;
  oss << stage << " failed (HRESULT=0x" << std::hex << std::uppercase
      << static_cast<unsigned long>(hr) << ")";
  return oss.str();
}

HRESULT StreamWriteWithSinkWriter(const GUID& codec_subtype,
                                  int width,
                                  int height,
                                  UINT32 bitrate,
                                  const VideoEncodeRequest& request,
                                  const std::wstring& output_path,
                                  std::string* error_out) {
  constexpr UINT32 kFpsNum = 5U;
  constexpr UINT32 kFpsDen = 1U;
  constexpr LONGLONG kTick100ns = 2000000LL;  // 0.2s per sample at 5 fps
  const double clamped_spf =
      std::max(0.25, std::min(5.0, request.seconds_per_frame));
  const int repeat_count =
      static_cast<int>(std::max(1LL, std::llround(clamped_spf * 5.0)));

  auto fail_hr = [&](const char* stage, HRESULT code) -> HRESULT {
    if (error_out) *error_out = FormatHrError(stage, code);
    return code;
  };

  ComPtr<IMFAttributes> attrs;
  HRESULT hr = MFCreateAttributes(&attrs, 2);
  if (FAILED(hr)) return fail_hr("MFCreateAttributes", hr);
  // Use reliable in-process software MFTs so missing/buggy GPU drivers never stall.
  attrs->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, FALSE);
  attrs->SetUINT32(MF_SINK_WRITER_DISABLE_THROTTLING, TRUE);

  ComPtr<IMFSinkWriter> writer;
  hr = MFCreateSinkWriterFromURL(output_path.c_str(), nullptr, attrs.get(),
                                 &writer);
  if (FAILED(hr)) return fail_hr("MFCreateSinkWriterFromURL", hr);

  ComPtr<IMFMediaType> out_type;
  hr = MFCreateMediaType(&out_type);
  if (FAILED(hr)) return fail_hr("MFCreateMediaType(out)", hr);
  out_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  out_type->SetGUID(MF_MT_SUBTYPE, codec_subtype);
  out_type->SetUINT32(MF_MT_AVG_BITRATE, bitrate);
  out_type->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  MFSetAttributeSize(out_type.get(), MF_MT_FRAME_SIZE,
                     static_cast<UINT32>(width), static_cast<UINT32>(height));
  MFSetAttributeRatio(out_type.get(), MF_MT_FRAME_RATE, kFpsNum, kFpsDen);
  MFSetAttributeRatio(out_type.get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);

  DWORD stream_index = 0;
  hr = writer->AddStream(out_type.get(), &stream_index);
  if (FAILED(hr)) return fail_hr("AddStream", hr);

  ComPtr<IMFMediaType> in_type;
  hr = MFCreateMediaType(&in_type);
  if (FAILED(hr)) return fail_hr("MFCreateMediaType(in)", hr);
  in_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  in_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
  in_type->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  MFSetAttributeSize(in_type.get(), MF_MT_FRAME_SIZE,
                     static_cast<UINT32>(width), static_cast<UINT32>(height));
  MFSetAttributeRatio(in_type.get(), MF_MT_FRAME_RATE, kFpsNum, kFpsDen);
  MFSetAttributeRatio(in_type.get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);

  hr = writer->SetInputMediaType(stream_index, in_type.get(), nullptr);
  if (FAILED(hr)) return fail_hr("SetInputMediaType", hr);

  hr = writer->BeginWriting();
  if (FAILED(hr)) return fail_hr("BeginWriting", hr);

  LONGLONG pts = 0;
  std::vector<uint8_t> nv12;
  for (size_t i = 0; i < request.frame_paths.size(); ++i) {
    std::wstring path_w = Utf8ToWide(request.frame_paths[i]);
    std::wstring caption_w =
        (request.show_watermark && i < request.captions.size())
            ? Utf8ToWide(request.captions[i])
            : L"";
    std::unique_ptr<Gdiplus::Bitmap> canvas;
    if (!RenderFrameBitmap(path_w, width, height, caption_w, &canvas,
                           error_out)) {
      return E_FAIL;
    }
    if (!BitmapToNv12(*canvas, width, height, &nv12)) {
      if (error_out) *error_out = "Failed to convert frame to NV12.";
      return E_FAIL;
    }

    for (int rep = 0; rep < repeat_count; ++rep) {
      ComPtr<IMFMediaBuffer> buffer;
      hr = MFCreateMemoryBuffer(static_cast<DWORD>(nv12.size()), &buffer);
      if (FAILED(hr)) return fail_hr("MFCreateMemoryBuffer", hr);

      BYTE* dest = nullptr;
      hr = buffer->Lock(&dest, nullptr, nullptr);
      if (FAILED(hr)) return fail_hr("IMFMediaBuffer::Lock", hr);
      std::memcpy(dest, nv12.data(), nv12.size());
      buffer->Unlock();
      buffer->SetCurrentLength(static_cast<DWORD>(nv12.size()));

      ComPtr<IMFSample> sample;
      hr = MFCreateSample(&sample);
      if (FAILED(hr)) return fail_hr("MFCreateSample", hr);
      hr = sample->AddBuffer(buffer.get());
      if (FAILED(hr)) return fail_hr("IMFSample::AddBuffer", hr);

      sample->SetSampleTime(pts);
      sample->SetSampleDuration(kTick100ns);
      hr = writer->WriteSample(stream_index, sample.get());
      if (FAILED(hr)) return fail_hr("WriteSample", hr);
      pts += kTick100ns;
    }
  }

  hr = writer->Finalize();
  if (FAILED(hr)) return fail_hr("Finalize", hr);
  return hr;
}

std::wstring FindFfmpegExecutable() {
  wchar_t found[MAX_PATH]{};
  if (SearchPathW(nullptr, L"ffmpeg.exe", nullptr, MAX_PATH, found, nullptr) > 0) {
    return std::wstring(found);
  }
  wchar_t local_app_data[MAX_PATH]{};
  if (SUCCEEDED(SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0,
                                 local_app_data))) {
    std::filesystem::path candidate =
        std::filesystem::path(local_app_data) / L"Planora" / L"tools" /
        L"ffmpeg.exe";
    if (std::filesystem::exists(candidate)) {
      return candidate.wstring();
    }
  }
  return L"";
}

bool TryEncodeWithFfmpegHevc(
    const std::vector<std::pair<std::wstring, std::wstring>>& prepared_frames,
    int target_w,
    int target_h,
    double seconds_per_frame,
    const std::wstring& output_path) {
  std::wstring ffmpeg = FindFfmpegExecutable();
  if (ffmpeg.empty() || prepared_frames.empty()) return false;

  CLSID png_clsid{};
  if (!GetImageEncoderClsid(L"image/png", &png_clsid)) return false;

  wchar_t temp_dir_buf[MAX_PATH]{};
  if (GetTempPathW(MAX_PATH, temp_dir_buf) == 0) return false;
  std::filesystem::path work_dir =
      std::filesystem::path(temp_dir_buf) /
      (L"PlanoraFFmpeg-" + std::to_wstring(GetTickCount64()));
  std::error_code ec;
  std::filesystem::create_directories(work_dir, ec);
  if (ec) return false;

  struct Cleanup {
    std::filesystem::path dir;
    ~Cleanup() {
      std::error_code ignored;
      std::filesystem::remove_all(dir, ignored);
    }
  } cleanup{work_dir};

  std::filesystem::path list_path = work_dir / L"frames.txt";
  std::ofstream list_file(list_path, std::ios::binary);
  if (!list_file.is_open()) return false;

  std::filesystem::path last_rendered;
  for (size_t i = 0; i < prepared_frames.size(); ++i) {
    std::unique_ptr<Gdiplus::Bitmap> bmp;
    if (!RenderFrameBitmap(prepared_frames[i].first, target_w, target_h,
                           prepared_frames[i].second, &bmp, nullptr)) {
      return false;
    }
    std::filesystem::path out_img =
        work_dir / (L"frame-" + std::to_wstring(i) + L".png");
    if (bmp->Save(out_img.wstring().c_str(), &png_clsid, nullptr) != Gdiplus::Ok) {
      return false;
    }
    std::string utf8_path = WideToUtf8(out_img.wstring());
    std::replace(utf8_path.begin(), utf8_path.end(), '\\', '/');
    list_file << "file '" << utf8_path << "'\n";
    list_file << "duration " << seconds_per_frame << "\n";
    last_rendered = out_img;
  }
  if (!last_rendered.empty()) {
    std::string utf8_path = WideToUtf8(last_rendered.wstring());
    std::replace(utf8_path.begin(), utf8_path.end(), '\\', '/');
    list_file << "file '" << utf8_path << "'\n";
  }
  list_file.close();

  std::wostringstream cmd;
  cmd << L"\"" << ffmpeg << L"\" -nostdin -y -f concat -safe 0 -i \""
      << list_path.wstring()
      << L"\" -c:v libx265 -tag:v hvc1 -crf 28 -preset veryfast -pix_fmt yuv420p -movflags +faststart \""
      << output_path << L"\"";
  std::wstring cmd_line = cmd.str();

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.bInheritHandle = TRUE;
  HANDLE nul_in = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                              &sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  HANDLE nul_out = CreateFileW(L"NUL", GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                               &sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  if (nul_in != INVALID_HANDLE_VALUE && nul_out != INVALID_HANDLE_VALUE) {
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = nul_in;
    si.hStdOutput = nul_out;
    si.hStdError = nul_out;
  }
  PROCESS_INFORMATION pi{};
  BOOL started = CreateProcessW(nullptr, cmd_line.data(), nullptr, nullptr, TRUE,
                                CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi);
  if (nul_in != INVALID_HANDLE_VALUE) CloseHandle(nul_in);
  if (nul_out != INVALID_HANDLE_VALUE) CloseHandle(nul_out);
  if (!started) {
    return false;
  }

  DWORD wait_rc = WaitForSingleObject(pi.hProcess, 90000);
  if (wait_rc == WAIT_TIMEOUT) {
    TerminateProcess(pi.hProcess, 1);
    CloseHandle(pi.hProcess);
    CloseHandle(pi.hThread);
    return false;
  }
  DWORD exit_code = 1;
  GetExitCodeProcess(pi.hProcess, &exit_code);
  CloseHandle(pi.hProcess);
  CloseHandle(pi.hThread);
  return exit_code == 0 && std::filesystem::exists(output_path);
}

}  // namespace

std::vector<DisplayInfo> ListDisplays() {
  std::vector<DisplayInfo> displays;
  EnumDisplayMonitors(nullptr, nullptr, EnumMonitorsCallback,
                      reinterpret_cast<LPARAM>(&displays));
  std::stable_sort(displays.begin(), displays.end(),
                   [](const DisplayInfo& a, const DisplayInfo& b) {
                     return a.is_primary && !b.is_primary;
                   });
  return displays;
}

CaptureResult CaptureFullScreen(const std::string& output_path,
                                const std::string& display_id,
                                int max_width,
                                int quality) {
  CaptureResult result;
  if (!GdiplusSession::EnsureStarted()) {
    result.error = "GDI+ initialization failed.";
    return result;
  }

  auto displays = ListDisplays();
  if (displays.empty()) {
    result.error = "No active Windows display found.";
    return result;
  }

  DisplayInfo target = displays.front();
  if (!display_id.empty()) {
    for (const auto& d : displays) {
      if (d.id == display_id) {
        target = d;
        break;
      }
    }
  }
  if (target.width <= 0 || target.height <= 0) {
    result.error = "Target display has invalid bounds.";
    return result;
  }

  HDC screen_dc = GetDC(nullptr);
  if (!screen_dc) {
    result.error = "GetDC(nullptr) failed.";
    return result;
  }
  HDC mem_dc = CreateCompatibleDC(screen_dc);
  if (!mem_dc) {
    ReleaseDC(nullptr, screen_dc);
    result.error = "CreateCompatibleDC failed.";
    return result;
  }
  HBITMAP hbitmap = CreateCompatibleBitmap(screen_dc, target.width, target.height);
  if (!hbitmap) {
    DeleteDC(mem_dc);
    ReleaseDC(nullptr, screen_dc);
    result.error = "CreateCompatibleBitmap failed.";
    return result;
  }

  HGDIOBJ old_obj = SelectObject(mem_dc, hbitmap);
  BOOL blt_ok = BitBlt(mem_dc, 0, 0, target.width, target.height, screen_dc,
                       target.left, target.top, SRCCOPY | CAPTUREBLT);
  SelectObject(mem_dc, old_obj);
  DeleteDC(mem_dc);
  ReleaseDC(nullptr, screen_dc);

  if (!blt_ok) {
    DeleteObject(hbitmap);
    result.error = "Screen BitBlt capture failed (session locked or unavailable).";
    return result;
  }

  auto captured = std::unique_ptr<Gdiplus::Bitmap>(
      Gdiplus::Bitmap::FromHBITMAP(hbitmap, nullptr));
  DeleteObject(hbitmap);

  if (!captured || captured->GetLastStatus() != Gdiplus::Ok) {
    result.error = "Failed to convert captured HBITMAP to GDI+ bitmap.";
    return result;
  }

  auto scaled_size = EvenDimensions(target.width, target.height, max_width);
  auto final_bmp = std::make_unique<Gdiplus::Bitmap>(
      scaled_size.first, scaled_size.second, PixelFormat24bppRGB);
  if (!final_bmp || final_bmp->GetLastStatus() != Gdiplus::Ok) {
    result.error = "Failed to allocate scaled output bitmap.";
    return result;
  }

  {
    Gdiplus::Graphics g(final_bmp.get());
    g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
    g.DrawImage(captured.get(), 0, 0, scaled_size.first, scaled_size.second);
  }

  CLSID jpeg_clsid{};
  if (!GetImageEncoderClsid(L"image/jpeg", &jpeg_clsid)) {
    result.error = "JPEG encoder CLSID not found.";
    return result;
  }

  std::wstring wide_out = Utf8ToWide(output_path);
  std::filesystem::path fs_out(wide_out);
  std::error_code ec;
  if (fs_out.has_parent_path()) {
    std::filesystem::create_directories(fs_out.parent_path(), ec);
  }

  ULONG clamped_quality = static_cast<ULONG>(std::max(30, std::min(100, quality)));
  Gdiplus::EncoderParameters params{};
  params.Count = 1;
  params.Parameter[0].Guid = Gdiplus::EncoderQuality;
  params.Parameter[0].Type = Gdiplus::EncoderParameterValueTypeLong;
  params.Parameter[0].NumberOfValues = 1;
  params.Parameter[0].Value = &clamped_quality;

  if (final_bmp->Save(wide_out.c_str(), &jpeg_clsid, &params) != Gdiplus::Ok) {
    result.error = "Failed to save captured screenshot to JPEG.";
    return result;
  }

  std::uintmax_t file_size = std::filesystem::file_size(fs_out, ec);
  result.ok = true;
  result.width = scaled_size.first;
  result.height = scaled_size.second;
  result.byte_size = ec ? 0 : static_cast<int64_t>(file_size);
  return result;
}

std::vector<uint8_t> EncodeRgbaToJpeg(const std::vector<uint8_t>& rgba_bytes,
                                      int width,
                                      int height,
                                      int quality,
                                      std::string* error_out) {
  if (!GdiplusSession::EnsureStarted()) {
    if (error_out) *error_out = "GDI+ initialization failed.";
    return {};
  }
  if (width <= 0 || height <= 0 ||
      rgba_bytes.size() < static_cast<size_t>(width) * height * 4) {
    if (error_out) *error_out = "Invalid RGBA pixel buffer size.";
    return {};
  }

  std::vector<uint8_t> bgra(rgba_bytes.size());
  for (size_t i = 0; i + 3 < rgba_bytes.size(); i += 4) {
    bgra[i + 0] = rgba_bytes[i + 2];
    bgra[i + 1] = rgba_bytes[i + 1];
    bgra[i + 2] = rgba_bytes[i + 0];
    bgra[i + 3] = rgba_bytes[i + 3];
  }

  Gdiplus::Bitmap bmp(width, height, width * 4, PixelFormat32bppARGB, bgra.data());
  if (bmp.GetLastStatus() != Gdiplus::Ok) {
    if (error_out) *error_out = "Unable to wrap BGRA bitmap.";
    return {};
  }

  CLSID jpeg_clsid{};
  if (!GetImageEncoderClsid(L"image/jpeg", &jpeg_clsid)) {
    if (error_out) *error_out = "JPEG encoder not found.";
    return {};
  }

  IStream* stream = nullptr;
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) || !stream) {
    if (error_out) *error_out = "CreateStreamOnHGlobal failed.";
    return {};
  }

  ULONG clamped_quality = static_cast<ULONG>(std::max(30, std::min(100, quality)));
  Gdiplus::EncoderParameters params{};
  params.Count = 1;
  params.Parameter[0].Guid = Gdiplus::EncoderQuality;
  params.Parameter[0].Type = Gdiplus::EncoderParameterValueTypeLong;
  params.Parameter[0].NumberOfValues = 1;
  params.Parameter[0].Value = &clamped_quality;

  if (bmp.Save(stream, &jpeg_clsid, &params) != Gdiplus::Ok) {
    stream->Release();
    if (error_out) *error_out = "GDI+ JPEG encoding to memory stream failed.";
    return {};
  }

  STATSTG stat{};
  if (FAILED(stream->Stat(&stat, STATFLAG_NONAME)) || stat.cbSize.QuadPart == 0) {
    stream->Release();
    if (error_out) *error_out = "JPEG memory stream empty.";
    return {};
  }

  std::vector<uint8_t> out(static_cast<size_t>(stat.cbSize.QuadPart));
  LARGE_INTEGER zero{};
  stream->Seek(zero, STREAM_SEEK_SET, nullptr);
  ULONG read_bytes = 0;
  stream->Read(out.data(), static_cast<ULONG>(out.size()), &read_bytes);
  stream->Release();
  out.resize(read_bytes);
  return out;
}

VideoEncodeResult EncodeTimelapseVideo(const VideoEncodeRequest& request) {
  VideoEncodeResult result;
  if (!GdiplusSession::EnsureStarted()) {
    result.error = "GDI+ initialization failed.";
    return result;
  }
  if (request.frame_paths.empty()) {
    result.error = "No frames selected for video export.";
    return result;
  }

  ScopedCom com;
  if (!com.ok()) {
    result.error = "COM initialization failed for Media Foundation.";
    return result;
  }
  ScopedMediaFoundation mf;

  std::wstring first_wide = Utf8ToWide(request.frame_paths[0]);
  int src_w = 1920;
  int src_h = 1080;
  {
    auto first_bmp = std::make_unique<Gdiplus::Bitmap>(first_wide.c_str());
    if (!first_bmp || first_bmp->GetLastStatus() != Gdiplus::Ok ||
        first_bmp->GetWidth() == 0) {
      result.error = "Unable to decode first screenshot: " + request.frame_paths[0];
      return result;
    }
    src_w = static_cast<int>(first_bmp->GetWidth());
    src_h = static_cast<int>(first_bmp->GetHeight());
  }

  auto dims = EvenDimensions(src_w, src_h, request.max_width);
  const int target_w = dims.first;
  const int target_h = dims.second;
  const UINT32 bitrate = target_w >= 1600 ? 1600000U : 900000U;
  const double clamped_spf = std::max(0.25, std::min(5.0, request.seconds_per_frame));

  std::wstring out_wide = Utf8ToWide(request.output_path);
  std::filesystem::path fs_out(out_wide);
  std::error_code ec;
  if (fs_out.has_parent_path()) {
    std::filesystem::create_directories(fs_out.parent_path(), ec);
  }
  std::filesystem::remove(fs_out, ec);

  // 1. Prefer ffmpeg libx265 when installed locally (most reliable software HEVC).
  if (!FindFfmpegExecutable().empty()) {
    std::vector<std::pair<std::wstring, std::wstring>> prepared;
    prepared.reserve(request.frame_paths.size());
    for (size_t i = 0; i < request.frame_paths.size(); ++i) {
      std::wstring path_w = Utf8ToWide(request.frame_paths[i]);
      std::wstring caption_w =
          (request.show_watermark && i < request.captions.size())
              ? Utf8ToWide(request.captions[i])
              : L"";
      prepared.emplace_back(std::move(path_w), std::move(caption_w));
    }
    if (TryEncodeWithFfmpegHevc(prepared, target_w, target_h, clamped_spf, out_wide)) {
      std::uintmax_t sz = std::filesystem::file_size(fs_out, ec);
      result.ok = true;
      result.output_path = request.output_path;
      result.codec = "H.265 (HEVC / libx265)";
      result.frame_count = static_cast<int>(request.frame_paths.size());
      result.byte_size = ec ? 0 : static_cast<int64_t>(sz);
      result.duration_seconds =
          static_cast<double>(request.frame_paths.size()) * clamped_spf;
      return result;
    }
    std::filesystem::remove(fs_out, ec);
  }

  // 2. Try built-in synchronous HEVC Media Foundation encoder MFT if present.
  std::string stream_err;
  if (mf.started && HasSyncEncoderMft(MFVideoFormat_HEVC)) {
    HRESULT hr_hevc = StreamWriteWithSinkWriter(
        MFVideoFormat_HEVC, target_w, target_h, bitrate, request, out_wide,
        &stream_err);
    if (SUCCEEDED(hr_hevc)) {
      std::uintmax_t sz = std::filesystem::file_size(fs_out, ec);
      result.ok = true;
      result.output_path = request.output_path;
      result.codec = "H.265 (HEVC)";
      result.frame_count = static_cast<int>(request.frame_paths.size());
      result.byte_size = ec ? 0 : static_cast<int64_t>(sz);
      result.duration_seconds =
          static_cast<double>(request.frame_paths.size()) * clamped_spf;
      return result;
    }
    std::filesystem::remove(fs_out, ec);
  }

  // 3. Fallback to synchronous software Media Foundation H.264 encoder (universal).
  if (mf.started) {
    stream_err.clear();
    HRESULT hr_h264 = StreamWriteWithSinkWriter(
        MFVideoFormat_H264, target_w, target_h, bitrate, request, out_wide,
        &stream_err);
    if (SUCCEEDED(hr_h264)) {
      std::uintmax_t sz = std::filesystem::file_size(fs_out, ec);
      result.ok = true;
      result.output_path = request.output_path;
      result.codec = "H.264";
      result.fallback_reason =
          "Windows HEVC Video Extension / ffmpeg was unavailable; fell back to H.264.";
      result.frame_count = static_cast<int>(request.frame_paths.size());
      result.byte_size = ec ? 0 : static_cast<int64_t>(sz);
      result.duration_seconds =
          static_cast<double>(request.frame_paths.size()) * clamped_spf;
      return result;
    }
  }

  result.error = !stream_err.empty()
      ? stream_err
      : "Both Windows Media Foundation HEVC/H.264 and ffmpeg encoding failed.";
  return result;
}

bool RevealInExplorer(const std::string& file_path) {
  std::wstring wide = Utf8ToWide(file_path);
  if (wide.empty()) return false;
  std::error_code ec;
  if (!std::filesystem::exists(wide, ec)) return false;
  std::wstring arg = L"/select,\"" + wide + L"\"";
  HINSTANCE res = ShellExecuteW(nullptr, L"open", L"explorer.exe", arg.c_str(),
                                nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<INT_PTR>(res) > 32;
}

namespace {

std::atomic<int64_t> g_key_presses{0};
std::atomic<int64_t> g_mouse_clicks{0};
std::atomic<int64_t> g_mouse_scrolls{0};
std::atomic<int64_t> g_mouse_distance_px{0};
std::atomic<bool> g_telemetry_active{false};
std::atomic<DWORD> g_hook_thread_id{0};

std::mutex g_telemetry_mutex;
std::thread g_telemetry_thread;

// Accessed strictly from the dedicated hook message-loop thread.
bool g_hook_key_down[256]{};
bool g_has_last_pt = false;
POINT g_last_pt{};
double g_dist_rem = 0.0;
int g_wheel_rem = 0;
double g_dpi_scale = 1.0;

double QuerySystemDpiScale() {
  using GetDpiForSystemFn = UINT(WINAPI*)();
  HMODULE user32 = GetModuleHandleW(L"user32.dll");
  if (user32) {
    auto fn = reinterpret_cast<GetDpiForSystemFn>(
        GetProcAddress(user32, "GetDpiForSystem"));
    if (fn) {
      UINT dpi = fn();
      if (dpi >= 96) return static_cast<double>(dpi) / 96.0;
    }
  }
  HDC hdc = GetDC(nullptr);
  if (hdc) {
    int dpi = GetDeviceCaps(hdc, LOGPIXELSX);
    ReleaseDC(nullptr, hdc);
    if (dpi >= 96) return static_cast<double>(dpi) / 96.0;
  }
  return 1.0;
}

LRESULT CALLBACK LowLevelKeyboardProc(int nCode,
                                      WPARAM wParam,
                                      LPARAM lParam) {
  if (nCode == HC_ACTION && lParam != 0) {
    const auto* kb = reinterpret_cast<const KBDLLHOOKSTRUCT*>(lParam);
    const DWORD vk = kb->vkCode & 0xFFu;
    if (wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN) {
      if (!g_hook_key_down[vk]) {
        g_hook_key_down[vk] = true;
        g_key_presses.fetch_add(1, std::memory_order_relaxed);
      }
    } else if (wParam == WM_KEYUP || wParam == WM_SYSKEYUP) {
      g_hook_key_down[vk] = false;
    }
  }
  return CallNextHookEx(nullptr, nCode, wParam, lParam);
}

LRESULT CALLBACK LowLevelMouseProc(int nCode, WPARAM wParam, LPARAM lParam) {
  if (nCode == HC_ACTION && lParam != 0) {
    const auto* ms = reinterpret_cast<const MSLLHOOKSTRUCT*>(lParam);
    switch (wParam) {
      case WM_LBUTTONDOWN:
      case WM_RBUTTONDOWN:
      case WM_MBUTTONDOWN:
      case WM_XBUTTONDOWN:
        g_mouse_clicks.fetch_add(1, std::memory_order_relaxed);
        break;
      case WM_MOUSEWHEEL:
      case WM_MOUSEHWHEEL: {
        const short delta = static_cast<short>(HIWORD(ms->mouseData));
        const int mag = std::abs(static_cast<int>(delta));
        if (mag > 0) {
          if (mag < 120 && g_wheel_rem == 0) {
            // Bias tiny initial precision-touchpad ticks so a gentle swipe registers cleanly.
            g_wheel_rem = 60;
          }
          g_wheel_rem += mag;
          const int steps = g_wheel_rem / 120;
          if (steps > 0) {
            g_wheel_rem %= 120;
            g_mouse_scrolls.fetch_add(steps, std::memory_order_relaxed);
          }
        }
        break;
      }
      case WM_MOUSEMOVE: {
        if (g_has_last_pt) {
          const double dx =
              static_cast<double>(ms->pt.x - g_last_pt.x) / g_dpi_scale;
          const double dy =
              static_cast<double>(ms->pt.y - g_last_pt.y) / g_dpi_scale;
          const double dist = std::hypot(dx, dy);
          if (dist > 0.0 && dist < 2000.0) {
            g_dist_rem += dist;
            const auto whole = static_cast<int64_t>(g_dist_rem);
            if (whole > 0) {
              g_dist_rem -= static_cast<double>(whole);
              g_mouse_distance_px.fetch_add(whole, std::memory_order_relaxed);
            }
          }
        }
        g_last_pt = ms->pt;
        g_has_last_pt = true;
        break;
      }
      default:
        break;
    }
  }
  return CallNextHookEx(nullptr, nCode, wParam, lParam);
}

}  // namespace

bool StartInputTelemetry() {
  std::lock_guard<std::mutex> lock(g_telemetry_mutex);
  if (g_telemetry_active.load(std::memory_order_acquire) &&
      g_telemetry_thread.joinable()) {
    return true;
  }
  if (g_telemetry_thread.joinable()) {
    g_telemetry_thread.join();
  }

  g_key_presses.store(0, std::memory_order_relaxed);
  g_mouse_clicks.store(0, std::memory_order_relaxed);
  g_mouse_scrolls.store(0, std::memory_order_relaxed);
  g_mouse_distance_px.store(0, std::memory_order_relaxed);

  std::mutex ready_mutex;
  std::condition_variable ready_cv;
  bool ready = false;
  bool hooked_ok = false;

  g_telemetry_thread = std::thread([&]() {
    MSG init_msg{};
    PeekMessageW(&init_msg, nullptr, WM_USER, WM_USER, PM_NOREMOVE);

    std::fill(std::begin(g_hook_key_down), std::end(g_hook_key_down), false);
    g_has_last_pt = false;
    g_dist_rem = 0.0;
    g_wheel_rem = 0;
    g_dpi_scale = QuerySystemDpiScale();
    if (g_dpi_scale < 1.0) g_dpi_scale = 1.0;

    POINT cursor{};
    if (GetCursorPos(&cursor)) {
      g_last_pt = cursor;
      g_has_last_pt = true;
    }

    HHOOK kb_hook = SetWindowsHookExW(
        WH_KEYBOARD_LL, LowLevelKeyboardProc, GetModuleHandleW(nullptr), 0);
    HHOOK ms_hook = SetWindowsHookExW(
        WH_MOUSE_LL, LowLevelMouseProc, GetModuleHandleW(nullptr), 0);

    const DWORD tid = GetCurrentThreadId();
    g_hook_thread_id.store(tid, std::memory_order_release);
    const bool ok = (kb_hook != nullptr || ms_hook != nullptr);
    g_telemetry_active.store(ok, std::memory_order_release);

    {
      std::lock_guard<std::mutex> rl(ready_mutex);
      hooked_ok = ok;
      ready = true;
    }
    ready_cv.notify_one();

    if (ok) {
      MSG msg{};
      while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
      }
    }

    if (kb_hook) UnhookWindowsHookEx(kb_hook);
    if (ms_hook) UnhookWindowsHookEx(ms_hook);
    g_telemetry_active.store(false, std::memory_order_release);
    g_hook_thread_id.store(0, std::memory_order_release);
  });

  std::unique_lock<std::mutex> rl(ready_mutex);
  ready_cv.wait(rl, [&]() { return ready; });
  if (!hooked_ok && g_telemetry_thread.joinable()) {
    g_telemetry_thread.join();
  }
  return hooked_ok;
}

InputTelemetryDelta TakeInputTelemetryDelta() {
  InputTelemetryDelta delta;
  delta.active = g_telemetry_active.load(std::memory_order_acquire);
  delta.key_presses = g_key_presses.exchange(0, std::memory_order_acq_rel);
  delta.mouse_clicks = g_mouse_clicks.exchange(0, std::memory_order_acq_rel);
  delta.mouse_scrolls = g_mouse_scrolls.exchange(0, std::memory_order_acq_rel);
  delta.mouse_distance_px =
      g_mouse_distance_px.exchange(0, std::memory_order_acq_rel);
  return delta;
}

InputTelemetryDelta StopInputTelemetry() {
  std::lock_guard<std::mutex> lock(g_telemetry_mutex);
  const DWORD tid = g_hook_thread_id.load(std::memory_order_acquire);
  if (tid != 0) {
    PostThreadMessageW(tid, WM_QUIT, 0, 0);
  }
  if (g_telemetry_thread.joinable()) {
    g_telemetry_thread.join();
  }
  g_telemetry_active.store(false, std::memory_order_release);
  InputTelemetryDelta delta;
  delta.active = false;
  delta.key_presses = g_key_presses.exchange(0, std::memory_order_acq_rel);
  delta.mouse_clicks = g_mouse_clicks.exchange(0, std::memory_order_acq_rel);
  delta.mouse_scrolls = g_mouse_scrolls.exchange(0, std::memory_order_acq_rel);
  delta.mouse_distance_px =
      g_mouse_distance_px.exchange(0, std::memory_order_acq_rel);
  return delta;
}

std::string GetForegroundAppName() {
  HWND hwnd = GetForegroundWindow();
  if (!hwnd) return "";
  DWORD pid = 0;
  GetWindowThreadProcessId(hwnd, &pid);
  if (pid == 0) return "";
  HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!proc) return "";

  wchar_t exe_buf[MAX_PATH * 2]{};
  DWORD exe_len = static_cast<DWORD>(std::size(exe_buf));
  BOOL ok = QueryFullProcessImageNameW(proc, 0, exe_buf, &exe_len);
  CloseHandle(proc);
  if (!ok || exe_len == 0) return "";

  std::filesystem::path exe_path(std::wstring(exe_buf, exe_len));
  std::wstring stem = exe_path.stem().wstring();
  if (stem.empty()) return "";

  std::wstring lower;
  lower.reserve(stem.size());
  for (wchar_t ch : stem) {
    lower.push_back(static_cast<wchar_t>(towlower(ch)));
  }

  if (lower == L"winword") return "Microsoft Word";
  if (lower == L"powerpnt") return "Microsoft PowerPoint";
  if (lower == L"excel") return "Microsoft Excel";
  if (lower == L"onenote") return "OneNote";
  if (lower == L"msedge") return "Microsoft Edge";
  if (lower == L"chrome") return "Google Chrome";
  if (lower == L"firefox") return "Firefox";
  if (lower == L"code") return "Visual Studio Code";
  if (lower == L"acrobat" || lower == L"acrord32") return "Adobe Acrobat";
  if (lower == L"notion") return "Notion";
  if (lower == L"obsidian") return "Obsidian";
  if (lower == L"wps" || lower == L"et" || lower == L"wpp") return "WPS Office";
  if (lower == L"planora") return "Planora";

  int utf8_len = WideCharToMultiByte(
      CP_UTF8, 0, stem.c_str(), static_cast<int>(stem.size()),
      nullptr, 0, nullptr, nullptr);
  if (utf8_len <= 0) return "";
  std::string out(utf8_len, '\0');
  WideCharToMultiByte(CP_UTF8, 0, stem.c_str(), static_cast<int>(stem.size()),
                      out.data(), utf8_len, nullptr, nullptr);
  return out;
}

}  // namespace writing_process
