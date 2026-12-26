#!/bin/zsh
# Makes SDRosetta-VERSION.dmg from the app already built by build.sh: the app, the link to Applications, the credits with the licences
# and the sources of the last commit, without recordings: GPL and LGPL want them together with the program.
set -e; cd "${0:A:h}"; A=SDRosetta.app
[[ -z $(git status --porcelain) ]] || { echo "ci sono modifiche senza commit: i sorgenti non corrisponderebbero all'app"; exit 1 }
codesign --verify --deep --strict $A
V=$(defaults read "$PWD/$A/Contents/Info" CFBundleShortVersionString); D=$(mktemp -d); O="$PWD/.build/SDRosetta-$V.dmg"
ditto $A $D/$A; cp CREDITS.md $D/Credits.txt; cp LICENSE "$D/License (GPL 3).txt"; cp Librerie/codec2/COPYING "$D/codec2 license (LGPL 2.1).txt"
git archive --format=zip --prefix="SDRosetta-$V/" -o "$D/Sources.zip" HEAD . ':(exclude)registrazioni-vere' ':(exclude)prove/voci'
if unzip -l "$D/Sources.zip" | grep -iE '\.(wav|mp3|m4a|flac|aif)$'; then echo "registrazioni nei sorgenti: mi fermo"; exit 1; fi; ln -s /Applications $D/Applications
hdiutil create -quiet -ov -volname "SDRosetta $V" -srcfolder $D -fs HFS+ -format UDZO "$O"; rm -rf "$D"
hdiutil verify -quiet "$O"; echo "$O"; du -h "$O" | cut -f1; shasum -a 256 "$O"
