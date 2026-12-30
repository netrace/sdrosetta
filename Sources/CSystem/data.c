#include "CSystem.h"
#include <stdlib.h>
#include <string.h>

// MARK: AES, from FIPS 197

static uint8_t box[256]; static int ready;
static uint8_t dbl(uint8_t x) { return (uint8_t)(x << 1 ^ (x >> 7) * 0x1b); }
static void fill(void) {
    uint8_t p = 1, q = 1;
    do {        // p runs over all the values, q is its inverse
        p = p ^ dbl(p); q ^= q << 1; q ^= q << 2; q ^= q << 4; if (q & 0x80) q ^= 0x09;
        box[p] = 0x63 ^ q ^ (uint8_t)(q << 1 | q >> 7) ^ (uint8_t)(q << 2 | q >> 6) ^ (uint8_t)(q << 3 | q >> 5) ^ (uint8_t)(q << 4 | q >> 4);
    } while (p != 1);
    box[0] = 0x63; ready = 1;       // filling it twice at the same moment writes the same values
}
void sys_aes_ctr(const uint8_t *key, int32_t size, const uint8_t *iv, const uint8_t *in, uint8_t *out, int32_t n) {
    if (!ready) fill();
    uint8_t w[240], c[16]; const int nk = size / 4, rounds = nk + 6; memcpy(w, key, size); memcpy(c, iv, 16);
    uint8_t rc = 1;
    for (int i = nk; i < 4 * (rounds + 1); i++) {
        uint8_t t[4]; memcpy(t, w + 4 * (i - 1), 4);
        if (i % nk == 0) { const uint8_t a = t[0]; t[0] = box[t[1]] ^ rc; t[1] = box[t[2]]; t[2] = box[t[3]]; t[3] = box[a]; rc = dbl(rc); }
        else if (nk > 6 && i % nk == 4) for (int k = 0; k < 4; k++) t[k] = box[t[k]];
        for (int k = 0; k < 4; k++) w[4 * i + k] = w[4 * (i - nk) + k] ^ t[k];
    }
    for (int32_t at = 0; at < n; at += 16) {
        uint8_t s[16], t[16]; for (int i = 0; i < 16; i++) s[i] = c[i] ^ w[i];
        for (int r = 1; r <= rounds; r++) {
            for (int i = 0; i < 16; i++) t[i] = box[s[(i + 4 * (i & 3)) & 15]];
            if (r < rounds) for (int k = 0; k < 16; k += 4) {
                const uint8_t a = t[k], b = t[k + 1], d = t[k + 2], e = t[k + 3], x = a ^ b ^ d ^ e;
                t[k] = a ^ x ^ dbl(a ^ b); t[k + 1] = b ^ x ^ dbl(b ^ d); t[k + 2] = d ^ x ^ dbl(d ^ e); t[k + 3] = e ^ x ^ dbl(e ^ a);
            }
            for (int i = 0; i < 16; i++) s[i] = t[i] ^ w[16 * r + i];
        }
        for (int i = 0; i < 16 && at + i < n; i++) out[at + i] = in[at + i] ^ s[i];
        for (int i = 15; i >= 0 && ++c[i] == 0; i--) {}
    }
}

// MARK: xz, from the specification of LZMA (public domain)

