#!/bin/zsh
# Publishes what is in the last commit: scripts/release.sh NOTES.md      (version and build already raised in build.sh, everything committed)
# Then downloads it again and checks hash, signature, code signature and that no recording has slipped in.
set -e; cd "${0:A:h}/.."; [[ -f $1 && -z $(git status --porcelain) ]] || { echo "notes file missing, or something not committed"; exit 1; }
V=$(sed -n 's/.*CFBundleShortVersionString<\/key><string>\([^<]*\).*/\1/p' build.sh); R=netrace/sdrosetta; F=.build/SDRosetta-$V.dmg; N=$(mktemp)
{ cat $1; echo; gh release view -R $R --json body -q .body | sed -n '/^By IU2VTP/,$p'; } > $N
./build.sh > /dev/null 2>&1; [[ $(defaults read "$PWD/SDRosetta.app/Contents/Info" CFBundleShortVersionString) == $V ]]
for f in MacOS/SDRosetta Helpers/rtl_433 Frameworks/{libcodec2,libmbe,librtlsdr}.dylib; do A=$(lipo -archs SDRosetta.app/Contents/$f); [[ $A == *arm64* && $A == *x86_64* ]] || { echo "$f is not for both kinds of Mac"; exit 1; }; done
./dmg.sh > /dev/null; scripts/publish.sh 2>&1 | tail -1
gh release create v$V $F $F.sig -R $R --target $(gh api repos/$R/commits/main -q .sha) --title "SDRosetta $V" --notes-file $N --latest
D=$(mktemp -d); gh release download v$V -R $R -D $D; cmp $D/SDRosetta-$V.dmg $F && echo "same file"
swift scripts/sign.swift check $D/SDRosetta-$V.dmg $(grep -rhoE '"[A-Za-z0-9+/]{43}="' Sources/ModeFinderApp/Updater.swift | tr -d '"')
M=$(hdiutil attach -nobrowse -readonly $D/SDRosetta-$V.dmg 2>/dev/null | grep -o '/Volumes/.*'); codesign --verify --deep --strict "$M/SDRosetta.app" && echo "codesign ok"
echo "recordings in the sources: $(unzip -l "$M/Sources.zip" | grep -ciE '\.(wav|mp3|cu8|flac)$')"; hdiutil detach "$M" > /dev/null 2>&1
echo "recordings on GitHub: $(gh api "repos/$R/git/trees/main?recursive=1" -q '.tree[].path' | grep -ciE '\.(wav|mp3|cu8|flac)$')"
echo "latest: $(gh api repos/$R/releases/latest -q .tag_name)"; rm -r $D $N
