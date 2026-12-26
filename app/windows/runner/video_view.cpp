#include "video_view.h"

#include <windows.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <wmcodecdsp.h>
#include <wrl/client.h>
#include <flutter/standard_method_codec.h>
#include <flutter_texture_registrar.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace {

using Microsoft::WRL::ComPtr;
using Clock = std::chrono::steady_clock;

struct Packet {
  std::vector<uint8_t> data;
  bool key;
  Clock::time_point arrived;
};

uint8_t Clamp(int value) {
  return static_cast<uint8_t>(std::min(255, std::max(0, value)));
}

// One decoder with its thread and texture.
class VideoView {
 public:
  explicit VideoView(FlutterDesktopTextureRegistrarRef textures)
      : textures_(textures) {
    FlutterDesktopTextureInfo info = {};
    info.type = kFlutterDesktopPixelBufferTexture;
    info.pixel_buffer_config.callback = &VideoView::CopyPixels;
    info.pixel_buffer_config.user_data = this;
    id_ = FlutterDesktopTextureRegistrarRegisterExternalTexture(textures_,
                                                                &info);
    thread_ = std::thread([this]() { Run(); });
  }

  int64_t id() const { return id_; }
  double milliseconds() const { return milliseconds_; }
  const char* error() const { return error_; }

  void Add(const std::vector<uint8_t>& data, bool key) {
    {
      std::lock_guard<std::mutex> lock(queue_mutex_);
      // Too far behind: continue from the next key frame.
      if (queue_.size() > 30) {
        queue_.clear();
        need_key_ = true;
      }
      if (need_key_ && !key) return;
      need_key_ = false;
      queue_.push_back({data, key, Clock::now()});
    }
    wake_.notify_one();
  }

  // Deletes |view| after Flutter stops using its texture.
  static void Destroy(VideoView* view) {
    {
      std::lock_guard<std::mutex> lock(view->queue_mutex_);
      view->stop_ = true;
    }
    view->wake_.notify_one();
    view->thread_.join();
    FlutterDesktopTextureRegistrarUnregisterExternalTexture(
        view->textures_, view->id_,
        [](void* data) { delete static_cast<VideoView*>(data); }, view);
  }

 private:
  // Called on the render thread; the lock is held until the release.
  static const FlutterDesktopPixelBuffer* CopyPixels(size_t, size_t,
                                                     void* data) {
    auto* view = static_cast<VideoView*>(data);
    view->pixel_mutex_.lock();
    if (view->front_.empty()) {
      view->pixel_mutex_.unlock();
      return nullptr;
    }
    view->pixels_.buffer = view->front_.data();
    view->pixels_.width = view->width_;
    view->pixels_.height = view->height_;
    view->pixels_.release_context = view;
    view->pixels_.release_callback = [](void* context) {
      static_cast<VideoView*>(context)->pixel_mutex_.unlock();
    };
    return &view->pixels_;
  }

  void Run() {
    const HRESULT com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const HRESULT mf = MFStartup(MF_VERSION);
    if (FAILED(mf) || !Open()) error_ = "Windows cannot decode this video.";
    for (;;) {
      Packet packet;
      {
        std::unique_lock<std::mutex> lock(queue_mutex_);
        wake_.wait(lock, [this]() { return stop_ || !queue_.empty(); });
        if (stop_) break;
        packet = std::move(queue_.front());
        queue_.pop_front();
      }
      if (decoder_) Decode(packet);
    }
    decoder_.Reset();
    if (SUCCEEDED(mf)) MFShutdown();
    if (SUCCEEDED(com)) CoUninitialize();
  }

