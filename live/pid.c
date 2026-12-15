// Whether the process `pid` runs, as this user may ask: a registry is one
// user's, so a pid another user's process has now is not its provider's.
#ifdef _WIN32
#include <windows.h>
int moonlight_process_runs(int pid) {
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
  DWORD code = 0;
  if (!process) return 0;
  int runs = GetExitCodeProcess(process, &code) && code == STILL_ACTIVE;
  CloseHandle(process);
  return runs;
}
#else
#include <signal.h>
int moonlight_process_runs(int pid) { return kill(pid, 0) == 0; }
#endif
