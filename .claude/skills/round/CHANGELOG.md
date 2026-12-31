**In one sentence, what this version is good for.** The reason to update, in the words of someone at the radio.

![What is seen, with invented signals](https://raw.githubusercontent.com/netrace/sdrosetta/main/docs/messages.png)

| | File | Needs |
|---|---|---|
| **Mac** | `SDRosetta-{{X.Y}}.dmg` | macOS 12 or later, Apple silicon or Intel |
| **Windows** | `SDRosetta-{{X.Y}}-Windows.exe` | Windows 10 (1809 or later) or 11, 64 bit, Intel or AMD |

## What is new
### New
- **What it is.** What you can do now, and where it is found in the window. (#N)
### Better
- **What it is.** Before → now, with a figure if it was measured, and on what. (#N)
### Fixed
- **What went wrong, as it was seen.** What happens now. Mac, Windows or both. (#N)

## Not tried
- What has only been tried on generated signals, or not on a real radio, stick or computer.

## Installing
Installed copies update by themselves when they are closed.

**Mac.** Open the DMG and drag SDRosetta to Applications. The app is not notarized by Apple, so macOS blocks it the first time: open it once, then go to System Settings → Privacy & Security and click "Open Anyway".

**Windows.** Open the `.exe` file; no administrator is needed. It is not signed for Windows: if a warning about an unknown publisher appears, choose *More info*, then *Run anyway*. Guide: [docs/WINDOWS.md](https://github.com/netrace/sdrosetta/blob/main/docs/WINDOWS.md).

By IU2VTP. Free software under the GNU GPL v3 or later; the sources are in the DMG (`Sources.zip`) and in this repository. The `.sig` files are only for the built-in updater.

**All the changes**: https://github.com/netrace/sdrosetta/compare/v{{BEFORE}}...v{{X.Y}}
