# SDRosetta (fino alla 1.5 si chiamava Mode Finder)

App macOS che ascolta la radio (scheda audio o KiwiSDR via Internet), riconosce da sola il modo e ne mostra il contenuto.
L'utente è un radioamatore italiano: rispondergli sempre in italiano. Commenti nel codice in italiano.
Obiettivo: **ogni modo riconosciuto va anche decodificato**, e i nominativi sentiti vanno in un elenco utile per il log.

## Struttura
- `Sources/CWCore`: motore CW; `cwbench` è il suo banco. La vecchia app CW Decoder è stata tolta: sta nella storia di Git, etichetta `cw-decoder-ultima`.
- `Sources/ModeCore`: riconoscimento e decodifica, senza interfaccia. `Detector.swift` è il centro: audio a 8 kHz, finestra di 10 s ogni 2,5 s, lavori in parallelo, `signals` più callback (`onText` FT8/FT4, `onMessage` HFDL, `onRead` tutti gli altri testi, `onImage` SSTV e meteofax).
  - `Sync` sincronismi a slot (FT8, FT4, JS8, WSPR, JT65, JT9); `FtDecoder`/`FtCode`/`FtText` lettura FT8/FT4; `Keyed` PSK, RTTY, NAVTEX, SITOR, DSC, Packet; `Mfsk` Olivia, MFSK e simili; `Other` SSTV, fax, Hell, voce, seriali; `WsprDecoder` (con `SlowReader`), `Js8*`, `JtDecoder` (JT65, JT9), `DscDecoder`, `OliviaReader`, `SstvDecoder`, `FaxDecoder` contenuti, tipi in `Reading`; `HfdlDecoder`/`HfdlLog` aerei; `Speech`/`Calls` voce e nominativi detti; `Kiwi` ricevitori in rete; `Clips` spezzoni salvati.
- `Sources/ModeFinderApp`: interfaccia SwiftUI. `Model` collega tutto; `MainView` finestra, `Contents` testi, voce e immagini, `FtPanel` messaggi, `Stations` nominativi e ADIF, `AirPanel`, `KiwiPanel`, `Dial` frequenza della radio scritta dall'utente, `Spots` invio, `SettingsView`/`Prefs` impostazioni, `Lingue/` testi (ogni testo nuovo va in tutte le lingue).
  - Pulsante Registra: `Recorder` (ModeCore) salva WAV e scheda JSON, coi 30 s precedenti, in `~/Library/Application Support/Mode Finder/Registrazioni`. Se l'utente chiede di controllare una registrazione, è lì.
  - `Model` ha due code: `intake` (audio, cascata, ascolto: solo cose brevi) e `queue` (riconoscimento, può durare un secondo). Mai far aspettare la prima dalla seconda, o la cascata scatta.
- `Sources/SpotCore`: invio a PSKReporter e WSPRnet, `spotbench` il suo banco. Mai inviare ciò che arriva da un KiwiSDR, dalla voce o da un file. Solo l'app vera parla con i siti: le copie di prova usano 127.0.0.1 (14739 UDP, 14740 HTTP).
- `Sources/modebench`: banco di prova (`Gen.swift` genera i segnali). `prove/`: script. `registrazioni-vere/`: audio reale.

## Comandi
- `./mb.sh` compila il banco; stampa solo gli errori. `./build.sh` compila `SDRosetta.app` nella cartella.
- `prove/tutto.sh`: tutte le prove (2-3 minuti, usa tutti i core: lanciarla in background e solo a lavoro finito). `--accetta` aggiorna `prove/atteso.txt`: solo dopo aver capito ogni differenza.
- `.build/release/modebench FILE.wav` riconosce; `--ft`, `--hfdl`, `--trascrivi`, `--voce` FILE leggono il contenuto; `--only NOME --seeds 5` un modo solo; `--traps` i falsi allarmi; `--ftsens` sensibilità FT8/FT4.
- `modebench --contenuto FILE… [--immagini CARTELLA] [--solo MODO]` stampa ciò che si legge e salva le immagini; `--sens MODO [--da --a --passo --prove]` sensibilità (WSPR, JT65, JT9, DSC, "JS8 normale", SSTV, METEOFAX, OLIVIA); `--codici` confronta JT65/JT9 con gli esempi pubblicati.
- `prove/copia.sh apri NOME CARTELLA [url-kiwi kHz MODO]`: copia di prova dell'app con preferenze sue; alla fine `chiudi`. `prove/kiwirec.py` registra da un KiwiSDR; `prove/sheet.py out.png file.wav…` disegna gli spettri.
- Nelle copie di prova `--file F.wav --finta-radio 7074` tratta il file come audio della propria radio a 7074 kHz, per provare log e invio.

