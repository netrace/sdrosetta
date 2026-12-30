// Stand-ins for the functions of Apple's Accelerate that the engine uses, for the systems that lack it.
// Swift sees them under Apple's names, with the same arguments and results; the C names differ, so both can live in one program.
#pragma once
#include <stdint.h>
#pragma clang assume_nonnull begin
#define AS(n) __attribute__((swift_name(n)))

typedef uintptr_t vDSP_Length;
typedef intptr_t vDSP_Stride;
typedef int32_t FFTRadix;
typedef int32_t FFTDirection;
typedef struct DSPSplitComplex { float *realp; float *imagp; } DSPSplitComplex;
typedef struct DSPComplex { float real, imag; } DSPComplex;
typedef struct CvFft *FFTSetup;
enum { kFFTRadix2 = 0 };
enum { FFT_FORWARD = 1, FFT_INVERSE = -1 };
enum { vDSP_HANN_DENORM = 0 };

void cv_dotpr(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Length n) AS("vDSP_dotpr(_:_:_:_:_:_:)");
void cv_vsmul(const float *a, vDSP_Stride ia, const float *b, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vsmul(_:_:_:_:_:_:)");
void cv_vsadd(const float *a, vDSP_Stride ia, const float *b, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vsadd(_:_:_:_:_:_:)");
void cv_vadd(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vadd(_:_:_:_:_:_:_:)");
/// c = a - b, with b first.
void cv_vsub(const float *b, vDSP_Stride ib, const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vsub(_:_:_:_:_:_:_:)");
void cv_vmul(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vmul(_:_:_:_:_:_:_:)");
/// c = a / b, with b first.
void cv_vdiv(const float *b, vDSP_Stride ib, const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vdiv(_:_:_:_:_:_:_:)");
void cv_svdiv(const float *a, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_svdiv(_:_:_:_:_:_:)");
void cv_vmax(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vmax(_:_:_:_:_:_:_:)");
void cv_vma(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, const float *c, vDSP_Stride ic, float *d, vDSP_Stride id, vDSP_Length n) AS("vDSP_vma(_:_:_:_:_:_:_:_:_:)");
void cv_vsma(const float *a, vDSP_Stride ia, const float *b, const float *c, vDSP_Stride ic, float *d, vDSP_Stride id, vDSP_Length n) AS("vDSP_vsma(_:_:_:_:_:_:_:_:)");
void cv_vclip(const float *a, vDSP_Stride ia, const float *lo, const float *hi, float *d, vDSP_Stride id, vDSP_Length n) AS("vDSP_vclip(_:_:_:_:_:_:_:)");
void cv_vclr(float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_vclr(_:_:_:)");
void cv_vsort(float *c, vDSP_Length n, int32_t order) AS("vDSP_vsort(_:_:_:)");
void cv_sve(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) AS("vDSP_sve(_:_:_:_:)");
void cv_meanv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) AS("vDSP_meanv(_:_:_:_:)");
void cv_measqv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) AS("vDSP_measqv(_:_:_:_:)");
void cv_rmsqv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) AS("vDSP_rmsqv(_:_:_:_:)");
/// Sums over a window of p that slides.
void cv_vswsum(const float *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n, vDSP_Length p) AS("vDSP_vswsum(_:_:_:_:_:_:)");
/// c[n] = sum of a[n + k] f[k].
void cv_conv(const float *a, vDSP_Stride ia, const float *f, vDSP_Stride iff, float *c, vDSP_Stride ic, vDSP_Length n, vDSP_Length p) AS("vDSP_conv(_:_:_:_:_:_:_:_:)");
void cv_desamp(const float *a, vDSP_Stride step, const float *f, float *c, vDSP_Length n, vDSP_Length p) AS("vDSP_desamp(_:_:_:_:_:_:)");
void cv_mmul(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic, vDSP_Length m, vDSP_Length n, vDSP_Length p) AS("vDSP_mmul(_:_:_:_:_:_:_:_:_:)");
void cv_hann(float *c, vDSP_Length n, int32_t flag) AS("vDSP_hann_window(_:_:_:)");
void cv_zvmags(const DSPSplitComplex *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) AS("vDSP_zvmags(_:_:_:_:_:)");
void cv_ctoz(const DSPComplex *c, vDSP_Stride ic, const DSPSplitComplex *z, vDSP_Stride iz, vDSP_Length n) AS("vDSP_ctoz(_:_:_:_:_:)");
_Nullable FFTSetup cv_fft_new(vDSP_Length log2n, FFTRadix r) AS("vDSP_create_fftsetup(_:_:)");
void cv_fft_free(_Nullable FFTSetup s) AS("vDSP_destroy_fftsetup(_:)");
/// Complex, in place, stride 1 only.
void cv_fft_zip(FFTSetup s, const DSPSplitComplex *c, vDSP_Stride ic, vDSP_Length log2n, FFTDirection d) AS("vDSP_fft_zip(_:_:_:_:_:)");
/// Real, in place, forward only; twice the usual size and with the last frequency in imagp[0], as Apple does.
void cv_fft_zrip(FFTSetup s, const DSPSplitComplex *c, vDSP_Stride ic, vDSP_Length log2n, FFTDirection d) AS("vDSP_fft_zrip(_:_:_:_:_:)");
#pragma clang assume_nonnull end
