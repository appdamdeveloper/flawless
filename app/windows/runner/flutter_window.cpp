#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "pc_control.h"
#include "resource.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kOpenCommand = 1;
constexpr UINT kQuitCommand = 2;
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  drop_channel_ = CreateDropChannel(
      flutter_controller_->engine()->messenger(), GetHandle());
  video_channel_ = CreateVideoChannel(
      flutter_controller_->engine()->messenger(),
      flutter_controller_->engine()->GetRegistrarForPlugin("FlawlessVideo"));
  notify_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "flawless/notify",
          &flutter::StandardMethodCodec::GetInstance());
  notify_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* path = std::get_if<std::string>(call.arguments());
        if (call.method_name() == "file" && path) {
          NotifyFile(*path);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
  pc_channel_ = CreatePcChannel(flutter_controller_->engine()->messenger());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  AddTrayIcon();

  return true;
}

void FlutterWindow::AddTrayIcon() {
  tray_ = {};
  tray_.cbSize = sizeof(tray_);
  tray_.hWnd = GetHandle();
  tray_.uID = 1;
  tray_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_.uCallbackMessage = kTrayMessage;
  tray_.hIcon = LoadIcon(GetModuleHandle(nullptr),
                         MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_.szTip, L"Flawless");
  Shell_NotifyIconW(NIM_ADD, &tray_);
}

void FlutterWindow::Reveal() {
  ShowWindow(GetHandle(), IsIconic(GetHandle()) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(GetHandle());
}

void FlutterWindow::ShowTrayMenu() {
  POINT cursor;
  GetCursorPos(&cursor);
  HMENU menu = CreatePopupMenu();
  AppendMenuW(menu, MF_STRING, kOpenCommand, L"Open Flawless");
  AppendMenuW(menu, MF_STRING, kQuitCommand, L"Quit");
  // Without this the menu stays open after a click elsewhere.
  SetForegroundWindow(GetHandle());
  const BOOL command =
      TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, cursor.x, cursor.y,
                     0, GetHandle(), nullptr);
  DestroyMenu(menu);
  if (command == static_cast<BOOL>(kOpenCommand)) {
    Reveal();
  } else if (command == static_cast<BOOL>(kQuitCommand)) {
    DestroyWindow(GetHandle());
  }
}

void FlutterWindow::NotifyFile(const std::string& path) {
  const int size =
      MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, nullptr, 0);
  if (size <= 1) return;
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, path.c_str(), -1, &wide[0], size);
  wide.resize(size - 1);
  for (auto& c : wide) {
    if (c == L'/') c = L'\\';
  }
  notified_ = wide;

  NOTIFYICONDATAW note = tray_;
  note.uFlags = NIF_INFO;
  wcscpy_s(note.szInfoTitle, L"File received");
  const std::wstring name = wide.substr(wide.find_last_of(L'\\') + 1);
  wcsncpy_s(note.szInfo, name.c_str(), _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &note);
}

void FlutterWindow::OpenNotified() {
  if (notified_.empty()) {
    Reveal();
    return;
  }
  const std::wstring select = L"/select,\"" + notified_ + L"\"";
  ShellExecuteW(nullptr, L"open", L"explorer.exe", select.c_str(), nullptr,
                SW_SHOWNORMAL);
}

void FlutterWindow::OnDestroy() {
  notify_channel_ = nullptr;
  pc_channel_ = nullptr;
  if (tray_.cbSize != 0) {
    Shell_NotifyIconW(NIM_DELETE, &tray_);
    tray_.cbSize = 0;
  }
  drop_channel_ = nullptr;
  video_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Before Flutter, which would treat closing as quitting.
  if (message == WM_CLOSE) {
    ShowWindow(hwnd, SW_HIDE);
    if (!told_) {
      told_ = true;
      notified_.clear();
      NOTIFYICONDATAW note = tray_;
      note.uFlags = NIF_INFO;
      wcscpy_s(note.szInfoTitle, L"Flawless is still running");
      wcscpy_s(note.szInfo, L"Files still arrive. Right-click the icon to quit.");
      Shell_NotifyIconW(NIM_MODIFY, &note);
    }
    return 0;
  }
  // The installer or Windows asks the app to end.
  if (message == WM_ENDSESSION && wparam) {
    DestroyWindow(hwnd);
    return 0;
  }
  if (message == kTrayMessage) {
    if (LOWORD(lparam) == WM_LBUTTONUP) Reveal();
    if (LOWORD(lparam) == WM_RBUTTONUP) ShowTrayMenu();
    if (LOWORD(lparam) == NIN_BALLOONUSERCLICK) OpenNotified();
    return 0;
  }
  if (message == kShowWindowMessage) {
    Reveal();
    return 0;
  }
  if (taskbar_created_ != 0 && message == taskbar_created_) AddTrayIcon();

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
