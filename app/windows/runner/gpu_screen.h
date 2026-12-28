// The screen captured (DXGI duplication), scaled and encoded on the graphics
// card. Any failure returns false, and the caller uses the processor instead.
#ifndef RUNNER_GPU_SCREEN_H_
#define RUNNER_GPU_SCREEN_H_

#include <windows.h>
#include <codecapi.h>
#include <d3d10_1.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <strmif.h>
#include <wrl/client.h>

#include <cstdint>
#include <vector>

#define GPU_TRY(call) \
  if (FAILED(call)) return false

class GpuScreen {
  template <class T>
  using Ptr = Microsoft::WRL::ComPtr<T>;

 public:
  ~GpuScreen() {
    if (activate_) activate_->ShutdownObject();
  }

  // Appends ready pictures: flags (1 key, 2 graphics card), width and height,
  // then H.264. [force] asks for a key frame.
  bool Next(bool force, std::vector<std::vector<uint8_t>>* out) {
    if (!started_) {
      started_ = true;
      ok_ = Start();
    }
    if (!ok_) return false;
    ok_ = Frame(force, out);
    return ok_;
  }

 private:
  static constexpr int kSlots = 4;
  static constexpr int kMax = 1920;

  bool Start() {
    static const HRESULT mf = MFStartup(MF_VERSION);
    GPU_TRY(mf);
    return Duplicate() && Processor() && Encoder();
  }

  // The device must be on the card that drives the main screen.
  bool Duplicate() {
    Ptr<IDXGIFactory1> factory;
    GPU_TRY(CreateDXGIFactory1(IID_PPV_ARGS(&factory)));
    Ptr<IDXGIAdapter1> adapter;
    for (UINT a = 0; factory->EnumAdapters1(a, &adapter) == S_OK; a++) {
      Ptr<IDXGIOutput> output;
      for (UINT o = 0; adapter->EnumOutputs(o, &output) == S_OK; o++) {
        DXGI_OUTPUT_DESC desc = {};
        output->GetDesc(&desc);
        if (desc.DesktopCoordinates.left != 0 ||
            desc.DesktopCoordinates.top != 0 ||
            desc.Rotation > DXGI_MODE_ROTATION_IDENTITY) {
          continue;
        }
        GPU_TRY(D3D11CreateDevice(
            adapter.Get(), D3D_DRIVER_TYPE_UNKNOWN, nullptr,
            D3D11_CREATE_DEVICE_BGRA_SUPPORT |
                D3D11_CREATE_DEVICE_VIDEO_SUPPORT,
            nullptr, 0, D3D11_SDK_VERSION, &device_, nullptr, &context_));
        Ptr<ID3D10Multithread> threads;
        GPU_TRY(device_.As(&threads));
        threads->SetMultithreadProtected(TRUE);
        Ptr<IDXGIOutput1> output1;
        GPU_TRY(output.As(&output1));
        GPU_TRY(output1->DuplicateOutput(device_.Get(), &duplication_));
        DXGI_OUTDUPL_DESC screen = {};
        duplication_->GetDesc(&screen);
        left_ = desc.DesktopCoordinates.left;
        top_ = desc.DesktopCoordinates.top;
        screen_w_ = screen.ModeDesc.Width;
        screen_h_ = screen.ModeDesc.Height;
        width_ = (screen_w_ > kMax ? kMax : screen_w_) & ~1;
        height_ = MulDiv(screen_h_, width_, screen_w_) & ~1;
        return true;
      }
    }
    return false;
  }

  bool Texture(int w, int h, DXGI_FORMAT format, UINT misc,
               Ptr<ID3D11Texture2D>* texture) {
    D3D11_TEXTURE2D_DESC desc = {};
    desc.Width = w;
    desc.Height = h;
    desc.MipLevels = 1;
    desc.ArraySize = 1;
    desc.Format = format;
    desc.SampleDesc.Count = 1;
    desc.BindFlags = D3D11_BIND_RENDER_TARGET;
    desc.MiscFlags = misc;
    GPU_TRY(device_->CreateTexture2D(&desc, nullptr,
                                     texture->ReleaseAndGetAddressOf()));
    return true;
  }

