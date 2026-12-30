#define _USE_MATH_DEFINES
#include "CVectors.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

// sums may be regrouped: that is what lets the compiler use the vector unit for them
#pragma clang fp reassociate(on)
#define FOR for (vDSP_Length i = 0; i < n; i++)
#define DO2(e) if (ia == 1 && ic == 1) FOR { const float x = a[i]; c[i] = (e); } else FOR { const float x = a[(vDSP_Stride)i * ia]; c[(vDSP_Stride)i * ic] = (e); }
#define DO3(e) if (ia == 1 && ib == 1 && ic == 1) FOR { const float x = a[i], y = b[i]; c[i] = (e); } \
    else FOR { const float x = a[(vDSP_Stride)i * ia], y = b[(vDSP_Stride)i * ib]; c[(vDSP_Stride)i * ic] = (e); }

static inline float dot(const float *a, const float *b, vDSP_Length n) {
    float s = 0;
    #pragma clang loop vectorize(enable) interleave_count(4)
    FOR s += a[i] * b[i];
    return s;
}
void cv_dotpr(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Length n) {
    if (ia == 1 && ib == 1) { *c = dot(a, b, n); return; }
    float s = 0; FOR s += a[(vDSP_Stride)i * ia] * b[(vDSP_Stride)i * ib]; *c = s;
}
void cv_vsmul(const float *a, vDSP_Stride ia, const float *b, float *c, vDSP_Stride ic, vDSP_Length n) { const float k = *b; DO2(x * k) }
void cv_vsadd(const float *a, vDSP_Stride ia, const float *b, float *c, vDSP_Stride ic, vDSP_Length n) { const float k = *b; DO2(x + k) }
void cv_vadd(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) { DO3(x + y) }
void cv_vsub(const float *b, vDSP_Stride ib, const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) { DO3(x - y) }
void cv_vmul(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) { DO3(x * y) }
void cv_vdiv(const float *b, vDSP_Stride ib, const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) { DO3(x / y) }
void cv_vmax(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) { DO3(x > y ? x : y) }
void cv_svdiv(const float *k, const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) { const float v = *k; DO2(v / x) }
void cv_vma(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, const float *c, vDSP_Stride ic, float *d, vDSP_Stride id, vDSP_Length n) {
    if (ia == 1 && ib == 1 && ic == 1 && id == 1) FOR d[i] = a[i] * b[i] + c[i];
    else FOR d[(vDSP_Stride)i * id] = a[(vDSP_Stride)i * ia] * b[(vDSP_Stride)i * ib] + c[(vDSP_Stride)i * ic];
}
void cv_vsma(const float *a, vDSP_Stride ia, const float *b, const float *c, vDSP_Stride ic, float *d, vDSP_Stride id, vDSP_Length n) {
    const float k = *b;
    if (ia == 1 && ic == 1 && id == 1) FOR d[i] = a[i] * k + c[i];
    else FOR d[(vDSP_Stride)i * id] = a[(vDSP_Stride)i * ia] * k + c[(vDSP_Stride)i * ic];
}
void cv_vclip(const float *a, vDSP_Stride ia, const float *lo, const float *hi, float *c, vDSP_Stride ic, vDSP_Length n) { const float l = *lo, h = *hi; DO2(x < l ? l : x > h ? h : x) }
void cv_vclr(float *c, vDSP_Stride ic, vDSP_Length n) { if (ic == 1) memset(c, 0, n * sizeof *c); else FOR c[(vDSP_Stride)i * ic] = 0; }
static int up(const void *a, const void *b) { const float x = *(const float *)a, y = *(const float *)b; return (x > y) - (x < y); }
static int down(const void *a, const void *b) { return up(b, a); }
void cv_vsort(float *c, vDSP_Length n, int32_t order) { qsort(c, n, sizeof *c, order > 0 ? up : down); }
void cv_sve(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) { float s = 0; if (ia == 1) FOR s += a[i]; else FOR s += a[(vDSP_Stride)i * ia]; *c = s; }
void cv_meanv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) { cv_sve(a, ia, c, n); *c /= n; }
void cv_measqv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) { cv_dotpr(a, ia, a, ia, c, n); *c /= n; }
void cv_rmsqv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) { cv_measqv(a, ia, c, n); *c = sqrtf(*c); }
void cv_vswsum(const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n, vDSP_Length p) {
    double s = 0; for (vDSP_Length i = 0; i < p; i++) s += a[(vDSP_Stride)i * ia];      // in double, or the error of the additions piles up
    FOR { c[(vDSP_Stride)i * ic] = (float)s; if (i + 1 < n) s += (double)a[(vDSP_Stride)(i + p) * ia] - a[(vDSP_Stride)i * ia]; }
}
void cv_conv(const float *a, vDSP_Stride ia, const float *f, vDSP_Stride iff, float *c, vDSP_Stride ic, vDSP_Length n, vDSP_Length p) { FOR cv_dotpr(a + (vDSP_Stride)i * ia, ia, f, iff, c + (vDSP_Stride)i * ic, p); }
void cv_desamp(const float *a, vDSP_Stride step, const float *f, float *c, vDSP_Length n, vDSP_Length p) { FOR c[i] = dot(a + (vDSP_Stride)i * step, f, p); }
void cv_mmul(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length m, vDSP_Length n, vDSP_Length p) {
    for (vDSP_Length r = 0; r < m; r++) {
        for (vDSP_Length j = 0; j < n; j++) c[(vDSP_Stride)(r * n + j) * ic] = 0;
        for (vDSP_Length k = 0; k < p; k++) {
            const float v = a[(vDSP_Stride)(r * p + k) * ia];
            if (ib == 1 && ic == 1) { float *o = c + r * n; const float *q = b + k * n; for (vDSP_Length j = 0; j < n; j++) o[j] += v * q[j]; }
            else for (vDSP_Length j = 0; j < n; j++) c[(vDSP_Stride)(r * n + j) * ic] += v * b[(vDSP_Stride)(k * n + j) * ib];
        }
    }
}
void cv_hann(float *c, vDSP_Length n, int32_t flag) { (void)flag; FOR c[i] = (float)(0.5 * (1 - cos(2 * M_PI * (double)i / (double)n))); }
void cv_zvmags(const DSPSplitComplex *z, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) {
    const float *a = z->realp, *b = z->imagp; const vDSP_Stride ib = ia; DO3(x * x + y * y)
}
void cv_ctoz(const DSPComplex *c, vDSP_Stride ic, const DSPSplitComplex *z, vDSP_Stride iz, vDSP_Length n) {
    const float *p = (const float *)c; float *r = z->realp, *m = z->imagp;       // Apple counts this step in floats
    if (ic == 2 && iz == 1) FOR { r[i] = p[2 * i]; m[i] = p[2 * i + 1]; }
    else FOR { r[(vDSP_Stride)i * iz] = p[(vDSP_Stride)i * ic]; m[(vDSP_Stride)i * iz] = p[(vDSP_Stride)i * ic + 1]; }
}

