#!/bin/zsh
# Fa SDRosetta-VERSIONE.dmg dall'app già compilata da build.sh: l'app, il collegamento ad Applicazioni e i crediti con le licenze.
set -e; cd "${0:A:h}"; A=SDRosetta.app
codesign --verify --deep --strict $A
V=$(defaults read "$PWD/$A/Contents/Info" CFBundleShortVersionString); D=$(mktemp -d); O="$PWD/.build/SDRosetta-$V.dmg"
ditto $A $D/$A; cp CREDITI.md $D/Crediti.txt; cp Librerie/codec2/COPYING "$D/Licenza codec2 (LGPL 2.1).txt"; ln -s /Applications $D/Applications
hdiutil create -quiet -ov -volname "SDRosetta $V" -srcfolder $D -fs HFS+ -format UDZO "$O"; rm -rf "$D"
hdiutil verify -quiet "$O"; echo "$O"; du -h "$O" | cut -f1; shasum -a 256 "$O"
