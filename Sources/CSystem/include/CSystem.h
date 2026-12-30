// What the engine asks of the operating system beyond Foundation: serial port, network line, shared libraries, clock; plus AES and
// xz, which on the Mac were Apple's. macOS, Linux and Windows.
#pragma once
#include <stdint.h>
#pragma clang assume_nonnull begin

/// A line (serial port or TCP), -1 if it does not open.
/// Serial: 8 bits, no parity, no flow control, nobody else at the same time. DTR and RTS follow `lines`: raised, on some interfaces they key the transmitter.
intptr_t sys_serial(const char *name, int32_t baud, int32_t two_stops, int32_t lines);
intptr_t sys_tcp(const char *host, const char *port, int32_t ms);
/// Bytes read, 0 if nothing arrives within `ms`, -1 if the line is gone.
int32_t sys_read(intptr_t line, uint8_t *b, int32_t n, int32_t ms);
/// Everything or nothing: 0, or -1 if the line is gone.
int32_t sys_write(intptr_t line, const uint8_t *b, int32_t n);
void sys_close(intptr_t line);
/// UDP: a line not tied to an address, and where to send. `sys_address`: 0, or -1 if the name is not found (IPv4 only).
intptr_t sys_udp(void);
int32_t sys_address(const char *host, const char *port, uint8_t to[_Nonnull 16]);
int32_t sys_udp_send(intptr_t line, const uint8_t to[_Nonnull 16], const uint8_t *b, int32_t n);
/// Names of the serial ports, separated by line breaks; returns the length.
int32_t sys_ports(char *out, int32_t room);

void *_Nullable sys_library(const char *path);
void *_Nullable sys_symbol(void *library, const char *name);
/// Processor time of this thread, in nanoseconds.
uint64_t sys_thread_ns(void);
/// Writing to a program that has ended must give an error, not close this one.
void sys_no_pipe_signal(void);
/// Standard input and output as plain bytes: Windows would change the line ends.
void sys_plain_pipes(void);

/// AES in counter mode; `key` of 16 or 32 bytes. Same operation both ways.
void sys_aes_ctr(const uint8_t *key, int32_t key_size, const uint8_t *iv, const uint8_t *in, uint8_t *out, int32_t n);
/// Opens an xz stream of one block, without looking at its check. Returns the bytes written, -1 if it is broken or does not fit.
int64_t sys_unxz(const uint8_t *in, int64_t n, uint8_t *out, int64_t room);
#pragma clang assume_nonnull end
