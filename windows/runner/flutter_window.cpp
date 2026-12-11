#include "flutter_window.h"

#include <commctrl.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr LONG kUiaRootObjectId = -25L;
constexpr UINT_PTR kFlutterViewSubclassId = 1;

bool IsScreenReaderActive() {
  BOOL screen_reader = FALSE;
  if (::SystemParametersInfoW(SPI_GETSCREENREADER, 0, &screen_reader, 0) &&
      screen_reader) {
    return true;
  }
  if (::FindWindowW(L"NarratorHelperWindow", nullptr) != nullptr ||
      ::GetModuleHandleW(L"nvdaControllerClient64.dll") != nullptr ||
      ::GetModuleHandleW(L"jhook.dll") != nullptr) {
    return true;
  }
  wchar_t env_buf[8] = {};
  const DWORD env_len =
      ::GetEnvironmentVariableW(L"AETHERIA_ENABLE_UIA", env_buf, 8);
  return env_len > 0 && env_buf[0] == L'1';
}

bool ShouldGuardAccessibilityObjectRequest(UINT message, LPARAM lparam) {
  if (message != WM_GETOBJECT) {
    return false;
  }
  const LONG obj_id = static_cast<LONG>(lparam);
  if (obj_id != OBJID_CLIENT && obj_id != kUiaRootObjectId) {
    return false;
  }
  return !IsScreenReaderActive();
}

LRESULT CALLBACK FlutterViewSubclassProc(HWND hwnd,
                                         UINT message,
                                         WPARAM wparam,
                                         LPARAM lparam,
                                         UINT_PTR subclass_id,
                                         DWORD_PTR /*ref_data*/) {
  if (ShouldGuardAccessibilityObjectRequest(message, lparam)) {
    // Guard against Flutter Engine 3.50.x AccessibilityBridge crash
    // (CreateRemoveReparentedNodesUpdate null parent deref) when non-screen-
    // reader desktop shell hooks/UIA tools probe WM_GETOBJECT.
    return ::DefWindowProcW(hwnd, message, wparam, lparam);
  }
  if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(hwnd, FlutterViewSubclassProc, subclass_id);
  }
  return ::DefSubclassProc(hwnd, message, wparam, lparam);
}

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
  HWND flutter_view_hwnd = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(flutter_view_hwnd);
  ::SetWindowSubclass(flutter_view_hwnd, FlutterViewSubclassProc,
                      kFlutterViewSubclassId, 0);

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
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (ShouldGuardAccessibilityObjectRequest(message, lparam)) {
    return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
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
