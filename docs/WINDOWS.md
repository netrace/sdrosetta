# SDRosetta for Windows

> Download: [SDRosetta-Windows.exe](https://github.com/netrace/sdrosetta/releases/latest/download/SDRosetta-Windows.exe), from the [latest release](https://github.com/netrace/sdrosetta/releases/latest), the same version as for the Mac. On a real computer with Windows 11 it has been used with a KiwiSDR and with a sound card; an RTL-SDR stick and a radio connected through CAT have not been tried there yet. Reports are welcome, good or bad.

The recognition and decoding are the same as on the Mac: the same code, built for Windows. Only the window is a different program: made with the native controls of Windows 11, laid out like the one on the Mac.

![The window on Windows Server 2025, which looks like Windows 11, with an invented recording](windows.png)

## What you need

- Windows 10 (version 1809 or later) or Windows 11, 64 bit, on an Intel or AMD processor.
- About 200 MB more if you want voice transcription.

## Installing

Download the `-Windows.exe` file from the page above and open it. The installer is for your user only and needs no administrator. It is not signed: Windows may warn about an unknown publisher the first time, and you have to choose to run it anyway.

## Updates

Once a day the app reads the list of versions from GitHub; nothing about you is sent, and it can be turned off in the settings. A new version is downloaded by itself (not on metered connections), its signature is checked, and it is installed when you close the app; a strip at the top says it is ready, and one click installs it at once and opens the app again. If you open the app while it is being installed, it starts as soon as that has finished. This too can be turned off: then the strip only offers the new version. An installer without the right signature is refused. The trial versions 0.1 and 0.2 cannot do this: install this one over them by hand, once.

## First steps

**With your own radio.** Connect it with its USB cable or an audio interface and set it to USB. Choose the audio input at the top left, type the frequency of the radio and press **Listen**.

**Without a radio.** Press **Choose Receiver…** and pick a KiwiSDR or an OpenWebRX. The known frequencies have a page of their own: search by name, country or number, and choose one to tune the receiver.

**With an RTL-SDR stick.** Windows needs the WinUSB driver for it, once:
1. Plug the stick in and open [Zadig](https://zadig.akeo.ie).
2. Choose the stick (often *Bulk-In, Interface (Interface 0)*; if it is not listed, turn on *Options → List All Devices*).
3. Choose **WinUSB** and install it. Be sure the stick is the one selected: Zadig replaces the driver of whatever is.

The stick then appears among the inputs. One on another computer works without any driver, through its `rtl_tcp` address.

**With CAT.** On the **CAT** page choose the model, the port and the speed set in the radio, then turn on **Connect the radio**. Many Icom, Kenwood, Elecraft and Yaesu radios are built in, nineteen OmniRig files are included and others can be added; `rigctld` works too. SDRosetta reads those files by itself, so OmniRig does not have to be installed. The app never transmits.

**Voice transcription.** On the **Voice** page press the button that downloads the Whisper model (about 190 MB, once, from Hugging Face). From then on the voice is transcribed on your computer: the sound never leaves it. On a slow computer the text may arrive late.

## Differences from the Mac version

| | Mac | Windows |
|---|---|---|
| Modes | all | the same |
| KiwiSDR, OpenWebRX, RTL-SDR, `rtl_tcp`, CAT | yes | yes |
| WebSDR | yes | not yet |
| Transcription | macOS models, macOS 26 | Whisper, any supported Windows |
| Updates from inside the app | yes | yes |

## What has been tried

On GitHub's Windows servers (virtual computers with Windows Server 2025 and no graphics card), with generated signals:
- the decoding engine gives the same results as on the Mac for a scene with RTTY, PSK31, CW, Olivia and FT8, and the same sensitivity for FT8 and FT4;
- the engine reads the same signals from a pretended sound card and from a pretended KiwiSDR;
- the window opens in Italian and English, light and dark, and shows the list of KiwiSDR receivers;
- the window is used with a mouse and a keyboard: pages, menus, a band drawn on the waterfall, known frequencies, settings;
- Whisper wrote down, from beginning to end, a minute of a voice made by Windows itself;
- the installer installs, starts and removes the program;
- the program updates itself from a pretended GitHub, and refuses a changed installer or one of another version.

On a real computer with Windows 11, by the author: listening through a KiwiSDR and through a sound card.

Not tried yet: a real stick, a real radio on CAT, Windows 10.

## Building

The window is written in C# with WinUI 3, Windows' own interface library, the engine in Swift; they talk through a pipe. You need the [Swift toolchain](https://www.swift.org/install/windows/), the [.NET 9 SDK](https://dotnet.microsoft.com), Git Bash with MinGW's gcc for the libraries and [Inno Setup](https://jrsoftware.org/isinfo.php) for the installer.

```bash
swift build -c release --product engine -Xswiftc -enable-testing
```

```bash
Libraries/windows.sh libs
```

```bash
dotnet publish windows/SDRosetta -c Release -o out
```

Then put `engine.exe`, the Swift and Visual C++ runtime libraries and the content of `libs` beside `SDRosetta.exe`. Every step, with the tests, is in [windows.yml](../.github/workflows/windows.yml).
