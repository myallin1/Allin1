#include "win_uia_reader.h"

#include <UIAutomation.h>
#include <dwmapi.h>
#include <oleauto.h>
#include <psapi.h>

#include <algorithm>
#include <cmath>
#include <cwctype>

namespace {

template <typename T>
class ScopedComPtr {
 public:
  ScopedComPtr() = default;
  ~ScopedComPtr() { Reset(); }

  ScopedComPtr(const ScopedComPtr&) = delete;
  ScopedComPtr& operator=(const ScopedComPtr&) = delete;

  T** Put() {
    Reset();
    return &ptr_;
  }

  T* Get() const { return ptr_; }
  T* operator->() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }

  void Reset(T* next = nullptr) {
    if (ptr_ != nullptr) {
      ptr_->Release();
    }
    ptr_ = next;
  }

  T* Detach() {
    T* out = ptr_;
    ptr_ = nullptr;
    return out;
  }

 private:
  T* ptr_ = nullptr;
};

class ScopedBstr {
 public:
  ScopedBstr() = default;
  ~ScopedBstr() { Reset(); }

  ScopedBstr(const ScopedBstr&) = delete;
  ScopedBstr& operator=(const ScopedBstr&) = delete;

  BSTR* Put() {
    Reset();
    return &bstr_;
  }

  BSTR Get() const { return bstr_; }

  void Reset() {
    if (bstr_ != nullptr) {
      ::SysFreeString(bstr_);
      bstr_ = nullptr;
    }
  }

 private:
  BSTR bstr_ = nullptr;
};

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                  static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                        static_cast<int>(utf8.size()), &out[0], len);
  return out;
}

std::string WideToUtf8(const wchar_t* wide, int wide_len = -1) {
  if (wide == nullptr || (wide_len == 0)) return std::string();
  int actual_len =
      wide_len < 0 ? static_cast<int>(::wcslen(wide)) : wide_len;
  if (actual_len <= 0) return std::string();
  int bytes = ::WideCharToMultiByte(CP_UTF8, 0, wide, actual_len, nullptr, 0,
                                    nullptr, nullptr);
  if (bytes <= 0) return std::string();
  std::string out(static_cast<size_t>(bytes), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide, actual_len, &out[0], bytes, nullptr,
                        nullptr);
  return out;
}

std::string BstrToUtf8(BSTR bstr) {
  if (bstr == nullptr) return std::string();
  return WideToUtf8(bstr, static_cast<int>(::SysStringLen(bstr)));
}

std::wstring ToLowerWide(const std::wstring& input) {
  std::wstring out = input;
  std::transform(out.begin(), out.end(), out.begin(),
                 [](wchar_t c) { return static_cast<wchar_t>(::towlower(c)); });
  return out;
}

bool ContainsCaseInsensitive(const std::string& haystack,
                             const std::string& needle) {
  if (needle.empty()) return true;
  if (haystack.empty()) return false;
  std::wstring h = ToLowerWide(Utf8ToWide(haystack));
  std::wstring n = ToLowerWide(Utf8ToWide(needle));
  return h.find(n) != std::wstring::npos;
}

bool EqualsCaseInsensitive(const std::string& a, const std::string& b) {
  if (a.empty() || b.empty()) return false;
  return ToLowerWide(Utf8ToWide(a)) == ToLowerWide(Utf8ToWide(b));
}

