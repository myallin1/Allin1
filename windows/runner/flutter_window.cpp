#include "flutter_window.h"

#include <windows.h>

#include <cmath>
#include <flutter/standard_method_codec.h>
#include <optional>
#include <string>
#include <variant>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

double GetDoubleArg(const flutter::EncodableMap& args, const char* key,
                    double fallback = 0.0) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return fallback;
  if (const auto* d = std::get_if<double>(&it->second)) return *d;
  if (const auto* i = std::get_if<int32_t>(&it->second)) {
    return static_cast<double>(*i);
  }
  if (const auto* l = std::get_if<int64_t>(&it->second)) {
    return static_cast<double>(*l);
  }
  return fallback;
}

std::string GetStringArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return "";
  if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
  return "";
}

void MoveCursorNormalized(double nx, double ny) {
  if (nx < 0.0) nx = 0.0;
  if (nx > 1.0) nx = 1.0;
  if (ny < 0.0) ny = 0.0;
  if (ny > 1.0) ny = 1.0;
  int screen_w = GetSystemMetrics(SM_CXSCREEN);
  int screen_h = GetSystemMetrics(SM_CYSCREEN);
  int x = static_cast<int>(std::lround(nx * (screen_w > 1 ? screen_w - 1 : 0)));
  int y = static_cast<int>(std::lround(ny * (screen_h > 1 ? screen_h - 1 : 0)));
  SetCursorPos(x, y);
}

void SendMouseButton(DWORD down_flag, DWORD up_flag) {
  INPUT inputs[2] = {};
  inputs[0].type = INPUT_MOUSE;
  inputs[0].mi.dwFlags = down_flag;
  inputs[1].type = INPUT_MOUSE;
  inputs[1].mi.dwFlags = up_flag;
  SendInput(2, inputs, sizeof(INPUT));
}

void SendWheel(int delta) {
  INPUT input = {};
  input.type = INPUT_MOUSE;
  input.mi.dwFlags = MOUSEEVENTF_WHEEL;
  input.mi.mouseData = static_cast<DWORD>(delta);
  SendInput(1, &input, sizeof(INPUT));
}

void SendVirtualKey(WORD vk) {
  INPUT inputs[2] = {};
  inputs[0].type = INPUT_KEYBOARD;
  inputs[0].ki.wVk = vk;
  inputs[1].type = INPUT_KEYBOARD;
  inputs[1].ki.wVk = vk;
  inputs[1].ki.dwFlags = KEYEVENTF_KEYUP;
  SendInput(2, inputs, sizeof(INPUT));
}

void SendKeyChord(WORD mod_vk, WORD key_vk) {
  INPUT inputs[4] = {};
  inputs[0].type = INPUT_KEYBOARD;
  inputs[0].ki.wVk = mod_vk;
  inputs[1].type = INPUT_KEYBOARD;
  inputs[1].ki.wVk = key_vk;
  inputs[2].type = INPUT_KEYBOARD;
  inputs[2].ki.wVk = key_vk;
  inputs[2].ki.dwFlags = KEYEVENTF_KEYUP;
  inputs[3].type = INPUT_KEYBOARD;
  inputs[3].ki.wVk = mod_vk;
  inputs[3].ki.dwFlags = KEYEVENTF_KEYUP;
  SendInput(4, inputs, sizeof(INPUT));
}

void SendUnicodeText(const std::string& utf8) {
  if (utf8.empty()) return;
  int wlen = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                 static_cast<int>(utf8.size()), nullptr, 0);
  if (wlen <= 0) return;
  std::wstring wide(static_cast<size_t>(wlen), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), &wide[0], wlen);
  std::vector<INPUT> inputs;
  inputs.reserve(wide.size() * 2);
  for (wchar_t ch : wide) {
    INPUT down = {};
    down.type = INPUT_KEYBOARD;
    down.ki.wScan = static_cast<WORD>(ch);
    down.ki.dwFlags = KEYEVENTF_UNICODE;
    inputs.push_back(down);
    INPUT up = down;
    up.ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;
    inputs.push_back(up);
  }
  SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT));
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

  remote_input_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.allin1.admin/remote_input",
          &flutter::StandardMethodCodec::GetInstance());
  remote_input_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());
        flutter::EncodableMap empty;
        const flutter::EncodableMap& map = args ? *args : empty;
        const std::string& method = call.method_name();

        if (method == "move") {
          MoveCursorNormalized(GetDoubleArg(map, "x"), GetDoubleArg(map, "y"));
          result->Success(flutter::EncodableValue(true));
        } else if (method == "click") {
          MoveCursorNormalized(GetDoubleArg(map, "x"), GetDoubleArg(map, "y"));
          std::string button = GetStringArg(map, "button");
          if (button == "right") {
            SendMouseButton(MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP);
          } else if (button == "double") {
            SendMouseButton(MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP);
            SendMouseButton(MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP);
          } else {
            SendMouseButton(MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP);
          }
          result->Success(flutter::EncodableValue(true));
        } else if (method == "scroll") {
          int delta = static_cast<int>(std::lround(GetDoubleArg(map, "dy")));
          SendWheel(delta);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "typeText") {
          SendUnicodeText(GetStringArg(map, "text"));
          result->Success(flutter::EncodableValue(true));
        } else if (method == "key") {
          std::string code = GetStringArg(map, "code");
          if (code == "enter") {
            SendVirtualKey(VK_RETURN);
          } else if (code == "backspace") {
            SendVirtualKey(VK_BACK);
          } else if (code == "escape") {
            SendVirtualKey(VK_ESCAPE);
          } else if (code == "tab") {
            SendVirtualKey(VK_TAB);
          } else if (code == "up") {
            SendVirtualKey(VK_UP);
          } else if (code == "down") {
            SendVirtualKey(VK_DOWN);
          } else if (code == "left") {
            SendVirtualKey(VK_LEFT);
          } else if (code == "right") {
            SendVirtualKey(VK_RIGHT);
          } else if (code == "ctrl_c") {
            SendKeyChord(VK_CONTROL, 'C');
          } else if (code == "ctrl_v") {
            SendKeyChord(VK_CONTROL, 'V');
          } else if (code == "alt_tab") {
            SendKeyChord(VK_MENU, VK_TAB);
          }
          result->Success(flutter::EncodableValue(true));
        } else {
          result->NotImplemented();
        }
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
  remote_input_channel_.reset();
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