  // Scales the BGRA screen into NV12 pictures.
  bool Processor() {
    GPU_TRY(device_.As(&video_));
    GPU_TRY(context_.As(&video_context_));
    D3D11_VIDEO_PROCESSOR_CONTENT_DESC content = {};
    content.InputFrameFormat = D3D11_VIDEO_FRAME_FORMAT_PROGRESSIVE;
    content.InputWidth = screen_w_;
    content.InputHeight = screen_h_;
    content.OutputWidth = width_;
    content.OutputHeight = height_;
    content.Usage = D3D11_VIDEO_USAGE_PLAYBACK_NORMAL;
    GPU_TRY(video_->CreateVideoProcessorEnumerator(&content, &enumerator_));
    GPU_TRY(video_->CreateVideoProcessor(enumerator_.Get(), 0, &processor_));
    if (!Texture(screen_w_, screen_h_, DXGI_FORMAT_B8G8R8A8_UNORM, 0, &last_) ||
        !Texture(screen_w_, screen_h_, DXGI_FORMAT_B8G8R8A8_UNORM,
                 D3D11_RESOURCE_MISC_GDI_COMPATIBLE, &drawn_)) {
      return false;
    }
    D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC in = {};
    in.ViewDimension = D3D11_VPIV_DIMENSION_TEXTURE2D;
    GPU_TRY(video_->CreateVideoProcessorInputView(
        drawn_.Get(), enumerator_.Get(), &in, &input_view_));
    D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC to = {};
    to.ViewDimension = D3D11_VPOV_DIMENSION_TEXTURE2D;
    for (int i = 0; i < kSlots; i++) {
      if (!Texture(width_, height_, DXGI_FORMAT_NV12, 0, &slots_[i])) {
        return false;
      }
      GPU_TRY(video_->CreateVideoProcessorOutputView(
          slots_[i].Get(), enumerator_.Get(), &to, &views_[i]));
    }
    return true;
  }

  // A laptop may list the encoders of two cards: take the one that accepts
  // this device.
  bool Encoder() {
    UINT token = 0;
    GPU_TRY(MFCreateDXGIDeviceManager(&token, &manager_));
    GPU_TRY(manager_->ResetDevice(device_.Get(), token));
    MFT_REGISTER_TYPE_INFO h264 = {MFMediaType_Video, MFVideoFormat_H264};
    IMFActivate** found = nullptr;
    UINT32 count = 0;
    GPU_TRY(MFTEnumEx(MFT_CATEGORY_VIDEO_ENCODER,
                      MFT_ENUM_FLAG_HARDWARE | MFT_ENUM_FLAG_SORTANDFILTER,
                      nullptr, &h264, &found, &count));
    for (UINT32 i = 0; i < count; i++) {
      if (!transform_) {
        if (Use(found[i])) {
          activate_ = found[i];
        } else {
          transform_.Reset();
          events_.Reset();
          codec_.Reset();
          found[i]->ShutdownObject();
        }
      }
      found[i]->Release();
    }
    CoTaskMemFree(found);
    return transform_ != nullptr;
  }

