// Must come before any header that brings in d3d10.h.
#include <d3d10_1.h>

#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include "pc_control.h"
#include "radio.h"

#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <shellapi.h>
#include <codecapi.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <strmif.h>
#include <wmcodecdsp.h>
#include <wrl/client.h>

#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;

#include "gpu_screen.h"

namespace {

constexpr int kMaxWidth = 1280;

constexpr int kFps = 30;
constexpr int kBitrate = 4000000;

// The main screen as BGRA, top row first. False on the lock screen.
bool Grab(int w, int h, std::vector<uint8_t>* pixels) {
  const int width = GetSystemMetrics(SM_CXSCREEN);
  const int height = GetSystemMetrics(SM_CYSCREEN);
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = w;
  info.bmiHeader.biHeight = -h;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  void* bits = nullptr;
  HDC screen = GetDC(nullptr);
  HDC memory = CreateCompatibleDC(screen);
  HBITMAP bitmap =
      CreateDIBSection(screen, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  BOOL ok = FALSE;
  if (bitmap) {
    HGDIOBJ old = SelectObject(memory, bitmap);
    SetStretchBltMode(memory, COLORONCOLOR);
    ok = StretchBlt(memory, 0, 0, w, h, screen, 0, 0, width, height,
                    SRCCOPY);
    CURSORINFO cursor = {sizeof(CURSORINFO)};
    if (ok && GetCursorInfo(&cursor) && (cursor.flags & CURSOR_SHOWING)) {
      DrawIcon(memory, MulDiv(cursor.ptScreenPos.x, w, width),
               MulDiv(cursor.ptScreenPos.y, h, height), cursor.hCursor);
    }
    GdiFlush();
    if (ok) {
      const auto* start = static_cast<const uint8_t*>(bits);
      pixels->assign(start, start + static_cast<size_t>(w) * h * 4);
    }
    SelectObject(memory, old);
    DeleteObject(bitmap);
  }
  DeleteDC(memory);
  ReleaseDC(nullptr, screen);
  return ok != FALSE;
}

void ToNv12(const std::vector<uint8_t>& bgra, int w, int h, uint8_t* out) {
  uint8_t* uv = out + w * h;
  for (int y = 0; y < h; y++) {
    const uint8_t* p = bgra.data() + static_cast<size_t>(y) * w * 4;
    for (int x = 0; x < w; x++, p += 4) {
      const int b = p[0], g = p[1], r = p[2];
      out[y * w + x] = static_cast<uint8_t>(
          ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16);
      if ((x & 1) == 0 && (y & 1) == 0) {
        const int at = (y / 2) * w + x;
        uv[at] = static_cast<uint8_t>(
            ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128);
        uv[at + 1] = static_cast<uint8_t>(
            ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128);
      }
    }
  }
}

// Windows' software H.264 encoder, one picture in and one out.
struct Encoder {
  ComPtr<IMFTransform> transform;
  ComPtr<ICodecAPI> codec;
  int width = 0;
  int height = 0;

  bool Type(int w, int h, const GUID& subtype, ComPtr<IMFMediaType>* type) {
    if (FAILED(MFCreateMediaType(type->ReleaseAndGetAddressOf()))) return false;
    IMFMediaType* t = type->Get();
    t->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    t->SetGUID(MF_MT_SUBTYPE, subtype);
    MFSetAttributeSize(t, MF_MT_FRAME_SIZE, w, h);
    MFSetAttributeRatio(t, MF_MT_FRAME_RATE, kFps, 1);
    t->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    return true;
  }

  bool Start(int w, int h) {
    if (transform && w == width && h == height) return true;
    static const HRESULT started = MFStartup(MF_VERSION);
    transform.Reset();
    codec.Reset();
    ComPtr<IMFTransform> next;
    ComPtr<IMFMediaType> output, input;
    if (FAILED(started) ||
        FAILED(CoCreateInstance(CLSID_CMSH264EncoderMFT, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&next))) ||
        FAILED(next.As(&codec))) {
      return false;
    }
    VARIANT low = {};
    low.vt = VT_BOOL;
    low.boolVal = VARIANT_TRUE;
    codec->SetValue(&CODECAPI_AVLowLatencyMode, &low);
    if (!Type(w, h, MFVideoFormat_H264, &output)) return false;
    output->SetUINT32(MF_MT_AVG_BITRATE, kBitrate);
    output->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_Base);
    if (FAILED(next->SetOutputType(0, output.Get(), 0)) ||
        !Type(w, h, MFVideoFormat_NV12, &input) ||
        FAILED(next->SetInputType(0, input.Get(), 0))) {
      return false;
    }
    next->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    transform = next;
    width = w;
    height = h;
    return true;
  }

