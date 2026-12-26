#include "flutter_window.h"

#include <windows.h>
#include <shellapi.h>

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

int GetIntArg(const flutter::EncodableMap& args, const char* key,
              int fallback = 0) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return fallback;
  if (const auto* i = std::get_if<int32_t>(&it->second)) return *i;
  if (const auto* l = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*l);
  }
  if (const auto* d = std::get_if<double>(&it->second)) {
    return static_cast<int>(std::lround(*d));
  }
  return fallback;
}

int64_t GetInt64Arg(const flutter::EncodableMap& args, const char* key,
                    int64_t fallback = 0) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return fallback;
  if (const auto* l = std::get_if<int64_t>(&it->second)) return *l;
  if (const auto* i = std::get_if<int32_t>(&it->second)) {
    return static_cast<int64_t>(*i);
  }
  return fallback;
}

bool GetBoolArg(const flutter::EncodableMap& args, const char* key,
                bool fallback = false) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return fallback;
  if (const auto* b = std::get_if<bool>(&it->second)) return *b;
  return fallback;
}

bool HasNumericArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it == args.end()) return false;
  return std::holds_alternative<int32_t>(it->second) ||
         std::holds_alternative<int64_t>(it->second) ||
         std::holds_alternative<double>(it->second);
}

flutter::EncodableMap ElementToMap(const WinUiaElementInfo& elem) {
  flutter::EncodableMap m;
  m[flutter::EncodableValue("name")] = flutter::EncodableValue(elem.name);
  m[flutter::EncodableValue("automationId")] =
      flutter::EncodableValue(elem.automation_id);
  m[flutter::EncodableValue("controlType")] =
      flutter::EncodableValue(elem.control_type);
  m[flutter::EncodableValue("value")] = flutter::EncodableValue(elem.value);
  m[flutter::EncodableValue("left")] = flutter::EncodableValue(elem.left);
  m[flutter::EncodableValue("top")] = flutter::EncodableValue(elem.top);
  m[flutter::EncodableValue("right")] = flutter::EncodableValue(elem.right);
  m[flutter::EncodableValue("bottom")] = flutter::EncodableValue(elem.bottom);
  m[flutter::EncodableValue("enabled")] =
      flutter::EncodableValue(elem.enabled);
  m[flutter::EncodableValue("offscreen")] =
      flutter::EncodableValue(elem.offscreen);
  return m;
}

