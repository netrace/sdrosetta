# Crediti e licenze

**SDRosetta** © 2026 IU2VTP.

È software libero: si può usare, studiare, modificare e ridistribuire secondo la GNU General Public License, versione 3 o (a scelta) successiva. È distribuito senza alcuna garanzia. Il testo completo è nel file `LICENSE`.

*SDRosetta is free software by IU2VTP, released under the GNU GPL version 3 or later, with no warranty. Full text in `LICENSE`.*

## Programmi e librerie da cui dipende o deriva

Il codice Swift è scritto per questo progetto, ma più parti sono nate studiando i sorgenti di altri programmi, e da quelli vengono formati, costanti e tabelle. Diversi sono sotto GPL: anche per questo SDRosetta usa la stessa licenza.

| Progetto | Autori | Licenza | Che cosa ne viene |
|---|---|---|---|
| [codec2 1.3.0](https://github.com/drowe67/codec2) | David Rowe e collaboratori | LGPL 2.1 | voce digitale FreeDV: libreria inclusa, a parte |
| [WSJT-X](https://github.com/WSJTX/wsjtx) | Joe Taylor K1JT e collaboratori | GPL 3 | sincronismi, codici e tabelle di WSPR, JT65, JT9, JT4, FST4, FST4W e Q65 |
| [fldigi](https://github.com/w1hkj/fldigi) | Dave Freese W1HKJ e collaboratori | GPL 3 o successiva | alfabeti di MFSK, DominoEX e THOR; MT63 e Olivia (codice di Pawel Jalocha SP9VRC); Throb, PSK con correzione, RSID, NAVTEX |
| [dumphfdl](https://github.com/szpajder/dumphfdl) | Tomasz Lemiech | GPL 3 o successiva | formato delle trame HFDL, sequenze note, messaggi ed elenco delle stazioni |
| [ft8_lib](https://github.com/kgoba/ft8_lib) | Kārlis Goba | MIT | tabelle di FT8 e FT4 |
| [JS8Core](https://github.com/JS8Call-improved/JS8Core) e [JS8Call](https://github.com/js8call/js8call) | Jordan Sherer e collaboratori | MIT; JS8Call GPL 3 | formato, tabelle e vocabolario di JS8 (dalla versione MIT) |
| [hf](https://github.com/yarda/hf) | Thomas Sailer | GPL 2 o successiva | verifica della tabella di Huffman di PACTOR-1 |

Altri sorgenti e dati consultati, senza includerne i file: libacars (messaggi HFDL), Dire Wolf (posizioni Mic-E), slowrx e colaclanth/sstv (tempi SSTV), openALE e gr-ale (ALE 2G), Rivet (Selcall HF), le estensioni di KiwiSDR di John Seamons ZL4VO/KF6VO (codici orari, Selcall, frequenze), Sigidwiki, priyom.org, UDXF, HFLINK e Wikipedia.

## codec2

È una libreria a parte, `Contents/Frameworks/libcodec2.dylib`, senza modifiche. Copyright © David Rowe e collaboratori, licenza LGPL 2.1. Si può sostituire con una versione propria: sorgenti, istruzioni e licenza sono in `Librerie/`, dentro i sorgenti di SDRosetta.

I suoi file `varicode*` dichiarano invece «GNU General Public License version 2.1», una versione che non esiste: codec2 nel suo insieme è pubblicata sotto LGPL 2.1.

Al suo interno contiene due parti con licenza BSD, riportate qui sotto: KISS FFT, di Mark Borgerding, e `lpcnet_freq`, di Mozilla.

## Licenza di ft8_lib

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

## Licenza di JS8Core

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

## Licenza di KISS FFT (dentro codec2)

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

## Licenza di lpcnet_freq (dentro codec2)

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