std::string ControlTypeName(CONTROLTYPEID id) {
  switch (id) {
    case UIA_ButtonControlTypeId:
      return "Button";
    case UIA_CheckBoxControlTypeId:
      return "CheckBox";
    case UIA_ComboBoxControlTypeId:
      return "ComboBox";
    case UIA_EditControlTypeId:
      return "Edit";
    case UIA_HyperlinkControlTypeId:
      return "Hyperlink";
    case UIA_ImageControlTypeId:
      return "Image";
    case UIA_ListItemControlTypeId:
      return "ListItem";
    case UIA_ListControlTypeId:
      return "List";
    case UIA_MenuControlTypeId:
      return "Menu";
    case UIA_MenuBarControlTypeId:
      return "MenuBar";
    case UIA_MenuItemControlTypeId:
      return "MenuItem";
    case UIA_RadioButtonControlTypeId:
      return "RadioButton";
    case UIA_ScrollBarControlTypeId:
      return "ScrollBar";
    case UIA_TabControlTypeId:
      return "Tab";
    case UIA_TabItemControlTypeId:
      return "TabItem";
    case UIA_TextControlTypeId:
      return "Text";
    case UIA_ToolBarControlTypeId:
      return "ToolBar";
    case UIA_TreeItemControlTypeId:
      return "TreeItem";
    case UIA_CustomControlTypeId:
      return "Custom";
    case UIA_GroupControlTypeId:
      return "Group";
    case UIA_DocumentControlTypeId:
      return "Document";
    case UIA_WindowControlTypeId:
      return "Window";
    case UIA_PaneControlTypeId:
      return "Pane";
    default:
      return "Control";
  }
}

std::string GetWindowTitleUtf8(HWND hwnd) {
  if (hwnd == nullptr) return std::string();
  int len = ::GetWindowTextLengthW(hwnd);
  if (len <= 0) return std::string();
  std::wstring buf(static_cast<size_t>(len) + 1, L'\0');
  int copied = ::GetWindowTextW(hwnd, &buf[0], len + 1);
  if (copied <= 0) return std::string();
  return WideToUtf8(buf.c_str(), copied);
}

std::string GetProcessNameFromPid(uint32_t pid) {
  if (pid == 0) return std::string();
  HANDLE proc = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (proc == nullptr) return std::string();
  wchar_t path[MAX_PATH] = {};
  DWORD size = MAX_PATH;
  std::string result;
  if (::QueryFullProcessImageNameW(proc, 0, path, &size) && size > 0) {
    std::wstring full(path, size);
    const size_t slash = full.find_last_of(L"\\/");
    std::wstring base =
        (slash == std::wstring::npos) ? full : full.substr(slash + 1);
    result = WideToUtf8(base.c_str(), static_cast<int>(base.size()));
  }
  ::CloseHandle(proc);
  return result;
}

bool IsWindowCloaked(HWND hwnd) {
  DWORD cloaked = 0;
  HRESULT hr =
      ::DwmGetWindowAttribute(hwnd, DWMWA_CLOAKED, &cloaked, sizeof(cloaked));
  return SUCCEEDED(hr) && cloaked != 0;
}

struct WindowSearchContext {
  std::string needle;
  HWND matched = nullptr;
};

BOOL CALLBACK EnumWindowSearchProc(HWND hwnd, LPARAM lparam) {
  auto* ctx = reinterpret_cast<WindowSearchContext*>(lparam);
  if (!::IsWindowVisible(hwnd) || IsWindowCloaked(hwnd)) {
    return TRUE;
  }
  RECT r = {};
  if (!::GetWindowRect(hwnd, &r) || r.right <= r.left || r.bottom <= r.top) {
    return TRUE;
  }
  const std::string title = GetWindowTitleUtf8(hwnd);
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  const std::string proc_name = GetProcessNameFromPid(pid);
  if (ContainsCaseInsensitive(title, ctx->needle) ||
      ContainsCaseInsensitive(proc_name, ctx->needle)) {
    ctx->matched = hwnd;
    return FALSE;
  }
  return TRUE;
}

HWND ResolveTargetWindow(const std::string& title_contains) {
  if (title_contains.empty()) {
    return ::GetForegroundWindow();
  }
  // Check foreground window first if it already matches.
  HWND fg = ::GetForegroundWindow();
  if (fg != nullptr && ::IsWindowVisible(fg) && !IsWindowCloaked(fg)) {
    const std::string fg_title = GetWindowTitleUtf8(fg);
    DWORD fg_pid = 0;
    ::GetWindowThreadProcessId(fg, &fg_pid);
    if (ContainsCaseInsensitive(fg_title, title_contains) ||
        ContainsCaseInsensitive(GetProcessNameFromPid(fg_pid),
                                title_contains)) {
      return fg;
    }
  }
  WindowSearchContext ctx;
  ctx.needle = title_contains;
  ::EnumWindows(EnumWindowSearchProc, reinterpret_cast<LPARAM>(&ctx));
  return ctx.matched;
}

