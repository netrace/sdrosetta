#!/usr/bin/env python3
"""Signals for log.sh: python3 -I scripts/olivia.py OUT.wav HOLES.wav
OUT: an Olivia 8/250 text with two stations at 1500 Hz and a CW one at 700 Hz. HOLES: an Olivia text with two blocks missing. Strong, with invented callsigns that stay valid when their last letters are missing.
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


def gap(text, f, *blocks):
    """The same with some blocks missing, as when a signal fades: three letters each."""
    x = olivia(text, f); size = len(x) // -(-len(text) // 3)
    for k in blocks: x[k * size:(k + 1) * size] = [0.0] * size
    return x


def save(path, *parts):
    """`parts`: second at which it starts, samples."""
    x = [0.0] * (max(t * FS + len(s) for t, s in parts) + 6 * FS)
    for t, s in parts:
        for i, v in enumerate(s): x[t * FS + i] += 0.2 * v
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(FS)
        w.writeframes(b"".join(struct.pack("<h", int((v + 0.02 * random.gauss(0, 1)) * 32000)) for v in x))


random.seed(3)
# from the fifth second two windows of the recogniser end inside a CW callsign
save(sys.argv[1], (3, olivia("XCQ DE OH1TST OH1TST PSE K  OH1TST DE IK0TST K  ", 1500)), (5, cw("CQ CQ DE IK0TST IK0TST PSE K  THE QUICK BROWN  IK0TST DE OH1TST OH1TST K ", 700, 25)))
# a hole before DE takes nothing from the callsign after it; between DE and the callsign others may have been named: OH3TST must not be listed
save(sys.argv[2], (3, gap("CQ CQ CQ OM DE OH2TST PSE K K DE CQ OH3TST PSE K", 1500, 3, 11)))
