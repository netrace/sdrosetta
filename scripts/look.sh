#!/bin/zsh
# Pictures of every page of the Mac's window, in the ways people have it: scripts/look.sh FOLDER [WAY…] [-- OPTIONS FOR --tour]
# WAY: it-light en-dark en-narrow it-old (all four if none is given). Two at a time, two or three minutes for all. ./build.sh first.
cd "${0:A:h}/.."; [[ -n $1 && $1 != -* ]] || { echo "which folder?"; exit 2 }
F=${1:A}; shift; ways=(); while (( $# )) && [[ $1 != -- ]]; do ways+=$1; shift; done; shift 2>/dev/null
(( $#ways )) || ways=(it-light en-dark en-narrow it-old)
[[ -d SDRosetta.app ]] || { echo "no SDRosetta.app here: ONLY=arm64 ./build.sh"; exit 2 }
[[ -z $(find Sources/{ModeFinderApp,AppCore,ModeCore,CWCore} -type f -newer SDRosetta.app/Contents/MacOS/SDRosetta | head -1) ]] || { echo "sources newer than the app: ONLY=arm64 ./build.sh"; exit 2 }
one() {      # its own copy, so that it touches nobody's settings; always the same names, so one run at a time
  local w=$1 n=look${1//-/} d=$F/$1; shift; local id=local.modefinder.prova.$n cut=0 x=()
  case $w in it-light) L=it K=light;; en-dark) L=en K=dark;; en-narrow) L=en K=light x=(--width 820);; it-old) L=it K=dark x=(--old --width 820);; *) echo "$w: unknown way"; return 2;; esac
  rm -rf $d; mkdir -p $d/app; scripts/copy.sh open $n $d/app > /dev/null; pkill -f "SDRosetta $n.app/Contents/MacOS"; sleep 1
  defaults write $id language $L; defaults write $id appearance $K; defaults write $id AppleLanguages -array $L
  "$d/app/SDRosetta $n.app/Contents/MacOS/SDRosetta" --photos $d --tour $x "$@" > $d/said.txt 2>&1 & local p=$!
  for i in {1..${LIMIT:-240}}; do kill -0 $p 2>/dev/null || break; sleep 1; done; kill $p 2>/dev/null && { cut=1; echo "$w: stopped after ${LIMIT:-240} s, pictures are missing" }
  scripts/copy.sh close $n $d/app > /dev/null; rm -rf $d/app; local c=($d/*.png(N)) want=$(sed -n 's/^tour: \([0-9]*\) photos$/\1/p' $d/said.txt); echo "$w: $#c pictures of ${want:-?} in $d"
  (( ! cut && $#c == ${want:-0} )) || return 1; swift scripts/tabs.swift $d      # each settings picture shows its own tab (#13)
}
bad=0; for a b in $ways; do one $a "$@" & P=$!; [[ -z $b ]] || one $b "$@" || bad=1; wait $P || bad=1; done; exit $bad