// FFT: bit reversal, then steps of four. Never written after its creation, so many threads can share one.
struct CvFft { vDSP_Length lg; uint32_t *rev; float *root; float **step; };      // root: cos and sin of 2πk/2^(lg+1); step[m]: factors to join pieces of 2^m
FFTSetup cv_fft_new(vDSP_Length lg, FFTRadix r) {
    if (r != kFFTRadix2 || lg > 24) return NULL;
    const vDSP_Length n = (vDSP_Length)1 << lg; FFTSetup s = calloc(1, sizeof *s);
    s->lg = lg; s->rev = malloc(n * sizeof *s->rev); s->root = malloc(2 * n * sizeof(float)); s->step = calloc(lg + 1, sizeof(float *));
    for (vDSP_Length i = 0; i < n; i++) {
        s->rev[i] = i == 0 ? 0 : (s->rev[i >> 1] >> 1) | (uint32_t)((i & 1) << (lg - 1));
        const double t = M_PI * (double)i / (double)n; s->root[2 * i] = (float)cos(t); s->root[2 * i + 1] = (float)sin(t);
    }
    for (vDSP_Length l = 0; l + 2 <= lg; l++) {
        const vDSP_Length m = (vDSP_Length)1 << l; float *w = s->step[l] = malloc(6 * m * sizeof(float));
        for (int q = 0; q < 3; q++) for (vDSP_Length k = 0; k < m; k++) {
            const double t = -2 * M_PI * (double)((q + 1) * k) / (double)(4 * m); w[2 * q * m + k] = (float)cos(t); w[(2 * q + 1) * m + k] = (float)sin(t);
        }
    }
    return s;
}
void cv_fft_free(FFTSetup s) { if (!s) return; for (vDSP_Length l = 0; l <= s->lg; l++) free(s->step[l]); free(s->step); free(s->rev); free(s->root); free(s); }

