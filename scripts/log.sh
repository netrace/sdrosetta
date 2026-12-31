#!/bin/zsh
# Do the texts and the callsign list say the same? About four minutes: first `modebench --holes`, a callsign damaged at every place (holes, idle, pauses, lost packets, the signal lost at any instant), then two recordings and three generated signals (Olivia and CW; Olivia with holes; PACTOR-1, PACTOR-3 and STANAG 4285) played as if from the radio, one recording as a plain file.
# Built with the options of mb.sh, or the two would rebuild everything in turn.
cd "${0:A:h}/.."
F=(cw-7029-due-stazioni:7029 roma-psk31:14070 roma-psk31:)
G=$(mktemp -d); trap 'rm -r $G' EXIT; python3 -I scripts/olivia.py $G/olivia.wav $G/holes.wav || { echo "callsign list: no generated signal"; exit 1 }
for f in $F; do [[ -f recordings/${f%:*}.wav ]] || { echo "callsign list: recordings missing, only the generated signal is tried"; F=(); break }; done
for b in corebench modebench; do nice swift build -j 4 -c release --product $b -Xswiftc -enable-testing 2>&1 | grep 'error:'; [[ ${pipestatus[1]} == 0 ]] || { echo "callsign list: $b does not build"; exit 1 }; done
.build/release/modebench --list-signals $G/packets.wav || { echo "callsign list: no generated signal"; exit 1 }
.build/release/modebench --holes > $G/said; H=$?; grep -E "wrong|WRONG|CUT|LOST|must not" $G/said | grep -v " 0 wrong"      # on its own: the others listen in real time
P=(); .build/release/corebench $G/olivia.wav --fake-radio 14070 --language en --check --expect OH1TST,IK0TST --read Olivia,CW & P+=($!)
.build/release/corebench $G/holes.wav --fake-radio 14070 --language en --check --expect OH2TST/P --read Olivia & P+=($!)
.build/release/corebench $G/packets.wav --fake-radio 14070 --language en --check --expect OH1TST,OH3TST --read PACTOR-1,PACTOR-3,STANAG & P+=($!)
for f in $F; do k=${f#*:}; .build/release/corebench recordings/${f%:*}.wav ${k:+--fake-radio} $k --language en --check & P+=($!); done
[[ $H == 0 ]] && echo "holes in callsigns: as they must be" || echo "holes in callsigns: WRONG"
R=$H; for p in $P; do wait $p || R=1; done
[[ $R == 0 ]] && echo "callsign list: as in the texts" || echo "callsign list: WRONG"; exit $R
