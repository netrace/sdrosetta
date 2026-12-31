---
name: new-mode
description: The complete list of places to touch when SDRosetta gets a new mode, from recogniser to callsigns, reports, hand-picked band, pages, both windows, bench and credits. Use it for any ticket that adds a mode or makes a recognised mode readable, and to review one.
---

# Add a mode

**First, is it allowed and can it be proved?** A public specification or a source with a compatible licence, read and not copied if in doubt; nothing encrypted; something independent to check it with (published examples, a recording, another program's output). Without the last one it may enter only as "tried on generated signals only", written on the ticket and in the README. Look at the nearest existing mode and do as it does: `git show 44c996a --stat` (readers with CRC), `git show 4d726b9 --stat` (serial modems).

Go down the list and write on the ticket "done" or "not needed, because":

1. **Generator first**, in `Sources/modebench` (`Gen….swift`), hooked up in `main.swift`; a row in `cases` if the recogniser names the mode. It must fail on today's code.
2. **Reader**, its own file in `Sources/ModeCore`. `import Vectors`, never `Accelerate`. Nothing is accepted without a check: CRC, or repetition, or agreement of the symbols.
3. **`Detector.swift`**: a job that names the signal with its lowest and highest frequency (from them comes what is no longer "unknown"), or for a continuous text the hook in `analyze`. If the carrier filter would remove the signal, the untouched audio (`ring`, `recent`).
   Raw 48 kHz signals: `ChannelReader` (`VhfData.swift`); wide ones: `WideUse` in `Stick.swift`.
4. **Text that grows**: `Streamed.families` in `Chat.swift`, a `Reading` with the same `id`; unread letters are "·", never left out (notes of `core` and `dsp`).
5. **Band picked by hand**: `ForcedReader.streams` (`Forced.swift`) or `SelfReader.groups`, `width` and `reader` (`SelfReader.swift`). Bench: `--force MODE --band lo,hi FILE`, `--forced --just MODE`.
6. **Where it is shown**: `Contents.asMessages` or `home` in `AppCore/Show.swift`; `Messages.swift` (`written`) for messages that are not contacts. The same for both windows: they decide nothing.
7. **Callsigns**: `AppCore/Model.swift`. Who is called and not heard does not enter. **Military text never enters the list nor the reports**: `show`, not `read`.
8. **Reports**: `SpotCore/Spot.swift`, only with a CRC and only a mode that PSKReporter or WSPRnet knows. In doubt, no.
9. **Known frequencies**: `Frequencies.swift`, with the offset between published centre and dial, only from a source that you name on the ticket.
10. **Words**: every new string also in `AppCore/Languages/English.swift`, the parts of messages included.
11. **Papers**: `CREDITS.md` (source and licence, also if only studied), the table of modes and the "tried on" list in `README.md`, `docs/WINDOWS.md` if one window lacks it, one line in `.claude/rules/decoders.md` or `vhf.md` (asked for on the ticket: `merge` refuses it from a branch).

## Trials
- `/try-mode`, all of it, with false readings on noise and the other modes: does the new one take the name of an old one, or the reverse? `scripts/against.sh --seeds 1 --base 900` must differ only by the new row.
- Off frequency, drifting, starting half way, two at once, with a pause.
- Processor time: `modebench --prof FILE.wav` before and after. Every job runs all the time on old Macs too.
- With `-O` in place of `-Ounchecked`, on a copy, as in `CLAUDE.md`: an index out of range is invisible otherwise.
- Without Apple's libraries: `PORTABLE=1`, as in `CLAUDE.md`, if a function of `Vectors` or `CSystem` is used for the first time.
