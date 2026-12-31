---
name: windows-run
description: Checks the Windows program of SDRosetta - engine on the Mac before pushing, then the run on GitHub with its errors and photographs. Use it for changes in windows/, Sources/engine, AppCore or Libraries, after a merge that touches what Windows is made of, and when the Windows run failed.
---

# Check Windows

**Before the merge**, on the Mac (the window compiles only on GitHub, the engine here too):
1. `python3 -I scripts/words.py`: nothing of Apple in the shared parts.
2. Engine: `PORTABLE=1 swift build --scratch-path .build/portable -c release --product engine -Xswiftc -enable-testing`, a file with `.build/release/modebench --scene S.wav`, then `python3 -I scripts/engine.py .build/portable/out/Products/Release/engine S.wav 60`, and once more with `--kiwi`. It must end with `good`.
3. A change in C#: read it twice. Names in `Hub.cs` against the fields in `Sources/engine/main.swift`, letter by letter: a wrong one compiles and shows nothing. Changes of the interface only from its own thread. A new control: its step in `windows/use.ps1`. There are no XAML files: the shared pieces are in `Ui.cs`.

**After the merge and `scripts/publish.sh`**:
4. `scripts/winrun.sh FOLDER`, in the background: it waits for the last run, says which jobs failed and why, and brings the photographs. **Read its first lines**: which commit the run is of, and what it does not cover.
5. Look at the photographs with Read: `photos/en` and `photos/it` (every page), `scales` (150% and 125%, narrowest window: cut controls are seen only here), `photos-voice`, `photos-installed`. Compare with the Mac's: same order, same words.

**When it failed**
- One job alone, with a message about the network, a download or a machine that stopped: `gh run rerun ID -R netrace/sdrosetta --failed`, **once**. If it fails again, it is ours.
- A trial that passes on the Mac and not there: usually timing (slower machine), file names, `\r\n`, or a function of `CVectors`/`windows.c` that differs. Try the stand-ins here with `PORTABLE=1`, as in `CLAUDE.md`.
- Failed because of a ticket already in `main`: P1 bug, before anything else, and a COE.
- Never make a trial shorter or looser to let it pass.

What was tried and what was not is written in `docs/WINDOWS.md`. The run uses pretended sound cards and receivers: "it works on Windows" is not proved by it for real sticks and radios.
