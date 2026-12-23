#ifndef RUNNER_TASKBAR_CONTROLS_H_
#define RUNNER_TASKBAR_CONTROLS_H_

#include <windows.h>

#include <shobjidl.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>

// Manages Windows Taskbar Thumbnail Toolbar playback buttons (ITaskbarList3)
// and synchronizes them with Dart playback state over a MethodChannel.
class TaskbarControls {
 public:
  TaskbarControls(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~TaskbarControls();

  TaskbarControls(const TaskbarControls&) = delete;
  TaskbarControls& operator=(const TaskbarControls&) = delete;

  // Handles TaskbarButtonCreated, THBN_CLICKED, WM_DPICHANGED, and
  // WM_SETTINGCHANGE. Returns a value only for messages that should stop
  // propagating.
  std::optional<LRESULT> HandleWindowMessage(HWND hwnd,
                                             UINT message,
                                             WPARAM wparam,
                                             LPARAM lparam);

 private:
  void SetupChannel(flutter::BinaryMessenger* messenger);
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void InitializeTaskbarButtons(HWND hwnd);
  void ApplyButtonState(HWND hwnd, UINT dpi_override = 0);
  void EnsureIcons(UINT dpi, bool light_taskbar);
  void DestroyIcons();
  void ReleaseTaskbarList();

  HWND hwnd_ = nullptr;
  UINT taskbar_created_msg_ = 0;
  ITaskbarList3* taskbar_list_ = nullptr;
  bool buttons_added_ = false;

  bool has_track_ = false;
  bool is_playing_ = false;
  bool can_previous_ = false;
  bool can_next_ = false;

  UINT icon_dpi_ = 0;
  bool icon_light_taskbar_ = false;
  HICON icon_previous_ = nullptr;
  HICON icon_play_ = nullptr;
  HICON icon_pause_ = nullptr;
  HICON icon_next_ = nullptr;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
};

#endif  // RUNNER_TASKBAR_CONTROLS_H_
