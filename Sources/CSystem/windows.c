#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define _CRT_SECURE_NO_WARNINGS
#include "CSystem.h"
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "advapi32.lib")

typedef struct { HANDLE port; SOCKET net; } Line;      // one of the two
static intptr_t keep(HANDLE p, SOCKET s) { Line *l = malloc(sizeof *l); l->port = p; l->net = s; return (intptr_t)l; }

intptr_t sys_tcp(const char *host, const char *port, int32_t ms) {
    WSADATA w; if (WSAStartup(MAKEWORD(2, 2), &w)) return -1;
    struct addrinfo hint = {0}, *all; hint.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(host, port, &hint, &all)) return -1;
    SOCKET got = INVALID_SOCKET;
    for (struct addrinfo *a = all; a && got == INVALID_SOCKET; a = a->ai_next) {
        const SOCKET f = socket(a->ai_family, a->ai_socktype, a->ai_protocol); if (f == INVALID_SOCKET) continue;
        u_long on = 1; ioctlsocket(f, FIONBIO, &on);
        if (connect(f, a->ai_addr, (int)a->ai_addrlen) == 0 || WSAGetLastError() == WSAEWOULDBLOCK) {
            // a refused connection shows among the exceptions, not among the writable ones
            fd_set ok, no; FD_ZERO(&ok); FD_ZERO(&no); FD_SET(f, &ok); FD_SET(f, &no); struct timeval t = {ms / 1000, ms % 1000 * 1000};
            if (select(0, NULL, &ok, &no, &t) > 0 && FD_ISSET(f, &ok) && !FD_ISSET(f, &no)) { got = f; break; }
        }
        closesocket(f);
    }
    freeaddrinfo(all); return got == INVALID_SOCKET ? -1 : keep(INVALID_HANDLE_VALUE, got);
}
intptr_t sys_serial(const char *name, int32_t baud, int32_t two, int32_t lines) {
    char path[64]; snprintf(path, sizeof path, "\\\\.\\%s", name);        // without the prefix COM10 and above do not open
    const HANDLE h = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL); if (h == INVALID_HANDLE_VALUE) return -1;
    DCB d = {0}; d.DCBlength = sizeof d; if (!GetCommState(h, &d)) { CloseHandle(h); return -1; }
    d.BaudRate = (DWORD)baud; d.ByteSize = 8; d.Parity = NOPARITY; d.StopBits = two ? TWOSTOPBITS : ONESTOPBIT; d.fBinary = TRUE; d.fParity = FALSE; d.fNull = FALSE; d.fAbortOnError = FALSE;
    d.fOutxCtsFlow = d.fOutxDsrFlow = d.fDsrSensitivity = d.fOutX = d.fInX = FALSE;
    d.fDtrControl = lines ? DTR_CONTROL_ENABLE : DTR_CONTROL_DISABLE; d.fRtsControl = lines ? RTS_CONTROL_ENABLE : RTS_CONTROL_DISABLE;
    if (!SetCommState(h, &d)) { CloseHandle(h); return -1; }
    PurgeComm(h, PURGE_RXCLEAR | PURGE_TXCLEAR); return keep(h, INVALID_SOCKET);
}
int32_t sys_read(intptr_t line, uint8_t *b, int32_t n, int32_t ms) {
    Line *l = (Line *)line;
    if (l->net != INVALID_SOCKET) {
        fd_set in; FD_ZERO(&in); FD_SET(l->net, &in); struct timeval t = {ms / 1000, ms % 1000 * 1000};
        if (select(0, &in, NULL, NULL, &t) <= 0) return 0;
        const int k = recv(l->net, (char *)b, n, 0); return k > 0 ? k : k < 0 && WSAGetLastError() == WSAEWOULDBLOCK ? 0 : -1;
    }
    // the first bytes that come, or nothing after the time given
    COMMTIMEOUTS t = {MAXDWORD, MAXDWORD, ms > 0 ? (DWORD)ms : 1, 0, 1000}; DWORD k = 0;
    if (ms <= 0) { t.ReadTotalTimeoutMultiplier = 0; t.ReadTotalTimeoutConstant = 0; }
    if (!SetCommTimeouts(l->port, &t) || !ReadFile(l->port, b, (DWORD)n, &k, NULL)) return -1;
    return (int32_t)k;
}
int32_t sys_write(intptr_t line, const uint8_t *b, int32_t n) {
    Line *l = (Line *)line;
    while (n > 0) {
        if (l->net != INVALID_SOCKET) {
            const int k = send(l->net, (const char *)b, n, 0);
            if (k > 0) { b += k; n -= k; } else if (WSAGetLastError() == WSAEWOULDBLOCK) Sleep(5); else return -1;
        } else { DWORD k = 0; if (!WriteFile(l->port, b, (DWORD)n, &k, NULL) || k == 0) return -1; b += k; n -= (int32_t)k; }
    }
    return 0;
}
void sys_close(intptr_t line) { Line *l = (Line *)line; if (l->net != INVALID_SOCKET) closesocket(l->net); else CloseHandle(l->port); free(l); }
intptr_t sys_udp(void) { WSADATA w; if (WSAStartup(MAKEWORD(2, 2), &w)) return -1; const SOCKET s = socket(AF_INET, SOCK_DGRAM, 0); return s == INVALID_SOCKET ? -1 : keep(INVALID_HANDLE_VALUE, s); }
int32_t sys_address(const char *host, const char *port, uint8_t to[16]) {
    struct addrinfo hint = {0}, *all; hint.ai_family = AF_INET; hint.ai_socktype = SOCK_DGRAM;
    WSADATA w; if (WSAStartup(MAKEWORD(2, 2), &w)) return -1;
    if (getaddrinfo(host, port, &hint, &all)) return -1;
    memcpy(to, all->ai_addr, 16); freeaddrinfo(all); return 0;
}
int32_t sys_udp_send(intptr_t line, const uint8_t to[16], const uint8_t *b, int32_t n) { return sendto(((Line *)line)->net, (const char *)b, n, 0, (const struct sockaddr *)to, 16) == n ? 0 : -1; }
int32_t sys_ports(char *out, int32_t room) {
    HKEY k; int32_t n = 0; if (RegOpenKeyExA(HKEY_LOCAL_MACHINE, "HARDWARE\\DEVICEMAP\\SERIALCOMM", 0, KEY_READ, &k)) return 0;
    for (DWORD i = 0;; i++) {
        char name[256], v[64]; DWORD a = sizeof name, c = sizeof v - 1, type; if (RegEnumValueA(k, i, name, &a, NULL, &type, (BYTE *)v, &c)) break;
        if (type != REG_SZ) continue; v[c] = 0; const int32_t l = (int32_t)strlen(v); if (n + l + 1 > room) break; memcpy(out + n, v, l); n += l; out[n++] = '\n';
    }
    RegCloseKey(k); return n;
}
static wchar_t *wide(const char *s) { const int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0); wchar_t *w = malloc(n * sizeof *w); MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n); return w; }
void *sys_library(const char *path) { wchar_t *w = wide(path); void *h = (void *)LoadLibraryW(w); free(w); return h; }
void *sys_symbol(void *l, const char *name) { return (void *)GetProcAddress((HMODULE)l, name); }
uint64_t sys_thread_ns(void) {
    FILETIME a, b, k, u; GetThreadTimes(GetCurrentThread(), &a, &b, &k, &u);
    return (((uint64_t)k.dwHighDateTime << 32 | k.dwLowDateTime) + ((uint64_t)u.dwHighDateTime << 32 | u.dwLowDateTime)) * 100;
}
void sys_plain_pipes(void) { _setmode(0, _O_BINARY); _setmode(1, _O_BINARY); }
void sys_no_pipe_signal(void) {}
#endif
