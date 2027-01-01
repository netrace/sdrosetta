#!/bin/bash
# voices.sh FOLDER: voices that speak invented words, for "this is no mode". Nobody was recorded: two free programs make them.
# flite (Carnegie Mellon, a licence like BSD's, voices included) and espeak-ng (GPL-3.0-or-later; what it says is not covered by it).
# Each set has voices of its own, so that the network is not tried on one that it has learnt.
set -e
say() { # set, number, words
  shuf -n 60 --random-source=<(yes "$1$2") research/words.txt | tr '\n' ' '
}
for s in learn choose exam; do mkdir -p "$1/$s"; done
k=0
fl() { for v in $2; do k=$((k+1)); flite -voice "$v" -t "$(say "$1" $k)" -o "$1_$k.wav"; mv "$1_$k.wav" "$OUT/$1/"; done; }
es() { for l in $2; do for v in $3; do k=$((k+1)); espeak-ng -v "$l+$v" -s $((130 + k * 7 % 60)) -w "$OUT/$1/$1_$k.wav" "$(say "$1" $k)"; done; done; }
OUT=$1
fl learn "kal16 rms slt"; es learn "en-us it de es" "m1 m2 m3 f1 f2"
es choose "fr pt" "m4 m5 f3"
fl exam "awb"; es exam "nl pl sv" "m6 m7 f4"
for s in learn choose exam; do echo "$s: $(ls "$1/$s" | wc -l) voices, $(du -sh "$1/$s" | cut -f1)"; done
