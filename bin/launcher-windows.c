/*
 * SurviveGame.exe - launcher for the Windows build of Survive.
 *
 * Runs bin\run.bat next to the executable (with the application folder as the
 * working directory) and waits for the game to finish, returning its exit code.
 * All Ruby/gems/engine handling stays in bin\run.bat so the portable package
 * behaves the same whether started from the .exe or from the .bat.
 */
#include <windows.h>

static const wchar_t *RUN_BAT = L"bin\\run.bat";

static void join_path(wchar_t *out, DWORD capacity, const wchar_t *dir, const wchar_t *name) {
    DWORD i = 0;
    while (dir[i] && i + 1 < capacity) {
        out[i] = dir[i];
        ++i;
    }
    if (i > 0 && out[i - 1] != L'\\' && out[i - 1] != L'/' && i + 1 < capacity) {
        out[i++] = L'\\';
    }
    DWORD j = 0;
    while (name[j] && i + 1 < capacity) {
        out[i++] = name[j++];
    }
    if (capacity > 0) {
        out[i] = 0;
    }
}

int WINAPI WinMain(HINSTANCE instance, HINSTANCE previous, LPSTR command_line, int show) {
    (void)instance;
    (void)previous;
    (void)command_line;
    (void)show;

    wchar_t exe_path[MAX_PATH * 2];
    DWORD length = GetModuleFileNameW(NULL, exe_path, (DWORD)(sizeof(exe_path) / sizeof(exe_path[0])));
    if (length == 0 || length >= sizeof(exe_path) / sizeof(exe_path[0])) {
        return 1;
    }
    /* Cut the executable name: the remainder is the application folder. */
    DWORD cut = length;
    while (cut > 0 && exe_path[cut - 1] != L'\\' && exe_path[cut - 1] != L'/') {
        --cut;
    }
    if (cut > 0) {
        exe_path[cut - 1] = 0;
    } else {
        exe_path[cut] = 0;
    }

    wchar_t bat_path[MAX_PATH * 2];
    join_path(bat_path, (DWORD)(sizeof(bat_path) / sizeof(bat_path[0])), exe_path, RUN_BAT);
    if (GetFileAttributesW(bat_path) == INVALID_FILE_ATTRIBUTES) {
        MessageBoxW(NULL, L"bin\\run.bat was not found next to SurviveGame.exe.", L"Survive",
                    MB_ICONERROR | MB_OK);
        return 1;
    }

    SIZE_T command_capacity = (lstrlenW(bat_path) + 32);
    wchar_t *command = (wchar_t *)HeapAlloc(GetProcessHeap(), 0, command_capacity * sizeof(wchar_t));
    if (command == NULL) {
        return 1;
    }
    /* cmd.exe /D /C ""<root>\bin\run.bat" " */
    lstrcpyW(command, L"cmd.exe /D /C \"\"");
    lstrcatW(command, bat_path);
    lstrcatW(command, L"\"\"");

    STARTUPINFOW startup;
    ZeroMemory(&startup, sizeof(startup));
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process;
    ZeroMemory(&process, sizeof(process));

    BOOL started = CreateProcessW(NULL, command, NULL, NULL, FALSE, 0, NULL, exe_path, &startup, &process);
    if (!started) {
        MessageBoxW(NULL, L"Could not start the game (cmd.exe / bin\\run.bat).", L"Survive",
                    MB_ICONERROR | MB_OK);
        HeapFree(GetProcessHeap(), 0, command);
        return 1;
    }

    WaitForSingleObject(process.hProcess, INFINITE);
    DWORD exit_code = 0;
    GetExitCodeProcess(process.hProcess, &exit_code);
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
    HeapFree(GetProcessHeap(), 0, command);
    return (int)exit_code;
}
