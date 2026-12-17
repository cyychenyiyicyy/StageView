#include "uvc_camera_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <flutter/texture_registrar.h>

#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <windows.h>
#include <wrl/client.h>

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace stageview {

namespace {

using Microsoft::WRL::ComPtr;

std::string WideToUtf8(const wchar_t* wstr) {
  if (!wstr || wstr[0] == L'\0') return std::string();
  int len = ::WideCharToMultiByte(CP_UTF8, 0, wstr, -1, nullptr, 0, nullptr,
                                  nullptr);
  if (len <= 1) return std::string();
  std::string out(static_cast<size_t>(len - 1), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wstr, -1, &out[0], len, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& str) {
  if (str.empty()) return std::wstring();
  int len = ::MultiByteToWideChar(CP_UTF8, 0, str.c_str(), -1, nullptr, 0);
  if (len <= 1) return std::wstring();
  std::wstring out(static_cast<size_t>(len - 1), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, str.c_str(), -1, &out[0], len);
  return out;
}

}  // namespace

class UvcCameraPlugin::Impl {
 public:
  explicit Impl(flutter::FlutterEngine* engine) {
    HRESULT hr = ::MFStartup(MF_VERSION, MFSTARTUP_NOSOCKET);
    mf_initialized_ = SUCCEEDED(hr);

    auto* raw_registrar = engine->GetRegistrarForPlugin("StageViewCameraPlugin");
    registrar_ =
        flutter::PluginRegistrarManager::GetInstance()
            ->GetRegistrar<flutter::PluginRegistrarWindows>(raw_registrar);
    texture_registrar_ = registrar_->texture_registrar();

    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        registrar_->messenger(), "stageview/camera",
        &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { HandleMethodCall(call, std::move(result)); });
  }

  ~Impl() {
    StopCamera();
    if (channel_) {
      channel_->SetMethodCallHandler(nullptr);
    }
    if (mf_initialized_) {
      ::MFShutdown();
      mf_initialized_ = false;
    }
  }

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const std::string& method = call.method_name();
    if (method == "listDevices") {
      result->Success(ListDevices());
      return;
    }
    if (method == "open") {
      std::string device_id;
      int req_w = 1920;
      int req_h = 1080;
      int req_fps = 30;
      if (const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto it_id = args->find(flutter::EncodableValue("deviceId"));
        if (it_id != args->end()) {
          if (const auto* s = std::get_if<std::string>(&it_id->second)) {
            device_id = *s;
          }
        }
        auto it_w = args->find(flutter::EncodableValue("width"));
        if (it_w != args->end()) {
          if (const auto* v = std::get_if<int32_t>(&it_w->second)) req_w = *v;
        }
        auto it_h = args->find(flutter::EncodableValue("height"));
        if (it_h != args->end()) {
          if (const auto* v = std::get_if<int32_t>(&it_h->second)) req_h = *v;
        }
        auto it_f = args->find(flutter::EncodableValue("fps"));
        if (it_f != args->end()) {
          if (const auto* v = std::get_if<int32_t>(&it_f->second)) req_fps = *v;
        }
      }
      result->Success(OpenCamera(device_id, req_w, req_h, req_fps));
      return;
    }
    if (method == "pauseUpload") {
      upload_paused_.store(true);
      result->Success();
      return;
    }
    if (method == "resumeUpload") {
      upload_paused_.store(false);
      if (texture_id_ >= 0 && texture_registrar_) {
        texture_registrar_->MarkTextureFrameAvailable(texture_id_);
      }
      result->Success();
      return;
    }
    if (method == "captureFrame") {
      result->Success(CaptureFrame());
      return;
    }
    if (method == "close") {
      StopCamera();
      result->Success();
      return;
    }
    result->NotImplemented();
  }

  flutter::EncodableValue ListDevices() {
    flutter::EncodableList list;
    if (!mf_initialized_) return flutter::EncodableValue(list);

    ComPtr<IMFAttributes> attrs;
    if (FAILED(::MFCreateAttributes(&attrs, 1))) {
      return flutter::EncodableValue(list);
    }
    if (FAILED(attrs->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
                              MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID))) {
      return flutter::EncodableValue(list);
    }

    IMFActivate** devices = nullptr;
    UINT32 count = 0;
    if (FAILED(::MFEnumDeviceSources(attrs.Get(), &devices, &count))) {
      return flutter::EncodableValue(list);
    }

    for (UINT32 i = 0; i < count; ++i) {
      wchar_t* name_w = nullptr;
      UINT32 name_len = 0;
      wchar_t* sym_w = nullptr;
      UINT32 sym_len = 0;
      devices[i]->GetAllocatedString(MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME,
                                     &name_w, &name_len);
      devices[i]->GetAllocatedString(
          MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_SYMBOLIC_LINK, &sym_w,
          &sym_len);

      std::string name = WideToUtf8(name_w);
      std::string sym = WideToUtf8(sym_w);
      if (name_w) ::CoTaskMemFree(name_w);
      if (sym_w) ::CoTaskMemFree(sym_w);
      devices[i]->Release();

      if (!sym.empty()) {
        flutter::EncodableMap entry;
        entry[flutter::EncodableValue("id")] = flutter::EncodableValue(sym);
        entry[flutter::EncodableValue("name")] =
            flutter::EncodableValue(name.empty() ? "UVC Camera" : name);
        entry[flutter::EncodableValue("backend")] =
            flutter::EncodableValue("mediafoundation");
        list.push_back(flutter::EncodableValue(entry));
      }
    }
    if (devices) ::CoTaskMemFree(devices);
    return flutter::EncodableValue(list);
  }

  flutter::EncodableValue OpenCamera(const std::string& device_id, int req_w,
                                     int req_h, int req_fps) {
    StopCamera();
    if (!mf_initialized_ || device_id.empty()) {
      return flutter::EncodableValue();
    }

    ComPtr<IMFAttributes> src_attrs;
    if (FAILED(::MFCreateAttributes(&src_attrs, 2))) {
      return flutter::EncodableValue();
    }
    if (FAILED(src_attrs->SetGUID(
            MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
            MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID))) {
      return flutter::EncodableValue();
    }
    std::wstring sym_w = Utf8ToWide(device_id);
    if (FAILED(src_attrs->SetString(
            MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_SYMBOLIC_LINK,
            sym_w.c_str()))) {
      return flutter::EncodableValue();
    }

    ComPtr<IMFMediaSource> source;
    if (FAILED(::MFCreateDeviceSource(src_attrs.Get(), &source))) {
      return flutter::EncodableValue();
    }

    ComPtr<IMFAttributes> reader_attrs;
    if (FAILED(::MFCreateAttributes(&reader_attrs, 2))) {
      return flutter::EncodableValue();
    }
    reader_attrs->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
    reader_attrs->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);

    ComPtr<IMFSourceReader> reader;
    if (FAILED(::MFCreateSourceReaderFromMediaSource(
            source.Get(), reader_attrs.Get(), &reader))) {
      return flutter::EncodableValue();
    }

    // Request RGB32 output so Media Foundation handles MJPEG/NV12/YUY2 decode.
    ComPtr<IMFMediaType> out_type;
    if (SUCCEEDED(::MFCreateMediaType(&out_type))) {
      out_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
      out_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
      if (req_w > 0 && req_h > 0) {
        ::MFSetAttributeSize(out_type.Get(), MF_MT_FRAME_SIZE,
                             static_cast<UINT32>(req_w),
                             static_cast<UINT32>(req_h));
      }
      if (req_fps > 0) {
        ::MFSetAttributeRatio(out_type.Get(), MF_MT_FRAME_RATE,
                              static_cast<UINT32>(req_fps), 1);
      }
      if (FAILED(reader->SetCurrentMediaType(
              static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), nullptr,
              out_type.Get()))) {
        // Fallback: ask for RGB32 at native device default size.
        ComPtr<IMFMediaType> fallback_type;
        if (SUCCEEDED(::MFCreateMediaType(&fallback_type))) {
          fallback_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
          fallback_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
          reader->SetCurrentMediaType(
              static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), nullptr,
              fallback_type.Get());
        }
      }
    }

    UINT32 actual_w = static_cast<UINT32>(req_w > 0 ? req_w : 1280);
    UINT32 actual_h = static_cast<UINT32>(req_h > 0 ? req_h : 720);
    ComPtr<IMFMediaType> cur_type;
    if (SUCCEEDED(reader->GetCurrentMediaType(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM),
            &cur_type))) {
      ::MFGetAttributeSize(cur_type.Get(), MF_MT_FRAME_SIZE, &actual_w,
                           &actual_h);
    }

    {
      std::lock_guard<std::mutex> lock(frame_mutex_);
      width_ = static_cast<int>(actual_w);
      height_ = static_cast<int>(actual_h);
      front_buffer_.assign(static_cast<size_t>(width_) * height_ * 4, 0);
      back_buffer_.assign(static_cast<size_t>(width_) * height_ * 4, 0);
      pixel_buffer_.buffer = front_buffer_.data();
      pixel_buffer_.width = static_cast<size_t>(width_);
      pixel_buffer_.height = static_cast<size_t>(height_);
    }

    texture_variant_ =
        std::make_unique<flutter::TextureVariant>(flutter::PixelBufferTexture(
            [this](size_t, size_t) -> const FlutterDesktopPixelBuffer* {
              std::lock_guard<std::mutex> lock(frame_mutex_);
              if (front_buffer_.empty()) return nullptr;
              pixel_buffer_.buffer = front_buffer_.data();
              pixel_buffer_.width = static_cast<size_t>(width_);
              pixel_buffer_.height = static_cast<size_t>(height_);
              return &pixel_buffer_;
            }));

    texture_id_ = texture_registrar_->RegisterTexture(texture_variant_.get());
    upload_paused_.store(false);
    running_.store(true);

    worker_ = std::thread([this, reader, source]() mutable {
      CaptureLoop(std::move(reader));
      source.Reset();
    });

    flutter::EncodableMap res;
    res[flutter::EncodableValue("textureId")] =
        flutter::EncodableValue(texture_id_);
    res[flutter::EncodableValue("width")] = flutter::EncodableValue(width_);
    res[flutter::EncodableValue("height")] = flutter::EncodableValue(height_);
    return flutter::EncodableValue(res);
  }

  void CaptureLoop(ComPtr<IMFSourceReader> reader) {
    while (running_.load()) {
      DWORD stream_idx = 0;
      DWORD flags = 0;
      LONGLONG timestamp = 0;
      ComPtr<IMFSample> sample;
      HRESULT hr = reader->ReadSample(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0,
          &stream_idx, &flags, &timestamp, &sample);
      if (FAILED(hr) || (flags & MF_SOURCE_READERF_ENDOFSTREAM)) {
        ::Sleep(10);
        continue;
      }
      if (!sample || upload_paused_.load()) {
        continue;
      }

      ComPtr<IMFMediaBuffer> buffer;
      if (FAILED(sample->ConvertToContiguousBuffer(&buffer))) continue;

      BYTE* src = nullptr;
      DWORD max_len = 0;
      DWORD cur_len = 0;
      if (FAILED(buffer->Lock(&src, &max_len, &cur_len))) continue;

      const size_t expected =
          static_cast<size_t>(width_) * static_cast<size_t>(height_) * 4;
      if (src && cur_len >= expected) {
        if (back_buffer_.size() != expected) back_buffer_.resize(expected);
        // Convert BGRA (MFVideoFormat_RGB32) -> RGBA for Flutter PixelBuffer.
        uint8_t* dst = back_buffer_.data();
        for (size_t i = 0; i < expected; i += 4) {
          dst[i + 0] = src[i + 2];
          dst[i + 1] = src[i + 1];
          dst[i + 2] = src[i + 0];
          dst[i + 3] = 255;
        }
        {
          std::lock_guard<std::mutex> lock(frame_mutex_);
          front_buffer_.swap(back_buffer_);
        }
        if (texture_id_ >= 0 && texture_registrar_ && !upload_paused_.load()) {
          texture_registrar_->MarkTextureFrameAvailable(texture_id_);
        }
      }
      buffer->Unlock();
    }
  }

  flutter::EncodableValue CaptureFrame() {
    std::lock_guard<std::mutex> lock(frame_mutex_);
    if (front_buffer_.empty() || width_ <= 0 || height_ <= 0) {
      return flutter::EncodableValue();
    }
    flutter::EncodableMap res;
    res[flutter::EncodableValue("rgba")] =
        flutter::EncodableValue(front_buffer_);
    res[flutter::EncodableValue("width")] = flutter::EncodableValue(width_);
    res[flutter::EncodableValue("height")] = flutter::EncodableValue(height_);
    return flutter::EncodableValue(res);
  }

  void StopCamera() {
    running_.store(false);
    if (worker_.joinable()) {
      worker_.join();
    }
    if (texture_id_ >= 0 && texture_registrar_) {
      texture_registrar_->UnregisterTexture(texture_id_);
      texture_id_ = -1;
    }
    texture_variant_.reset();
  }

  bool mf_initialized_ = false;
  flutter::PluginRegistrarWindows* registrar_ = nullptr;
  flutter::TextureRegistrar* texture_registrar_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  std::unique_ptr<flutter::TextureVariant> texture_variant_;
  int64_t texture_id_ = -1;

  std::atomic<bool> running_{false};
  std::atomic<bool> upload_paused_{false};
  std::thread worker_;

  std::mutex frame_mutex_;
  int width_ = 0;
  int height_ = 0;
  std::vector<uint8_t> front_buffer_;
  std::vector<uint8_t> back_buffer_;
  FlutterDesktopPixelBuffer pixel_buffer_{};
};

UvcCameraPlugin::UvcCameraPlugin(flutter::FlutterEngine* engine)
    : impl_(std::make_unique<Impl>(engine)) {}

UvcCameraPlugin::~UvcCameraPlugin() = default;

}  // namespace stageview
