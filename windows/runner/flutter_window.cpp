#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <shellapi.h>

#include <cstdint>
#include <cstring>
#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  int size_needed = ::WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (size_needed <= 0) return {};
  std::string result(static_cast<size_t>(size_needed), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                        result.data(), size_needed, nullptr, nullptr);
  return result;
}

bool HasImageExtension(const std::string& utf8_path) {
  size_t dot = utf8_path.find_last_of('.');
  if (dot == std::string::npos || dot + 1 >= utf8_path.size()) return false;
  std::string ext = utf8_path.substr(dot + 1);
  for (char& ch : ext) {
    if (ch >= 'A' && ch <= 'Z') {
      ch = static_cast<char>(ch - 'A' + 'a');
    }
  }
  return ext == "png" || ext == "jpg" || ext == "jpeg" || ext == "gif" ||
         ext == "webp" || ext == "bmp";
}

std::vector<uint8_t> WrapDibAsBmp(const uint8_t* dib_data, size_t dib_size) {
  if (!dib_data || dib_size < sizeof(BITMAPINFOHEADER)) {
    return {};
  }
  BITMAPINFOHEADER info{};
  std::memcpy(&info, dib_data, sizeof(BITMAPINFOHEADER));
  if (info.biSize < sizeof(BITMAPINFOHEADER) || info.biSize > dib_size) {
    return {};
  }

  uint32_t color_bytes = 0;
  if (info.biClrUsed > 0) {
    color_bytes = info.biClrUsed * 4u;
  } else if (info.biBitCount <= 8) {
    color_bytes = (1u << info.biBitCount) * 4u;
  } else if (info.biCompression == BI_BITFIELDS &&
             info.biSize == sizeof(BITMAPINFOHEADER)) {
    color_bytes = 12u;
  }

  const uint32_t file_header_size = 14u;
  const uint32_t pixel_offset = file_header_size + info.biSize + color_bytes;
  const uint32_t total_size =
      file_header_size + static_cast<uint32_t>(dib_size);

  std::vector<uint8_t> bmp(total_size, 0);
  // 'BM'
  bmp[0] = 0x42;
  bmp[1] = 0x4D;
  std::memcpy(bmp.data() + 2, &total_size, sizeof(uint32_t));
  // reserved bytes [6..9] stay 0
  std::memcpy(bmp.data() + 10, &pixel_offset, sizeof(uint32_t));
  std::memcpy(bmp.data() + file_header_size, dib_data, dib_size);
  return bmp;
}

