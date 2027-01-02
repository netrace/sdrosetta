<img src="docs/icon.png" width="128" alt="SDRosetta icon">

# SDRosetta

**The Rosetta Stone of radio signals.**

An app for macOS and Windows that listens to the radio, works out the transmission mode by itself and shows what is being sent.
The signal comes from the sound card, from an RTL-SDR stick, or from a receiver over the Internet: [KiwiSDR](http://kiwisdr.com), [OpenWebRX](https://www.openwebrx.de) (often VHF and UHF too) or [WebSDR](http://websdr.org) (on the Mac only, for now). The interface is in Italian and English.

![The FT8 page: signals framed on the waterfall, messages in the middle, callsigns on the right](docs/messages.png)

*In all the pictures the signals, callsigns, flights and texts are invented: they were generated for this page. Callsigns end in DEMO or TEST.*

## A look around

**Several modes at once.** Morse, PSK31, RTTY and Olivia side by side: each signal is found, named and read on its own.

![CW, PSK31, RTTY and Olivia decoded at the same time](docs/texts.png)

**Images.** SSTV pictures and weather charts appear line by line while they arrive.

![An SSTV picture in Martin M1](docs/images.png)

**Aircraft.** HFDL messages are shown in the style of a cockpit printer, with positions, flights and ground stations.

![HFDL messages from invented flights](docs/aircraft.png)

**Voice.** SSB conversations become text; the words it is not sure about are in grey.

![Transcription of an invented conversation](docs/voice.png)

## Examples

### Listen to your own radio
1. Connect the radio to the computer with its USB cable or an audio interface, and set it to USB, for example on 7074 kHz.
2. In SDRosetta choose the audio input at the top left (here `USB Audio CODEC`) and press **Listen**.
3. Type `7074` in **Radio frequency**, above the waterfall: messages and log entries then carry the right frequency.
4. After one or two 15-second FT8 slots the messages appear:

```
UTC time    dB    Hz  Message
11:34:15    +3   520  CQ DL0DEMO            Germany
11:34:15   -11  1702  CQ JA1DEMO            Japan
11:34:00    +0  1250  <F4DEMO> SM5TEST RR73  Sweden
```

### Listen without a radio
1. Choose **Internet radio or RTL-SDR stick** as the input and pick a receiver.
2. Open **Known Frequencies…** and click an entry, for example a weather fax or an HFDL channel: frequency and mode are set for you.
3. The contents appear on their own page: Messages, Texts, Voice, Aircraft or Images.

### Use an RTL-SDR stick
1. Plug it in: it appears by itself in the list of inputs, at the top left. With several sticks each one has its line, with its serial number. A stick on another computer works too: choose **Internet radio or RTL-SDR stick**, then **RTL-SDR** in the receiver panel, and type the address of its `rtl_tcp`.
2. Type a frequency in the bar above the waterfall and choose NBFM; the gain is there too. On 1090 MHz you see aircraft, around 433.92 and 868.3 MHz sensors and tyre pressure, on 869.525 MHz Meshtastic.

3. For the pictures of a weather satellite see below.

The stick support was tested with a simulated stick on the network and with recordings made by real ones, not yet with a stick plugged into a computer: if yours does not work, please open an issue.

### Receive a weather satellite
1. You need an RTL-SDR stick and an outdoor antenna for 137 MHz: a V dipole or a QFH, with a clear view of the sky.
2. Look up when Meteor-M N2-3 or N2-4 passes over you, with any satellite prediction site or app. A good pass lasts 10 to 15 minutes.
3. A minute before, tune 137900 kHz in NBFM (sometimes the satellites move to 137100). Frequency error, symbol rate and type of modulation are found by themselves.
4. The picture grows on the **Images** page: one in colour from the visible channels, one in grey for each infrared channel. When the satellite climbs from south to north the picture is upside down, because the first row received is the southern one.

The decoder reads a real recording of the older Meteor-M N2 almost without a gap. For N2-3 and N2-4, which use another modulation, it has so far been tried only on generated signals: reports are welcome.

### Read digital voice from your own radio
Use an output that gives the untouched FM signal (often called *discriminator* or *9600 baud data*) and an audio interface at 44.1 kHz or more. The normal loudspeaker output is not enough.

### Read a signal the program is not sure about
1. Drag across the signal on the waterfall, or double-click it if it was already found.
2. Move the edges until they enclose it, then choose a mode, or let the program look for one.

### Fill in your log
1. The callsigns heard are listed on the right. Tick the ones you worked.
2. Press **Export…**: you get an ADIF file, which logging programs can import.

### Open a recording
Choose **Analyse Audio File…** from the menu and pick an audio file. Callsigns found in a file do not enter the list.

## What it reads

| Group | Modes |
|---|---|
| Morse and keyboard | CW, RTTY, PSK31/63/125/250 and QPSK, PSK with error correction (63F, 125R, 250R, 500R), Olivia, Contestia, MFSK, DominoEX, THOR, MT63, Throb, Feld Hell |
| Weak signals | FT8, FT4, JS8, WSPR, JT65, JT9, JT4, FST4, FST4W, Q65, MSK144 (meteor trails) |
| Packet | Packet at 300, 1200 and 9600 baud, with APRS; PACTOR-1 and PACTOR-3 (all six speeds, compressed text included; files are only announced); ARDOP calls and identifications (callsigns and locator, not the data) |
| Images | SSTV (Martin, Scottie, Robot, PD), weather fax, Meteor-M weather satellites (LRPT, stick only) |
| Ships and aircraft | NAVTEX/SITOR-B, SITOR-A, DSC on HF and on VHF channel 70, HFDL, SELCAL |
| Utility and military | ALE 2G (calls and messages), HF Selcall, STANAG 4285, STANAG 4529, STANAG 4539 (MIL-STD-188-110B/C appendix C, 3200 to 12800 bit/s) and MIL-STD-188-110A when not encrypted |
| Digital voice (FM) | DMR, D-STAR, C4FM (System Fusion), NXDN, dPMR (dPMR446 too), P25 and M17: callsigns or numbers, talk groups, repeater, text, position. The voice too, played and written down (not NXDN full rate, nor encrypted calls) |
| VHF and UHF data (FM or AM) | POCSAG and FLEX pagers, AIS (ships), weather balloons (RS41, M10, M20, DFM, iMet-1, iMet-4, iMet-54), ACARS and VDL2 (aircraft messages), Packet and APRS |
| Radio networks (FM) | MPT1327 control channel: who calls whom and on which channel. TETRA and EDACS: only what the base station announces about its network, never the traffic |
| Broadcasting (stick only) | FM radio with RDS: name of the station, text, kind of programme, time |
| Satellites (stick only) | Inmarsat-C safety messages for ships (SafetyNET) around 1541 MHz, with an L-band antenna |
| Wide signals (stick only) | ADS-B (aircraft on 1090 MHz), UAT on 978 MHz (light aircraft and aviation weather, United States only), LoRa: Meshtastic on its public channel, LoRa APRS, LoRaWAN |
| Sensors, remote controls, tyre pressure | more than 200 models around 315, 433, 868 and 915 MHz, through rtl_433. Best with a stick; through OpenWebRX only the narrow ones |
| Time and beacons | WWV and WWVH date and time (needs audio down to 100 Hz, or tuning 1 kHz lower), the IBP beacon chain, letter beacons, CHU (closed in June 2026: recordings only) |
| Longwave | DCF77, MSF, TDF, WWVB, JJY, RBU and BPC time codes; EFR grid telecontrol (129.1, 135.6 and 139 kHz); NDB beacons; DGPS corrections; 85 Hz RTTY (DDH47) |
| Voice | SSB transcription, with the callsigns heard; FreeDV 1600, 700D and 700E digital voice: listening, transcription and transmitted callsign. Transcription on the Mac requires macOS 26 and a Mac that supports it, such as those with Apple silicon; on Windows it uses Whisper, downloaded when you ask for it |

Other modes are only identified:

- **Usually encrypted**, so unreadable even with a decoder: CIS-12/45/60/93, the Japanese "Slot machine", naval MSK on VLF, synchronous FSK at 75 baud. The program does not try to decrypt anything.
- **Readable in theory, decoder not written yet**: PACTOR-2, the data of ARDOP, FreeDV 2020.
- **Named only, content not read yet**: DRM digital broadcasting, with its robustness mode (A to D); station name and sound are not decoded.
- **Closed or out of reach**: VARA (its format is not public), DAB and Iridium are not recognised at all.
- **Nothing to read**: radars, the UVB-76 buzzer, RWM pulses. AM stations can be listened to.

### What has met a real signal
Not every reader has met a real transmission yet: reports and recordings are welcome.

- **Tried on real signals or recordings**: most of the HF modes, the naming of DRM (China National Radio, in USB and in AM), RS41, M20, DFM-09/17, VDL2, DSC on channel 70, Meteor-M N2, FLEX, MSK144, PACTOR-3 (levels 1 to 6), STANAG 4539 at 8000 bit/s. UAT was tried on frames really received, put back on a generated signal.
- **Only on generated signals so far**: RDS, dPMR, TETRA, MPT1327, EDACS, Packet 9600, ARDOP, Inmarsat-C, NXDN, P25, M17, Meshtastic, LoRa APRS, M10, iMet (all models), the text of STANAG 4529 (on a real recording only the idle signal was read) and the other speeds of STANAG 4539. RTL-SDR sticks have been tried only with a simulated one.

## Connect your radio with CAT
With CAT you no longer type the frequency: the app follows the dial of the radio, and the bar, the known frequencies and the FT8/WSPR menus tune the radio. The app never transmits.

1. Click **Connect with CAT…** in the bar above the waterfall, or open Settings → CAT.
2. Choose the model, the port of the cable and the speed set in the radio, then turn on **Connect the radio**.

- **Icom** (CI-V), **Kenwood**, **Elecraft**, **Yaesu** and compatible radios are built in.
- **OmniRig files**: OmniRig itself only runs on Windows, but the app reads its radio description files. Nineteen written by its author are included; get the others from the [OmniRig page](https://www.dxatlas.com/OmniRig/) ("Rig INI files") and add them with **Add an OmniRig file…**.
- **`rigctld`** from [Hamlib](https://hamlib.github.io): hundreds more radios, and several programs can share one.

Leave **Power the interface from DTR and RTS** off unless the cable needs it: on some interfaces those lines key the transmitter. So far CAT has been tried only with simulated radios.

## Other features

- **CAT**: the app reads frequency and mode from your radio and tunes it. See [below](#connect-your-radio-with-cat).
- **Tuning always at hand**: frequency, step, mode, filter and gain stay in a bar above the waterfall. Type the frequency, or move it with the mouse wheel, the ↑ and ↓ keys or the − and + buttons.
- **Frequency under the pointer**: rest the mouse on the waterfall to read it, in Hz and, when the radio's frequency is known, in kHz on the air.
- **Hand-picked band**: drag across the waterfall to mark a band and move its edges, or double-click a signal that was already found. Then set the mode, or let the program find it, and decoding restarts on that band alone. Every mode the program can read is in the list, voice included (as it is, LSB heard in USB, or AM), and the voice is transcribed.
- **Hear one signal**: click a segment on the waterfall, or mark a band, and the speakers play only that stretch. Click an empty spot to hear everything again. The speaker button in the toolbar turns the sound on and off, for the sound card and files too.
- **Plausible modes**: next to each signal are the other modes that could explain it; one click tries to read it that way. Filled star: a recogniser found it there; empty star: only the width fits.
- List of callsigns heard, useful for logging, with export.
- Optional reporting to PSKReporter and WSPRnet: off until you turn it on with a valid callsign and locator. Anything received through an Internet receiver is never reported.
- **Updates**: once a day the app reads the latest version number from GitHub (it can be turned off in the settings, and nothing about you is sent). A new version is downloaded by itself (not on metered connections), the author's signature is checked, and it is installed when you close the app; one click installs it at once. You can turn this off too and decide each time.
- More than 11,000 known frequencies from longwave to 1.7 GHz, searchable by name, country or number: air routes, VOLMET, HFDL and airlines, coast stations and ship channels, weather fax, time signals, amateur and CB channels, military, number stations, broadcasters with their hours, aeronautical beacons all over the world, amateur repeaters, PMR446, marine VHF, weather balloons, sensors and aircraft.
- Recording of an unrecognised signal, including the previous 30 seconds.

## Installing

### Mac
You need macOS 12 or later, on a Mac with Apple silicon or Intel: the same app runs on both.

1. Download [SDRosetta for the Mac](https://sdrosetta.org/download/mac/), always the [latest release](https://github.com/netrace/sdrosetta/releases/latest), open it and drag SDRosetta to Applications.
2. The app is not notarized by Apple, so macOS blocks it the first time. Open it once, then go to System Settings → Privacy & Security and click "Open Anyway".

### Windows
You need Windows 10 (1809 or later) or Windows 11, 64 bit, Intel or AMD. Download [SDRosetta for Windows](https://sdrosetta.org/download/windows/), from the same [latest release](https://github.com/netrace/sdrosetta/releases/latest), and open it. Same engine and same version as on the Mac, in a native window laid out in the same way. What has been tried on real equipment, and the differences, are in [docs/WINDOWS.md](docs/WINDOWS.md).

## Reports and who works on it
Found a bug, or missing something? [Open an issue](https://github.com/netrace/sdrosetta/issues). Those marked `team` come from a team of AI agents that tries and improves the app: simulated users who really use it, developers, a reviewer and a tester. The project is an experiment: since the end of 2026 the team also publishes the versions by itself, when every check has passed, and no person looks at each one first. IU2VTP sets the direction and can stop everything.

## Building

**Mac.** You need macOS 14 or later and Apple's Command Line Tools (`xcode-select --install`); Xcode is not required.

```bash
./build.sh
```

The result is `SDRosetta.app` in this folder.

**Windows.** The decoding engine is the same code; the window is in `windows/SDRosetta` (C#, WinUI 3). Both are built, tried and packed into the installer by [.github/workflows/windows.yml](.github/workflows/windows.yml), which holds every step.

## Testing the recogniser

```bash
./mb.sh
```

```bash
.build/release/modebench FILE.wav
```

`scripts/all.sh` runs all the tests; those on real recordings, which are not in the repository, are skipped. `modebench --showcase FOLDER` generates the signals used for the pictures above. The code structure is described in [CLAUDE.md](CLAUDE.md).

## OpenWebRX and WebSDR
- **OpenWebRX**: the owner prepares some bands and one at a time is on the air for each radio. Changing it changes it for everybody listening to that radio, so SDRosetta does it only when you ask, and tells how many others are connected.
- **WebSDR**: SDRosetta opens the receiver's original page in a window and listens to the sound it plays, like a virtual audio cable. Leave that window open. You can tune from SDRosetta or on the page.
- The list comes from [Receiverbook](https://www.receiverbook.de); with your locator in the settings the nearest come first.
- On VHF and UHF in FM, SDRosetta asks for the raw signal and decodes it by itself: about half of the receivers offer it. With the others only the audio arrives, and digital voice cannot be read.

## KiwiSDR

The receivers belong to volunteers who make them available to everyone: one connection at a time, only for as long as needed, and within the limits set by their owners.

## Author, licence and credits

SDRosetta is by **IU2VTP**, © 2026.

It is free software under the [GNU GPL version 3 or later](LICENSE), with no warranty. It includes the codec2 and libusb libraries (LGPL 2.1), mbelib (ISC), the RTL-SDR driver and rtl_433 (GPL 2 or later), and owes a lot to other projects, including WSJT-X, fldigi and dumphfdl: authors and licences are in [CREDITS.md](CREDITS.md).

### Patent notice

The voice of DMR, D-STAR, C4FM, NXDN and P25 is decoded with [mbelib](https://github.com/szechyjs/mbelib). Its licence covers the code, not the method: its authors warn that compiled programs may be covered by patents. For AMBE+2 (DMR, NXDN and most C4FM), Google Patents lists [US 8,359,197](https://patents.google.com/patent/US8359197B2/en) as active in the United States until 20 May 2028, and the European patents [EP 1465158](https://patents.google.com/patent/EP1465158B1/en) and [EP 1748425](https://patents.google.com/patent/EP1748425B1/en) as expired on 26 March 2024. This is not legal advice: check the rules where you live before using or redistributing it. SDRosetta only decodes this voice, it does not encode it.
