---
name: look-window
description: Photographs every page, settings tab and panel of the SDRosetta Mac window in Italian and English, light and dark, narrow and with the parts for macOS 12-13, in one command. Use it after any change in Sources/ModeFinderApp, for new or longer words, or to judge how the interface looks.
---

# Look at the Mac's window

1. `ONLY=arm64 ./build.sh`, in the folder of the change.
2. `scripts/look.sh FOLDER` (FOLDER in your scratchpad), in the background: two or three minutes. It uses test copies with their own settings: never the user's app. Four ways: `it-light`, `en-dark`, `en-narrow` (820 points, the narrowest), `it-old` (`--old`, the stand-ins for macOS 12 and 13, narrow). Only one: `scripts/look.sh FOLDER en-narrow`. A whole round has 19 pictures a way, also with the Mac busy; it ends with an error if one is missing or if a `set-…` picture shows a tab that is not its own (#13): read the line it prints, it says which.
   With a signal inside: `scripts/look.sh FOLDER en-dark -- --file F.wav --fake-radio 14074 --signal FT8 --when 40` (it listens in real time: `LIMIT=330` for long files). A file to use: `.build/release/modebench --scene FILE.wav` makes one.
3. Look at the pictures with Read: the pages touched in all four ways, the others at least in `en-narrow`, where things get cut. File names: `page-…`, `signal`, `mixed`, `band`, `set-…` (settings), `panel-…` (receivers), `known`.

**Look for**: cut or overlapping words, a word left in Italian in English or the reverse, a symbol missing in `it-old`, grey on grey in dark, an empty page that does not say what to do, two buttons that seem to do the same thing, something that jumps when a signal arrives (compare two moments).

Other things, one by one, with `scripts/visit.sh NAME FOLDER OPTIONS`: band picked with the mouse `--span 1300,1450 --as CW`; tuning bar `--bar`; list of frequencies `--list "words"`; a receiver on the network `--net KiwiSDR --at URL --khz N` (short, one at a time); radio through CAT `--cat MODEL --port PORT`; About and settings `--info`.

- The black title bar in the pictures is normal. In dark, the names of the settings tabs come out white on white only in the `set-…` pictures, which are a copy drawn aside: the real settings window reads well. To see that one, `--photos FOLDER --real-settings` on a test copy.
- A picture does not show that a button works: say what you saw and what you pressed.
- Pictures with callsigns heard on the air never leave this Mac.
- What is seen in one window goes into the other: `/windows-run`.
