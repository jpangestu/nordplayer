#include "taskbar_controls.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>
#include <utility>

namespace {

constexpr UINT kButtonPrevious = 1001;
constexpr UINT kButtonPlayPause = 1002;
constexpr UINT kButtonNext = 1003;

constexpr wchar_t kPersonalizeRegKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr wchar_t kSystemUsesLightThemeValue[] = L"SystemUsesLightTheme";

enum class IconKind { kPrevious, kPlay, kPause, kNext };

bool IsSystemTaskbarLight() {
  DWORD light_theme = 0;
  DWORD size = sizeof(light_theme);
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER, kPersonalizeRegKey, kSystemUsesLightThemeValue,
      RRF_RT_REG_DWORD, nullptr, &light_theme, &size);
  if (status == ERROR_SUCCESS) {
    return light_theme != 0;
  }
  return false;
}

bool PointInRect(float x, float y, float x0, float y0, float x1, float y1) {
  return x >= x0 && x <= x1 && y >= y0 && y <= y1;
}

bool PointInTriangle(float px,
                     float py,
                     float ax,
                     float ay,
                     float bx,
                     float by,
                     float cx,
                     float cy) {
  auto cross = [](float x1, float y1, float x2, float y2, float x3, float y3) {
    return (x1 - x3) * (y2 - y3) - (x2 - x3) * (y1 - y3);
  };
  const float d1 = cross(px, py, ax, ay, bx, by);
  const float d2 = cross(px, py, bx, by, cx, cy);
  const float d3 = cross(px, py, cx, cy, ax, ay);
  const bool has_neg = (d1 < 0.0f) || (d2 < 0.0f) || (d3 < 0.0f);
  const bool has_pos = (d1 > 0.0f) || (d2 > 0.0f) || (d3 > 0.0f);
  return !(has_neg && has_pos);
}

bool SampleGlyph(IconKind kind, float x, float y) {
  switch (kind) {
    case IconKind::kPlay:
      return PointInTriangle(x, y, 0.26f, 0.16f, 0.82f, 0.50f, 0.26f, 0.84f);
    case IconKind::kPause:
      return PointInRect(x, y, 0.22f, 0.18f, 0.40f, 0.82f) ||
             PointInRect(x, y, 0.60f, 0.18f, 0.78f, 0.82f);
    case IconKind::kPrevious:
      return PointInRect(x, y, 0.18f, 0.20f, 0.28f, 0.80f) ||
             PointInTriangle(x, y, 0.82f, 0.20f, 0.32f, 0.50f, 0.82f, 0.80f);
    case IconKind::kNext:
      return PointInTriangle(x, y, 0.18f, 0.20f, 0.68f, 0.50f, 0.18f, 0.80f) ||
             PointInRect(x, y, 0.72f, 0.20f, 0.82f, 0.80f);
  }
  return false;
}

// Renders a crisp 4x4 supersampled 32-bit premultiplied BGRA HICON without
// starting GDI+ (which spawns a hidden top-level hook window).
HICON CreateGlyphIcon(IconKind kind, int size, COLORREF color) {
  size = std::max(size, 16);

  BITMAPV5HEADER bi{};
  bi.bV5Size = sizeof(bi);
  bi.bV5Width = size;
  bi.bV5Height = -size;  // top-down
  bi.bV5Planes = 1;
  bi.bV5BitCount = 32;
  bi.bV5Compression = BI_BITFIELDS;
  bi.bV5RedMask = 0x00FF0000;
  bi.bV5GreenMask = 0x0000FF00;
  bi.bV5BlueMask = 0x000000FF;
  bi.bV5AlphaMask = 0xFF000000;

  HDC screen_dc = ::GetDC(nullptr);
  if (!screen_dc) {
    return nullptr;
  }

  void* bits = nullptr;
  HBITMAP color_bmp = ::CreateDIBSection(
      screen_dc, reinterpret_cast<BITMAPINFO*>(&bi), DIB_RGB_COLORS, &bits,
      nullptr, 0);
  ::ReleaseDC(nullptr, screen_dc);
  if (!color_bmp || !bits) {
    if (color_bmp) {
      ::DeleteObject(color_bmp);
    }
    return nullptr;
  }

  const uint8_t red = GetRValue(color);
  const uint8_t green = GetGValue(color);
  const uint8_t blue = GetBValue(color);
  auto* pixels = static_cast<uint32_t*>(bits);

  constexpr int kSamplesPerAxis = 4;
  constexpr float kInvTotalSamples =
      1.0f / static_cast<float>(kSamplesPerAxis * kSamplesPerAxis);

  for (int py = 0; py < size; ++py) {
    for (int px = 0; px < size; ++px) {
      int hits = 0;
      for (int sy = 0; sy < kSamplesPerAxis; ++sy) {
        const float y =
            (static_cast<float>(py) + (static_cast<float>(sy) + 0.5f) / 4.0f) /
            static_cast<float>(size);
        for (int sx = 0; sx < kSamplesPerAxis; ++sx) {
          const float x = (static_cast<float>(px) +
                           (static_cast<float>(sx) + 0.5f) / 4.0f) /
                          static_cast<float>(size);
          if (SampleGlyph(kind, x, y)) {
            ++hits;
          }
        }
      }

      if (hits == 0) {
        pixels[py * size + px] = 0;
      } else {
        const float coverage = static_cast<float>(hits) * kInvTotalSamples;
        const auto a = static_cast<uint8_t>(std::lround(coverage * 255.0f));
        const auto r = static_cast<uint8_t>(std::lround(red * coverage));
        const auto g = static_cast<uint8_t>(std::lround(green * coverage));
        const auto b = static_cast<uint8_t>(std::lround(blue * coverage));
        pixels[py * size + px] = (static_cast<uint32_t>(a) << 24) |
                                 (static_cast<uint32_t>(r) << 16) |
                                 (static_cast<uint32_t>(g) << 8) |
                                 static_cast<uint32_t>(b);
      }
    }
  }

  HBITMAP mask_bmp = ::CreateBitmap(size, size, 1, 1, nullptr);
  HICON icon = nullptr;
  if (mask_bmp) {
    ICONINFO ii{};
    ii.fIcon = TRUE;
    ii.xHotspot = 0;
    ii.yHotspot = 0;
    ii.hbmMask = mask_bmp;
    ii.hbmColor = color_bmp;
    icon = ::CreateIconIndirect(&ii);
    ::DeleteObject(mask_bmp);
  }

  ::DeleteObject(color_bmp);
  return icon;
}

