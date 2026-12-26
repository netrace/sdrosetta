#!/bin/zsh
# Fa SDRosetta-VERSIONE.dmg dall'app già compilata da build.sh: l'app, il collegamento ad Applicazioni, i crediti con le licenze
# e i sorgenti dell'ultimo commit, senza registrazioni: GPL e LGPL li vogliono insieme al programma.
set -e; cd "${0:A:h}"; A=SDRosetta.app
[[ -z $(git status --porcelain) ]] || { echo "ci sono modifiche senza commit: i sorgenti non corrisponderebbero all'app"; exit 1 }
codesign --verify --deep --strict $A
V=$(defaults read "$PWD/$A/Contents/Info" CFBundleShortVersionString); D=$(mktemp -d); O="$PWD/.build/SDRosetta-$V.dmg"
ditto $A $D/$A; cp CREDITI.md $D/Crediti.txt; cp LICENSE "$D/Licenza (GPL 3).txt"; cp Librerie/codec2/COPYING "$D/Licenza codec2 (LGPL 2.1).txt"
git archive --format=zip --prefix="SDRosetta-$V/" -o "$D/Sorgenti.zip" HEAD . ':(exclude)registrazioni-vere' ':(exclude)prove/voci'
if unzip -l "$D/Sorgenti.zip" | grep -iE '\.(wav|mp3|m4a|flac|aif)$'; then echo "registrazioni nei sorgenti: mi fermo"; exit 1; fi; ln -s /Applications $D/Applications
hdiutil create -quiet -ov -volname "SDRosetta $V" -srcfolder $D -fs HFS+ -format UDZO "$O"; rm -rf "$D"
hdiutil verify -quiet "$O"; echo "$O"; du -h "$O" | cut -f1; shasum -a 256 "$O"