bool TryReadElementInfo(IUIAutomationElement* elem, WinUiaElementInfo* out) {
  if (elem == nullptr || out == nullptr) return false;

  ScopedBstr name;
  elem->get_CurrentName(name.Put());
  ScopedBstr auto_id;
  elem->get_CurrentAutomationId(auto_id.Put());
  CONTROLTYPEID ct = 0;
  elem->get_CurrentControlType(&ct);
  BOOL enabled = FALSE;
  elem->get_CurrentIsEnabled(&enabled);
  BOOL offscreen = FALSE;
  elem->get_CurrentIsOffscreen(&offscreen);

  RECT rect = {};
  HRESULT rect_hr = elem->get_CurrentBoundingRectangle(&rect);
  const bool valid_rect =
      SUCCEEDED(rect_hr) && rect.right > rect.left && rect.bottom > rect.top &&
      rect.left > -32000 && rect.top > -32000 && rect.right < 32000 &&
      rect.bottom < 32000;

  std::string value_str;
  ScopedComPtr<IUIAutomationValuePattern> val_pattern;
  if (SUCCEEDED(elem->GetCurrentPatternAs(
          UIA_ValuePatternId, __uuidof(IUIAutomationValuePattern),
          reinterpret_cast<void**>(val_pattern.Put()))) &&
      val_pattern) {
    ScopedBstr val_bstr;
    if (SUCCEEDED(val_pattern->get_CurrentValue(val_bstr.Put()))) {
      value_str = BstrToUtf8(val_bstr.Get());
    }
  }

  out->name = BstrToUtf8(name.Get());
  out->automation_id = BstrToUtf8(auto_id.Get());
  out->control_type = ControlTypeName(ct);
  out->value = value_str;
  out->left = valid_rect ? rect.left : 0;
  out->top = valid_rect ? rect.top : 0;
  out->right = valid_rect ? rect.right : 0;
  out->bottom = valid_rect ? rect.bottom : 0;
  out->enabled = (enabled != FALSE);
  out->offscreen = (offscreen != FALSE) || !valid_rect;
  return true;
}

void WalkSubtree(IUIAutomationTreeWalker* walker, IUIAutomationElement* node,
                 int depth, int max_depth, int max_elements,
                 std::vector<WinUiaElementInfo>* out) {
  if (walker == nullptr || node == nullptr || out == nullptr) return;
  if (static_cast<int>(out->size()) >= max_elements || depth > max_depth) {
    return;
  }

  WinUiaElementInfo info;
  if (TryReadElementInfo(node, &info)) {
    const bool interesting = !info.name.empty() ||
                             !info.automation_id.empty() ||
                             !info.value.empty();
    if (interesting && !info.offscreen) {
      out->push_back(info);
      if (static_cast<int>(out->size()) >= max_elements) {
        return;
      }
    }
  }

  if (depth >= max_depth) return;

  ScopedComPtr<IUIAutomationElement> child;
  if (FAILED(walker->GetFirstChildElement(node, child.Put())) || !child) {
    return;
  }

  while (child && static_cast<int>(out->size()) < max_elements) {
    WalkSubtree(walker, child.Get(), depth + 1, max_depth, max_elements, out);
    ScopedComPtr<IUIAutomationElement> next;
    if (FAILED(walker->GetNextSiblingElement(child.Get(), next.Put())) ||
        !next) {
      break;
    }
    child.Reset(next.Detach());
  }
}

