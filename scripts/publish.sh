#!/bin/zsh
# Pushes `main` to GitHub (netrace/sdrosetta) without the recordings, removed from the history too.
# The last two names are the ones the folders had until 28/12/2026: they must stay here, because the history still holds them.
# Works on a copy: the local repository does not change. The filter always gives the same commits, so each push continues the previous one.
set -e; cd "${0:A:h}/.."; T=$(mktemp -d)
git clone -q --single-branch --no-tags --branch main "file://$PWD" $T/r; cd $T/r; git remote remove origin
FILTER_BRANCH_SQUELCH_WARNING=1 git filter-branch --index-filter 'git rm -r -q --cached --ignore-unmatch -- recordings scripts/voices registrazioni-vere prove/voci' -- main > /dev/null
git update-ref -d refs/original/refs/heads/main; git reflog expire --expire=now --all; git gc -q --prune=now
# no audio in any commit, otherwise stop
if git rev-list --objects --all | grep -iE '\.(wav|mp3|m4a|flac|aif)$|^[0-9a-f]+ (recordings|scripts/voices|registrazioni-vere|prove/voci)(/|$)'; then echo "recordings still present: not pushing"; exit 1; fi
echo "commit $(git rev-list --count main), $(du -sh .git | cut -f1)"
[[ $1 == --dry-run ]] && { echo $T/r; exit }
git push https://github.com/netrace/sdrosetta.git main:main; rm -rf "$T"
