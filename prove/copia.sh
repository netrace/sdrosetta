#!/bin/zsh
# Copia di prova dell'app, separata da quella installata: prove/copia.sh apri NOME CARTELLA [url-kiwi kHz MODO] | chiudi NOME CARTELLA
set -e; cd "${0:A:h}/.."; N=$2; ID=local.modefinder.prova.$N; A="$3/Mode Finder $N.app"
[[ $N =~ '^[a-z0-9]+$' && -d $3 ]] || { echo "NOME solo lettere minuscole e cifre, CARTELLA esistente"; exit 1; }
pkill -f "Mode Finder $N.app/Contents/MacOS" || true; sleep 1; rm -rf "$A"
if [[ $1 == chiudi ]]; then defaults delete $ID 2>/dev/null || true; rm -rf "$HOME/Library/Application Support/Mode Finder Prova/$ID"; echo chiusa; exit; fi
cp -R "Mode Finder.app" "$A"; plutil -replace CFBundleIdentifier -string $ID "$A/Contents/Info.plist"; plutil -replace CFBundleName -string "Mode Finder $N" "$A/Contents/Info.plist"; codesign --force -s - "$A" 2>/dev/null
defaults write $ID monitor -bool false
if [[ -n $4 ]]; then defaults write $ID device kiwisdr; defaults write $ID kiwi -data $(printf '{"url":"%s","name":"Prova","kHz":%s,"mode":"%s","lo":200,"hi":3200}' $4 $5 ${6:-USB} | xxd -p | tr -d '\n'); fi
open -n "$A"; sleep 3; echo "aperta: $ID"
