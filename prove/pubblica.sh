#!/bin/zsh
# Carica `main` su GitHub (netrace/sdrosetta) senza le registrazioni, tolte anche dalla storia.
# Lavora su una copia: il repository locale non cambia. Il filtro dà sempre gli stessi commit, quindi ogni invio prosegue il precedente.
set -e; cd "${0:A:h}/.."; T=$(mktemp -d)
git clone -q --single-branch --no-tags --branch main "file://$PWD" $T/r; cd $T/r; git remote remove origin
FILTER_BRANCH_SQUELCH_WARNING=1 git filter-branch --index-filter 'git rm -r -q --cached --ignore-unmatch -- registrazioni-vere prove/voci' -- main > /dev/null
git update-ref -d refs/original/refs/heads/main; git reflog expire --expire=now --all; git gc -q --prune=now
# niente audio in nessun commit, altrimenti ci si ferma
if git rev-list --objects --all | grep -iE '\.(wav|mp3|m4a|flac|aif)$|registrazioni-vere/|prove/voci/'; then echo "restano registrazioni: non invio"; exit 1; fi
echo "commit $(git rev-list --count main), $(du -sh .git | cut -f1)"
[[ $1 == --prova ]] && { echo $T/r; exit }
git push https://github.com/netrace/sdrosetta.git main:main; rm -rf "$T"