bool GetMapBool(const flutter::EncodableMap& map,
                const char* key,
                bool fallback) {
  const auto it = map.find(flutter::EncodableValue(std::string(key)));
  if (it != map.end()) {
    if (const auto* value = std::get_if<bool>(&it->second)) {
      return *value;
    }
  }
  return fallback;
}

void FillButton(THUMBBUTTON* button,
                UINT id,
                HICON icon,
                const wchar_t* tooltip,
                bool enabled) {
  *button = {};
  button->dwMask = THB_ICON | THB_TOOLTIP | THB_FLAGS;
  button->iId = id;
  button->hIcon = icon;
  button->dwFlags = enabled ? THBF_ENABLED : THBF_DISABLED;
  wcsncpy_s(button->szTip, tooltip, _TRUNCATE);
}

}  // namespace

TaskbarControls::TaskbarControls(HWND hwnd,
                                 flutter::BinaryMessenger* messenger)
    : hwnd_(hwnd) {
  taskbar_created_msg_ = ::RegisterWindowMessageW(L"TaskbarButtonCreated");
  if (hwnd_ && taskbar_created_msg_ != 0) {
    ::ChangeWindowMessageFilterEx(hwnd_, taskbar_created_msg_, MSGFLT_ALLOW,
                                  nullptr);
  }
  SetupChannel(messenger);
}

TaskbarControls::~TaskbarControls() {
  *alive_ = false;
  channel_.reset();
  ReleaseTaskbarList();
  DestroyIcons();
}

void TaskbarControls::SetupChannel(flutter::BinaryMessenger* messenger) {
  if (!messenger) {
    return;
  }
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "nordplayer/taskbar_controls",
      &flutter::StandardMethodCodec::GetInstance());
  auto alive = alive_;
  channel_->SetMethodCallHandler(
      [this, alive](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (!*alive) {
          result->NotImplemented();
          return;
        }
        HandleMethodCall(call, std::move(result));
      });
}

void TaskbarControls::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "updateState") {
    result->NotImplemented();
    return;
  }

  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!args) {
    result->Error("InvalidArguments",
                  "Expected map arguments for updateState.");
    return;
  }

  has_track_ = GetMapBool(*args, "hasTrack", false);
  is_playing_ = GetMapBool(*args, "isPlaying", false);
  can_previous_ = GetMapBool(*args, "canPrevious", false);
  can_next_ = GetMapBool(*args, "canNext", false);

  if (buttons_added_ && hwnd_) {
    ApplyButtonState(hwnd_);
  }

  result->Success();
}

