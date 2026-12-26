#include "drop_folder.h"

#include <exdisp.h>
#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <wrl/client.h>

#include <string>

#include "utils.h"

namespace {

using Microsoft::WRL::ComPtr;

// The path that an Explorer view shows, empty for places like "This PC".
std::wstring ViewFolder(IShellBrowser* browser) {
  ComPtr<IShellView> view;
  ComPtr<IFolderView> folder_view;
  ComPtr<IPersistFolder2> folder;
  if (FAILED(browser->QueryActiveShellView(&view)) ||
      FAILED(view.As(&folder_view)) ||
      FAILED(folder_view->GetFolder(IID_PPV_ARGS(&folder)))) {
    return L"";
  }
  PIDLIST_ABSOLUTE pidl = nullptr;
  if (FAILED(folder->GetCurFolder(&pidl))) return L"";
  wchar_t path[MAX_PATH] = {};
  const BOOL ok = ::SHGetPathFromIDListW(pidl, path);
  ::CoTaskMemFree(pidl);
  return ok ? path : L"";
}

std::wstring ExplorerFolder(HWND top) {
  ComPtr<IShellWindows> windows;
  if (FAILED(::CoCreateInstance(CLSID_ShellWindows, nullptr, CLSCTX_ALL,
                                IID_PPV_ARGS(&windows)))) {
    return L"";
  }
  // Windows 11 tabs share one window; the first child is the visible tab.
  const HWND active_tab =
      ::FindWindowExW(top, nullptr, L"ShellTabWindowClass", nullptr);
  long count = 0;
  windows->get_Count(&count);
  for (long i = 0; i < count; i++) {
    VARIANT index;
    ::VariantInit(&index);
    index.vt = VT_I4;
    index.lVal = i;
    ComPtr<IDispatch> item;
    ComPtr<IWebBrowserApp> app;
    SHANDLE_PTR handle = 0;
    if (windows->Item(index, &item) != S_OK || FAILED(item.As(&app)) ||
        FAILED(app->get_HWND(&handle)) ||
        reinterpret_cast<HWND>(handle) != top) {
      continue;
    }
    ComPtr<IShellBrowser> browser;
    if (FAILED(::IUnknown_QueryService(app.Get(), SID_STopLevelBrowser,
                                       IID_PPV_ARGS(&browser)))) {
      continue;
    }
    HWND tab = nullptr;
    if (active_tab != nullptr &&
        (FAILED(browser->GetWindow(&tab)) || tab != active_tab)) {
      continue;
    }
    return ViewFolder(browser.Get());
  }
  return L"";
}

std::wstring DesktopFolder() {
  PWSTR path = nullptr;
  std::wstring result;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_Desktop, 0, nullptr, &path))) {
    result = path;
  }
  ::CoTaskMemFree(path);
  return result;
}

flutter::EncodableValue FolderUnderCursor(HWND own_window) {
  POINT point;
  if (!::GetCursorPos(&point)) return flutter::EncodableValue("");
  const HWND top = ::GetAncestor(::WindowFromPoint(point), GA_ROOT);
  if (top == own_window) return flutter::EncodableValue();
  wchar_t name[64] = {};
  ::GetClassNameW(top, name, 64);
  const std::wstring kind = name;
  std::wstring folder;
  if (kind == L"Progman" || kind == L"WorkerW") {
    folder = DesktopFolder();
  } else if (kind == L"CabinetWClass") {
    folder = ExplorerFolder(top);
  }
  return flutter::EncodableValue(
      folder.empty() ? std::string() : Utf8FromUtf16(folder.c_str()));
}

}  // namespace

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateDropChannel(flutter::BinaryMessenger* messenger, HWND own_window) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "flawless/drop",
          &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([own_window](const auto& call, auto result) {
    if (call.method_name() == "folder") {
      result->Success(FolderUnderCursor(own_window));
    } else {
      result->NotImplemented();
    }
  });
  return channel;
}