## Vincoli
- Niente Xcode, solo Command Line Tools: `@State` e altre macro SwiftUI non compilano. Lo stato sta in `ObservableObject` con `@Published`.
- Swift lento sulle espressioni lunghe ("unable to type-check"): spezzarle e dichiarare i tipi.
- `ls` nella shell dell'utente è un alias che aggiunge virgolette ai nomi: usare i glob o `/bin/ls`.
- `Station` si salva in JSON: i campi nuovi devono essere facoltativi, o l'elenco dell'utente non si rilegge più.
- KiwiSDR: una connessione per ricevitore, brevi, mai aggirare i limiti dei proprietari.
- Non toccare `/Applications/SDRosetta.app` né `/Applications/Mode Finder.app` né l'app aperta dall'utente: l'installazione si fa solo dopo il suo sì.
- Non inventare: ciò che è incerto si mostra come incerto; con CRC si mostra come sicuro. Meglio nessun testo che testo falso.
- Punti deboli noti: Packet 300 con evanescenza forte, SSTV Martin M1 a 0 dB.

## Lavoro in parallelo
Ogni sessione lavora nel suo worktree, con commit piccoli sul suo ramo, e non unisce né tocca `main`. L'unione si fa nella sessione principale.
Per non scontrarsi: decodificatori solo in `ModeCore`, `modebench`, `prove`, `registrazioni-vere`; interfaccia solo in `ModeFinderApp`; invio nominativi solo in `Sources/SpotCore` e nel suo banco. Se serve toccare altro, il minimo indispensabile, e dirlo nel resoconto finale.
Resoconto finale breve: che cosa funziona, come è stato provato, che cosa manca, quali punti di aggancio servono agli altri.
- `CwReader` legge di continuo ogni CW riconosciuto; le finestre di 10 s servono solo a trovarlo. In `austria-wspr80.wav` il CW a 289 Hz è vero: radiofaro IZ3DVW/BEACON con portanti lunghe fra un messaggio e l'altro.
- `Stanag.swift` legge lo STANAG 4285 a tutte le velocità (75-3600 bit/s): sincronismo, RLS, intercalatore, Viterbi, poi `StanagText` (5 bit, ASCII, riposo, cifra). A 8 fasi e senza correzione è provato solo su segnali generati. Il testo non passa mai da `Qso`: non deve finire fra i nominativi. Banco: `modebench --stanag FILE`, `--stanagsens [--fasi N]`.
- `Mil110.swift` legge il MIL-188-110A seriale (75-2400): ascolta sempre il preambolo, o si aggancia a metà (`late`) quando `Serial` vede la trama. `Pactor.swift` e `SitorA.swift` lavorano sullo stesso `ToneBank` su tutta la banda: un pacchetto PACTOR-1 vale solo se un altro torna al passo di 1,25, 1,40 o 0,96 s. `Nomi.swift` dà solo il nome (FreeDV, STANAG 4529/4539, CIS-12/45/60/93, PACTOR-3), da durate o passi esatti. Fuori: VARA HF, ARDOP, PACTOR-2.
- Banco dei modem (`GenModem.swift`): `--sens MIL-188-110A|PACTOR-1|SITOR-A [--db 20,3 --prove 4 --vel 600 --tardi]`, `--mil FILE`, `--nomi`, `--arqrumore --ore 6`.
- `Odd.swift` dà un nome a segnali senza testo: radar, radio in AM, FSK sincrona a scarto largo, radiofari a lettera. Radiofari e radio AM si cercano sull'audio intatto: il filtro delle portanti li toglie.
- Per cercare segnali nuovi: `prove/kiwiscan.py` dà la mappa di un tratto di banda, `prove/kiwirec.py` registra, `modebench FILE` li legge, `prove/sp.py` ne fa il disegno.
- Lettori di testo continuo (`LiveText` in `Chat.swift`): si creano in `Detector.analyze` quando il riconoscitore dà un nome al segnale, recuperano il passato da `recent(seconds:)`, danno `Reading` con lo stesso `id` che cresce. `Streamed.families` elenca i modi che finiscono fra i testi e non fra i messaggi. `ConvStream` e `MfskText` servono a tutti i modi con codice K=7 e alfabeto MFSK.
- `ToneReader.swift` legge MFSK, DominoEX e THOR; `Wording.swift` separa il testo dalla spazzatura lettera per lettera (serve a ogni modo senza controllo d'errore). Banco: `modebench --sens CHAT [--solo MODO] [-v]`, `--scene` immagini e cambi di stazione, `--toni MODO TESTO` i toni di prova, uguali a quelli di fldigi. Mancano DominoEX con FEC (MultiPSK) e la lettura delle immagini, che vengono solo saltate.
- `Ale.swift` ascolta sempre, senza aspettare il riconoscitore. Una parola isolata non vale: ne servono due in fila.
- Sotto i 500 kHz (`OrariLf`, `Efr`, `Ndb`, `Vlf`): audio intatto (`ring`, `recent`), perché il filtro delle portanti toglierebbe proprio il segnale. La stazione oraria la decide il codice, mai la frequenza. Una nota sola di una telescrivente può imitare JJY (DDH47): `shifted` guarda se quando tace ne suona un'altra. MSK si riconosce dal quadrato del segnale; il nome DGPS solo con la parità RTCM giusta. Prove: `--sens ORARI|DGPS|NDB|EFR|RTTY85|"MSK 100"`.
- `Fst4.swift` (FST4 e FST4W da 15 a 300 s), `Jt4.swift` (A-G), `Q65.swift` (15-120 s, A-E) cercano da soli il sincronismo su tutta la banda (FST4 da 300 s solo 1000-2000 Hz) e non passano da `SyncMode`; `SlowWidth` dice al riconoscitore la larghezza. Ogni riga di spettro si somma subito a tutti gli inizi possibili: poco calcolo, ma circa 100 MB di memoria in tutto. Banco in `GenWsjt.swift`: `--codici` confronta i toni con quelli di WSJT-X, `--sens FST4W-120` (o `JT4A`, `Q65-60B`…) la sensibilità. JT4 non ha CRC: si accetta solo se i simboli si sommano in fase, quindi non legge segnali allargati dal Doppler (microonde).
- FST4W si trova davvero di notte a 3568,6, 7038,6 e 10138,7 kHz USB, accanto al WSPR, più che a 474,2 kHz; `db1.wspr.live` (codice 3) dice chi trasmette.
- `SelcallHf.swift` (CCIR 493-4, anche invertito) e `Ibp.swift` (radiofari, dal ritmo e senza orologio) ascoltano sempre anch'essi; il Selcall letto toglie il «DSC» dallo stesso posto. Prove: `modebench --chiamate`.
- `Frequenze.swift`: frequenze note, con scarto fra centro pubblicato e sintonia. Per una voce nuova serve la riga inglese in `Lingue/Inglese.swift`. Nella pagina del segnale è un indizio, mai un riconoscimento.
- Nomi rimasti apposta: identificativo `local.modefinder`, cartella dati `Mode Finder` e target `ModeFinderApp`. Cambiarli farebbe perdere all'utente impostazioni, nominativi e permesso del microfono.
- `Packet.swift` (AX.25 e APRS), `Selcal.swift` e `Orari.swift` (CHU, battiti al secondo) ascoltano sempre, come `Ale.swift`. `FskBank` è il demodulatore FSK comune. Una trama Packet corretta a mano (`checked=false`) vale solo se due letture diverse danno gli stessi byte. CHU ha chiuso il 22 giugno 2026: serve solo per le registrazioni. Banco: `modebench --utility`, `--rumore SECONDI`, `--sens "Packet 300"|"Packet 1200"|SELCAL|CHU`.
- `Multi.swift` aggancia `Mt63.swift`, `PskR.swift` e `Throb.swift`: provati solo su segnali generati e su audio fatto con le classi di fldigi, mai su trasmissioni vere. Banco: `--sens MULTI`, `--testi`.
- **Banda a mano**: `Forzato.swift` (`ForcedReader`) isola la banda, impone il modo o lo cerca lì dentro; `BandPicker.swift` è il selettore sulla cascata e la sua barra. Ciò che legge si mostra soltanto: non entra nei nominativi né negli invii. Un modo nuovo va aggiunto a `ForcedReader.modes`. Banco: `--forza MODO|? --banda lo,hi FILE`, `--forzati [--solo MODO] [-v]`, `--forzati --immagini-forzate`.
- `Foto.swift`: nelle copie di prova `--foto CARTELLA --tratto lo,hi --modo CW` prova il selettore con il mouse simulato e salva le immagini della finestra, anche a schermo bloccato. Nelle immagini la barra del titolo resta nera: è normale.
- Meteofax debole: `Picture.faint` lo riconosce dalla sola somiglianza fra righe (non a 60 righe/min: i segnali orari battono ogni secondo). `FaxDecoder` misura la ruvidezza dell'ampiezza (1 nota pulita, 2 solo soffio): decide quanto mediare i grigi e quando la trasmissione è finita anche senza tono di arresto. Dopo una carta aspetta 10 s, perché la finestra del riconoscitore la contiene ancora. Banco: `--sens METEOFAX [--db N] [--immagini CARTELLA]`.
- Il motore è compilato con `-Ounchecked`: un indice fuori limite non dà errore, legge a caso e ogni tanto chiude l'app. Dopo un riconoscitore nuovo, copiare `Sources`, `Package.swift` e `mb.sh` in una cartella temporanea, mettere `-O` al posto di `-Ounchecked` e passarci registrazioni e banchi: si ferma alla riga sbagliata.
- `modebench` occupa fino a 1,5 GB per processo: tredici insieme hanno riavviato il Mac (16 GB). Ora se ne eseguono tre alla volta e gli altri aspettano: non aggirare il limite, e non lanciare copie vecchie del programma, che non ce l'hanno.
- WWV/WWVH: il codice è sulla nota a 100 Hz, impulsi quasi uguali a JJY; si cerca solo a 100 Hz o a ±100 Hz da una portante molto più forte. Sulle sue frequenze il KiwiSDR viene chiesto da 50 Hz (`KiwiTune.onWwv`). `BASSO=50 python3 prove/kiwirec.py …` per registrarla. WWVH provata solo su segnali generati.
