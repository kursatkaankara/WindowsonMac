/* Uçtan uca test: konsol programı (x86_64-w64-mingw32-gcc hello.c -o hello.exe) */
#include <stdio.h>
#include <stdlib.h>
#include <windows.h>

int main(int argc, char **argv) {
#ifdef _WIN64
    const char *arch = "x64";
#else
    const char *arch = "x86";
#endif
    SYSTEM_INFO si;
    GetNativeSystemInfo(&si);
    printf("Merhaba! Windows %s programi calisiyor (pointer=%d bit)\n", arch, (int)(sizeof(void *) * 8));
    printf("args:");
    for (int i = 1; i < argc; i++) printf(" [%s]", argv[i]);
    printf("\n");
    char cwd[MAX_PATH];
    GetCurrentDirectoryA(MAX_PATH, cwd);
    printf("cwd=%s\n", cwd);
    const char *env = getenv("WOM_E2E");
    printf("WOM_E2E=%s\n", env ? env : "(yok)");
    OSVERSIONINFOA vi;
    ZeroMemory(&vi, sizeof(vi));
    vi.dwOSVersionInfoSize = sizeof(vi);
    GetVersionExA(&vi);
    printf("windows=%lu.%lu build %lu\n", vi.dwMajorVersion, vi.dwMinorVersion, vi.dwBuildNumber);
    fprintf(stderr, "stderr satiri\n");
    fflush(stdout);
    return 42;
}