void PopulateScreenMetrics(WinUiaWindowSnapshot* snap) {
  snap->screen_width = ::GetSystemMetrics(SM_CXSCREEN);
  snap->screen_height = ::GetSystemMetrics(SM_CYSCREEN);
  snap->virtual_left = ::GetSystemMetrics(SM_XVIRTUALSCREEN);
  snap->virtual_top = ::GetSystemMetrics(SM_YVIRTUALSCREEN);
  snap->virtual_width = ::GetSystemMetrics(SM_CXVIRTUALSCREEN);
  snap->virtual_height = ::GetSystemMetrics(SM_CYVIRTUALSCREEN);
}

int ScoreElementMatch(const WinUiaElementInfo& elem, const std::string& label,
                      const std::string& automation_id, bool exact) {
  if (elem.offscreen || elem.right <= elem.left || elem.bottom <= elem.top) {
    return 0;
  }
  int score = 0;
  if (!automation_id.empty()) {
    if (EqualsCaseInsensitive(elem.automation_id, automation_id)) {
      score = 120;
    } else if (!exact &&
               ContainsCaseInsensitive(elem.automation_id, automation_id)) {
      score = 70;
    }
  }
  if (score == 0 && !label.empty()) {
    if (EqualsCaseInsensitive(elem.name, label)) {
      score = 100;
    } else if (EqualsCaseInsensitive(elem.automation_id, label)) {
      score = 95;
    } else if (!exact && ContainsCaseInsensitive(elem.name, label)) {
      score = 60;
    } else if (!exact && ContainsCaseInsensitive(elem.automation_id, label)) {
      score = 50;
    }
  }
  if (score > 0 && elem.enabled) {
    score += 20;
  }
  if (score > 0 && (elem.control_type == "Button" ||
                    elem.control_type == "Edit" ||
                    elem.control_type == "MenuItem" ||
                    elem.control_type == "Hyperlink")) {
    score += 10;
  }
  return score;
}

}  // namespace

WinUiaReader::WinUiaReader() {
  ::InitializeCriticalSection(&call_mutex_);
  ::InitializeCriticalSection(&mutex_);
  mutex_initialized_ = true;
}

WinUiaReader::~WinUiaReader() {
  Stop();
  if (mutex_initialized_) {
    ::DeleteCriticalSection(&mutex_);
    ::DeleteCriticalSection(&call_mutex_);
    mutex_initialized_ = false;
  }
}

bool WinUiaReader::IsHwndElevated(HWND hwnd, uint32_t* out_pid) {
  if (hwnd == nullptr || !::IsWindow(hwnd)) return false;
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  if (out_pid != nullptr) {
    *out_pid = static_cast<uint32_t>(pid);
  }
  if (pid == 0) return false;

  HANDLE proc = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (proc == nullptr) {
    // Access denied opening an active window process almost always indicates
    // a protected/elevated process under UIPI.
    return ::GetLastError() == ERROR_ACCESS_DENIED;
  }

  BOOL elevated = FALSE;
  HANDLE token = nullptr;
  if (::OpenProcessToken(proc, TOKEN_QUERY, &token)) {
    TOKEN_ELEVATION te = {};
    DWORD ret_len = 0;
    if (::GetTokenInformation(token, TokenElevation, &te, sizeof(te),
                              &ret_len)) {
      elevated = (te.TokenIsElevated != 0);
    }
    ::CloseHandle(token);
  } else if (::GetLastError() == ERROR_ACCESS_DENIED) {
    elevated = TRUE;
  }
  ::CloseHandle(proc);
  return elevated != FALSE;
}

bool WinUiaReader::EnsureStarted() {
  if (thread_ != nullptr) return true;
  request_event_ = ::CreateEventW(nullptr, FALSE, FALSE, nullptr);
  done_event_ = ::CreateEventW(nullptr, FALSE, FALSE, nullptr);
  if (request_event_ == nullptr || done_event_ == nullptr) {
    Stop();
    return false;
  }
  thread_ = ::CreateThread(nullptr, 0, WorkerThreadProc, this, 0, nullptr);
  if (thread_ == nullptr) {
    Stop();
    return false;
  }
  return true;
}

