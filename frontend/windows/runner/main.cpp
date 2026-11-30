#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  RECT workArea{};
  int winW = 860;
  int winH = 700;
  int originX = 10;
  int originY = 10;
  if (::SystemParametersInfo(SPI_GETWORKAREA, 0, &workArea, 0)) {
    const int workW = workArea.right - workArea.left;
    const int workH = workArea.bottom - workArea.top;
    const int maxW = (workW > 400) ? (workW - 40) : workW;
    const int maxH = (workH > 560) ? (workH - 40) : workH;
    winW = static_cast<int>(workW * 0.54);
    if (winW < 420) winW = 420;
    if (winW > 1020) winW = 1020;
    if (winW > maxW) winW = maxW;

    winH = static_cast<int>(workH * 0.84);
    if (winH < 560) winH = 560;
    if (winH > 1033) winH = 1033;
    if (winH > maxH) winH = maxH;

    originX = workArea.left + (workW - winW) / 2;
    originY = workArea.top + (workH - winH) / 2;
  }

  FlutterWindow window(project);
  Win32Window::Point origin(originX, originY);
  Win32Window::Size size(winW, winH);
  if (!window.Create(L"synq", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