void MoveCursorFromArgs(const flutter::EncodableMap& map) {
  if (HasNumericArg(map, "screenX") && HasNumericArg(map, "screenY")) {
    int sx = GetIntArg(map, "screenX");
    int sy = GetIntArg(map, "screenY");
    SetCursorPos(sx, sy);
    return;
  }
  double nx = GetDoubleArg(map, "x");
  double ny = GetDoubleArg(map, "y");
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

bool LaunchAllowlistedApp(const std::string& app_name) {
  std::wstring exe;
  if (app_name == "calculator") {
    exe = L"calc.exe";
  } else if (app_name == "notepad") {
    exe = L"notepad.exe";
  } else if (app_name == "chrome") {
    exe = L"chrome.exe";
  } else if (app_name == "edge") {
    exe = L"msedge.exe";
  } else if (app_name == "explorer") {
    exe = L"explorer.exe";
  } else if (app_name == "settings") {
    exe = L"ms-settings:";
  } else {
    return false;
  }
  HINSTANCE res = ::ShellExecuteW(nullptr, L"open", exe.c_str(), nullptr,
                                  nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<intptr_t>(res) > 32;
}

bool SendMouseButton(DWORD down_flag, DWORD up_flag) {
  INPUT inputs[2] = {};
  inputs[0].type = INPUT_MOUSE;
  inputs[0].mi.dwFlags = down_flag;
  inputs[1].type = INPUT_MOUSE;
  inputs[1].mi.dwFlags = up_flag;
  return SendInput(2, inputs, sizeof(INPUT)) == 2;
}

bool SendWheel(int delta) {
  INPUT input = {};
  input.type = INPUT_MOUSE;
  input.mi.dwFlags = MOUSEEVENTF_WHEEL;
  input.mi.mouseData = static_cast<DWORD>(delta);
  return SendInput(1, &input, sizeof(INPUT)) == 1;
}

bool SendVirtualKey(WORD vk, bool extended = false) {
  DWORD ext_flag = extended ? KEYEVENTF_EXTENDEDKEY : 0;
  INPUT inputs[2] = {};
  inputs[0].type = INPUT_KEYBOARD;
  inputs[0].ki.wVk = vk;
  inputs[0].ki.dwFlags = ext_flag;
  inputs[1].type = INPUT_KEYBOARD;
  inputs[1].ki.wVk = vk;
  inputs[1].ki.dwFlags = ext_flag | KEYEVENTF_KEYUP;
  return SendInput(2, inputs, sizeof(INPUT)) == 2;
}

bool SendKeyChord(WORD mod_vk, WORD key_vk) {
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
  return SendInput(4, inputs, sizeof(INPUT)) == 4;
}

bool SendUnicodeText(const std::string& utf8) {
  if (utf8.empty()) return true;
  int wlen = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                 static_cast<int>(utf8.size()), nullptr, 0);
  if (wlen <= 0) return false;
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
  const UINT sent =
      SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT));
  return sent == static_cast<UINT>(inputs.size());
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
          MoveCursorFromArgs(map);
          result->Success(flutter::EncodableValue(true));
        } else if (method == "click") {
          MoveCursorFromArgs(map);
          std::string button = GetStringArg(map, "button");
          bool ok = false;
          if (button == "right") {
            ok = SendMouseButton(MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP);
          } else if (button == "double") {
            ok = SendMouseButton(MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP) &&
                 SendMouseButton(MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP);
          } else {
            ok = SendMouseButton(MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP);
          }
          if (ok) {
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("UIPI_BLOCKED", "SendInput blocked (elevated window or lock screen)");
          }
        } else if (method == "focusWindow") {
          int64_t raw_hwnd = GetInt64Arg(map, "hwnd");
          HWND target = reinterpret_cast<HWND>(raw_hwnd);
          if (target == nullptr || !IsWindow(target)) {
            result->Error("INVALID_WINDOW", "Target window handle is invalid");
          } else if (WinUiaReader::IsHwndElevated(target)) {
            result->Error("UIPI_BLOCKED",
                          "Target window is elevated (UIPI blocks focus/input)");
          } else {
            if (IsIconic(target)) {
              ShowWindow(target, SW_RESTORE);
            }
            bool ok = SetForegroundWindow(target) != FALSE;
            result->Success(flutter::EncodableValue(ok));
          }
        } else if (method == "launchApp") {
          std::string app_name = GetStringArg(map, "app");
          const bool allowed =
              app_name == "calculator" || app_name == "notepad" ||
              app_name == "chrome" || app_name == "edge" ||
              app_name == "explorer" || app_name == "settings";
          if (!allowed) {
            result->Error(
                "UNSUPPORTED_APP",
                "Only allowlisted apps (calculator, notepad, chrome, edge, explorer, settings) can be launched");
          } else if (LaunchAllowlistedApp(app_name)) {
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("LAUNCH_FAILED", "Failed to launch allowlisted app");
          }
        } else if (method == "scroll") {
          int delta = static_cast<int>(std::lround(GetDoubleArg(map, "dy")));
          if (SendWheel(delta)) {
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("UIPI_BLOCKED", "SendInput scroll blocked");
          }
        } else if (method == "typeText") {
          if (SendUnicodeText(GetStringArg(map, "text"))) {
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("UIPI_BLOCKED", "SendInput text blocked");
          }
        } else if (method == "key") {
          std::string code = GetStringArg(map, "code");
          bool ok = true;
          if (code == "enter") {
            ok = SendVirtualKey(VK_RETURN);
          } else if (code == "backspace") {
            ok = SendVirtualKey(VK_BACK);
          } else if (code == "escape") {
            ok = SendVirtualKey(VK_ESCAPE);
          } else if (code == "tab") {
            ok = SendVirtualKey(VK_TAB);
          } else if (code == "up") {
            ok = SendVirtualKey(VK_UP, true);
          } else if (code == "down") {
            ok = SendVirtualKey(VK_DOWN, true);
          } else if (code == "left") {
            ok = SendVirtualKey(VK_LEFT, true);
          } else if (code == "right") {
            ok = SendVirtualKey(VK_RIGHT, true);
          } else if (code == "ctrl_c") {
            ok = SendKeyChord(VK_CONTROL, 'C');
          } else if (code == "ctrl_v") {
            ok = SendKeyChord(VK_CONTROL, 'V');
          } else if (code == "alt_tab") {
            ok = SendKeyChord(VK_MENU, VK_TAB);
          }
          if (ok) {
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("UIPI_BLOCKED", "SendInput key blocked");
          }
        } else {
          result->NotImplemented();
        }
      });

  remote_read_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.allin1.admin/remote_read",
          &flutter::StandardMethodCodec::GetInstance());
  remote_read_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments());
        flutter::EncodableMap empty;
        const flutter::EncodableMap& map = args ? *args : empty;
        const std::string& method = call.method_name();

        if (method == "readWindow") {
          const std::string title_contains = GetStringArg(map, "titleContains");
          const int max_depth = GetIntArg(map, "maxDepth", 8);
          const int max_elements = GetIntArg(map, "maxElements", 160);
          const WinUiaWindowSnapshot snap =
              uia_reader_.ReadWindow(title_contains, max_depth, max_elements);

          flutter::EncodableMap out;
          out[flutter::EncodableValue("found")] =
              flutter::EncodableValue(snap.found);
          out[flutter::EncodableValue("elevated")] =
              flutter::EncodableValue(snap.elevated);
          out[flutter::EncodableValue("hwnd")] =
              flutter::EncodableValue(snap.hwnd);
          out[flutter::EncodableValue("pid")] =
              flutter::EncodableValue(static_cast<int64_t>(snap.pid));
          out[flutter::EncodableValue("title")] =
              flutter::EncodableValue(snap.title);
          out[flutter::EncodableValue("processName")] =
              flutter::EncodableValue(snap.process_name);
          out[flutter::EncodableValue("error")] =
              flutter::EncodableValue(snap.error);
          out[flutter::EncodableValue("screenWidth")] =
              flutter::EncodableValue(snap.screen_width);
          out[flutter::EncodableValue("screenHeight")] =
              flutter::EncodableValue(snap.screen_height);
          out[flutter::EncodableValue("virtualLeft")] =
              flutter::EncodableValue(snap.virtual_left);
          out[flutter::EncodableValue("virtualTop")] =
              flutter::EncodableValue(snap.virtual_top);
          out[flutter::EncodableValue("virtualWidth")] =
              flutter::EncodableValue(snap.virtual_width);
          out[flutter::EncodableValue("virtualHeight")] =
              flutter::EncodableValue(snap.virtual_height);
          flutter::EncodableList list;
          list.reserve(snap.elements.size());
          for (const auto& elem : snap.elements) {
            list.push_back(flutter::EncodableValue(ElementToMap(elem)));
          }
          out[flutter::EncodableValue("elements")] =
              flutter::EncodableValue(std::move(list));
          result->Success(flutter::EncodableValue(std::move(out)));
        } else if (method == "findElement") {
          const std::string label = GetStringArg(map, "label");
          const std::string automation_id = GetStringArg(map, "automationId");
          const std::string title_contains = GetStringArg(map, "titleContains");
          const bool exact = GetBoolArg(map, "exact", false);
          const WinUiaMatchResult match = uia_reader_.FindElement(
              label, automation_id, title_contains, exact);

          flutter::EncodableMap out;
          out[flutter::EncodableValue("found")] =
              flutter::EncodableValue(match.found);
          out[flutter::EncodableValue("elevated")] =
              flutter::EncodableValue(match.elevated);
          out[flutter::EncodableValue("hwnd")] =
              flutter::EncodableValue(match.hwnd);
          out[flutter::EncodableValue("pid")] =
              flutter::EncodableValue(static_cast<int64_t>(match.pid));
          out[flutter::EncodableValue("windowTitle")] =
              flutter::EncodableValue(match.window_title);
          out[flutter::EncodableValue("processName")] =
              flutter::EncodableValue(match.process_name);
          out[flutter::EncodableValue("error")] =
              flutter::EncodableValue(match.error);
          out[flutter::EncodableValue("centerX")] =
              flutter::EncodableValue(match.center_x);
          out[flutter::EncodableValue("centerY")] =
              flutter::EncodableValue(match.center_y);
          out[flutter::EncodableValue("element")] =
              flutter::EncodableValue(ElementToMap(match.element));
          result->Success(flutter::EncodableValue(std::move(out)));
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
  remote_read_channel_.reset();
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