  bool Use(IMFActivate* activate) {
    GPU_TRY(activate->ActivateObject(IID_PPV_ARGS(&transform_)));
    Ptr<IMFAttributes> attributes;
    GPU_TRY(transform_->GetAttributes(&attributes));
    GPU_TRY(attributes->SetUINT32(MF_TRANSFORM_ASYNC_UNLOCK, TRUE));
    GPU_TRY(transform_->ProcessMessage(
        MFT_MESSAGE_SET_D3D_MANAGER,
        reinterpret_cast<ULONG_PTR>(manager_.Get())));
    GPU_TRY(transform_.As(&events_));
    GPU_TRY(transform_.As(&codec_));
    VARIANT yes = {};
    yes.vt = VT_BOOL;
    yes.boolVal = VARIANT_TRUE;
    codec_->SetValue(&CODECAPI_AVLowLatencyMode, &yes);
    Ptr<IMFMediaType> output, input;
    if (!Type(MFVideoFormat_H264, &output)) return false;
    output->SetUINT32(MF_MT_AVG_BITRATE, 8000000);
    output->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_Base);
    GPU_TRY(transform_->SetOutputType(0, output.Get(), 0));
    if (!Type(MFVideoFormat_NV12, &input)) return false;
    GPU_TRY(transform_->SetInputType(0, input.Get(), 0));
    GPU_TRY(transform_->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0));
    GPU_TRY(transform_->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0));
    return true;
  }

  bool Type(const GUID& subtype, Ptr<IMFMediaType>* type) {
    GPU_TRY(MFCreateMediaType(type->ReleaseAndGetAddressOf()));
    IMFMediaType* t = type->Get();
    t->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    t->SetGUID(MF_MT_SUBTYPE, subtype);
    MFSetAttributeSize(t, MF_MT_FRAME_SIZE, width_, height_);
    MFSetAttributeRatio(t, MF_MT_FRAME_RATE, 30, 1);
    t->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    return true;
  }

  bool Frame(bool force, std::vector<std::vector<uint8_t>>* out) {
    DXGI_OUTDUPL_FRAME_INFO info = {};
    Ptr<IDXGIResource> resource;
    const HRESULT got = duplication_->AcquireNextFrame(have_screen_ ? 0 : 200,
                                                       &info, &resource);
    if (SUCCEEDED(got)) {
      Ptr<ID3D11Texture2D> texture;
      if (info.LastPresentTime.QuadPart != 0 &&
          SUCCEEDED(resource.As(&texture))) {
        context_->CopyResource(last_.Get(), texture.Get());
        have_screen_ = true;
      }
      duplication_->ReleaseFrame();
    } else if (got != DXGI_ERROR_WAIT_TIMEOUT) {
      return false;  // Lock screen, new resolution: start again later.
    }
    if (!have_screen_) return true;
    wanted_key_ = wanted_key_ || force;
    if (!Pump(out, [this] { return needs_ > 0; })) return false;
    context_->CopyResource(drawn_.Get(), last_.Get());
    Cursor();
    D3D11_VIDEO_PROCESSOR_STREAM stream = {};
    stream.Enable = TRUE;
    stream.pInputSurface = input_view_.Get();
    GPU_TRY(video_context_->VideoProcessorBlt(
        processor_.Get(), views_[slot_].Get(), 0, 1, &stream));
    Ptr<IMFMediaBuffer> buffer;
    Ptr<IMFSample> sample;
    GPU_TRY(MFCreateDXGISurfaceBuffer(__uuidof(ID3D11Texture2D),
                                      slots_[slot_].Get(), 0, FALSE, &buffer));
    slot_ = (slot_ + 1) % kSlots;
    GPU_TRY(MFCreateSample(&sample));
    sample->AddBuffer(buffer.Get());
    sample->SetSampleTime(static_cast<LONGLONG>(GetTickCount64()) * 10000);
    sample->SetSampleDuration(10000000 / 30);
    if (wanted_key_) {
      VARIANT one = {};
      one.vt = VT_UI4;
      one.ulVal = 1;
      codec_->SetValue(&CODECAPI_AVEncVideoForceKeyFrame, &one);
      wanted_key_ = false;
    }
    GPU_TRY(transform_->ProcessInput(0, sample.Get(), 0));
    needs_--;
    // The picture is ready now, or with the next call.
    const size_t before = out->size();
    const ULONGLONG start = GetTickCount64();
    return Pump(out, [this, out, before, start] {
      return out->size() > before || GetTickCount64() - start > 30;
    });
  }

  // The duplicated picture has no cursor.
  void Cursor() {
    CURSORINFO cursor = {sizeof(CURSORINFO)};
    Ptr<IDXGISurface1> surface;
    HDC dc = nullptr;
    if (!GetCursorInfo(&cursor) || !(cursor.flags & CURSOR_SHOWING) ||
        FAILED(drawn_.As(&surface)) || FAILED(surface->GetDC(FALSE, &dc))) {
      return;
    }
    ICONINFO icon = {};
    if (GetIconInfo(cursor.hCursor, &icon)) {
      DrawIconEx(dc, cursor.ptScreenPos.x - left_ - icon.xHotspot,
                 cursor.ptScreenPos.y - top_ - icon.yHotspot, cursor.hCursor,
                 0, 0, 0, nullptr, DI_NORMAL);
      if (icon.hbmMask) DeleteObject(icon.hbmMask);
      if (icon.hbmColor) DeleteObject(icon.hbmColor);
    }
    surface->ReleaseDC(nullptr);
  }

  // Handles the encoder's events until [done]. False if it stops answering.
  template <class Done>
  bool Pump(std::vector<std::vector<uint8_t>>* out, Done done) {
    const ULONGLONG start = GetTickCount64();
    while (true) {
      Ptr<IMFMediaEvent> event;
      const HRESULT got = events_->GetEvent(MF_EVENT_FLAG_NO_WAIT, &event);
      if (got == MF_E_NO_EVENTS_AVAILABLE) {
        if (done()) return true;
        if (GetTickCount64() - start > 500) return false;
        Sleep(1);
        continue;
      }
      GPU_TRY(got);
      MediaEventType type = MEUnknown;
      GPU_TRY(event->GetType(&type));
      if (type == METransformNeedInput) needs_++;
      if (type == METransformHaveOutput && !Output(out)) return false;
    }
  }

  bool Output(std::vector<std::vector<uint8_t>>* out) {
    MFT_OUTPUT_DATA_BUFFER output = {};
    DWORD status = 0;
    const HRESULT done = transform_->ProcessOutput(0, 1, &output, &status);
    if (output.pEvents) output.pEvents->Release();
    Ptr<IMFSample> sample;
    sample.Attach(output.pSample);
    if (done == MF_E_TRANSFORM_STREAM_CHANGE) {
      Ptr<IMFMediaType> type;
      GPU_TRY(transform_->GetOutputAvailableType(0, 0, &type));
      GPU_TRY(transform_->SetOutputType(0, type.Get(), 0));
      return true;
    }
    GPU_TRY(done);
    Ptr<IMFMediaBuffer> buffer;
    BYTE* data = nullptr;
    DWORD length = 0;
    if (!sample) return false;
    GPU_TRY(sample->ConvertToContiguousBuffer(&buffer));
    GPU_TRY(buffer->Lock(&data, nullptr, &length));
    bool header = false;
    bool key =
        MFGetAttributeUINT32(sample.Get(), MFSampleExtension_CleanPoint, 0) != 0;
    for (DWORD i = 0; i + 3 < length && i < 128; i++) {
      if (data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1) {
        const int nal = data[i + 3] & 0x1f;
        if (nal == 7) header = true;
        if (nal == 5) key = true;
      }
    }
    std::vector<uint8_t> picture = {
        static_cast<uint8_t>(key ? 3 : 2), static_cast<uint8_t>(width_ >> 8),
        static_cast<uint8_t>(width_ & 255), static_cast<uint8_t>(height_ >> 8),
        static_cast<uint8_t>(height_ & 255)};
    if (key && !header) {
      Ptr<IMFMediaType> type;
      UINT8* blob = nullptr;
      UINT32 size = 0;
      if (SUCCEEDED(transform_->GetOutputCurrentType(0, &type)) &&
          SUCCEEDED(type->GetAllocatedBlob(MF_MT_MPEG_SEQUENCE_HEADER, &blob,
                                           &size))) {
        picture.insert(picture.end(), blob, blob + size);
        CoTaskMemFree(blob);
      }
    }
    picture.insert(picture.end(), data, data + length);
    buffer->Unlock();
    out->push_back(std::move(picture));
    return true;
  }

  Ptr<ID3D11Device> device_;
  Ptr<ID3D11DeviceContext> context_;
  Ptr<IDXGIOutputDuplication> duplication_;
  Ptr<ID3D11VideoDevice> video_;
  Ptr<ID3D11VideoContext> video_context_;
  Ptr<ID3D11VideoProcessorEnumerator> enumerator_;
  Ptr<ID3D11VideoProcessor> processor_;
  Ptr<ID3D11VideoProcessorInputView> input_view_;
  Ptr<ID3D11VideoProcessorOutputView> views_[kSlots];
  Ptr<ID3D11Texture2D> last_, drawn_, slots_[kSlots];
  Ptr<IMFDXGIDeviceManager> manager_;
  Ptr<IMFActivate> activate_;
  Ptr<IMFTransform> transform_;
  Ptr<IMFMediaEventGenerator> events_;
  Ptr<ICodecAPI> codec_;
  int left_ = 0, top_ = 0, screen_w_ = 0, screen_h_ = 0;
  int width_ = 0, height_ = 0, slot_ = 0, needs_ = 0;
  bool started_ = false, ok_ = false, have_screen_ = false, wanted_key_ = false;
};

#undef GPU_TRY

#endif  // RUNNER_GPU_SCREEN_H_