  // Appends the encoded picture to [out]. [key] says if it is a key frame.
  void Encode(const std::vector<uint8_t>& bgra, bool force, bool* key,
              std::vector<uint8_t>* out) {
    const DWORD size = width * height * 3 / 2;
    ComPtr<IMFMediaBuffer> buffer;
    ComPtr<IMFSample> sample;
    BYTE* data = nullptr;
    if (FAILED(MFCreateMemoryBuffer(size, &buffer)) ||
        FAILED(buffer->Lock(&data, nullptr, nullptr))) {
      return;
    }
    ToNv12(bgra, width, height, data);
    buffer->Unlock();
    buffer->SetCurrentLength(size);
    if (FAILED(MFCreateSample(&sample))) return;
    sample->AddBuffer(buffer.Get());
    sample->SetSampleTime(static_cast<LONGLONG>(GetTickCount64()) * 10000);
    sample->SetSampleDuration(10000000 / kFps);
    if (force) {
      VARIANT one = {};
      one.vt = VT_UI4;
      one.ulVal = 1;
      codec->SetValue(&CODECAPI_AVEncVideoForceKeyFrame, &one);
    }
    if (FAILED(transform->ProcessInput(0, sample.Get(), 0))) return;

    MFT_OUTPUT_STREAM_INFO info = {};
    ComPtr<IMFMediaBuffer> encoded;
    ComPtr<IMFSample> result;
    if (FAILED(transform->GetOutputStreamInfo(0, &info)) ||
        FAILED(MFCreateMemoryBuffer(info.cbSize ? info.cbSize : size,
                                    &encoded)) ||
        FAILED(MFCreateSample(&result))) {
      return;
    }
    result->AddBuffer(encoded.Get());
    MFT_OUTPUT_DATA_BUFFER output = {};
    output.pSample = result.Get();
    DWORD status = 0;
    const HRESULT done = transform->ProcessOutput(0, 1, &output, &status);
    if (output.pEvents) output.pEvents->Release();
    DWORD length = 0;
    if (FAILED(done) || FAILED(encoded->Lock(&data, nullptr, &length))) return;
    *key = MFGetAttributeUINT32(result.Get(), MFSampleExtension_CleanPoint, 0);
    if (*key) AddHeader(data, length, out);
    out->insert(out->end(), data, data + length);
    encoded->Unlock();
  }

  // A key frame must start with SPS and PPS.
  void AddHeader(const BYTE* data, DWORD length, std::vector<uint8_t>* out) {
    for (DWORD i = 0; i + 3 < length && i < 64; i++) {
      if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 &&
          (data[i + 3] & 0x1f) == 7) {
        return;
      }
    }
    ComPtr<IMFMediaType> type;
    UINT8* header = nullptr;
    UINT32 count = 0;
    if (SUCCEEDED(transform->GetOutputCurrentType(0, &type)) &&
        SUCCEEDED(type->GetAllocatedBlob(MF_MT_MPEG_SEQUENCE_HEADER, &header,
                                         &count))) {
      out->insert(out->end(), header, header + count);
      CoTaskMemFree(header);
    }
  }
};

// Shared with the capture thread, which keeps the window thread free.
struct Stream {
  std::mutex lock;
  std::deque<std::vector<uint8_t>> ready;
  ULONGLONG asked = 0;
  bool running = false;
  bool key = false;
  bool failed = false;
};

Stream& Shared() {
  static Stream* stream = new Stream();  // Lives as long as the app.
  return *stream;
}

// Key flag, width and height (2 bytes each), then H.264. False when the screen
// cannot be read.
bool Picture(Encoder* encoder, bool force, std::vector<uint8_t>* out) {
  const int width = GetSystemMetrics(SM_CXSCREEN);
  const int height = GetSystemMetrics(SM_CYSCREEN);
  if (width <= 0 || height <= 0) return false;
  const int w = (width > kMaxWidth ? kMaxWidth : width) & ~1;
  const int h = MulDiv(height, w, width) & ~1;
  std::vector<uint8_t> pixels;
  if (!Grab(w, h, &pixels) || !encoder->Start(w, h)) return false;
  *out = {0, static_cast<uint8_t>(w >> 8), static_cast<uint8_t>(w & 255),
          static_cast<uint8_t>(h >> 8), static_cast<uint8_t>(h & 255)};
  bool key = false;
  encoder->Encode(pixels, force, &key, out);
  (*out)[0] = key ? 1 : 0;
  return true;
}