void TaskbarControls::InitializeTaskbarButtons(HWND hwnd) {
  ReleaseTaskbarList();
  buttons_added_ = false;

  HRESULT hr = ::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER,
                                  IID_PPV_ARGS(&taskbar_list_));
  if (FAILED(hr) || !taskbar_list_) {
    ReleaseTaskbarList();
    return;
  }

  hr = taskbar_list_->HrInit();
  if (FAILED(hr)) {
    ReleaseTaskbarList();
    return;
  }

  UINT dpi = ::GetDpiForWindow(hwnd);
  if (dpi == 0) {
    dpi = 96;
  }
  EnsureIcons(dpi, IsSystemTaskbarLight());

  THUMBBUTTON buttons[3];
  FillButton(&buttons[0], kButtonPrevious, icon_previous_, L"Previous",
             can_previous_);
  FillButton(&buttons[1], kButtonPlayPause,
             is_playing_ ? icon_pause_ : icon_play_,
             is_playing_ ? L"Pause" : L"Play", has_track_);
  FillButton(&buttons[2], kButtonNext, icon_next_, L"Next", can_next_);

  hr = taskbar_list_->ThumbBarAddButtons(hwnd, 3, buttons);
  buttons_added_ = SUCCEEDED(hr);
}

void TaskbarControls::ApplyButtonState(HWND hwnd, UINT dpi_override) {
  if (!taskbar_list_ || !buttons_added_) {
    return;
  }

  UINT dpi = dpi_override != 0 ? dpi_override : ::GetDpiForWindow(hwnd);
  if (dpi == 0) {
    dpi = 96;
  }
  EnsureIcons(dpi, IsSystemTaskbarLight());

  THUMBBUTTON buttons[3];
  FillButton(&buttons[0], kButtonPrevious, icon_previous_, L"Previous",
             can_previous_);
  FillButton(&buttons[1], kButtonPlayPause,
             is_playing_ ? icon_pause_ : icon_play_,
             is_playing_ ? L"Pause" : L"Play", has_track_);
  FillButton(&buttons[2], kButtonNext, icon_next_, L"Next", can_next_);

  taskbar_list_->ThumbBarUpdateButtons(hwnd, 3, buttons);
}

void TaskbarControls::EnsureIcons(UINT dpi, bool light_taskbar) {
  if (icon_dpi_ == dpi && icon_light_taskbar_ == light_taskbar &&
      icon_previous_ && icon_play_ && icon_pause_ && icon_next_) {
    return;
  }

  DestroyIcons();
  icon_dpi_ = dpi;
  icon_light_taskbar_ = light_taskbar;

  const int icon_size = ::GetSystemMetricsForDpi(SM_CXSMICON, dpi);
  const COLORREF color = light_taskbar ? RGB(24, 24, 24) : RGB(242, 242, 242);

  icon_previous_ = CreateGlyphIcon(IconKind::kPrevious, icon_size, color);
  icon_play_ = CreateGlyphIcon(IconKind::kPlay, icon_size, color);
  icon_pause_ = CreateGlyphIcon(IconKind::kPause, icon_size, color);
  icon_next_ = CreateGlyphIcon(IconKind::kNext, icon_size, color);
}

void TaskbarControls::DestroyIcons() {
  if (icon_previous_) {
    ::DestroyIcon(icon_previous_);
    icon_previous_ = nullptr;
  }
  if (icon_play_) {
    ::DestroyIcon(icon_play_);
    icon_play_ = nullptr;
  }
  if (icon_pause_) {
    ::DestroyIcon(icon_pause_);
    icon_pause_ = nullptr;
  }
  if (icon_next_) {
    ::DestroyIcon(icon_next_);
    icon_next_ = nullptr;
  }
  icon_dpi_ = 0;
}

void TaskbarControls::ReleaseTaskbarList() {
  if (taskbar_list_) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
}

std::optional<LRESULT> TaskbarControls::HandleWindowMessage(HWND hwnd,
                                                            UINT message,
                                                            WPARAM wparam,
                                                            LPARAM lparam) {
  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    InitializeTaskbarButtons(hwnd);
    return 0;
  }

  if (message == WM_COMMAND && HIWORD(wparam) == THBN_CLICKED) {
    const char* action = nullptr;
    switch (LOWORD(wparam)) {
      case kButtonPrevious:
        action = "previous";
        break;
      case kButtonPlayPause:
        action = "playPause";
        break;
      case kButtonNext:
        action = "next";
        break;
      default:
        break;
    }
    if (action && channel_) {
      channel_->InvokeMethod(
          "onAction",
          std::make_unique<flutter::EncodableValue>(std::string(action)));
      return 0;
    }
  }

  if (message == WM_DPICHANGED) {
    if (buttons_added_) {
      const UINT new_dpi = HIWORD(wparam);
      if (new_dpi != 0) {
        ApplyButtonState(hwnd, new_dpi);
      }
    }
    return std::nullopt;
  }

  if (message == WM_SETTINGCHANGE) {
    if (buttons_added_ && IsSystemTaskbarLight() != icon_light_taskbar_) {
      ApplyButtonState(hwnd);
    }
    return std::nullopt;
  }

  return std::nullopt;
}
