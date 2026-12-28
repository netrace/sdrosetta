# Credits and licences

**SDRosetta** © 2026 IU2VTP.

SDRosetta is free software: you can use, study, modify and redistribute it under the GNU General Public License, version 3 or (at your option) any later version. It is distributed without any warranty. The full text is in the `LICENSE` file (`License.txt` inside the app).

## Programs and libraries it depends on or derives from

The Swift code was written for this project, but several parts came from studying the source code of other programs, which provided formats, constants and tables. Some of them are under the GPL: this is one of the reasons why SDRosetta uses the same licence.

| Project | Authors | Licence | What comes from it |
|---|---|---|---|
| [codec2 1.3.0](https://github.com/drowe67/codec2) | David Rowe and contributors | LGPL 2.1 | FreeDV digital voice: bundled as a separate library |
| [WSJT-X](https://github.com/WSJTX/wsjtx) | Joe Taylor K1JT and contributors | GPL 3 | synchronisation patterns, codes and tables for WSPR, JT65, JT9, JT4, FST4, FST4W and Q65 |
| [fldigi](https://github.com/w1hkj/fldigi) | Dave Freese W1HKJ and contributors | GPL 3 or later | MFSK, DominoEX and THOR alphabets; MT63 and Olivia (code by Pawel Jalocha SP9VRC); Throb, PSK with error correction, RSID, NAVTEX |
| [dumphfdl](https://github.com/szpajder/dumphfdl) | Tomasz Lemiech | GPL 3 or later | HFDL frame format, known sequences, messages and station list |
| [ft8_lib](https://github.com/kgoba/ft8_lib) | Kārlis Goba | MIT | FT8 and FT4 tables |
| [JS8Core](https://github.com/JS8Call-improved/JS8Core) and [JS8Call](https://github.com/js8call/js8call) | Jordan Sherer and contributors | MIT; JS8Call GPL 3 | JS8 format, tables and vocabulary (from the MIT version) |
| [hf](https://github.com/yarda/hf) | Thomas Sailer | GPL 2 or later | check of the PACTOR-1 Huffman table |

Other sources and data consulted, without including their files: libacars (HFDL messages), Dire Wolf (Mic-E positions), slowrx and colaclanth/sstv (SSTV timings), openALE and gr-ale (ALE 2G), Rivet (HF Selcall), the KiwiSDR extensions by John Seamons ZL4VO/KF6VO (time codes, Selcall, frequencies), Sigidwiki, priyom.org, UDXF, HFLINK and Wikipedia.

Known frequencies: broadcast, coast station and other schedules by [EiBi](http://www.eibispace.de/) (Eike Bierwirth, free to copy, distribute and use in other software); aeronautical beacons from [OurAirports](https://ourairports.com/data/) (public domain). Facts checked against ITU Radio Regulations Appendices 17 and 27, 47 CFR 87.263, BIPM, NOAA, DWD, IARU Region 1, William Hepburn's VOLMET and coast station lists, the Btown Monitoring Post list, dumphfdl and WSJT-X.

Internet receivers: the messages of OpenWebRX were learned from the source code of [OpenWebRX](https://github.com/jketterl/openwebrx) (Jakob Ketterl and contributors, AGPL 3) and [OpenWebRX+](https://github.com/luarvique/openwebrx) (Marat Fayzullin); none of it is included. The list of OpenWebRX and WebSDR receivers comes from [Receiverbook](https://www.receiverbook.de). [WebSDR](http://websdr.org) is by Pieter-Tjerk de Boer, PA3FWM: SDRosetta contains none of its code and shows the original page of each receiver.

## codec2

It is a separate library, `Contents/Frameworks/libcodec2.dylib`, unmodified. Copyright © David Rowe and contributors, LGPL 2.1 licence. You can replace it with your own version: sources, instructions and licence are in `Libraries/`, inside the SDRosetta sources.

Its `varicode*` files instead state "GNU General Public License version 2.1", a version that does not exist: codec2 as a whole is published under the LGPL 2.1.

It contains two parts under a BSD licence, reproduced below: KISS FFT, by Mark Borgerding, and `lpcnet_freq`, by Mozilla.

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
