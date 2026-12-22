// Single-process CLI adapter. Slots 0/1 are inputs, 2 is a fresh temporary file.
#define _FILE_OFFSET_BITS 64
#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#ifdef _WIN32
#include <windows.h>
#define seek64 _fseeki64
#define tell64 _ftelli64
static int wide(const char *s, wchar_t *w) {
    return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, 32768);
}
#else
#include <unistd.h>
#define seek64 fseeko
#define tell64 ftello
#endif

static FILE *files[3];

int64_t mv_open(int slot, const char *path) {
#ifdef _WIN32
    wchar_t name[32768];
    if (!wide(path, name)) return -1;
    FILE *f = _wfopen(name, slot == 2 ? L"w+bx" : L"rb");
#else
    FILE *f = fopen(path, slot == 2 ? "w+bx" : "rb");
#endif
    if (!f) return -1;
    files[slot] = f;
    if (slot == 2) return 0;
    if (seek64(f, 0, SEEK_END)) return -1;
    return tell64(f);
}

int mv_read(int slot, int64_t offset, unsigned char *buf, int n) {
    FILE *f = files[slot];
    return !seek64(f, offset, SEEK_SET) && fread(buf, 1, n, f) == (size_t)n;
}

int mv_write(int64_t offset, const unsigned char *buf, int n) {
    return !seek64(files[2], offset, SEEK_SET) &&
           fwrite(buf, 1, n, files[2]) == (size_t)n && !ferror(files[2]);
}

int64_t mv_length(void) {
    if (fflush(files[2]) || ferror(files[2]) || seek64(files[2], 0, SEEK_END)) return -1;
    return tell64(files[2]);
}

int mv_finish(const char *tmp, const char *dest, int publish) {
    int ok = !fclose(files[2]) && publish;
#ifdef _WIN32
    wchar_t src[32768], dst[32768];
    if (!wide(tmp, src)) return 0;
    if (ok && wide(dest, dst) && MoveFileW(src, dst)) return 1;
    DeleteFileW(src);
    return 0;
#else
    ok = ok && !link(tmp, dest);
    unlink(tmp);
    return ok;
#endif
}

void mv_fail(void) { exit(1); }