typedef struct {
    const uint8_t *p, *end; uint32_t range, code; int bad;
    uint8_t *out; int64_t at, room, base;
    int lc, lp, pb, state; uint32_t rep[4];
    uint16_t match[192], is_rep[12], g0[12], g1[12], g2[12], long0[192], slot[256], special[128], align[16], len[2][514], lit[0x300 << 4];
} Lz;
static void calm(uint16_t *p, size_t n) { for (size_t i = 0; i < n; i++) p[i] = 1024; }
static void fresh(Lz *z) {
    z->state = 0; memset(z->rep, 0, sizeof z->rep);
    calm(z->match, 192); calm(z->is_rep, 12); calm(z->g0, 12); calm(z->g1, 12); calm(z->g2, 12); calm(z->long0, 192); calm(z->slot, 256); calm(z->special, 128); calm(z->align, 16);
    calm(z->len[0], 514); calm(z->len[1], 514); calm(z->lit, 0x300 << 4);
}
static void norm(Lz *z) { if (z->range < 1u << 24) { z->range <<= 8; z->code <<= 8; if (z->p < z->end) z->code |= *z->p++; else z->bad = 1; } }
static int bit(Lz *z, uint16_t *p) {
    norm(z); const uint32_t b = (z->range >> 11) * *p;
    if (z->code < b) { z->range = b; *p += (2048 - *p) >> 5; return 0; }
    z->range -= b; z->code -= b; *p -= *p >> 5; return 1;
}
static uint32_t tree(Lz *z, uint16_t *p, int n) { uint32_t m = 1; for (int i = 0; i < n; i++) m = m << 1 | bit(z, p + m); return m - (1u << n); }
static uint32_t back(Lz *z, uint16_t *p, int n) { uint32_t m = 1, v = 0; for (int i = 0; i < n; i++) { const uint32_t b = bit(z, p + m); m = m << 1 | b; v |= b << i; } return v; }
static uint32_t plain(Lz *z, int n) { uint32_t v = 0; while (n--) { norm(z); z->range >>= 1; const uint32_t b = z->code >= z->range; if (b) z->code -= z->range; v = v << 1 | b; } return v; }
static uint32_t length(Lz *z, uint16_t *p, int pos) { if (!bit(z, p)) return tree(z, p + 2 + 8 * pos, 3); if (!bit(z, p + 1)) return 8 + tree(z, p + 130 + 8 * pos, 3); return 16 + tree(z, p + 258, 8); }
static void chunk(Lz *z, int64_t stop) {
    while (z->at < stop && !z->bad) {
        const int64_t here = z->at - z->base; const int pos = (int)(here & ((1 << z->pb) - 1)), s = z->state;
        if (!bit(z, &z->match[s * 16 + pos])) {
            const uint32_t last = here ? z->out[z->at - 1] : 0, k = ((uint32_t)(here & ((1 << z->lp) - 1)) << z->lc) + (last >> (8 - z->lc)); uint16_t *p = z->lit + 0x300 * k; uint32_t m = 1;
            if (s >= 7) {
                if ((int64_t)z->rep[0] >= here) { z->bad = 1; return; }
                uint32_t old = z->out[z->at - z->rep[0] - 1];
                do { const uint32_t o = old >> 7 & 1, b = (old <<= 1, bit(z, p + ((1 + o) << 8) + m)); m = m << 1 | b; if (o != b) break; } while (m < 0x100);
            }
            while (m < 0x100) m = m << 1 | bit(z, p + m);
            z->out[z->at++] = (uint8_t)m; z->state = s < 4 ? 0 : s < 10 ? s - 3 : s - 6; continue;
        }
        uint32_t n;
        if (bit(z, &z->is_rep[s])) {
            if (!here) { z->bad = 1; return; }
            if (!bit(z, &z->g0[s])) {
                if (!bit(z, &z->long0[s * 16 + pos])) { if ((int64_t)z->rep[0] >= here) { z->bad = 1; return; } z->state = s < 7 ? 9 : 11; z->out[z->at] = z->out[z->at - z->rep[0] - 1]; z->at++; continue; }
            } else {
                uint32_t d;
                if (!bit(z, &z->g1[s])) d = z->rep[1]; else { if (!bit(z, &z->g2[s])) d = z->rep[2]; else { d = z->rep[3]; z->rep[3] = z->rep[2]; } z->rep[2] = z->rep[1]; }
                z->rep[1] = z->rep[0]; z->rep[0] = d;
            }
            n = length(z, z->len[1], pos); z->state = s < 7 ? 8 : 11;
        } else {
            z->rep[3] = z->rep[2]; z->rep[2] = z->rep[1]; z->rep[1] = z->rep[0]; n = length(z, z->len[0], pos); z->state = s < 7 ? 7 : 10;
            const uint32_t k = tree(z, z->slot + 64 * (n < 4 ? n : 3), 6); uint32_t d = k;
            if (k >= 4) {
                const int e = (int)(k >> 1) - 1; d = (2 | (k & 1)) << e;
                if (k < 14) d += back(z, z->special + d - k, e); else { d += plain(z, e - 4) << 4; d += back(z, z->align, 4); }
            }
            z->rep[0] = d;
        }
        n += 2; if ((int64_t)z->rep[0] >= here || z->at + n > stop) { z->bad = 1; return; }
        for (; n; n--, z->at++) z->out[z->at] = z->out[z->at - z->rep[0] - 1];
    }
}
int64_t sys_unxz(const uint8_t *in, int64_t n, uint8_t *out, int64_t room) {
    static const uint8_t magic[6] = {0xFD, '7', 'z', 'X', 'Z', 0};
    if (n < 32 || memcmp(in, magic, 6)) return -1;
    Lz *z = calloc(1, sizeof *z); const uint8_t *p = in + 12 + (in[12] + 1) * 4, *end = in + n; z->out = out; z->room = room; int64_t r = -1;
    while (p < end) {
        const uint8_t c = *p++; if (c == 0) { r = z->at; break; }
        if (end - p < 6) break;
        if (c < 0x80) {
            const int64_t k = (p[0] << 8 | p[1]) + 1; p += 2; if (c > 2 || end - p < k || z->at + k > room) break;
            if (c == 1) z->base = z->at; memcpy(out + z->at, p, k); z->at += k; p += k; continue;
        }
        const int64_t big = ((int64_t)(c & 0x1f) << 16 | p[0] << 8 | p[1]) + 1, small = (p[2] << 8 | p[3]) + 1; const int reset = c >> 5 & 3; p += 4;
        if (reset == 3) z->base = z->at;
        if (reset >= 2) { int v = *p++; if (v >= 225) break; z->pb = v / 45; v %= 45; z->lp = v / 9; z->lc = v % 9; if (z->lc + z->lp > 4) break; }
        if (reset) fresh(z);
        if (end - p < small || small < 5 || z->at + big > room) break;
        z->p = p + 5; z->end = p + small; z->range = 0xFFFFFFFF; z->code = (uint32_t)p[1] << 24 | p[2] << 16 | p[3] << 8 | p[4]; p += small;
        const int64_t stop = z->at + big; chunk(z, stop); if (z->bad || z->at != stop) break;
    }
    free(z); return r;
}