void WinUiaReader::Stop() {
  if (thread_ != nullptr) {
    ::EnterCriticalSection(&mutex_);
    pending_kind_ = RequestKind::kShutdown;
    ::LeaveCriticalSection(&mutex_);
    if (request_event_ != nullptr) {
      ::SetEvent(request_event_);
    }
    ::WaitForSingleObject(thread_, 3000);
    ::CloseHandle(thread_);
    thread_ = nullptr;
  }
  if (request_event_ != nullptr) {
    ::CloseHandle(request_event_);
    request_event_ = nullptr;
  }
  if (done_event_ != nullptr) {
    ::CloseHandle(done_event_);
    done_event_ = nullptr;
  }
}

DWORD WINAPI WinUiaReader::WorkerThreadProc(LPVOID param) {
  auto* self = reinterpret_cast<WinUiaReader*>(param);
  self->RunWorkerLoop();
  return 0;
}

void WinUiaReader::RunWorkerLoop() {
  const HRESULT com_hr = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  ScopedComPtr<IUIAutomation> uia;
  HRESULT uia_hr = E_FAIL;
  if (SUCCEEDED(com_hr) || com_hr == RPC_E_CHANGED_MODE) {
    uia_hr = ::CoCreateInstance(CLSID_CUIAutomation, nullptr,
                                CLSCTX_INPROC_SERVER, __uuidof(IUIAutomation),
                                reinterpret_cast<void**>(uia.Put()));
  }

  for (;;) {
    DWORD wait = ::WaitForSingleObject(request_event_, INFINITE);
    if (wait != WAIT_OBJECT_0) break;

    ::EnterCriticalSection(&mutex_);
    const RequestKind kind = pending_kind_;
    const std::string title_contains = req_title_contains_;
    const std::string label = req_label_;
    const std::string automation_id = req_automation_id_;
    const int max_depth = req_max_depth_;
    const int max_elements = req_max_elements_;
    const bool exact = req_exact_;
    ::LeaveCriticalSection(&mutex_);

    if (kind == RequestKind::kShutdown) {
      break;
    }

    WinUiaWindowSnapshot snap;
    PopulateScreenMetrics(&snap);

    if (FAILED(uia_hr) || !uia) {
      snap.error = "IUIAutomation initialization failed";
    } else {
      HWND target = ResolveTargetWindow(title_contains);
      if (target == nullptr || !::IsWindow(target)) {
        snap.error = title_contains.empty()
                         ? "No foreground window available"
                         : "Target window not found: " + title_contains;
      } else {
        snap.found = true;
        snap.hwnd = reinterpret_cast<int64_t>(target);
        uint32_t pid = 0;
        snap.elevated = IsHwndElevated(target, &pid);
        snap.pid = pid;
        snap.title = GetWindowTitleUtf8(target);
        snap.process_name = GetProcessNameFromPid(pid);

        ScopedComPtr<IUIAutomationElement> root;
        ScopedComPtr<IUIAutomationTreeWalker> walker;
        if (SUCCEEDED(uia->ElementFromHandle(target, root.Put())) && root &&
            SUCCEEDED(uia->get_ControlViewWalker(walker.Put())) && walker) {
          WalkSubtree(walker.Get(), root.Get(), 0, max_depth, max_elements,
                      &snap.elements);
        } else {
          snap.error = "ElementFromHandle failed for target window";
        }
      }
    }

    if (kind == RequestKind::kReadWindow) {
      ::EnterCriticalSection(&mutex_);
      res_snapshot_ = std::move(snap);
      pending_kind_ = RequestKind::kNone;
      ::LeaveCriticalSection(&mutex_);
    } else if (kind == RequestKind::kFindElement) {
      WinUiaMatchResult match;
      match.elevated = snap.elevated;
      match.hwnd = snap.hwnd;
      match.pid = snap.pid;
      match.window_title = snap.title;
      match.process_name = snap.process_name;
      match.error = snap.error;

      if (snap.found) {
        int best_score = 0;
        const WinUiaElementInfo* best_elem = nullptr;
        for (const auto& elem : snap.elements) {
          const int score =
              ScoreElementMatch(elem, label, automation_id, exact);
          if (score > best_score) {
            best_score = score;
            best_elem = &elem;
          }
        }
        if (best_elem != nullptr) {
          match.found = true;
          match.element = *best_elem;
          match.center_x = (best_elem->left + best_elem->right) / 2;
          match.center_y = (best_elem->top + best_elem->bottom) / 2;
          match.error.clear();
        } else if (match.error.empty()) {
          match.error = "Element not found: " +
                        (!label.empty() ? label : automation_id);
        }
      }

      ::EnterCriticalSection(&mutex_);
      res_match_ = std::move(match);
      pending_kind_ = RequestKind::kNone;
      ::LeaveCriticalSection(&mutex_);
    }

    ::SetEvent(done_event_);
  }

  uia.Reset();
  if (SUCCEEDED(com_hr)) {
    ::CoUninitialize();
  }
}

