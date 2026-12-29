#include "flutter_window.h"

#include <dwmapi.h>
#include <shellapi.h>
#include <algorithm>
#include <filesystem>
#include <optional>
#include <vector>

namespace {
using Value = flutter::EncodableValue;
using Pixels = std::vector<int32_t>;

void ShowSelection(HWND hwnd) {
  SetWindowDisplayAffinity(hwnd, WDA_NONE);
  SetWindowRgn(hwnd, nullptr, FALSE);
  SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, GetSystemMetrics(SM_CXSCREEN),
               GetSystemMetrics(SM_CYSCREEN), SWP_NOACTIVATE);
}

// A single shaped window leaves the recorded desktop directly interactive.
// Layout is [window xywh, toolbar xywh, capture xywh, optional preview xywh] in physical pixels.
bool ShowToolbar(HWND hwnd, const Pixels& b) {
  if (b.size() != 12 && b.size() != 16) return false;
  DWORD affinity = 0;
  if (!GetWindowDisplayAffinity(hwnd, &affinity) || affinity != 0x11) {
    // Prevent the toolbar and outline from appearing during live moves.
    SetWindowDisplayAffinity(hwnd, 0x11);  // WDA_EXCLUDEFROMCAPTURE
  }
  HRGN shape = CreateRectRgn(b[8]-2, b[9]-2, b[8]+b[10]+2, b[9]+b[11]+2);
  HRGN hole = CreateRectRgn(b[8], b[9], b[8]+b[10], b[9]+b[11]);
  HRGN bar = CreateRectRgn(b[4], b[5], b[4]+b[6], b[5]+b[7]);
  CombineRgn(shape, shape, hole, RGN_DIFF);
  CombineRgn(shape, shape, bar, RGN_OR);
  if (b.size() == 16) {
    HRGN preview = CreateRectRgn(b[12], b[13], b[12]+b[14], b[13]+b[15]);
    CombineRgn(shape, shape, preview, RGN_OR);
    DeleteObject(preview);
  }
  DeleteObject(hole);
  DeleteObject(bar);
  if (!SetWindowRgn(hwnd, shape, TRUE)) {
    DeleteObject(shape);
    return false;
  }
  // Windows takes ownership of shape on success.
  return SetWindowPos(hwnd, HWND_TOPMOST, b[0], b[1], b[2], b[3],
                      SWP_NOACTIVATE) != FALSE;
}
}  // namespace

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  HWND hwnd = GetHandle();
  if (GetWindowLongPtr(hwnd, GWL_STYLE) & WS_POPUP) {
    // Let Flutter's translucent selection scrim composite over the desktop.
    DWM_BLURBEHIND blur{};
    blur.dwFlags = DWM_BB_ENABLE | DWM_BB_BLURREGION;
    blur.fEnable = TRUE;
    blur.hRgnBlur = CreateRectRgn(0, 0, -1, -1);
    DwmEnableBlurBehindWindow(hwnd, &blur);
    DeleteObject(blur.hRgnBlur);
    ShowSelection(hwnd);
  } else {
    RECT work{}, rect{};
    SystemParametersInfo(SPI_GETWORKAREA, 0, &work, 0);
    GetWindowRect(hwnd, &rect);
    const LONG width = std::min(work.right - work.left, rect.right - rect.left);
    const LONG height = std::min(work.bottom - work.top, rect.bottom - rect.top);
    SetWindowPos(hwnd, nullptr, (work.left + work.right - width) / 2,
                 (work.top + work.bottom - height) / 2, width, height, SWP_NOZORDER);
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

  channel_ = std::make_unique<Channel>(
      flutter_controller_->engine()->messenger(), "rec/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [hwnd](const flutter::MethodCall<Value>& call,
             std::unique_ptr<flutter::MethodResult<Value>> result) {
        const auto& method = call.method_name();
        if (method == "buildLabel") {
          result->Success(Value(std::string("v" FLUTTER_VERSION "  /  " REC_COMMIT)));
          return;
        } else if (method == "screen") {
          result->Success(Value(Pixels{GetSystemMetrics(SM_CXSCREEN),
                                       GetSystemMetrics(SM_CYSCREEN)}));
          return;
        } else if (method == "cursor") {
          POINT pt{};
          if (GetCursorPos(&pt)) {
            const bool down = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
            result->Success(Value(Pixels{static_cast<int>(pt.x),
                                         static_cast<int>(pt.y), down ? 1 : 0}));
            return;
          }
        } else if (method == "toolbar") {
          const auto* bounds = std::get_if<Pixels>(call.arguments());
          if (!bounds || !ShowToolbar(hwnd, *bounds)) {
            result->Error("layout", "Cannot position the recording controls.");
            return;
          }
        } else if (method == "hide") {
          ShowWindow(hwnd, SW_HIDE);
        } else if (method == "excludeFromCapture") {
          if (!SetWindowDisplayAffinity(hwnd, 0x11)) {
            result->Error("capture", "Cannot exclude the editor from desktop capture.");
            return;
          }
        } else if (method == "select") {
          ShowSelection(hwnd);
          if (!IsWindowVisible(hwnd)) {
            ShowWindow(hwnd, SW_SHOWNORMAL);
            SetForegroundWindow(hwnd);
          }
        } else if (method == "openFolder" || method == "openFolderInBackground") {
          const auto* path = std::get_if<std::string>(call.arguments());
          if (!path || path->empty()) {
            result->Error("folder", "Missing recordings directory.");
            return;
          }
          const auto folder = std::filesystem::u8path(*path);
          const DWORD flags = GetFileAttributesW(folder.c_str());
          if (flags == INVALID_FILE_ATTRIBUTES || !(flags & FILE_ATTRIBUTE_DIRECTORY)) {
            result->Error("folder", "Recordings directory unavailable.");
            return;
          }
          // Leave keyboard focus on the selector unless Rec is exiting.
          const int show = method == "openFolderInBackground"
                               ? SW_SHOWNOACTIVATE
                               : SW_SHOWNORMAL;
          const auto opened = ShellExecuteW(hwnd, nullptr, folder.c_str(), nullptr,
                                            nullptr, show);
          if (reinterpret_cast<INT_PTR>(opened) <= 32) {
            result->Error("folder", "Windows could not open the folder.");
            return;
          }
        } else if (method == "quit") {
          PostMessage(hwnd, WM_APP + 1, 0, 0);
        } else {
          result->NotImplemented();
          return;
        }
        result->Success();
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_GETMINMAXINFO && !(GetWindowLongPtr(hwnd, GWL_STYLE) & WS_POPUP)) {
    auto limits = reinterpret_cast<MINMAXINFO*>(lparam);
    const auto dpi = GetDpiForWindow(hwnd);
    limits->ptMinTrackSize = {MulDiv(760, dpi, 96), MulDiv(460, dpi, 96)};
    return 0;
  }
  if (message == WM_CLOSE && channel_) {
    channel_->InvokeMethod("close", nullptr);
    return 0;
  }
  if (message == WM_APP + 1) {
    DestroyWindow(hwnd);
    return 0;
  }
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
