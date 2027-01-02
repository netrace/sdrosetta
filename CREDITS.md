# Credits and licences

**SDRosetta** © 2026 IU2VTP.

SDRosetta is free software: you can use, study, modify and redistribute it under the GNU General Public License, version 3 or (at your option) any later version. It is distributed without any warranty. The full text is in the `LICENSE` file (`License.txt` inside the app).

## Programs and libraries it depends on or derives from

The Swift code was written for this project, but several parts came from studying the source code of other programs, which provided formats, constants and tables. Some of them are under the GPL: this is one of the reasons why SDRosetta uses the same licence.

| Project | Authors | Licence | What comes from it |
|---|---|---|---|
| [codec2 1.3.0](https://github.com/drowe67/codec2) | David Rowe and contributors | LGPL 2.1 | FreeDV and M17 digital voice: bundled as a separate library |
| [NAudio 2.2.1](https://github.com/naudio/NAudio) | Mark Heath and contributors | MIT | sound cards, in the Windows window only |
| [Whisper.net](https://github.com/sandrohanea/whisper.net), with [whisper.cpp](https://github.com/ggml-org/whisper.cpp) and the [Whisper](https://github.com/openai/whisper) model by OpenAI | Sandro Hanea; Georgi Gerganov and contributors; OpenAI | MIT | transcription of the voice, in the Windows version only; the model is downloaded when the user asks |
| [mbelib 1.3.0](https://github.com/szechyjs/mbelib) | mbelib Author (anonymous) | ISC | Voice of DMR, D-STAR, C4FM, NXDN and P25: bundled as a separate library. May be covered by patents in some countries: see the patent notice in the README |
| [rtl-sdr](https://github.com/rtlsdrblog/rtl-sdr-blog) (RTL-SDR Blog version) | Steve Markgraf, Dimitri Stolnikov, RTL-SDR Blog and contributors | GPL 2 or later | driver of the RTL-SDR sticks: bundled as a separate library |
| [libusb 1.0.27](https://github.com/libusb/libusb) | the libusb contributors | LGPL 2.1 or later | USB access, inside the library of the driver |
| [rtl_433 25.02](https://github.com/merbanan/rtl_433) | Benjamin Larsson, Christian W. Zuckschwerdt and contributors | GPL 2 or later | sensors, remote controls and tyre pressure: bundled as a separate program |
| [MMDVMHost](https://github.com/g4klx/MMDVMHost) | Jonathan Naylor G4KLX | GPL 2 or later | formats, codes and tables of DMR, D-STAR, System Fusion, NXDN and P25 |
| [dsdcc](https://github.com/f4exb/dsdcc) | Edouard Griffiths F4EXB | GPL 3 | details of the digital voice frames |
| [multimon-ng](https://github.com/EliasOenal/multimon-ng) | Elias Önal and contributors | GPL 2 or later | formats of POCSAG, FLEX and MPT1327 |
| [dsd-fme](https://github.com/lwvmobile/dsd-fme) | lwvmobile and contributors, from the DSD author (anonymous) | ISC; EDACS part from ledacs by SP5WWP | formats of dPMR and EDACS |
| [osmo-tetra](https://github.com/sq5bpf/osmo-tetra-sq5bpf) | Harald Welte, Jacek Lipkowski SQ5BPF and contributors | AGPL 3 | format of the TETRA synchronisation burst, studied without including its code |
| [dump978](https://github.com/mutability/dump978) | Oliver Jowett | GPL 2 or later | format of UAT |
| [ardopcf](https://github.com/pflarue/ardop) | Rick Muething, John Wiseman, Peter LaRue | MIT | format of the ARDOP calls and identifications |
| [inmarsatc](https://github.com/cropinghigh/inmarsatc) | cropinghigh, based on Scytale-C by microp11 | GPL 3 | format of Inmarsat-C |
| [RS](https://github.com/rs1729/RS) | Zilog80 | GPL 3 | formats of the RS41, M10, M20, DFM and iMet weather balloons, iMet-54 and iMet-1-AB included |
| [hfmodem](https://github.com/sstjohn/hfmodem) protocol notes | Saul St John W9SSJ | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) (the notes; the program, AGPL 3, was not used) | what the published description of PACTOR-3 leaves out: polynomials, order of the bits, whitening, break-in packets. Rewritten and changed where a real recording said otherwise |
| [dumpvdl2](https://github.com/szpajder/dumpvdl2) | Tomasz Lemiech | GPL 3 or later | VDL2 frame format, codes and parameters |
| [meteor_decode](https://github.com/dbdexter-dev/meteor_decode) | dbdexter-dev | MIT | LRPT format of the Meteor-M satellites: frames, interleaving, packets, compression (licence below) |
| [SatDump](https://github.com/SatDump/SatDump) | Aang23 and contributors | GPL 3 | LRPT of Meteor-M N2-3 and N2-4: modulation, rates, order of the lines |
| [gr-lora_sdr](https://github.com/tapparelj/gr-lora_sdr) | Joachim Tapparel, EPFL | GPL 3 | bit order, codes and whitening of LoRa |
| [WSJT-X](https://github.com/WSJTX/wsjtx) | Joe Taylor K1JT and contributors | GPL 3 | synchronisation patterns, codes and tables for WSPR, JT65, JT9, JT4, FST4, FST4W, Q65 and MSK144 |
| [OmniRig](https://github.com/VE3NEA/OmniRig) | Alex Shovkoplyas VE3NEA | MIT | format of the radio description files, studied from its sources; 19 files written by him, unchanged, in `Libraries/omnirig` with their licence |
| [fldigi](https://github.com/w1hkj/fldigi) | Dave Freese W1HKJ and contributors | GPL 3 or later | MFSK, DominoEX and THOR alphabets; MT63 and Olivia (code by Pawel Jalocha SP9VRC); Throb, PSK with error correction, RSID, NAVTEX |
| [dumphfdl](https://github.com/szpajder/dumphfdl) | Tomasz Lemiech | GPL 3 or later | HFDL frame format, known sequences, messages and station list |
| [ft8_lib](https://github.com/kgoba/ft8_lib) | Kārlis Goba | MIT | FT8 and FT4 tables |
| [JS8Core](https://github.com/JS8Call-improved/JS8Core) and [JS8Call](https://github.com/js8call/js8call) | Jordan Sherer and contributors | MIT; JS8Call GPL 3 | JS8 format, tables and vocabulary (from the MIT version) |
| [hf](https://github.com/yarda/hf) | Thomas Sailer | GPL 2 or later | check of the PACTOR-1 Huffman table |

Other sources and data consulted, without including their files: radiosonde_auto_rx and sondedump (weather balloons), libacars (HFDL messages), Dire Wolf (Mic-E positions), slowrx and colaclanth/sstv (SSTV timings), openALE and gr-ale (ALE 2G), Rivet (HF Selcall), the KiwiSDR extensions by John Seamons ZL4VO/KF6VO (time codes, Selcall, frequencies), Sigidwiki, priyom.org, UDXF, HFLINK and Wikipedia; mobilinkd's M17 demodulator and the M17 specification, acarsdec by Thierry Leconte (ACARS and its test recording), dump1090 by Salvatore Sanfilippo and *The 1090 MHz Riddle* by Junzi Sun (ADS-B), the Meshtastic documentation (packet format and the published key of its default channel). The tests use the public recordings of rtl_433_tests, which are not included.

Published descriptions: DRM from ETSI ES 201 980 (Digital Radio Mondiale, system specification): durations of the robustness modes, carriers and pilots, used to name it; PACTOR-3 from Recommendation ITU-R M.1798-1; its compression trees from "PACTOR-2/3/4 Advanced Data Compression" (SCS Spezielle Communications Systeme, 2018); STANAG 4539 from MIL-STD-188-110C, appendix C; STANAG 4529 from the test procedures of the US Joint Interoperability Test Command.

Known frequencies: broadcast, coast station and other schedules by [EiBi](http://www.eibispace.de/) (Eike Bierwirth, free to copy, distribute and use in other software); aeronautical beacons from [OurAirports](https://ourairports.com/data/) (public domain). Facts checked against ITU Radio Regulations Appendices 17 and 27, 47 CFR 87.263, BIPM, NOAA, DWD, IARU Region 1, William Hepburn's VOLMET and coast station lists, the Btown Monitoring Post list, dumphfdl and WSJT-X, IARU Region 1 VHF and UHF band plans, and [SondeHub](https://sondehub.org) for the weather balloon sites.

Internet receivers: the messages of OpenWebRX were learned from the source code of [OpenWebRX](https://github.com/jketterl/openwebrx) (Jakob Ketterl and contributors, AGPL 3) and [OpenWebRX+](https://github.com/luarvique/openwebrx) (Marat Fayzullin); none of it is included. The list of OpenWebRX and WebSDR receivers comes from [Receiverbook](https://www.receiverbook.de). [WebSDR](http://websdr.org) is by Pieter-Tjerk de Boer, PA3FWM: SDRosetta contains none of its code and shows the original page of each receiver.

## Icon

`icon.png` was generated with ChatGPT (OpenAI) for this project and chosen by IU2VTP; `icon.swift` cuts it to the sizes of the two programs.

## RTL-SDR driver, libusb and rtl_433

`Contents/Frameworks/librtlsdr.dylib` contains the RTL-SDR driver and libusb, `Contents/Helpers/rtl_433` is a program of its own that SDRosetta starts when needed. Both are built from the unmodified sources in `Libraries/` by `Libraries/radio.sh`, so you can replace them. On Windows they are `rtlsdr.dll` and `rtl_433.exe`, beside the program, built by `Libraries/windows.sh`. rtl_433 also contains mongoose (Cesanta, GPL 2) and jsmn (Serge Zaitsev, MIT). The licences are in the app's `Contents/Resources` folder.

## Windows version

Besides the parts marked above, it carries the runtime libraries of [Swift](https://github.com/swiftlang/swift) (Apache 2.0 with Runtime Library Exception), of [.NET](https://github.com/dotnet/runtime) (MIT), of Microsoft Visual C++ and of the [Windows App SDK](https://github.com/microsoft/WindowsAppSDK) with WinUI 3. The last two are redistributable under Microsoft's own terms, which are not a free software licence. WinUI is used only by the window, `SDRosetta.exe`, written entirely by IU2VTP; every part taken from others under the GPL is in separate programs and libraries that do not use it. The installer is made with [Inno Setup](https://jrsoftware.org/isinfo.php) by Jordan Russell and Martijn Laan. The licences are in the `Licences` folder beside the program.

## codec2

It is a separate library, `Contents/Frameworks/libcodec2.dylib` (`codec2.dll` on Windows), unmodified. Copyright © David Rowe and contributors, LGPL 2.1 licence. You can replace it with your own version: sources, instructions and licence are in `Libraries/`, inside the SDRosetta sources.

Its `varicode*` files instead state "GNU General Public License version 2.1", a version that does not exist: codec2 as a whole is published under the LGPL 2.1.

It contains two parts under a BSD licence, reproduced below: KISS FFT, by Mark Borgerding, and `lpcnet_freq`, by Mozilla.

## meteor_decode licence

```
Copyright © 2021 dbdexter-dev

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the “Software”), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is furnished
to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## ft8_lib licence

```
MIT License

Copyright (c) 2018 Kārlis Goba

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## JS8Core licence

```
MIT License

Copyright (c) 2025 js8core contributors
Copyright (c) 2018 Jordan Sherer
Copyright (c) 2026 JS8Call (Official)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## KISS FFT licence (inside codec2)

```
Copyright (c) 2003-2010, Mark Borgerding

All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright notice,
this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above copyright notice,
this list of conditions and the following disclaimer in the documentation and/or
other materials provided with the distribution.
    * Neither the author nor the names of any contributors may be used to
endorse or promote products derived from this software without specific prior
written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## lpcnet_freq licence (inside codec2)

```
Copyright (c) 2017-2018 Mozilla

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:

- Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.

- Redistributions in binary form must reproduce the above copyright
notice, this list of conditions and the following disclaimer in the
documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED.  IN NO EVENT SHALL THE FOUNDATION OR
CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