flutter::EncodableValue ReadWindowsClipboardImage(HWND owner) {
  if (!::OpenClipboard(owner)) {
    return flutter::EncodableValue();
  }

  flutter::EncodableValue response;

  // 1. Check copied image files from Explorer (CF_HDROP)
  if (::IsClipboardFormatAvailable(CF_HDROP)) {
    HANDLE handle = ::GetClipboardData(CF_HDROP);
    if (handle != nullptr) {
      HDROP hdrop = static_cast<HDROP>(::GlobalLock(handle));
      if (hdrop != nullptr) {
        UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
        for (UINT i = 0; i < count; ++i) {
          UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
          if (len > 0) {
            std::wstring buf(len + 1, L'\0');
            ::DragQueryFileW(hdrop, i, buf.data(), len + 1);
            buf.resize(len);
            std::string utf8 = WideToUtf8(buf);
            if (HasImageExtension(utf8)) {
              flutter::EncodableMap map;
              map[flutter::EncodableValue("path")] =
                  flutter::EncodableValue(utf8);
              response = flutter::EncodableValue(std::move(map));
              break;
            }
          }
        }
        ::GlobalUnlock(handle);
      }
    }
  }

  // 2. Check registered PNG format (browsers / modern screenshot tools)
  if (response.IsNull()) {
    UINT png_format = ::RegisterClipboardFormatW(L"PNG");
    if (png_format != 0 && ::IsClipboardFormatAvailable(png_format)) {
      HANDLE handle = ::GetClipboardData(png_format);
      if (handle != nullptr) {
        SIZE_T size = ::GlobalSize(handle);
        const auto* ptr = static_cast<const uint8_t*>(::GlobalLock(handle));
        if (ptr != nullptr && size > 0) {
          std::vector<uint8_t> bytes(ptr, ptr + size);
          flutter::EncodableMap map;
          map[flutter::EncodableValue("bytes")] =
              flutter::EncodableValue(std::move(bytes));
          map[flutter::EncodableValue("name")] =
              flutter::EncodableValue(std::string("clipboard.png"));
          response = flutter::EncodableValue(std::move(map));
        }
        if (ptr != nullptr) {
          ::GlobalUnlock(handle);
        }
      }
    }
  }

  // 3. Check CF_DIB / CF_DIBV5 (Win+Shift+S, PrintScreen, QQ/WeChat screenshots)
  if (response.IsNull()) {
    UINT dib_format = 0;
    if (::IsClipboardFormatAvailable(CF_DIB)) {
      dib_format = CF_DIB;
    } else if (::IsClipboardFormatAvailable(CF_DIBV5)) {
      dib_format = CF_DIBV5;
    }
    if (dib_format != 0) {
      HANDLE handle = ::GetClipboardData(dib_format);
      if (handle != nullptr) {
        SIZE_T size = ::GlobalSize(handle);
        const auto* ptr = static_cast<const uint8_t*>(::GlobalLock(handle));
        if (ptr != nullptr && size >= sizeof(BITMAPINFOHEADER)) {
          std::vector<uint8_t> bmp = WrapDibAsBmp(ptr, static_cast<size_t>(size));
          if (!bmp.empty()) {
            flutter::EncodableMap map;
            map[flutter::EncodableValue("bytes")] =
                flutter::EncodableValue(std::move(bmp));
            map[flutter::EncodableValue("name")] =
                flutter::EncodableValue(std::string("clipboard.bmp"));
            response = flutter::EncodableValue(std::move(map));
          }
        }
        if (ptr != nullptr) {
          ::GlobalUnlock(handle);
        }
      }
    }
  }

  ::CloseClipboard();
  return response;
}

class NativeFileDropTarget final : public IDropTarget {
 public:
  NativeFileDropTarget(
      HWND hwnd,
      flutter::MethodChannel<flutter::EncodableValue>* channel)
      : hwnd_(hwnd), channel_(channel) {}

  void DetachChannel() { channel_ = nullptr; }

