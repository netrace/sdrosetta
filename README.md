# SDRosetta

**The Rosetta Stone of radio signals.**

A macOS app that listens to the radio, works out the transmission mode by itself and shows what is being sent.
Audio comes from the sound card or from a [KiwiSDR](http://kiwisdr.com) receiver over the Internet. The interface is in Italian and English.

## What it reads

| Group | Modes |
|---|---|
| Morse and keyboard | CW, RTTY, PSK31/63/125/250 and QPSK, PSK with error correction (63F, 125R, 250R, 500R), Olivia, Contestia, MFSK, DominoEX, THOR, MT63, Throb, Feld Hell |
| Weak signals | FT8, FT4, JS8, WSPR, JT65, JT9, JT4, FST4, FST4W, Q65 |
| Packet | Packet at 300 and 1200 baud, with APRS; PACTOR-1 |
| Images | SSTV (Martin, Scottie, Robot, PD), weather fax |
| Ships and aircraft | NAVTEX/SITOR-B, SITOR-A, DSC, HFDL, SELCAL |
| Utility and military | ALE 2G (calls and messages), HF Selcall, STANAG 4285 and MIL-STD-188-110A when not encrypted |
| Time and beacons | WWV and WWVH date and time (needs audio down to 100 Hz, or tuning 1 kHz lower), the IBP beacon chain, letter beacons, CHU (closed in June 2026: recordings only) |
| Longwave | DCF77, MSF, TDF, WWVB, JJY, RBU and BPC time codes; EFR grid telecontrol (129.1, 135.6 and 139 kHz); NDB beacons; DGPS corrections; 85 Hz RTTY (DDH47) |
| Voice | SSB transcription, with the callsigns heard; FreeDV 1600, 700D and 700E digital voice: listening, transcription and transmitted callsign. Transcription requires macOS 26 |

Other modes are only identified:

- **Usually encrypted**, so unreadable even with a decoder: CIS-12/45/60/93, the Japanese "Slot machine", naval MSK on VLF, synchronous FSK at 75 baud. The program does not try to decrypt anything.
- **Readable in theory, decoder not written yet**: PACTOR-3, FreeDV 2020, STANAG 4539 and 4529 when not encrypted.
- **Nothing to read**: radars, the UVB-76 buzzer, RWM pulses. AM stations can be listened to.

## Other features

- **Hand-picked band**: drag across the waterfall to mark a band and move its edges, or double-click a signal that was already found. Then set the mode, or let the program find it, and decoding restarts on that band alone.
- **Plausible modes**: next to each signal are the other modes that could explain it; one click tries to read it that way. Filled star: a recogniser found it there; empty star: only the width fits.
- List of callsigns heard, useful for logging, with export.
- Optional reporting to PSKReporter and WSPRnet: off until you turn it on with a valid callsign and locator. Anything received through a KiwiSDR is never reported.
- Window of known frequencies, from longwave to 30 MHz.
- Recording of an unrecognised signal, including the previous 30 seconds.

## Installing

You need a Mac with Apple silicon (M1 or later) and macOS 14 or later.

1. Download the `.dmg` file from the [latest release](https://github.com/netrace/sdrosetta/releases/latest), open it and drag SDRosetta to Applications.
2. The app is not notarized by Apple, so macOS blocks it the first time. Open it once, then go to System Settings → Privacy & Security and click "Open Anyway".

## Building

You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`); Xcode is not required.

```bash
./build.sh
```

The result is `SDRosetta.app` in this folder.

## Testing the recogniser

```bash
./mb.sh
```

```bash
.build/release/modebench FILE.wav
```

`prove/tutto.sh` runs all the tests; those on real recordings, which are not in the repository, are skipped. The code structure is described in [CLAUDE.md](CLAUDE.md). Code comments are in Italian.

## KiwiSDR

The receivers belong to volunteers who make them available to everyone: one connection at a time, only for as long as needed, and within the limits set by their owners.

## Author, licence and credits

SDRosetta is by **IU2VTP**, © 2026.

It is free software under the [GNU GPL version 3 or later](LICENSE), with no warranty. It uses the codec2 library (LGPL 2.1) and owes a lot to other projects, including WSJT-X, fldigi and dumphfdl: authors and licences are in [CREDITS.md](CREDITS.md).
