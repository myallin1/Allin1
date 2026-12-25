#ifndef RUNNER_WIN_UIA_READER_H_
#define RUNNER_WIN_UIA_READER_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

struct WinUiaElementInfo {
  std::string name;
  std::string automation_id;
  std::string control_type;
  std::string value;
  int32_t left = 0;
  int32_t top = 0;
  int32_t right = 0;
  int32_t bottom = 0;
  bool enabled = false;
  bool offscreen = false;
};

struct WinUiaWindowSnapshot {
  bool found = false;
  bool elevated = false;
  int64_t hwnd = 0;
  uint32_t pid = 0;
  std::string title;
  std::string process_name;
  std::string error;
  int32_t screen_width = 0;
  int32_t screen_height = 0;
  int32_t virtual_left = 0;
  int32_t virtual_top = 0;
  int32_t virtual_width = 0;
  int32_t virtual_height = 0;
  std::vector<WinUiaElementInfo> elements;
};

struct WinUiaMatchResult {
  bool found = false;
  bool elevated = false;
  int64_t hwnd = 0;
  uint32_t pid = 0;
  std::string window_title;
  std::string process_name;
  std::string error;
  WinUiaElementInfo element;
  int32_t center_x = 0;
  int32_t center_y = 0;
};

// Strictly read-only Windows UI Automation (UIA) inspector running on a
// dedicated COINIT_MULTITHREADED COM worker thread to avoid re-entrancy
// deadlocks with Flutter's STA main thread.
class WinUiaReader {
 public:
  WinUiaReader();
  ~WinUiaReader();

  WinUiaReader(const WinUiaReader&) = delete;
  WinUiaReader& operator=(const WinUiaReader&) = delete;

  WinUiaWindowSnapshot ReadWindow(const std::string& title_contains,
                                  int max_depth, int max_elements);

  WinUiaMatchResult FindElement(const std::string& label,
                                const std::string& automation_id,
                                const std::string& title_contains, bool exact);

  static bool IsHwndElevated(HWND hwnd, uint32_t* out_pid = nullptr);

 private:
  enum class RequestKind {
    kNone,
    kReadWindow,
    kFindElement,
    kShutdown,
  };

  bool EnsureStarted();
  void Stop();
  static DWORD WINAPI WorkerThreadProc(LPVOID param);
  void RunWorkerLoop();

  CRITICAL_SECTION call_mutex_{};
  CRITICAL_SECTION mutex_{};
  bool mutex_initialized_ = false;
  HANDLE thread_ = nullptr;
  HANDLE request_event_ = nullptr;
  HANDLE done_event_ = nullptr;

  RequestKind pending_kind_ = RequestKind::kNone;
  std::string req_title_contains_;
  std::string req_label_;
  std::string req_automation_id_;
  int req_max_depth_ = 6;
  int req_max_elements_ = 120;
  bool req_exact_ = false;

  WinUiaWindowSnapshot res_snapshot_;
  WinUiaMatchResult res_match_;
};

#endif  // RUNNER_WIN_UIA_READER_H_