  // IUnknown
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** ppvObject) override {
    if (!ppvObject) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDropTarget) {
      *ppvObject = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppvObject = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return static_cast<ULONG>(::InterlockedIncrement(&ref_count_));
  }

  ULONG STDMETHODCALLTYPE Release() override {
    ULONG count = static_cast<ULONG>(::InterlockedDecrement(&ref_count_));
    if (count == 0) {
      delete this;
    }
    return count;
  }

  // IDropTarget
  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* pDataObj, DWORD /*grfKeyState*/,
                                      POINTL pt, DWORD* pdwEffect) override {
    has_files_ = SupportsHDrop(pDataObj);
    if (pdwEffect) {
      *pdwEffect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    }
    if (has_files_ && channel_) {
      InvokePositionEvent("onDragEnter", pt);
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD /*grfKeyState*/, POINTL pt,
                                     DWORD* pdwEffect) override {
    if (pdwEffect) {
      *pdwEffect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    }
    if (has_files_ && channel_) {
      InvokePositionEvent("onDragOver", pt);
    }
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (has_files_ && channel_) {
      flutter::EncodableMap args;
      channel_->InvokeMethod(
          "onDragLeave",
          std::make_unique<flutter::EncodableValue>(std::move(args)));
    }
    has_files_ = false;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* pDataObj, DWORD /*grfKeyState*/,
                                 POINTL pt, DWORD* pdwEffect) override {
    bool handled = false;
    if (pDataObj && SupportsHDrop(pDataObj)) {
      FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
      STGMEDIUM stg{};
      if (SUCCEEDED(pDataObj->GetData(&fmt, &stg))) {
        HDROP hdrop = static_cast<HDROP>(::GlobalLock(stg.hGlobal));
        if (hdrop != nullptr) {
          flutter::EncodableList paths;
          UINT count = ::DragQueryFileW(hdrop, 0xFFFFFFFF, nullptr, 0);
          for (UINT i = 0; i < count; ++i) {
            UINT len = ::DragQueryFileW(hdrop, i, nullptr, 0);
            if (len > 0) {
              std::wstring buf(len + 1, L'\0');
              ::DragQueryFileW(hdrop, i, buf.data(), len + 1);
              buf.resize(len);
              paths.emplace_back(WideToUtf8(buf));
            }
          }
          ::GlobalUnlock(stg.hGlobal);

          if (channel_) {
            auto coords = ToLogicalCoords(pt);
            flutter::EncodableMap args;
            args[flutter::EncodableValue("x")] =
                flutter::EncodableValue(coords.first);
            args[flutter::EncodableValue("y")] =
                flutter::EncodableValue(coords.second);
            args[flutter::EncodableValue("paths")] =
                flutter::EncodableValue(std::move(paths));
            channel_->InvokeMethod(
                "onDrop",
                std::make_unique<flutter::EncodableValue>(std::move(args)));
          }
          handled = true;
        }
        ::ReleaseStgMedium(&stg);
      }
    }
    has_files_ = false;
    if (pdwEffect) {
      *pdwEffect = handled ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    }
    return S_OK;
  }

 private:
  static bool SupportsHDrop(IDataObject* pDataObj) {
    if (!pDataObj) return false;
    FORMATETC fmt = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    return SUCCEEDED(pDataObj->QueryGetData(&fmt));
  }

  std::pair<double, double> ToLogicalCoords(POINTL pt) const {
    POINT client_pt = {pt.x, pt.y};
    ::ScreenToClient(hwnd_, &client_pt);
    UINT dpi = FlutterDesktopGetDpiForHWND(hwnd_);
    double scale = dpi > 0 ? (static_cast<double>(dpi) / 96.0) : 1.0;
    return {static_cast<double>(client_pt.x) / scale,
            static_cast<double>(client_pt.y) / scale};
  }

  void InvokePositionEvent(const std::string& method, POINTL pt) {
    if (!channel_) return;
    auto coords = ToLogicalCoords(pt);
    flutter::EncodableMap args;
    args[flutter::EncodableValue("x")] = flutter::EncodableValue(coords.first);
    args[flutter::EncodableValue("y")] = flutter::EncodableValue(coords.second);
    channel_->InvokeMethod(
        method, std::make_unique<flutter::EncodableValue>(std::move(args)));
  }

  LONG ref_count_ = 1;
  HWND hwnd_;
  flutter::MethodChannel<flutter::EncodableValue>* channel_;
  bool has_files_ = false;
};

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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  SetupDesktopIOChannel();
  RegisterNativeDropTarget();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupDesktopIOChannel() {
  desktop_io_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "xiadaoex/desktop_io",
          &flutter::StandardMethodCodec::GetInstance());

  desktop_io_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "readClipboardImage") {
          result->Success(ReadWindowsClipboardImage(GetHandle()));
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::RegisterNativeDropTarget() {
  HWND view_hwnd = flutter_controller_->view()->GetNativeWindow();
  if (!view_hwnd) return;
  auto* target =
      new NativeFileDropTarget(view_hwnd, desktop_io_channel_.get());
  if (SUCCEEDED(::RegisterDragDrop(view_hwnd, target))) {
    drop_target_ = target;
    drop_target_hwnd_ = view_hwnd;
  } else {
    target->Release();
  }
}

void FlutterWindow::UnregisterNativeDropTarget() {
  if (drop_target_ != nullptr) {
    static_cast<NativeFileDropTarget*>(drop_target_)->DetachChannel();
    if (drop_target_hwnd_ != nullptr) {
      ::RevokeDragDrop(drop_target_hwnd_);
    }
    drop_target_->Release();
    drop_target_ = nullptr;
    drop_target_hwnd_ = nullptr;
  }
}

void FlutterWindow::OnDestroy() {
  UnregisterNativeDropTarget();
  desktop_io_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
