#!/usr/bin/env python3
"""Tries the engine without a window: engine.py ENGINE FILE.wav [seconds] [--kiwi]. With --kiwi the sound comes from fakekiwi.py instead.
 Plays the window's part: a sound card that hears the file
(16 bit WAV), a tuned radio, a hand-picked band, English. Prints what a window would show; exit code 1 if something is missing."""
import json, struct, subprocess, sys, threading, time, wave
import os
kiwi = "--kiwi" in sys.argv; argv = [a for a in sys.argv if a != "--kiwi"]
exe, wav = argv[1:3]; most = float(argv[3]) if len(argv) > 3 else 45
if kiwi: far = subprocess.Popen([sys.executable, os.path.join(os.path.dirname(__file__), "fakekiwi.py"), wav, "18073"]); time.sleep(1)
p = subprocess.Popen([exe, "--trial"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
now, count, lock = {}, {}, threading.Lock()
def out(kind, body):
    with lock: p.stdin.write(struct.pack("<I", 1 + len(body)) + kind + body); p.stdin.flush()
def do(what, **k): out(b"J", json.dumps({"do": what, **k}).encode())
def hear():
    while len(h := p.stdout.read(4)) == 4:
        b = p.stdout.read(struct.unpack("<I", h)[0]); k = chr(b[0]); count[k] = count.get(k, 0) + 1
        if k == "J": d = json.loads(b[1:]); now[d["section"]] = d["data"]
        elif k == "S":      # voice to be transcribed: words that anybody can tell from real ones
            n, rate, l = struct.unpack("<III", b[1:13]); do("spoken", id=n, language="en_GB", words=[{"text": "hello from " + "india uniform two victor tango papa ", "sure": 0.9}, {"text": "%.0f seconds" % ((len(b) - 13 - l) / 4 / rate), "sure": 0.9}])
        elif k == "W": now["fall"] = struct.unpack("<II", b[1:9]) + (len(b) - 9,)
threading.Thread(target=hear, daemon=True).start()
do("inputs", list=[{"id": "card", "name": "Card"}], usual="card"); do("language", text="en"); do("speech", languages=["en_GB"]); do("clear"); 
if kiwi: do("servers", text="KiwiSDR"); do("server", text="http://127.0.0.1:18073", name="Fake")
else: do("input", text="card")
do("frequency", text="14074"); do("mode", mode="USB"); do("listen")
w = wave.open(wav); rate, ch, n = w.getframerate(), w.getnchannels(), w.getframerate() // 20; t0 = time.time(); k = 0; picked = False
while time.time() - t0 < most and p.poll() is None and (b := w.readframes(n)):
    if not kiwi:
        v = struct.unpack("<%dh" % (len(b) // 2), b); out(b"A", struct.pack("<II", rate, ch) + struct.pack("<%df" % len(v), *(x / 32768 for x in v)))
    k += 1; time.sleep(max(0, t0 + k / 20 - time.time()))
    if not picked and now.get("signals"): picked = True; do("choose", id=now["signals"][0]["id"]); do("sound", on=True); do("band", id=now["signals"][0]["id"]); do("bandGo")
time.sleep(4); alive = p.poll() is None; s = now
print("capture", s.get("capture"), "| state", {k: s["state"][k] for k in ("listening", "input", "tuned", "message", "watched")}); print("language", s["labels"]["language"], s["labels"]["text"]["listen"], len(s["labels"]["text"]))
for x in s["signals"]: print("signal ", x["mode"], round(x["center"]), "Hz", x["kHz"], x["label"], x["detail"][:40])
print("messages", s["messages"]["total"], [x["text"] for x in s["messages"]["rows"][-4:]]); print("texts   ", [(x["mode"], x["text"][-40:]) for x in s["texts"]]); print("stations", [x["call"] for x in s["stations"]["rows"]])
print("voice   ", [x["text"] for x in s["voice"]["lines"]]); print("known   ", s["known"]["total"], [(x["title"], x["list"][0]["kHz"]) for x in s["known"]["list"][:3]], "| cat", len(s["cat"]["models"]), "models", s["cat"]["ports"], s["cat"]["word"]); print("band    ", {k: s["band"][k] for k in ("on", "mode", "note")}, s["band"]["text"][-60:]); print("fall", s.get("fall"), "| pieces", count)
good = bool(alive and s["signals"] and s["stations"]["rows"] and s.get("fall") and count.get("A"))      # now: what follows empties it
do("clear"); do("forgetAll"); do("stop"); time.sleep(0.5); p.stdin.close(); code = p.wait(10); far.kill() if kiwi else None; print("exit", code)
good = good and code == 0
print("good" if good else "SOMETHING IS MISSING", flush=True); os._exit(0 if good else 1)      # at once: the thread that reads would be cut off in the middle