// Runs while the phone asks. No picture is dropped: it waits instead.
void Capture() {
  Stream& stream = Shared();
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  {
    Encoder encoder;
    std::unique_ptr<GpuScreen> gpu;
    ULONGLONG retry = 0;  // When to try the graphics card again.
    bool was_gpu = false;
    while (true) {
      const ULONGLONG started = GetTickCount64();
      bool force = false;
      bool full = false;
      {
        std::lock_guard<std::mutex> guard(stream.lock);
        if (started - stream.asked > 2000) {
          stream.running = false;
          break;
        }
        full = stream.ready.size() >= 2;
        if (!full) {
          force = stream.key;
          stream.key = false;
        }
      }
      if (full) {
        Sleep(4);
        continue;
      }
      std::vector<std::vector<uint8_t>> pictures;
      bool ok = false;
      if (!gpu && started >= retry) gpu = std::make_unique<GpuScreen>();
      if (gpu) {
        ok = gpu->Next(force, &pictures);
        if (!ok) {
          gpu.reset();
          retry = started + 5000;
        }
      }
      if (ok) {
        was_gpu = true;
      } else {
        std::vector<uint8_t> out;
        // After the card stops, the processor starts with a key frame.
        ok = Picture(&encoder, force || was_gpu, &out);
        was_gpu = false;
        if (out.size() > 5) pictures.push_back(std::move(out));
      }
      {
        std::lock_guard<std::mutex> guard(stream.lock);
        stream.failed = !ok;
        if (!ok && force) stream.key = true;
        for (auto& picture : pictures) {
          stream.ready.push_back(std::move(picture));
        }
      }
      const ULONGLONG spent = GetTickCount64() - started;
      if (!ok) {
        Sleep(500);
      } else if (spent < 1000 / kFps) {
        Sleep(static_cast<DWORD>(1000 / kFps - spent));
      }
    }
  }
  CoUninitialize();
}

// The oldest ready picture; 5 zero bytes when none is ready yet, and empty
// when the screen cannot be read.
std::vector<uint8_t> Video(bool force) {
  Stream& stream = Shared();
  std::lock_guard<std::mutex> guard(stream.lock);
  stream.asked = GetTickCount64();
  if (force) {
    stream.ready.clear();
    stream.key = true;
  }
  if (!stream.running) {
    stream.running = true;
    stream.key = true;
    stream.failed = false;
    stream.ready.clear();
    std::thread(Capture).detach();
  }
  if (stream.failed) return {};
  if (stream.ready.empty()) return std::vector<uint8_t>(5, 0);
  std::vector<uint8_t> out = std::move(stream.ready.front());
  stream.ready.pop_front();
  return out;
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

void Input(const std::string& action, double x, double y) {
  if (action.rfind("text:", 0) == 0) return Type(action.substr(5));
  if (action == "key:enter") return Press(VK_RETURN);
  if (action == "key:backspace") return Press(VK_BACK);
  if (action == "key:escape") return Press(VK_ESCAPE);
  if (action == "key:windows") return Press(VK_LWIN);

  if (action == "to") {
    // The finger's place, as parts of the screen.
    SetCursorPos(static_cast<int>(x * GetSystemMetrics(SM_CXSCREEN)),
                 static_cast<int>(y * GetSystemMetrics(SM_CYSCREEN)));
    Mouse(MOUSEEVENTF_MOVE);  // So that a drag notices the new place.
    return;
  }
  if (action == "down") return Mouse(MOUSEEVENTF_LEFTDOWN);
  if (action == "up") return Mouse(MOUSEEVENTF_LEFTUP);
  if (action == "move") {
    // [x] and [y] are steps here, as parts of the screen.
    POINT at = {};
    GetCursorPos(&at);
    SetCursorPos(
        at.x + static_cast<int>(x * GetSystemMetrics(SM_CXSCREEN)),
        at.y + static_cast<int>(y * GetSystemMetrics(SM_CYSCREEN)));
    Mouse(MOUSEEVENTF_MOVE);
    return;
  }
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
        const std::string& method = call.method_name();
        if (method == "nearbyStart") {
          const auto* values =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (values) {
            const auto name = values->find(flutter::EncodableValue("name"));
            const auto port = values->find(flutter::EncodableValue("port"));
            if (name != values->end() && port != values->end()) {
              const auto* text = std::get_if<std::string>(&name->second);
              const auto* number = std::get_if<int32_t>(&port->second);
              if (text && number) RadioStart(text->c_str(), *number);
            }
          }
          result->Success();
          return;
        }
        if (method == "nearbyStatus") {
          result->Success(flutter::EncodableValue(RadioStatus()));
          return;
        }
        if (method == "nearbyStop") {
          RadioStop();
          result->Success();
          return;
        }
        if (method == "radioSettings") {
          ShellExecuteW(nullptr, L"open", L"ms-settings:bluetooth", nullptr,
                        nullptr, SW_SHOWNORMAL);
          result->Success();
          return;
        }
        if (call.method_name() == "video" || call.method_name() == "key") {
          result->Success(
              flutter::EncodableValue(Video(call.method_name() == "key")));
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
