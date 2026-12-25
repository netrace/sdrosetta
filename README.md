# SDRosetta

**La stele di Rosetta dei segnali radio.**

App per macOS che ascolta la radio, riconosce da sola il modo di trasmissione e ne mostra il contenuto.
L'audio arriva dalla scheda audio oppure da un ricevitore [KiwiSDR](http://kiwisdr.com) via Internet.

*A macOS app that listens to HF radio audio (sound card or KiwiSDR), identifies the transmission mode and decodes it. Interface in Italian and English.*

## Che cosa legge

| Gruppo | Modi |
|---|---|
| Telegrafia e tastiera | CW, RTTY, PSK31/63/125/250 e QPSK, Olivia, Contestia, Feld Hell |
| Segnali deboli | FT8, FT4, JS8, WSPR, JT65, JT9 |
| Immagini | SSTV (Martin, Scottie, Robot, PD), meteofax |
| Navi e aerei | NAVTEX/SITOR-B, DSC, HFDL |
| Servizio e militari | ALE 2G (chiamate e messaggi), STANAG 4285 fino a 1200 bit/s se non cifrato |
| Voce | trascrizione dell'SSB, con i nominativi sentiti |

Riconosce soltanto, senza leggerne il contenuto: MIL-STD-188-110A, radar, radiofari a lettera, FSK sincrona a 75 baud, radio AM.

In lavorazione: MFSK, DominoEX, THOR, MT63, Throb, PSK con correzione, Packet/APRS, SELCAL, segnali orari, FST4, PACTOR-1.

I segnali cifrati si riconoscono e basta: il programma non tenta di decifrarli.

## Altre funzioni

- Elenco dei nominativi sentiti, utile per il log, ed esportazione.
- Invio facoltativo a PSKReporter e WSPRnet: spento finché non lo si accende con nominativo e locatore validi. Ciò che arriva da un KiwiSDR non si invia mai.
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