WinUiaWindowSnapshot WinUiaReader::ReadWindow(
    const std::string& title_contains, int max_depth, int max_elements) {
  WinUiaWindowSnapshot out;
  ::EnterCriticalSection(&call_mutex_);
  if (!EnsureStarted()) {
    ::LeaveCriticalSection(&call_mutex_);
    out.error = "Failed to start UIA worker thread";
    return out;
  }

  ::EnterCriticalSection(&mutex_);
  pending_kind_ = RequestKind::kReadWindow;
  req_title_contains_ = title_contains;
  req_max_depth_ = (max_depth > 0 && max_depth <= 16) ? max_depth : 8;
  req_max_elements_ =
      (max_elements > 0 && max_elements <= 500) ? max_elements : 160;
  ::ResetEvent(done_event_);
  ::LeaveCriticalSection(&mutex_);

  ::SetEvent(request_event_);
  if (::WaitForSingleObject(done_event_, 4000) != WAIT_OBJECT_0) {
    ::LeaveCriticalSection(&call_mutex_);
    out.error = "UIA ReadWindow timed out";
    return out;
  }

  ::EnterCriticalSection(&mutex_);
  out = std::move(res_snapshot_);
  ::LeaveCriticalSection(&mutex_);
  ::LeaveCriticalSection(&call_mutex_);
  return out;
}

WinUiaMatchResult WinUiaReader::FindElement(
    const std::string& label, const std::string& automation_id,
    const std::string& title_contains, bool exact) {
  WinUiaMatchResult out;
  if (label.empty() && automation_id.empty()) {
    out.error = "Either label or automationId must be non-empty";
    return out;
  }
  ::EnterCriticalSection(&call_mutex_);
  if (!EnsureStarted()) {
    ::LeaveCriticalSection(&call_mutex_);
    out.error = "Failed to start UIA worker thread";
    return out;
  }

  ::EnterCriticalSection(&mutex_);
  pending_kind_ = RequestKind::kFindElement;
  req_title_contains_ = title_contains;
  req_label_ = label;
  req_automation_id_ = automation_id;
  req_max_depth_ = 12;
  req_max_elements_ = 300;
  req_exact_ = exact;
  ::ResetEvent(done_event_);
  ::LeaveCriticalSection(&mutex_);

  ::SetEvent(request_event_);
  if (::WaitForSingleObject(done_event_, 4000) != WAIT_OBJECT_0) {
    ::LeaveCriticalSection(&call_mutex_);
    out.error = "UIA FindElement timed out";
    return out;
  }

  ::EnterCriticalSection(&mutex_);
  out = std::move(res_match_);
  ::LeaveCriticalSection(&mutex_);
  ::LeaveCriticalSection(&call_mutex_);
  return out;
}
