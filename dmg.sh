#!/bin/zsh
# Makes SDRosetta-VERSION.dmg from the app already built by build.sh: the app, the link to Applications, the credits with the licences
# and the sources of the last commit, without recordings: GPL and LGPL want them together with the program.
set -e; cd "${0:A:h}"; A=SDRosetta.app
[[ -z $(git status --porcelain) ]] || { echo "there are uncommitted changes: the sources would not match the app"; exit 1 }
codesign --verify --deep --strict $A
V=$(defaults read "$PWD/$A/Contents/Info" CFBundleShortVersionString); D=$(mktemp -d); O="$PWD/.build/SDRosetta-$V.dmg"
ditto $A $D/$A; cp CREDITS.md $D/Credits.txt; cp LICENSE "$D/License (GPL 3).txt"; cp Libraries/codec2/COPYING "$D/codec2 license (LGPL 2.1).txt"; cp Libraries/mbelib/COPYRIGHT "$D/mbelib license (ISC).txt"; cp Libraries/libusb/COPYING "$D/libusb license (LGPL 2.1).txt"; cp Libraries/rtl_433/COPYING "$D/rtl_433 and rtl-sdr license (GPL 2).txt"
git archive --format=zip --prefix="SDRosetta-$V/" -o "$D/Sources.zip" HEAD . ':(exclude)recordings' ':(exclude)scripts/voices'
if unzip -l "$D/Sources.zip" | grep -iE '\.(wav|mp3|m4a|flac|aif)$'; then echo "recordings in the sources: stopping"; exit 1; fi; ln -s /Applications $D/Applications
hdiutil create -quiet -ov -volname "SDRosetta $V" -srcfolder $D -fs HFS+ -format UDZO "$O"; rm -rf "$D"
hdiutil verify -quiet "$O"
# without this signature the built-in updater refuses the file: both go into the release. The key is only on the author's Mac
if [[ -f ${SDROSETTA_KEY:-~/.config/sdrosetta/release.key} ]]; then swift scripts/sign.swift sign "$O"; swift scripts/sign.swift check "$O" "$(sed -n 's/.*publicKey = "\(.*\)"/\1/p' Sources/ModeFinderApp/Updater.swift)"
else rm -f "$O.sig"; echo "no signing key: this DMG cannot be used by the updater"; fi
echo "$O"; du -h "$O" | cut -f1; shasum -a 256 "$O"
