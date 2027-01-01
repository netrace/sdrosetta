#!/bin/zsh
# The trials with generated signals only, each with a yes or a no: scripts/trials.sh table K/N | traps K/N | holes | rest. For GitHub's Macs (mac.yml), which have no recordings; here too.
# BENCH=… tries another bench. Exit 0 as it must be, 1 not.
cd "${0:A:h}/.."; B=${BENCH:-.build/release/modebench}; T=$(mktemp -d); trap 'rm -r $T' EXIT; bad=0
no() { echo "WRONG: $1"; bad=1 }
case $1 in
  table) $B --seeds 1 --base 900 --part $2 > $T/all || no "the bench stopped"; cat $T/all; grep -q '^TOTALE' $T/all || no "no table"
    grep '/1 ' $T/all > $T/missed; python3 -I scripts/table.py scripts/table.txt $T/missed || no "signals that were recognised and no longer are";;
  traps) $B --traps --seeds 1 --base 40 --part $2 > $T/all || no "the bench stopped"; cat $T/all
    n=$(grep -c '^trappola' $T/all); (( n > 0 && n == $(grep -c 'nessun falso' $T/all) )) || no "false alarms";;
  holes) $B --holes > $T/all || no "callsigns damaged at some place"; grep -vE ' 0 wrong' $T/all | tail -40;;
  rest) python3 -I scripts/words.py || no "words"
    for o in codes voices frequencies callsigns ftsens; do $B --$o > $T/$o || no "--$o stopped"; echo "--$o:"; tail -3 $T/$o; done
    grep -qE 'false' $T/codes && no "--codes"
    # without the library of the voices nearly every line says 0: at 30 dB all the pieces must be right
    awk '{split($0, a, " 30 dB "); split(a[2], b, "[/ ]"); if (b[1] + 0 == 0 || b[1] != b[2]) exit 1; n++} END {if (n < 6) exit 1}' $T/voices || no "--voices"
    grep -q 'all right$' $T/frequencies || no "--frequencies"
    grep -q '^ok' $T/callsigns || no "--callsigns"; grep -v '^ok' $T/callsigns && no "--callsigns"; grep -qx 'sbagliati 0' $T/ftsens || no "--ftsens"
    # right at the strength where they always are
    awk '/^FT8/ {ok += /-18 dB: 100%/} /^FT4/ {ok += /-12 dB: 100%/} END {exit ok != 2}' $T/ftsens || no "FT8 or FT4 read less than before";;
  *) echo "which trial?"; exit 2;;
esac
(( bad )) || echo "as it must be"; exit $bad
