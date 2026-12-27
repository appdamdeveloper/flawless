#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <string>

#include <memory>

#include "drop_folder.h"
#include "video_view.h"
#include "win32_window.h"

// Sent by a second copy of the app, so that the first one shows itself.
constexpr UINT kShowWindowMessage = WM_APP + 2;

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Closing only hides the window: files still arrive. Quit is in the tray.
  void AddTrayIcon();
  void Reveal();
  void ShowTrayMenu();
  // The popup about a received file, and the click on it.
  void NotifyFile(const std::string& path);
  void OpenNotified();

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      notify_channel_;
  std::wstring notified_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> pc_channel_;

  NOTIFYICONDATAW tray_{};
  UINT taskbar_created_ = 0;
  bool told_ = false;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Finds the folder where a dragged file was released.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      drop_channel_;

  // Shows the phone's screen.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      video_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
