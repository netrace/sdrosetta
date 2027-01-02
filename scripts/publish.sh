#!/bin/zsh
# Pushes `main` (or, with --branch NAME, that branch) to GitHub (netrace/sdrosetta) without the recordings, removed from the history too.
# The last two names are the ones the folders had until 28/12/2026: they must stay here, because the history still holds them.
# Works on a copy: the local repository does not change. The filter always gives the same commits, so each push continues the previous one.
set -e; cd "${0:A:h}/.."; zmodload zsh/system; mkdir -p .build; : >> .build/publish.lock; zsystem flock -t 300 .build/publish.lock || { echo "another publication is at work: not pushing"; exit 1 }      # two rounds may be at work: one copy and push at a time, or the second is refused by GitHub
T=$(mktemp -d); W=main; [[ $1 == --branch ]] && { W=$2; shift 2 }
git clone -q --single-branch --no-tags --branch $W "file://$PWD" $T/r; cd $T/r; git remote remove origin
FILTER_BRANCH_SQUELCH_WARNING=1 git filter-branch --index-filter 'git rm -r -q --cached --ignore-unmatch -- recordings scripts/voices registrazioni-vere prove/voci' -- $W > /dev/null
git update-ref -d refs/original/refs/heads/$W; git reflog expire --expire=now --all; git gc -q --prune=now
# no script that does not even start (COE 002)
for f in scripts/*.py; do [[ $W != main ]] || python3 -I -c 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())' $f || { echo "$f is broken: not pushing"; exit 1 }; done
for f in *.sh scripts/*.sh; do [[ $W != main || $(head -1 $f) != *zsh* ]] || zsh -n $f || { echo "$f is broken: not pushing"; exit 1 }; done
# no audio in any commit, otherwise stop
if git rev-list --objects --all | grep -iE '\.(wav|mp3|m4a|flac|aif)$|^[0-9a-f]+ (recordings|scripts/voices|registrazioni-vere|prove/voci)(/|$)'; then echo "recordings still present: not pushing"; exit 1; fi
echo "commit $(git rev-list --count $W), $(du -sh .git | cut -f1)"
[[ $1 == --dry-run ]] && { echo $T/r; exit }
git push https://github.com/netrace/sdrosetta.git $W:$W; rm -rf "$T"
