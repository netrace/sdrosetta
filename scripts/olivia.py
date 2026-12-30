#!/usr/bin/env python3
"""Signals for log.sh: python3 -I scripts/olivia.py OUT.wav
An Olivia 8/250 text with two stations at 1500 Hz and a CW one at 700 Hz, strong, with invented callsigns that stay valid when their last letters are missing.
An Olivia block carries three letters: the letter in front of the text makes the first callsign end across two blocks."""
import math, random, struct, sys, wave
FS = 8000
MORSE = dict(zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", ".- -... -.-. -.. . ..-. --. .... .. .--- -.- .-.. -- -. --- .--. --.- .-. ... - ..- ...- .-- -..- -.-- --.. ----- .---- ..--- ...-- ....- ..... -.... --... ---.. ----.".split()))


def olivia(text, f, n=8, bw=250):
    bits, rows, key, space = n.bit_length() - 1, 64, 0xE257E6D0291574EC, bw / n
    text += "\0" * (-len(text) % bits)
    out, phase = [], 0.0
    for i in range(0, len(text), bits):
        block = [0] * rows
        for k in range(bits):
            c = ord(text[i + k]); minus = c >= rows; c %= rows
            for t in range(rows):
                if (bin(c & t).count("1") + bin(c).count("1") + minus + (key >> ((k * 13 + t) % rows))) & 1:
                    block[t] |= 1 << ((k + t) % bits)
        for b in block:
            w = 2 * math.pi * (f - bw / 2 + space / 2 + (b ^ b >> 1) * space) / FS
            for _ in range(int(FS / space)):
                phase += w; out.append(math.sin(phase))
    return out


def cw(text, f, wpm):
    keys = "".join("0000" if c == " " else "".join("10" if e == "." else "1110" for e in MORSE[c]) + "00" for c in text) + "000"
    out, level, dot = [], 0.0, 1.2 / wpm * FS
    for i in range(int(len(keys) * dot)):
        level += max(-1 / 32, min(1 / 32, int(keys[int(i / dot)]) - level)); out.append(level * math.sin(2 * math.pi * f / FS * i))
    return out


a = olivia("XCQ DE OH1TST OH1TST PSE K  OH1TST DE IK0TST K  ", 1500)
b = cw("CQ CQ DE IK0TST IK0TST PSE K  THE QUICK BROWN  IK0TST DE OH1TST OH1TST K ", 700, 25)
random.seed(3); x = [0.0] * (3 * FS + max(len(a), len(b)) + 6 * FS)
for start, s in ((3, a), (5, b)):       # from the fifth second two windows of the recogniser end inside a CW callsign
    for i, v in enumerate(s): x[start * FS + i] += 0.2 * v
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(FS)
    w.writeframes(b"".join(struct.pack("<h", int((v + 0.02 * random.gauss(0, 1)) * 32000)) for v in x))
