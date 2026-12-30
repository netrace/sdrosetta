#!/bin/zsh
# One use of the app by a simulated user: scripts/visit.sh NAME FOLDER OPTIONS…    (options of Photos.swift, without --photos: see CLAUDE.md)
# A test copy with its own preferences, no sound, at most LIMIT seconds (default 330); the pictures and what it printed (said.txt) stay in FOLDER.
set -e; cd "${0:A:h}/.."; N=$1; F=${2:A}; shift 2; mkdir -p $F $F/app; [[ -d SDRosetta.app ]] || { echo "no SDRosetta.app here: ./build.sh first"; exit 1; }
scripts/copy.sh open $N $F/app > /dev/null; pkill -f "SDRosetta $N.app/Contents/MacOS" || true; sleep 1
"$F/app/SDRosetta $N.app/Contents/MacOS/SDRosetta" --photos $F "$@" > $F/said.txt 2>&1 & P=$!
for i in {1..${LIMIT:-330}}; do kill -0 $P 2>/dev/null || break; sleep 1; done; kill -0 $P 2>/dev/null && { echo "stopped after ${LIMIT:-330} s"; kill $P }
scripts/copy.sh close $N $F/app > /dev/null; rm -rf $F/app; command ls $F; tail -40 $F/said.txt
