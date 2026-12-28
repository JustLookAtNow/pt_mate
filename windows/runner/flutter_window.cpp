#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <filesystem>
#include <optional>
#include <thread>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kSetupExited = WM_APP + 100;

// Let Inno elevate itself so runasoriginaluser can relaunch without admin
// privileges. Starting the bootstrapper alone does not imply UAC consent.
bool StartUpdate(HWND window, const std::string& path) {
  const auto file = std::filesystem::u8path(path).make_preferred();
  const auto pid = std::to_wstring(GetCurrentProcessId());
  const auto name = L"Local\\PTMateUpdate-" + pid;
  HANDLE ready = CreateEventW(nullptr, TRUE, FALSE, name.c_str());
  if (!ready) return false;

  const auto args =
      L"/SILENT /NORESTART /NORESTARTAPPLICATIONS /OTA=1 /OTAPID=" + pid;
  SHELLEXECUTEINFOW info{};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
  info.hwnd = window;
  info.lpFile = file.c_str();
  info.lpParameters = args.c_str();
  info.nShow = SW_SHOWNORMAL;
  if (!ShellExecuteExW(&info) || !info.hProcess) {
    CloseHandle(ready);
    return false;
  }

  std::thread([window, ready, process = info.hProcess]() {
    const HANDLE handles[] = {ready, process};
    const DWORD result = WaitForMultipleObjects(2, handles, FALSE, INFINITE);
    CloseHandle(ready);
    CloseHandle(process);
    PostMessageW(window, result == WAIT_OBJECT_0 ? WM_CLOSE : kSetupExited, 0, 0);
  }).detach();
  return true;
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
  flutter::MethodChannel<flutter::EncodableValue> update_channel(
      flutter_controller_->engine()->messenger(), "pt_mate/windows_update",
      &flutter::StandardMethodCodec::GetInstance());
  update_channel.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "install") {
      result->NotImplemented();
      return;
    }
    const auto* path = std::get_if<std::string>(call.arguments());
    if (!path || update_result_ || !StartUpdate(GetHandle(), *path)) {
      result->Error("launch_failed");
      return;
    }
    update_result_ = std::move(result);
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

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
    case kSetupExited:
      if (update_result_) {
        update_result_->Error("cancelled");
        update_result_.reset();
      }
      return 0;
    case WM_CLOSE:
      if (update_result_) {
        update_result_->Success();
        update_result_.reset();
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
