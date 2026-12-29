// A driver with two sticks that are not there, to try a test copy of the app without hardware:
//   cc -dynamiclib -install_name @rpath/librtlsdr.dylib -o COPY.app/Contents/Frameworks/librtlsdr.dylib scripts/fakestick.c   (then sign the copy again)
//   open -n COPY.app --env FAKESTICK=FILE.cu8 --args …      FILE: 8 bit pairs at 960 kHz, made by `modebench --sky FILE.wav --cu8 FILE.cu8`
// It writes what the app asks for in FILE.cu8.log.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
struct dev { int k; volatile int stop; double rate; } devs[2];
typedef struct dev D; typedef void (*cb)(unsigned char *, uint32_t, void *);
static void note(const char *w, D *d, double v) { char p[1024]; snprintf(p, sizeof p, "%s.log", getenv("FAKESTICK") ?: "/dev/null"); FILE *f = fopen(p, "a"); if (f) { fprintf(f, "stick %d %s %.0f\n", d->k, w, v); fclose(f); } }
uint32_t rtlsdr_get_device_count(void) { return 2; }
const char *rtlsdr_get_device_name(uint32_t k) { return "Generic RTL2832U OEM"; }
int rtlsdr_get_device_usb_strings(uint32_t k, char *m, char *p, char *s) { strcpy(m, k ? "RTLSDRBlog" : "Realtek"); strcpy(p, k ? "Blog V4" : "RTL2838UHIDIR"); strcpy(s, k ? "00000002" : "00000001"); return 0; }
int rtlsdr_open(D **d, uint32_t k) { *d = &devs[k]; devs[k].k = k; devs[k].stop = 0; note("open", *d, 0); return 0; }
int rtlsdr_close(D *d) { note("close", d, 0); return 0; }
int rtlsdr_check_dongle_model(void *d, char *m, char *p) { return ((D *)d)->k; }
int rtlsdr_set_sample_rate(D *d, uint32_t v) { d->rate = v; note("rate", d, v); return 0; }
int rtlsdr_set_center_freq(D *d, uint32_t v) { note("centre", d, v); return 0; }
int rtlsdr_set_freq_correction(D *d, int v) { note("ppm", d, v); return 0; }
int rtlsdr_set_direct_sampling(D *d, int v) { note("direct", d, v); return 0; }
int rtlsdr_set_tuner_gain_mode(D *d, int v) { note("manual gain", d, v); return 0; }
int rtlsdr_set_tuner_gain(D *d, int v) { note("gain", d, v); return 0; }
int rtlsdr_reset_buffer(D *d) { return 0; }
int rtlsdr_cancel_async(D *d) { d->stop = 1; return 0; }
int rtlsdr_read_async(D *d, cb f, void *c, uint32_t n, uint32_t len) {
    FILE *in = fopen(getenv("FAKESTICK") ?: "", "rb"); unsigned char b[65536];
    while (!d->stop) { size_t g = in ? fread(b, 1, sizeof b, in) : 0; if (g < sizeof b) { memset(b + g, 127, sizeof b - g); if (in) rewind(in); } f(b, sizeof b, c); usleep(sizeof b / 2 / d->rate * 1e6 * 0.98); }
    if (in) fclose(in); return 0;
}
