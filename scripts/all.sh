#!/bin/zsh
# Full tests, about three minutes: synthetic table, traps, real recordings compared with recordings/expected.txt, callsign list (log.sh).
# INTEL=1 scripts/all.sh tries the bench for Intel Macs instead (./mb.sh intel first): results must be the same.
# With --accept the current situation becomes the expected one.
cd "${0:A:h}/.."; [[ -x .build/release/modebench ]] || ./mb.sh
python3 -I scripts/words.py
T=$(mktemp -d); export B=${BENCH:-.build/${INTEL:+intel/}release/modebench}
# the real recordings are not in the repository: they contain voices and transmissions of others
R=(recordings/*.wav(N)); V=(); for f in scripts/voices/*.wav(N); do V+=(--voice $f); done
$B --seeds 1 --base 900 > $T/tab & $B --traps --seeds 2 --base 40 $V > $T/trap & wait
(( $#R )) && print -l $R | tr '\n' '\0' | xargs -0 -P 6 -n 1 sh scripts/line.sh | LC_ALL=C sort > $T/reg
$B --callsigns | grep -v '^ok' ; $B --ftsens | tee $T/ft | grep -v 'sbagliati 0'
grep -E '^TOTALE|/1 ' $T/tab; echo "clean traps $(grep -c 'nessun falso' $T/trap) of $(grep -c '^trappola' $T/trap)"; grep '^trappola' $T/trap | grep FALSI
(( $#R )) && [[ $1 == --accept ]] && cp $T/reg recordings/expected.txt
if (( $#R )); then diff recordings/expected.txt $T/reg && echo "recordings: as expected"; else echo "recordings: skipped, folder recordings missing"; fi; rm -r $T
# what these checks find wrong ends the whole run with an error, and no version goes out (#29)
BAD=$(mktemp); wrong() { echo "$1: WRONG"; echo "$1" >> $BAD }
$B --areas --only FT8 > $T.areas && echo "areas of unknown signals: none over the others" || { wrong "areas of unknown signals"; grep "^  " $T.areas }; rm $T.areas; $B --areas --steady > /dev/null && echo "steady signals: none goes out" || wrong "steady signals"     # --areas alone: all the scenes, two minutes
for k in 1 2 3; do ($B --areas --alone --db 15 --part $k/3 > $T.alone$k && echo "each mode alone $k/3: no unknown areas at its edges" || { wrong "each mode alone $k/3"; cat $T.alone$k }; rm $T.alone$k) & done; wait     # about five minutes
scripts/log.sh; E=$?      # alone, because it listens in real time
[[ ! -s $BAD ]] || E=1; rm $BAD; exit $E