static void join4(float *restrict r, float *restrict i, vDSP_Length m, const float *restrict w) {
    float *restrict r1 = r + m, *restrict r2 = r + 2 * m, *restrict r3 = r + 3 * m, *restrict i1 = i + m, *restrict i2 = i + 2 * m, *restrict i3 = i + 3 * m;
    const float *c1 = w, *s1 = w + m, *c2 = w + 2 * m, *s2 = w + 3 * m, *c3 = w + 4 * m, *s3 = w + 5 * m;
    #pragma clang loop vectorize(assume_safety)
    for (vDSP_Length k = 0; k < m; k++) {
        // in memory the second and third quarter are swapped, because of the reversal of the bits
        const float br = r1[k] * c2[k] - i1[k] * s2[k], bi = r1[k] * s2[k] + i1[k] * c2[k];
        const float cr = r2[k] * c1[k] - i2[k] * s1[k], ci = r2[k] * s1[k] + i2[k] * c1[k];
        const float dr = r3[k] * c3[k] - i3[k] * s3[k], di = r3[k] * s3[k] + i3[k] * c3[k];
        const float pr = r[k] + br, pi = i[k] + bi, qr = r[k] - br, qi = i[k] - bi, tr = cr + dr, ti = ci + di, ur = cr - dr, ui = ci - di;
        r[k] = pr + tr; i[k] = pi + ti; r2[k] = pr - tr; i2[k] = pi - ti;
        r1[k] = qr + ui; i1[k] = qi - ur; r3[k] = qr - ui; i3[k] = qi + ur;
    }
}
static void fft(FFTSetup s, float *r, float *m, vDSP_Length lg) {
    const vDSP_Length n = (vDSP_Length)1 << lg; const int cut = (int)(s->lg - lg);
    for (vDSP_Length i = 0; i < n; i++) {
        const vDSP_Length j = s->rev[i] >> cut;
        if (i < j) { float t = r[i]; r[i] = r[j]; r[j] = t; t = m[i]; m[i] = m[j]; m[j] = t; }
    }
    vDSP_Length l = 0;
    if (lg & 1) { for (vDSP_Length i = 0; i < n; i += 2) { const float a = r[i], b = m[i], c = r[i + 1], d = m[i + 1]; r[i] = a + c; m[i] = b + d; r[i + 1] = a - c; m[i + 1] = b - d; } l = 1; }
    for (; l < lg; l += 2) { const vDSP_Length q = (vDSP_Length)1 << l; for (vDSP_Length i = 0; i < n; i += 4 * q) join4(r + i, m + i, q, s->step[l]); }
}
void cv_fft_zip(FFTSetup s, const DSPSplitComplex *c, vDSP_Stride ic, vDSP_Length lg, FFTDirection d) {
    if (ic != 1 || lg > s->lg) abort();
    if (d == FFT_FORWARD) fft(s, c->realp, c->imagp, lg); else fft(s, c->imagp, c->realp, lg);
}
void cv_fft_zrip(FFTSetup s, const DSPSplitComplex *c, vDSP_Stride ic, vDSP_Length lg, FFTDirection d) {
    if (ic != 1 || lg > s->lg || lg < 1 || d != FFT_FORWARD) abort();
    float *r = c->realp, *m = c->imagp; const vDSP_Length h = (vDSP_Length)1 << (lg - 1), jump = (vDSP_Length)1 << (s->lg - lg + 1);
    fft(s, r, m, lg - 1);
    const float z = r[0], y = m[0]; r[0] = 2 * (z + y); m[0] = 2 * (z - y);
    for (vDSP_Length k = 1; k <= h / 2; k++) {
        const vDSP_Length j = h - k; const float wr = s->root[2 * k * jump], wi = s->root[2 * k * jump + 1];
        const float er = r[k] + r[j], ei = m[k] - m[j], or = m[k] + m[j], oi = r[j] - r[k];        // even and odd samples, both doubled
        const float tr = or * wr + oi * wi, ti = oi * wr - or * wi;
        r[k] = er + tr; m[k] = ei + ti; r[j] = er - tr; m[j] = ti - ei;
    }
}
