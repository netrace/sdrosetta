/* For MinGW: written by hand from what libusb's configure would give. */
#define DEFAULT_VISIBILITY /**/
#define ENABLE_LOGGING 1
#define HAVE_SYS_TIME_H 1
#define HAVE_STRUCT_TIMESPEC 1
#define PLATFORM_WINDOWS 1
#define PRINTF_FORMAT(a, b) __attribute__ ((__format__ (__gnu_printf__, a, b)))
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
