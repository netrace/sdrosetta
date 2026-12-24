#!/bin/zsh
# Prove complete, circa due minuti: tabella sintetica, trappole, registrazioni vere a confronto con prove/atteso.txt.
# Con --accetta la situazione attuale diventa quella attesa.
cd "${0:A:h}/.."; [[ -x .build/release/modebench ]] || ./mb.sh
T=$(mktemp -d); B=.build/release/modebench
$B --seeds 1 --base 900 > $T/tab & $B --traps --seeds 2 --base 40 --voice prove/voci/v1.wav --voice prove/voci/v2.wav > $T/trap & wait
print -l registrazioni-vere/*.wav | tr '\n' '\0' | xargs -0 -P 6 -n 1 sh prove/riga.sh | sort > $T/reg
$B --nominativi | grep -v '^ok' ; $B --ftsens | tee $T/ft | grep -v 'sbagliati 0'
grep -E '^TOTALE|/1 ' $T/tab; echo "trappole pulite $(grep -c 'nessun falso' $T/trap) su $(grep -c '^trappola' $T/trap)"; grep '^trappola' $T/trap | grep FALSI
[[ $1 == --accetta ]] && cp $T/reg prove/atteso.txt
diff prove/atteso.txt $T/reg && echo "registrazioni: come atteso"; rm -r $T
