#!/bin/zsh
# Publishes the Windows installer made by GitHub: scripts/winrelease.sh NOTES.md      (version raised in windows/SDRosetta/SDRosetta.csproj, everything committed on `windows`, pushed, and merged into `main`)
# It takes the installer of the last run of the branch, signs it here (the key never leaves this Mac), publishes and checks what was published.
set -e; cd "${0:A:h}/.."; [[ -f $1 && -z $(git status --porcelain) ]] || { echo "notes file missing, or something not committed"; exit 1; }
R=netrace/sdrosetta; V=$(sed -n 's/.*<Version>\(.*\)<.*/\1/p' windows/SDRosetta/SDRosetta.csproj); F=SDRosetta-$V-Windows.exe; D=$(mktemp -d); K=$(grep -oE 'Key = "[A-Za-z0-9+/]{43}="' windows/SDRosetta/Updater.cs | cut -d'"' -f2)
[[ $(git rev-parse main:windows main:Sources) == $(git rev-parse windows:windows windows:Sources) ]] || { echo "main and windows differ"; exit 1; }
X=($(gh run list -R $R --workflow windows.yml --branch windows -L 1 --json databaseId,conclusion,headSha -q '.[0]|"\(.databaseId) \(.conclusion) \(.headSha)"')); [[ $X[2] == success ]] || { echo "the last run is not finished or failed"; exit 1; }
[[ $X[3] == $(gh api repos/$R/commits/windows -q .sha) ]] || { echo "the last run is not of the last commit"; exit 1; }
[[ $(gh api repos/$R/commits/$X[3] -q .commit.message | head -1) == $(git log -1 --format=%s windows --) ]] || { echo "the last commit has not been pushed"; exit 1; }
gh run download $X[1] -R $R -n installer -D $D; swift scripts/sign.swift sign $D/$F; swift scripts/sign.swift check $D/$F $K
gh release create windows-$V $D/$F $D/$F.sig -R $R --target $(gh api repos/$R/commits/main -q .sha) --title "SDRosetta $V for Windows (trial)" --notes-file $1 --prerelease --latest=false
mkdir $D/again; gh release download windows-$V -R $R -D $D/again; cmp $D/$F $D/again/$F && swift scripts/sign.swift check $D/again/$F $K; echo "latest for the Mac: $(gh api repos/$R/releases/latest -q .tag_name)"; rm -r $D
