# SDRosetta

**La stele di Rosetta dei segnali radio.**

App per macOS che ascolta la radio, riconosce da sola il modo di trasmissione e ne mostra il contenuto.
L'audio arriva dalla scheda audio oppure da un ricevitore [KiwiSDR](http://kiwisdr.com) via Internet.

*A macOS app that listens to HF radio audio (sound card or KiwiSDR), identifies the transmission mode and decodes it. Interface in Italian and English.*

## Che cosa legge

| Gruppo | Modi |
|---|---|
| Telegrafia e tastiera | CW, RTTY, PSK31/63/125/250 e QPSK, PSK con correzione (63F, 125R, 250R, 500R), Olivia, Contestia, MFSK, DominoEX, THOR, MT63, Throb, Feld Hell |
| Segnali deboli | FT8, FT4, JS8, WSPR, JT65, JT9, JT4, FST4, FST4W, Q65 |
| Pacchetto | Packet a 300 e 1200 baud, con APRS; PACTOR-1 |
| Immagini | SSTV (Martin, Scottie, Robot, PD), meteofax |
| Navi e aerei | NAVTEX/SITOR-B, SITOR-A, DSC, HFDL, SELCAL |
| Servizio e militari | ALE 2G (chiamate e messaggi), Selcall HF, STANAG 4285 e MIL-STD-188-110A se non cifrati |
| Ore e radiofari | catena IBP, CHU (ha chiuso nel giugno 2026: solo registrazioni) |
| Onde lunghe | codici orari DCF77, MSF, TDF, WWVB, JJY, RBU e BPC; telecomandi di rete EFR (129,1, 135,6 e 139 kHz); radiofari NDB; correzioni DGPS; RTTY a 85 Hz (DDH47) |
| Voce | trascrizione dell'SSB, con i nominativi sentiti |

Riconosce soltanto, senza leggerne il contenuto: STANAG 4539 e 4529, PACTOR-3, CIS-12/45/60/93, FreeDV, «Slot machine» giapponese, UVB-76, radar, radiofari a lettera, WWV e RWM, MSK navale in VLF, FSK sincrona a 75 baud, radio AM.

I segnali cifrati si riconoscono e basta: il programma non tenta di decifrarli.

## Altre funzioni

- **Banda scelta a mano**: si trascina sulla cascata per tracciare una banda, se ne spostano i bordi, oppure si parte da un segnale già trovato con un doppio clic. Poi si impone il modo, o si lascia che lo trovi il programma, e la lettura riparte su quella banda soltanto.
- Elenco dei nominativi sentiti, utile per il log, ed esportazione.
- Invio facoltativo a PSKReporter e WSPRnet: spento finché non lo si accende con nominativo e locatore validi. Ciò che arriva da un KiwiSDR non si invia mai.
- Finestra delle frequenze note, dalle onde lunghe ai 30 MHz.
- Registrazione di un segnale non riconosciuto, compresi i 30 secondi precedenti.

## Compilare

Servono macOS 14 o successivo e i Command Line Tools di Apple (`xcode-select --install`); Xcode non serve.

```bash
./build.sh
```

Il risultato è `SDRosetta.app` in questa cartella.

## Provare il riconoscitore

```bash
./mb.sh
```

```bash
.build/release/modebench FILE.wav
```

`prove/tutto.sh` esegue tutte le prove. La struttura del codice è descritta in [CLAUDE.md](CLAUDE.md).

## KiwiSDR

I ricevitori sono di volontari che li mettono a disposizione di tutti: un collegamento per volta, solo per il tempo che serve, e rispettando i limiti scelti da chi li ospita.

## Crediti

Parti e tabelle di altri progetti: vedi [CREDITI.md](CREDITI.md).
