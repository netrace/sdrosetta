---
name: try-mode
description: Tries one mode of SDRosetta quickly - generated signal, sensitivity, false readings, recordings - and compares this branch with `main`. Use it after any change in Sources/ModeCore or CWCore, to reproduce a bug of a decoder, or to judge whether a change made something worse.
---

# Try a mode, and compare it with `main`

From the ticket's worktree, after `./mb.sh` there (the main folder must be built too; `against.sh` says if it is not). From the shortest to the longest: stop at the first that shows something wrong.

1. **Does it recognise the mode?** `scripts/against.sh --only NAME --seeds 5` : clean, 0 dB, fading, pulses, carrier. `NAME` is a part of the name, as in the first column of `modebench --seeds 1`; a name that matches nothing tries nothing: look at the rows.
2. **Does it read it, and how weak?** The bench of that mode, through `scripts/against.sh` as well:

| Mode | Options |
|---|---|
| FT8, FT4 | `--ftsens` |
| WSPR, JT65, JT9, JT4A, FST4-…, Q65-60B, DSC, "JS8 normale" | `--sens NAME --low -30 --high -20 --step 2 --tries 20` |
| SSTV, METEOFAX, OLIVIA | `--sens NAME` |
| MFSK, DominoEX, THOR | `--sens CHAT --just NAME --no-scenes --no-noise` (its noise is three hours of sound and all the recordings: a long trial, only for thresholds) |
| MT63, PSK-R, Throb | `--sens MULTI` |
| NAVTEX | `--navtex` |
| Packet, SELCAL, CHU | `--utility`, `--sens "Packet 300"` |
| MIL-188-110A, PACTOR-1, SITOR-A | `--sens NAME --db 10,3,0 --tries 4` |
| STANAG, 4539, PACTOR-3 | `--stanagsens [--4529]`, `--110c`, `--p3` |
| Time stations, NDB, DGPS, EFR | `--sens TIME`, `--sens NDB` … |
| Selcall HF, beacons | `--calls` |
| VHF and digital voice | `--vhf`, `--trunk`, `--air`, `--voices`, `--wide lora`, `--lrpt` |

   Others, and what each option means: `.claude/rules/decoders.md` and `vhf.md`.
3. **Does it make things up?** Always, when a threshold or an acceptance rule was touched: `scripts/against.sh --traps --seeds 2`, and the noise bench of the family (`--noise 600`, `--airnoise 600`, `--iqnoise 600`, `--arqnoise --hours 1`). One more false reading weighs more than one more dB.
4. **Callsigns** of a text mode: `--holes --only NAME`, then again with two other `--base N`. Text alone: `--holes --only text`, one second.
5. **Real signals**: `scripts/against.sh --content FILE.wav --just MODE` (seconds), then `scripts/against.sh FILE.wav` (the whole recogniser). Names in `recordings/`; they never leave this Mac.
6. **All of it** (`scripts/all.sh`) is run once for all the tickets of a version, by `scripts/ship.sh` before it goes out; nobody runs it for a single ticket (IU2VTP, 02/01/2027). Whoever develops tries what was touched and what shares its code, and says on the ticket that the full run is still to be done.

**A trial is made once** (#27): `python3 -I scripts/measure.py OPTIONS` (`--main` for `main`) makes it, or gives the figures back if it was already made on the same sources, with an ID that the judges can look up. Only trials whose noise has a seed are kept; of the others it says so.

Aim at about a minute a trial: fewer strengths around the weak end (`--low`, `--high`, `--step`), more `--tries`. Two short ones side by side, never a long one next to `all.sh`.

## Reading the result
- `EQUAL` / `DIFFERENT`, then "<" is `main`, ">" is this branch. Most benches use the same signals each time; if one draws them at random (run it twice on `main`: do the figures move?), a difference of one or two tries says nothing: raise `--tries` or `--seeds`, or change `--base`.
- The `NOMI SBAGLIATI` column and `FALSI:` are wrong names; `SBAGLIATO` is a wrong text.
- On the ticket: the command, both figures, how many tries. Not "it works".
- A generated signal shows that the reader agrees with our generator. It does not show that the mode is right: that takes a recording or the published examples (`--codes`). Say which of the two you have.
