#!/bin/zsh
# Lets a version out by itself, Mac and Windows together: scripts/ship.sh NOTES.md. Asked for by IU2VTP on 30/12/2026: the team publishes without waiting.
# Installed copies update themselves, so everything is checked here and not left to whoever runs it. When something is missing it stops, and nothing has been published.
#   --try NOTES.md     the same checks on this Mac, without raising the version, pushing or publishing
#   --withdraw X.Y     takes a bad version back: it becomes a draft, nobody is offered it any more, and the one before is the latest again
setopt pipefail; cd "${0:A:h}/.."; R=netrace/sdrosetta; TRY=; [[ $1 == --try ]] && { TRY=1; shift }
stop() { echo "NOT PUBLISHED: $1"; exit 1 }
if [[ $1 == --withdraw ]]; then
  [[ $2 =~ '^[0-9]+\.[0-9]+$' ]] || { echo "which version?"; exit 1 }
  gh release edit v$2 -R $R --draft=true > /dev/null && echo "withdrawn v$2; latest: $(gh api repos/$R/releases/latest -q .tag_name)"; exit
fi
[[ -f $1 ]] || stop "notes file missing"; N=${1:A}
[[ -z $(git status --porcelain) && $(git branch --show-current) == main ]] || stop "something not committed, or not on main"
python3 -I scripts/board.py release $N || [[ -n $TRY ]] || exit 1
V=$(sed -n 's/.*CFBundleShortVersionString<\/key><string>\([^<]*\).*/\1/p' build.sh); B=$(sed -n 's/.*CFBundleVersion<\/key><string>\([0-9]*\).*/\1/p' build.sh)
if [[ -z $TRY ]]; then
  # only the second number goes up: the first one is IU2VTP's. A version raised earlier and never published is used again
  if gh release view v$V -R $R > /dev/null 2>&1; then
    W=${V%.*}.$(( ${V#*.} + 1 )); sed -i '' "s|ShortVersionString</key><string>$V<|ShortVersionString</key><string>$W<|; s|CFBundleVersion</key><string>$B<|CFBundleVersion</key><string>$((B + 1))<|" build.sh; sed -i '' "s|<Version>$V<|<Version>$W<|" windows/SDRosetta/SDRosetta.csproj
    [[ $(git diff --numstat | awk '{n += $1} END {print n}') == 3 ]] || { git checkout -q build.sh windows/SDRosetta/SDRosetta.csproj; stop "the version could not be raised" }
    V=$W; git commit -qam "Version $V

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" || stop "commit"
  fi
  grep -qF "SDRosetta-$V.dmg" $N && grep -qF "SDRosetta-$V-Windows.exe" $N && grep -qF "...v$V" $N || stop "the notes are not of version $V"      # the raised version is used next time
  scripts/publish.sh > /dev/null 2>&1 || stop "scripts/publish.sh"
fi
# what the checks look at: if all of them passed on these very files and only the sending failed, they are not made again (said by IU2VTP, 01/01/2027)
OK=.build/checked; SEEN="$V $(git ls-files -s Sources Libraries windows Package.swift build.sh mb.sh dmg.sh .github scripts recordings ':!scripts/ship.sh' ':!scripts/release.sh' ':!scripts/board.py' | shasum -a 256 | cut -c1-64) $(cat recordings/*.wav recordings/expected.txt | shasum -a 256 | cut -c1-64)"
T=$(mktemp -d)
if [[ -z $TRY && -f $OK && $(cat $OK) == $SEEN ]]; then echo "version $V: all checks already passed on these very files ($(date -r $OK '+%d/%m %H:%M'))"; else
echo "version $V: checks begin $(date +%H:%M)"
# this Mac and GitHub's Windows at the same time
( ./mb.sh > $T/mb && scripts/all.sh > $T/all 2>&1; echo $? > $T/all.end; ONLY=arm64 ./build.sh > /dev/null 2>&1 && scripts/update.sh > $T/update 2>&1 ) & MAC=$!
if [[ -z $TRY ]]; then
  H=$(gh api repos/$R/commits/main -q .sha); Q() { gh run list -R $R --workflow windows.yml --branch main -L 5 --json headSha,status,conclusion -q ".[]|select(.headSha==\"$H\")|.status+\" \"+.conclusion" | head -1 }
  for i in {1..80}; do W=$(Q); [[ $W == completed* ]] && break; sleep 60; done
fi
wait $MAC; cat $T/all $T/update 2>/dev/null
[[ $(cat $T/all.end 2>/dev/null) == 0 ]] || stop "scripts/all.sh failed"
grep -q '^recordings: as expected' $T/all && grep -q '^callsign list: as in the texts' $T/all || stop "recordings or callsign list"
for l in "areas of unknown signals: none" "steady signals: none" "each mode alone "{1,2,3}"/3: no unknown"; do grep -qF "$l" $T/all || stop "false unknown signals (#29): $l… is missing"; done
C=($(sed -n 's/^clean traps \([0-9]*\) of \([0-9]*\).*/\1 \2/p' $T/all)); [[ -n $C[1] && $C[1] == $C[2] && $C[1] -ge 23 ]] || stop "false alarms"
# the table of generated signals: nothing that was recognised in scripts/table.txt may be missed now
grep -q '^TOTALE' $T/all || stop "the table of generated signals is missing"; grep '/1 ' $T/all > $T/table
python3 -I scripts/table.py scripts/table.txt $T/table || stop "signals that were recognised and no longer are"
grep -q '^off: .*fetched 0' $T/update && grep -q '^by itself: 9.0' $T/update && grep -q '^whole' $T/update && grep -q "^changed file: $V," $T/update || stop "the update of an installed copy (scripts/update.sh)"
[[ -n $TRY ]] && { echo "all checks passed; nothing published"; exit }
[[ $W == "completed success" ]] || stop "the Windows run: ${W:-never started}"
echo $SEEN > $OK; fi      # the Windows run is looked at again by release.sh, which takes the installer from it
[[ -z $(git status --porcelain) ]] || stop "something changed meanwhile"
{ cat $N; echo; echo "_Prepared, tested and published by the project's team of AI agents, without a person checking this version first. Something wrong? [Tell us](https://github.com/$R/issues)._" } > $T/notes
scripts/release.sh $T/notes > $T/out 2>&1; E=$?; cat $T/out
if [[ $E != 0 ]] || ! grep -q '^codesign ok' $T/out || ! grep -q "^latest: v$V$" $T/out || [[ $(grep -c '^recordings .*: 0$' $T/out) != 2 ]]; then
  gh release view v$V -R $R > /dev/null 2>&1 && $0 --withdraw $V; stop "scripts/release.sh"
fi
# the version is out whatever happens here: the milestone and the words on its tickets can be done again
python3 -I scripts/board.py shipped $V || echo "published, but its tickets do not say so: python3 -I scripts/board.py shipped $V"
rm -r $T; echo "PUBLISHED $V"
