# Crediti

Il codice di SDRosetta è scritto apposta per questo progetto. Alcune tabelle vengono da altri programmi:

- **ft8_lib**, Kārlis Goba, licenza MIT: tabelle di FT8 e FT4 (`Sources/ModeCore/FtCode.swift`).
- **JS8Core / JS8Call**, Jordan Sherer e collaboratori, licenza MIT: formato, tabelle e vocabolario di JS8 (`Js8.swift`, `Js8Code.swift`, `Js8Words.swift`).
- **Alfabeti a lunghezza variabile** di MFSK (IZ8BLY), DominoEX e THOR: definizioni di protocollo, ricavate dalle tabelle di fldigi (`Varicode.swift`).
- **codec2 1.3.0**, David Rowe e collaboratori, licenza LGPL 2.1: voce digitale FreeDV. È una libreria a parte, `Contents/Frameworks/libcodec2.dylib`, senza modifiche. I sorgenti, le istruzioni per compilarla e la licenza sono in `Librerie/` nel repository di SDRosetta; gli originali in https://github.com/drowe67/codec2 (versione 1.3.0). Si può sostituire con una versione propria.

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