  bool Open() {
    ComPtr<IMFTransform> decoder;
    if (FAILED(CoCreateInstance(CLSID_CMSH264DecoderMFT, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&decoder)))) {
      return false;
    }
    ComPtr<IMFAttributes> attributes;
    if (SUCCEEDED(decoder->GetAttributes(&attributes))) {
      attributes->SetUINT32(MF_LOW_LATENCY, TRUE);
    }
    ComPtr<IMFMediaType> input;
    if (FAILED(MFCreateMediaType(&input))) return false;
    input->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    input->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
    if (FAILED(decoder->SetInputType(0, input.Get(), 0))) return false;
    decoder_ = decoder;
    if (!ChooseOutput()) {
      decoder_.Reset();
      return false;
    }
    decoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    decoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
    return true;
  }

  // Picks NV12, and reads the picture's layout.
  bool ChooseOutput() {
    for (DWORD i = 0;; i++) {
      ComPtr<IMFMediaType> type;
      if (FAILED(decoder_->GetOutputAvailableType(0, i, &type))) return false;
      GUID subtype = {};
      type->GetGUID(MF_MT_SUBTYPE, &subtype);
      if (subtype != MFVideoFormat_NV12) continue;
      if (FAILED(decoder_->SetOutputType(0, type.Get(), 0))) return false;
      UINT32 width = 0;
      UINT32 height = 0;
      MFGetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, &width, &height);
      coded_height_ = height;
      stride_ = MFGetAttributeUINT32(type.Get(), MF_MT_DEFAULT_STRIDE, width);
      shown_width_ = width;
      shown_height_ = height;
      MFVideoArea area = {};
      if (SUCCEEDED(type->GetBlob(MF_MT_MINIMUM_DISPLAY_APERTURE,
                                  reinterpret_cast<UINT8*>(&area),
                                  sizeof(area), nullptr))) {
        shown_width_ = static_cast<UINT32>(area.Area.cx);
        shown_height_ = static_cast<UINT32>(area.Area.cy);
      }
      return true;
    }
  }

  static ComPtr<IMFSample> NewSample(DWORD size) {
    ComPtr<IMFSample> sample;
    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(MFCreateSample(&sample)) ||
        FAILED(MFCreateMemoryBuffer(size, &buffer)) ||
        FAILED(sample->AddBuffer(buffer.Get()))) {
      return nullptr;
    }
    return sample;
  }

  void Decode(const Packet& packet) {
    const DWORD size = static_cast<DWORD>(packet.data.size());
    if (size == 0) return;
    ComPtr<IMFSample> sample = NewSample(size);
    ComPtr<IMFMediaBuffer> buffer;
    BYTE* target = nullptr;
    if (!sample || FAILED(sample->GetBufferByIndex(0, &buffer)) ||
        FAILED(buffer->Lock(&target, nullptr, nullptr))) {
      return;
    }
    memcpy(target, packet.data.data(), size);
    buffer->Unlock();
    buffer->SetCurrentLength(size);
    sample->SetSampleTime(time_);
    time_ += 166667;  // 60 fps, in 100 ns units.
    HRESULT hr = decoder_->ProcessInput(0, sample.Get(), 0);
    if (hr == MF_E_NOTACCEPTING) {
      Drain(packet.arrived);
      hr = decoder_->ProcessInput(0, sample.Get(), 0);
    }
    if (SUCCEEDED(hr)) Drain(packet.arrived);
  }

  void Drain(Clock::time_point arrived) {
    for (int changes = 0; changes < 4;) {
      MFT_OUTPUT_STREAM_INFO info = {};
      if (FAILED(decoder_->GetOutputStreamInfo(0, &info))) return;
      ComPtr<IMFSample> sample = NewSample(info.cbSize);
      if (!sample) return;
      MFT_OUTPUT_DATA_BUFFER output = {};
      output.pSample = sample.Get();
      DWORD status = 0;
      const HRESULT hr = decoder_->ProcessOutput(0, 1, &output, &status);
      if (output.pEvents) output.pEvents->Release();
      if (hr == MF_E_TRANSFORM_STREAM_CHANGE) {
        // The real size is known now, or the phone was rotated.
        changes++;
        if (!ChooseOutput()) return;
        continue;
      }
      if (FAILED(hr)) return;  // Usually MF_E_TRANSFORM_NEED_MORE_INPUT.
      Show(sample.Get(), arrived);
    }
  }

  // NV12 (BT.601) to RGBA, then swaps it in front.
  void Show(IMFSample* sample, Clock::time_point arrived) {
    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(sample->ConvertToContiguousBuffer(&buffer))) return;
    BYTE* source = nullptr;
    DWORD length = 0;
    if (FAILED(buffer->Lock(&source, nullptr, &length))) return;
    const size_t width = shown_width_;
    const size_t height = shown_height_;
    const size_t stride = stride_;
    if (width > 0 && height > 0 && width <= stride && height <= coded_height_ &&
        length >= stride * coded_height_ * 3 / 2) {
      back_.resize(width * height * 4);
      const BYTE* chroma = source + stride * coded_height_;
      uint8_t* out = back_.data();
      for (size_t y = 0; y < height; y++) {
        const BYTE* luma = source + stride * y;
        const BYTE* uv = chroma + stride * (y / 2);
        for (size_t x = 0; x < width; x++) {
          const int c = 298 * (luma[x] - 16) + 128;
          const int d = uv[x & ~static_cast<size_t>(1)] - 128;
          const int e = uv[x | 1] - 128;
          *out++ = Clamp((c + 409 * e) >> 8);
          *out++ = Clamp((c - 100 * d - 208 * e) >> 8);
          *out++ = Clamp((c + 516 * d) >> 8);
          *out++ = 255;
        }
      }
      {
        std::lock_guard<std::mutex> lock(pixel_mutex_);
        front_.swap(back_);
        width_ = width;
        height_ = height;
      }
      FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(textures_,
                                                                      id_);
      const double took =
          std::chrono::duration<double, std::milli>(Clock::now() - arrived)
              .count();
      const double before = milliseconds_;
      milliseconds_ = before == 0 ? took : before * 0.9 + took * 0.1;
    }
    buffer->Unlock();
  }

  FlutterDesktopTextureRegistrarRef textures_;
  int64_t id_ = 0;

  std::mutex queue_mutex_;
  std::condition_variable wake_;
  std::deque<Packet> queue_;
  bool stop_ = false;
  bool need_key_ = true;

  // Used only by the decoding thread.
  ComPtr<IMFTransform> decoder_;
  std::vector<uint8_t> back_;
  size_t stride_ = 0;
  size_t coded_height_ = 0;
  size_t shown_width_ = 0;
  size_t shown_height_ = 0;
  LONGLONG time_ = 0;

  std::mutex pixel_mutex_;
  std::vector<uint8_t> front_;
  size_t width_ = 0;
  size_t height_ = 0;
  FlutterDesktopPixelBuffer pixels_ = {};

  std::atomic<double> milliseconds_{0};
  std::atomic<const char*> error_{""};
  std::thread thread_;
};

