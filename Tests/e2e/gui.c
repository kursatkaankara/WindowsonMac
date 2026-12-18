/* Uçtan uca test: Win32 GUI programı (x86_64-w64-mingw32-gcc gui.c -o gui.exe -mwindows) */
#include <windows.h>

static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    switch (msg) {
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        RECT rc;
        GetClientRect(hwnd, &rc);
        rc.bottom -= 60;
        HFONT font = CreateFontA(34, 0, 0, 0, FW_BOLD, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, "Tahoma");
        HFONT old = (HFONT)SelectObject(dc, font);
        SetBkMode(dc, TRANSPARENT);
        SetTextColor(dc, RGB(37, 99, 235));
#ifdef _WIN64
        DrawTextA(dc, "Win32 x64 GUI on macOS via Wine", -1, &rc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
#else
        DrawTextA(dc, "Win32 x86 GUI on macOS via Wine", -1, &rc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
#endif
        SelectObject(dc, old);
        DeleteObject(font);
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_COMMAND:
    case WM_TIMER:
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY:
        PostQuitMessage(7);
        return 0;
    }
    return DefWindowProcA(hwnd, msg, wParam, lParam);
}

int WINAPI WinMain(HINSTANCE inst, HINSTANCE prev, LPSTR cmd, int show) {
    WNDCLASSA wc;
    ZeroMemory(&wc, sizeof(wc));
    wc.lpfnWndProc = WndProc;
    wc.hInstance = inst;
    wc.lpszClassName = "WindowsOnMacE2E";
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    wc.hCursor = LoadCursor(NULL, IDC_ARROW);
    RegisterClassA(&wc);
    HWND hwnd = CreateWindowA("WindowsOnMacE2E", "WindowsOnMac E2E", WS_OVERLAPPEDWINDOW | WS_VISIBLE,
                              120, 120, 720, 380, NULL, NULL, inst, NULL);
    CreateWindowA("BUTTON", "Kapat", WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON, 300, 270, 120, 34, hwnd, (HMENU)1, inst, NULL);
    SetTimer(hwnd, 1, 25000, NULL);
    MSG msg;
    while (GetMessageA(&msg, NULL, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageA(&msg);
    }
    return (int)msg.wParam;
}
