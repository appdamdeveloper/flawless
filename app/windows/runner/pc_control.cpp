#include "pc_control.h"

#include <flutter/standard_method_codec.h>
#include <objidl.h>
#include <wincodec.h>
#include <windows.h>
#include <wrl/client.h>

#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

namespace {

constexpr int kMaxWidth = 1280;

// The screen with the mouse on it, scaled down. Null on the lock screen.
HBITMAP Grab() {
  const int width = GetSystemMetrics(SM_CXSCREEN);
  const int height = GetSystemMetrics(SM_CYSCREEN);
  if (width <= 0 || height <= 0) return nullptr;
  const int w = width > kMaxWidth ? kMaxWidth : width;
  const int h = MulDiv(height, w, width);

  HDC screen = GetDC(nullptr);
  HDC memory = CreateCompatibleDC(screen);
  HBITMAP bitmap = CreateCompatibleBitmap(screen, w, h);
  HGDIOBJ old = SelectObject(memory, bitmap);
  SetStretchBltMode(memory, HALFTONE);
  SetBrushOrgEx(memory, 0, 0, nullptr);
  const BOOL ok = StretchBlt(memory, 0, 0, w, h, screen, 0, 0, width, height,
                             SRCCOPY | CAPTUREBLT);
  CURSORINFO cursor = {sizeof(CURSORINFO)};
  if (ok && GetCursorInfo(&cursor) && (cursor.flags & CURSOR_SHOWING)) {
    DrawIcon(memory, MulDiv(cursor.ptScreenPos.x, w, width),
             MulDiv(cursor.ptScreenPos.y, h, height), cursor.hCursor);
  }
  SelectObject(memory, old);
  DeleteDC(memory);
  ReleaseDC(nullptr, screen);
  if (!ok) {
    DeleteObject(bitmap);
    return nullptr;
  }
  return bitmap;
}

std::vector<uint8_t> Jpeg(HBITMAP bitmap) {
  std::vector<uint8_t> bytes;
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICBitmap> source;
  ComPtr<IWICFormatConverter> converter;
  ComPtr<IStream> stream;
  ComPtr<IWICBitmapEncoder> encoder;
  ComPtr<IWICBitmapFrameEncode> frame;
  ComPtr<IPropertyBag2> options;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory))) ||
      FAILED(factory->CreateBitmapFromHBITMAP(bitmap, nullptr,
                                              WICBitmapIgnoreAlpha, &source)) ||
      FAILED(factory->CreateFormatConverter(&converter)) ||
      FAILED(converter->Initialize(source.Get(), GUID_WICPixelFormat24bppBGR,
                                   WICBitmapDitherTypeNone, nullptr, 0.0,
                                   WICBitmapPaletteTypeCustom)) ||
      FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) ||
      FAILED(factory->CreateEncoder(GUID_ContainerFormatJpeg, nullptr,
                                    &encoder)) ||
      FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache)) ||
      FAILED(encoder->CreateNewFrame(&frame, &options))) {
    return bytes;
  }
  wchar_t quality_name[] = L"ImageQuality";
  PROPBAG2 property = {};
  property.pstrName = quality_name;
  VARIANT quality = {};
  quality.vt = VT_R4;
  quality.fltVal = 0.55f;
  options->Write(1, &property, &quality);
  if (FAILED(frame->Initialize(options.Get())) ||
      FAILED(frame->WriteSource(converter.Get(), nullptr)) ||
      FAILED(frame->Commit()) || FAILED(encoder->Commit())) {
    return bytes;
  }
  STATSTG stat = {};
  if (FAILED(stream->Stat(&stat, STATFLAG_NONAME))) return bytes;
  bytes.resize(static_cast<size_t>(stat.cbSize.QuadPart));
  LARGE_INTEGER start = {};
  stream->Seek(start, STREAM_SEEK_SET, nullptr);
  ULONG read = 0;
  stream->Read(bytes.data(), static_cast<ULONG>(bytes.size()), &read);
  bytes.resize(read);
  return bytes;
}

void Mouse(DWORD flags, DWORD data = 0) {
  INPUT input = {};
  input.type = INPUT_MOUSE;
  input.mi.dwFlags = flags;
  input.mi.mouseData = data;
  SendInput(1, &input, sizeof(INPUT));
}

void Key(WORD key, WORD scan, DWORD flags) {
  INPUT input = {};
  input.type = INPUT_KEYBOARD;
  input.ki.wVk = key;
  input.ki.wScan = scan;
  input.ki.dwFlags = flags;
  SendInput(1, &input, sizeof(INPUT));
}

void Press(WORD key) {
  Key(key, 0, 0);
  Key(key, 0, KEYEVENTF_KEYUP);
}

void Type(const std::string& text) {
  const int size =
      MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  if (size <= 1) return;
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, &wide[0], size);
  wide.resize(size - 1);
  for (const wchar_t c : wide) {
    Key(0, c, KEYEVENTF_UNICODE);
    Key(0, c, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP);
  }
}

// [x] and [y] are parts of the screen, from 0 to 1.
void Input(const std::string& action, double x, double y) {
  if (action.rfind("text:", 0) == 0) return Type(action.substr(5));
  if (action == "key:enter") return Press(VK_RETURN);
  if (action == "key:backspace") return Press(VK_BACK);
  if (action == "key:escape") return Press(VK_ESCAPE);
  if (action == "key:windows") return Press(VK_LWIN);

  SetCursorPos(static_cast<int>(x * (GetSystemMetrics(SM_CXSCREEN) - 1)),
               static_cast<int>(y * (GetSystemMetrics(SM_CYSCREEN) - 1)));
  if (action == "click") {
    Mouse(MOUSEEVENTF_LEFTDOWN);
    Mouse(MOUSEEVENTF_LEFTUP);
  } else if (action == "right") {
    Mouse(MOUSEEVENTF_RIGHTDOWN);
    Mouse(MOUSEEVENTF_RIGHTUP);
  } else if (action == "scrollup") {
    Mouse(MOUSEEVENTF_WHEEL, static_cast<DWORD>(WHEEL_DELTA));
  } else if (action == "scrolldown") {
    Mouse(MOUSEEVENTF_WHEEL, static_cast<DWORD>(-WHEEL_DELTA));
  }
}

}  // namespace

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreatePcChannel(flutter::BinaryMessenger* messenger) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "flawless/pc",
          &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "shot") {
          HBITMAP bitmap = Grab();
          std::vector<uint8_t> bytes;
          if (bitmap) {
            bytes = Jpeg(bitmap);
            DeleteObject(bitmap);
          }
          result->Success(flutter::EncodableValue(bytes));
          return;
        }
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (call.method_name() != "input" || !args) {
          result->NotImplemented();
          return;
        }
        const auto find = [args](const char* name) {
          const auto found = args->find(flutter::EncodableValue(name));
          return found == args->end() ? nullptr : &found->second;
        };
        const auto* action_value = find("action");
        const auto* x_value = find("x");
        const auto* y_value = find("y");
        const auto* action =
            action_value ? std::get_if<std::string>(action_value) : nullptr;
        const auto* x = x_value ? std::get_if<double>(x_value) : nullptr;
        const auto* y = y_value ? std::get_if<double>(y_value) : nullptr;
        if (action && x && y) Input(*action, *x, *y);
        result->Success();
      });
  return channel;
}