struct Holder {
  VideoView* view = nullptr;

  void Close() {
    if (view) VideoView::Destroy(view);
    view = nullptr;
  }
};

}  // namespace

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateVideoChannel(flutter::BinaryMessenger* messenger,
                   FlutterDesktopPluginRegistrarRef registrar) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "flawless/video",
          &flutter::StandardMethodCodec::GetInstance());
  auto textures = FlutterDesktopRegistrarGetTextureRegistrar(registrar);
  // Not deleted on exit: the process ends with the window.
  auto holder = std::make_shared<Holder>();
  channel->SetMethodCallHandler([textures, holder](const auto& call,
                                                   auto result) {
    const std::string& method = call.method_name();
    if (method == "open") {
      holder->Close();
      holder->view = new VideoView(textures);
      result->Success(flutter::EncodableValue(holder->view->id()));
    } else if (method == "keyFrame" || method == "frame") {
      const auto* data = std::get_if<std::vector<uint8_t>>(call.arguments());
      if (holder->view && data) {
        holder->view->Add(*data, method == "keyFrame");
      }
      result->Success();
    } else if (method == "status") {
      flutter::EncodableMap status;
      if (holder->view) {
        status[flutter::EncodableValue("ms")] =
            flutter::EncodableValue(holder->view->milliseconds());
        status[flutter::EncodableValue("error")] =
            flutter::EncodableValue(std::string(holder->view->error()));
      }
      result->Success(flutter::EncodableValue(status));
    } else if (method == "close") {
      holder->Close();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  return channel;
}
