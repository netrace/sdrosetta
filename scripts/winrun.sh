#!/bin/zsh
# The last Windows run on GitHub: scripts/winrun.sh FOLDER. Waits for its end (run it in the background), says which jobs failed and why,
# and leaves the photographs in FOLDER. It only reads. Exit 0 passed, 1 failed, 2 not known.
cd "${0:A:h}/.."; R=netrace/sdrosetta; [[ -n $1 ]] || { echo "which folder?"; exit 2 }; F=${1:A}; mkdir -p $F
I=$(gh run list -R $R --workflow windows.yml --branch main -L 1 --json databaseId -q '.[0].databaseId'); [[ -n $I ]] || { echo "no run found"; exit 2 }
S=$(gh api repos/$R/commits/$(gh run view $I -R $R --json headSha -q .headSha) -q '.commit.message | split("\n")[0]'); echo "run $I: $S"
# GitHub's commits have other numbers than ours: the title (whole, from the commit: the run's own is cut short) says which one it is
C=$(git log main -n 200 --format='%H %s' | while read -r h s; do [[ $s == "$S" ]] && { echo $h; break }; done)
if [[ -z $C ]]; then echo "its commit is not found here: check by hand that it is yours"
else L=$(git log $C..main --format=%s -- Sources ':!Sources/ModeFinderApp' Package.swift Libraries windows scripts/engine.py .github); [[ -z $L ]] || { echo "NOT covered by this run, pushed or committed later:"; echo $L }; fi
for i in {1..${LIMIT:-90}}; do X=$(gh run view $I -R $R --json status,conclusion -q '.status+" "+.conclusion'); [[ $X == completed* ]] && break; sleep 30; done
[[ $X == completed* ]] || { echo "still going: $X"; exit 2 }
echo $X; gh run view $I -R $R --json jobs -q '.jobs[] | select(.conclusion != "success") | .conclusion+"  "+.name'
[[ $X == *success ]] || gh run view $I -R $R --log-failed 2>/dev/null | cut -f1,3- | cut -c1-240 | grep -iE 'error|exit|missing|SBAGLIATO|FALSI|fail' | tail -40
for n in photos photos-voice photos-installed scales; do rm -rf $F/$n; gh run download $I -R $R -n $n -D $F/$n 2>/dev/null && echo "$n: $(find $F/$n -name '*.png' | wc -l | tr -d ' ') pictures" || echo "$n: none"; done
[[ $X == *success ]]
