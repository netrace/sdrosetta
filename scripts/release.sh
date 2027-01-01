#!/bin/zsh
# Publishes one version for Mac and Windows: scripts/release.sh NOTES.md
# Before: version raised in build.sh (with the build) and in windows/SDRosetta/SDRosetta.csproj, everything committed, scripts/publish.sh, and the Windows run on GitHub finished well.
# The Windows installer is the one made by that run; both are signed here (the key never leaves this Mac), then downloaded again and checked.
set -e; cd "${0:A:h}/.."; [[ -f $1 && -z $(git status --porcelain) && $(git branch --show-current) == main ]] || { echo "notes file missing, something not committed, or not on main"; exit 1; }
V=$(sed -n 's/.*CFBundleShortVersionString<\/key><string>\([^<]*\).*/\1/p' build.sh); R=netrace/sdrosetta; F=.build/SDRosetta-$V.dmg; N=$(mktemp); D=$(mktemp -d); E=$D/SDRosetta-$V-Windows.exe
K=$(grep -rhoE '"[A-Za-z0-9+/]{43}="' Sources/ModeFinderApp/Updater.swift | tr -d '"')
[[ $(sed -n 's/.*<Version>\(.*\)<.*/\1/p' windows/SDRosetta/SDRosetta.csproj) == $V ]] || { echo "Mac and Windows have different versions"; exit 1; }
grep -qF "\"$K\"" windows/SDRosetta/Updater.cs || { echo "Mac and Windows have different keys"; exit 1; }
# the installer must come from these very sources, whatever was committed later about the rest
X=($(gh run list -R $R --workflow windows.yml --branch main -L 1 --json databaseId,conclusion,headSha -q '.[0]|"\(.databaseId) \(.conclusion) \(.headSha)"')); [[ $X[2] == success ]] || { echo "the last Windows run is not finished or failed"; exit 1; }
for p in windows Libraries Package.swift Sources/{AppCore,CSystem,CVectors,CWCore,ModeCore,Observing,SpotCore,Vectors,engine}; do
  [[ $(git rev-parse HEAD:$p) == $(gh api "repos/$R/git/trees/$X[3]?recursive=1" -q ".tree[]|select(.path==\"$p\").sha") ]] || { echo "the last Windows run was made with another $p"; exit 1; }
done
gh run download $X[1] -R $R -n installer -D $D; swift scripts/sign.swift sign $E; swift scripts/sign.swift check $E $K
# the closing part (installing) is taken from the last release, unless the notes have it
{ cat $1; grep -q '^By IU2VTP' $1 || { echo; gh release view -R $R --json body -q .body | sed -n '/^By IU2VTP/,$p'; }; } > $N
./build.sh > /dev/null 2>&1; [[ $(defaults read "$PWD/SDRosetta.app/Contents/Info" CFBundleShortVersionString) == $V ]]
for f in MacOS/SDRosetta Helpers/rtl_433 Frameworks/{libcodec2,libmbe,librtlsdr}.dylib; do A=$(lipo -archs SDRosetta.app/Contents/$f); [[ $A == *arm64* && $A == *x86_64* ]] || { echo "$f is not for both kinds of Mac"; exit 1; }; done
./dmg.sh > /dev/null; scripts/publish.sh 2>&1 | tail -1
# the same two files under a name that never changes, for the links of a site or a post: releases/latest/download/NAME (#17, asked for by IU2VTP). The updaters look only for those with the number
S=($D/SDRosetta.dmg $D/SDRosetta-Windows.exe); cp $F $S[1]; cp $E $S[2]
# first a draft, which nobody sees: a file that does not go up is tried again (4.2 stopped here, 01/01/2027: "upload timed out"), and only the whole version is shown
gh release create v$V -R $R --draft --target $(gh api repos/$R/commits/main -q .sha) --title "SDRosetta $V" --notes-file $N
for f in $F $F.sig $E $E.sig $S; do
  for i in {1..6}; do gh release upload v$V $f -R $R --clobber && break; [[ $i != 6 ]] || { echo "${f:t} does not go up: the draft is removed, nothing was published"; gh release delete v$V -R $R --yes; exit 1; }; sleep 15; done
done
gh release edit v$V -R $R --draft=false --latest
# each check on its own, never `check && next`: zsh does not stop for what fails on the left of && (found by the marketing checker, 01/01/2027)
mkdir $D/again; gh release download v$V -R $R -D $D/again; for f in $F $E; do cmp $D/again/${f:t} $f; swift scripts/sign.swift check $D/again/${f:t} $K; done
cmp $D/again/SDRosetta.dmg $F; cmp $D/again/SDRosetta-Windows.exe $E
# the address people use may take a while to follow the new version: that is said, but takes back no good version
for k in 1 2; do
  for i in {1..10}; do curl -fsSL --max-time 200 -o $D/fixed https://github.com/$R/releases/latest/download/${S[k]:t} && cmp -s $D/fixed $S[k] && { echo "${S[k]:t}: fixed address ok"; break; }; [[ $i != 10 ]] || echo "TO LOOK AT: the fixed address of ${S[k]:t} does not give version $V yet"; sleep 10; done
done
M=$(hdiutil attach -nobrowse -readonly $D/again/SDRosetta-$V.dmg 2>/dev/null | grep -o '/Volumes/.*'); codesign --verify --deep --strict "$M/SDRosetta.app"; echo "codesign ok"
L=$(unzip -l "$M/Sources.zip"); echo "recordings in the sources: $(echo $L | grep -ciE '\.(wav|mp3|cu8|flac)$')"; hdiutil detach "$M" > /dev/null 2>&1
L=$(gh api "repos/$R/git/trees/main?recursive=1" -q '.tree[].path'); echo "recordings on GitHub: $(echo $L | grep -ciE '\.(wav|mp3|cu8|flac)$')"
echo "latest: $(gh api repos/$R/releases/latest -q .tag_name)"; rm -r $D $N
