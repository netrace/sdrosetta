#ifndef _WIN32
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include "CSystem.h"
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

intptr_t sys_tcp(const char *host, const char *port, int32_t ms) {
    struct addrinfo hint = {0}, *all; hint.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(host, port, &hint, &all)) return -1;
    int got = -1;
    for (struct addrinfo *a = all; a && got < 0; a = a->ai_next) {
        const int f = socket(a->ai_family, a->ai_socktype, a->ai_protocol); if (f < 0) continue;
#ifdef SO_NOSIGPIPE
        int one = 1; setsockopt(f, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
#endif
        fcntl(f, F_SETFL, O_NONBLOCK);
        if (connect(f, a->ai_addr, a->ai_addrlen) == 0 || errno == EINPROGRESS) {
            struct pollfd q = {f, POLLOUT, 0}; int e = 0; socklen_t n = sizeof e;
            if (poll(&q, 1, ms) > 0 && getsockopt(f, SOL_SOCKET, SO_ERROR, &e, &n) == 0 && e == 0) { got = f; break; }
        }
        close(f);
    }
    freeaddrinfo(all); return got;
}
static speed_t rate(int32_t b) {
#ifdef __APPLE__
    return (speed_t)b;
#else
    static const struct { int32_t b; speed_t s; } t[] = {{1200, B1200}, {2400, B2400}, {4800, B4800}, {9600, B9600}, {19200, B19200}, {38400, B38400}, {57600, B57600}, {115200, B115200}};
    for (int i = 0; i < 8; i++) if (t[i].b == b) return t[i].s; return B0;
#endif
}
intptr_t sys_serial(const char *name, int32_t baud, int32_t two, int32_t lines) {
    char path[512]; snprintf(path, sizeof path, "%s%s", name[0] == '/' ? "" : "/dev/", name);
    const int f = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK); if (f < 0) return -1;
    struct termios t; int bits = TIOCM_DTR | TIOCM_RTS;
    if (ioctl(f, TIOCEXCL)) { close(f); return -1; }        // nobody else at the same time
    // the system raises DTR and RTS on opening, and on some interfaces they key the transmitter: down at once
    ioctl(f, lines ? TIOCMBIS : TIOCMBIC, &bits);
    if (tcgetattr(f, &t)) { close(f); return -1; }
    cfmakeraw(&t); t.c_cflag |= CS8 | CLOCAL | CREAD; t.c_cflag &= ~(tcflag_t)(PARENB | CRTSCTS); if (two) t.c_cflag |= CSTOPB; else t.c_cflag &= ~(tcflag_t)CSTOPB;
    cfsetspeed(&t, rate(baud)); if (tcsetattr(f, TCSANOW, &t)) { close(f); return -1; }
    tcflush(f, TCIOFLUSH); return f;
}
int32_t sys_read(intptr_t f, uint8_t *b, int32_t n, int32_t ms) {
    struct pollfd q = {(int)f, POLLIN, 0}; if (poll(&q, 1, ms) <= 0) return 0;
    const ssize_t k = read((int)f, b, n); return k > 0 ? (int32_t)k : k < 0 && (errno == EAGAIN || errno == EINTR) ? 0 : -1;
}
int32_t sys_write(intptr_t f, const uint8_t *b, int32_t n) {
    while (n > 0) {
        const ssize_t k = write((int)f, b, n);
        if (k > 0) { b += k; n -= (int32_t)k; } else if (errno == EAGAIN || errno == EINTR) { struct timespec t = {0, 5000000}; nanosleep(&t, 0); } else return -1;
    }
    return 0;
}
void sys_close(intptr_t f) { close((int)f); }
intptr_t sys_udp(void) { return socket(AF_INET, SOCK_DGRAM, 0); }
int32_t sys_address(const char *host, const char *port, uint8_t to[16]) {
    struct addrinfo hint = {0}, *all; hint.ai_family = AF_INET; hint.ai_socktype = SOCK_DGRAM;
    if (getaddrinfo(host, port, &hint, &all)) return -1;
    memcpy(to, all->ai_addr, 16); freeaddrinfo(all); return 0;
}
int32_t sys_udp_send(intptr_t f, const uint8_t to[16], const uint8_t *b, int32_t n) { return sendto((int)f, b, n, 0, (const struct sockaddr *)to, 16) == n ? 0 : -1; }
int32_t sys_ports(char *out, int32_t room) {
    DIR *d = opendir("/dev"); int32_t n = 0; if (!d) return 0;
    for (struct dirent *e; (e = readdir(d));) {
        const char *s = e->d_name; const int32_t l = (int32_t)strlen(s);
#ifdef __APPLE__
        if (strncmp(s, "cu.", 3)) continue;
#else
        if (strncmp(s, "ttyUSB", 6) && strncmp(s, "ttyACM", 6)) continue;
#endif
        if (n + l + 1 > room) break; memcpy(out + n, s, l); n += l; out[n++] = '\n';
    }
    closedir(d); return n;
}
void *sys_library(const char *path) { return dlopen(path, RTLD_NOW | RTLD_LOCAL); }
void *sys_symbol(void *l, const char *name) { return dlsym(l, name); }
uint64_t sys_thread_ns(void) { struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec; }
void sys_plain_pipes(void) {}
void sys_no_pipe_signal(void) { signal(SIGPIPE, SIG_IGN); }
#endif
