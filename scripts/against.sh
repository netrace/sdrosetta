#!/bin/zsh
# The same trial on `main` and here: scripts/against.sh OPTIONS OF MODEBENCH…    From a ticket's worktree, both already built (./mb.sh).
# Prints what is equal in one word, otherwise the two outputs line by line ("<" main, ">" here). Exit 0 equal, 1 different, 2 could not try.
cd "${0:A:h}/.."; B=.build/release/modebench; M=$(git worktree list --porcelain | head -1 | cut -c10-)
[[ ${M:A} != ${PWD:A} ]] || { echo "this is the main folder: go to the worktree of the ticket"; exit 2 }
(( $# )) || { echo "which trial? for example --only MT63 --seeds 5"; exit 2 }
for d in "$M" "$PWD"; do
  [[ -x $d/$B ]] || { echo "not built: ./mb.sh in $d"; exit 2 }
  [[ -z $(find $d/Sources/{CWCore,ModeCore,Vectors,CVectors,CSystem,modebench} -type f -newer $d/$B 2>/dev/null | head -1) ]] || { echo "sources newer than the bench: ./mb.sh in $d"; exit 2 }
done
[[ $(git -C "$M" rev-parse main) == $(git merge-base main HEAD) ]] || echo "note: main has gone on since this branch: merge it, or part of the difference is not yours"
T=$(mktemp -d); "$M/$B" "$@" > $T/main 2>&1 & P=$!; $B "$@" > $T/here 2>&1; H=$?; wait $P; W=$?
# the time taken is never the same
for f in main here; do sed -E '/s di audio in/d' $T/$f > $T/$f.txt; done
echo "main: exit $W, $(wc -l < $T/main.txt | tr -d ' ') lines   here: exit $H, $(wc -l < $T/here.txt | tr -d ' ') lines"
[[ -s $T/main.txt || -s $T/here.txt ]] || { echo "no output: is the option right?"; rm -r $T; exit 2 }
if diff $T/main.txt $T/here.txt > $T/diff && [[ $W == $H ]]; then echo EQUAL; tail -${LINES_SHOWN:-12} $T/here.txt; rm -r $T; exit 0; fi
echo DIFFERENT; head -${LINES_SHOWN:-80} $T/diff; rm -r $T; exit 1
