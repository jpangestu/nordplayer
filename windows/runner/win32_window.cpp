#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>

#include "resource.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

#ifndef DWMWA_CAPTION_COLOR
#define DWMWA_CAPTION_COLOR 35
#endif

#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif

constexpr const wchar_t kWindowClassName[] = L"NORDPLAYER_WIN32_WINDOW";

/// Registry key for Windows OS theme preference.
///
/// A value of 0 indicates apps should use dark mode. A non-zero or missing
/// value indicates apps should use light mode.
constexpr const wchar_t kGetPreferredBrightnessRegKey[] =
  L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kGetPreferredBrightnessRegValue[] = L"AppsUseLightTheme";

/// Registry path for Nordplayer app settings
constexpr const wchar_t kAppRegKey[] = L"Software\\Nordplayer";
constexpr const wchar_t kAppThemeColorRegValue[] = L"ThemeColor";
constexpr const wchar_t kAppIsDarkRegValue[] = L"IsDarkMode";

/// Default fallback color: Nord Polar Night #2E3440 (R: 46, G: 52, B: 64)
constexpr COLORREF kDefaultNordColor = RGB(46, 52, 64);

COLORREF GetSavedThemeColor() {
  DWORD color_val = 0;
  DWORD size = sizeof(color_val);
  LSTATUS status = RegGetValueW(
      HKEY_CURRENT_USER, kAppRegKey, kAppThemeColorRegValue,
      RRF_RT_REG_DWORD, nullptr, &color_val, &size);

  if (status == ERROR_SUCCESS) {
    // Stored as 0x00RRGGBB
    BYTE r = (color_val >> 16) & 0xFF;
    BYTE g = (color_val >> 8) & 0xFF;
    BYTE b = color_val & 0xFF;
    return RGB(r, g, b);
  }
  return kDefaultNordColor;
}

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    // Omit CS_HREDRAW | CS_VREDRAW so resizing does not invalidate the entire
    // parent client area on every pixel move; the hosted Flutter view owns all
    // client-area rendering.
    window_class.style = 0;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));

    // Leave hbrBackground null so DefWindowProc never paints a solid GDI fill
    // during interactive resizes.
    window_class.hbrBackground = nullptr;

    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x < 0 ? 0 : origin.x),
                              static_cast<LONG>(origin.y < 0 ? 0 : origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  MONITORINFO monitor_info{};
  monitor_info.cbSize = sizeof(MONITORINFO);
  GetMonitorInfoW(monitor, &monitor_info);

  int scaled_width = Scale(size.width, scale_factor);
  int scaled_height = Scale(size.height, scale_factor);

  // Auto-center within the monitor work area (excluding taskbar) if origin < 0;
  // otherwise, apply DPI scaling to the explicit coordinates.
  int x = origin.x < 0
          ? monitor_info.rcWork.left +
            (monitor_info.rcWork.right - monitor_info.rcWork.left - scaled_width) / 2
          : Scale(origin.x, scale_factor);
  int y = origin.y < 0
          ? monitor_info.rcWork.top +
            (monitor_info.rcWork.bottom - monitor_info.rcWork.top - scaled_height) / 2
          : Scale(origin.y, scale_factor);

  // Clip child window regions so the parent never paints over the hosted
  // Flutter view during interactive resizes.
  HWND window = CreateWindow(
      window_class, title.c_str(), WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
      x, y,
      scaled_width, scaled_height,
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }

    case WM_ERASEBKGND:
      // Returning 1 prevents Win32 from flashing a GDI fill during live resize
      // or corrupting DWM glass alpha when system backdrops are active.
      return 1;

    case WM_SIZE: {
      if (wparam != SIZE_MINIMIZED && child_content_ != nullptr) {
        RECT rect = GetClientArea();
        int width = rect.right - rect.left;
        int height = rect.bottom - rect.top;
        if (width > 0 && height > 0) {
          // Resize the child Flutter view without copying stale GDI bits.
          SetWindowPos(child_content_, nullptr, rect.left, rect.top, width,
                       height,
                       SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOCOPYBITS);
        }
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (LOWORD(wparam) != WA_INACTIVE && child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  // Check app setting first, fallback to OS setting
  DWORD is_dark = 1; // Default to dark (Nord)
  DWORD size = sizeof(is_dark);

  LSTATUS status = RegGetValueW(HKEY_CURRENT_USER, kAppRegKey, kAppIsDarkRegValue,
                                RRF_RT_REG_DWORD, nullptr, &is_dark, &size);

  if (status != ERROR_SUCCESS) {
    // Fallback to system preference if app registry key not found
    DWORD light_mode;
    DWORD light_mode_size = sizeof(light_mode);
    if (RegGetValueW(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,
                     kGetPreferredBrightnessRegValue, RRF_RT_REG_DWORD,
                     nullptr, &light_mode, &light_mode_size) == ERROR_SUCCESS) {
      is_dark = (light_mode == 0) ? 1 : 0;
    }
  }

  BOOL enable_dark_mode = is_dark != 0;
  DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                        &enable_dark_mode, sizeof(enable_dark_mode));

  // Only set a solid DWM caption bar color when no system backdrop (Mica/Acrylic)
  // is active, so WM_DWMCOLORIZATIONCOLORCHANGED does not clobber DWMWA_COLOR_NONE.
  DWORD backdrop_type = 0;
  HRESULT hr = DwmGetWindowAttribute(window, DWMWA_SYSTEMBACKDROP_TYPE,
                                     &backdrop_type, sizeof(backdrop_type));
  bool has_system_backdrop = SUCCEEDED(hr) && backdrop_type > 1;
  if (!has_system_backdrop) {
    COLORREF caption_color = GetSavedThemeColor();
    DwmSetWindowAttribute(window, DWMWA_CAPTION_COLOR,
                          &caption_color, sizeof(caption_color));
  }
}
