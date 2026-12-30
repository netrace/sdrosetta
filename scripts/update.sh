#!/bin/zsh
# Tries the Mac's updater: scripts/update.sh, after ONLY=arm64 ./build.sh. Old copy → DMG called 9.0 → closes → what is left. Also: skipped with silent off, changed file, second attempt
cd "${0:A:h}/.."; S=$(mktemp -d); mkdir -p $S/mu/feed; ID=local.modefinder.prova.agg; A="$S/mu/SDRosetta agg.app"; X="$A/Contents/MacOS/SDRosetta"
ver() { plutil -extract CFBundleShortVersionString raw "$A/Contents/Info.plist" }
export SDROSETTA_KEY=$HOME/.config/sdrosetta/release.key
fresh() { scripts/copy.sh open agg $S/mu >/dev/null; pkill -f "SDRosetta agg.app/Contents/MacOS"; sleep 1 }
fresh; D=$S/mu/dmg; rm -rf $D; mkdir $D; cp -R "$A" $D/SDRosetta.app; plutil -replace CFBundleShortVersionString -string 9.0 $D/SDRosetta.app/Contents/Info.plist; codesign --force -s - $D/SDRosetta.app 2>/dev/null
hdiutil create -quiet -ov -volname T -srcfolder $D -format UDZO $S/mu/feed/SDRosetta-9.0.dmg; swift scripts/sign.swift sign $S/mu/feed/SDRosetta-9.0.dmg
U=http://127.0.0.1:8124; echo "{\"tag_name\":\"v9.0\",\"assets\":[{\"name\":\"SDRosetta-9.0.dmg\",\"browser_download_url\":\"$U/SDRosetta-9.0.dmg\"},{\"name\":\"SDRosetta-9.0.dmg.sig\",\"browser_download_url\":\"$U/SDRosetta-9.0.dmg.sig\"}]}" > $S/mu/feed/latest
python3 -I -m http.server 8124 --bind 127.0.0.1 -d $S/mu/feed >$S/mu/web.txt 2>&1 & W=$!
go() { : > $S/mu/web.txt; "$X" --update-feed $U/latest & P=$!; sleep ${1:-14}; [[ -n $2 ]] && $=2; osascript -e "tell application id \"$ID\" to quit" 2>/dev/null || kill -TERM $P; for i in {1..20}; do kill -0 $P 2>/dev/null || break; sleep .5; done; kill -0 $P 2>/dev/null && { echo "still open"; kill $P }; sleep 1 }
defaults write $ID updateSilent -bool false; go 6; echo "off: $(ver), fetched $(grep -c 'dmg HTTP' $S/mu/web.txt)"
defaults delete $ID updateSilent; defaults delete $ID updateLast; go; echo "by itself: $(ver), fetched $(grep -c 'dmg HTTP' $S/mu/web.txt), tried $(defaults read $ID updateTried)"; codesign --verify --deep --strict "$A" && echo "whole"
fresh; defaults delete $ID updateLast 2>/dev/null; defaults delete $ID updateTried 2>/dev/null; printf 'x' | dd of=$S/mu/feed/SDRosetta-9.0.dmg bs=1 seek=5000 conv=notrunc 2>/dev/null; go; echo "changed file: $(ver), tried $(defaults read $ID updateTried 2>&1 | tail -1 | cut -c1-40)"
kill $W; scripts/copy.sh close agg $S/mu; rm -rf $S
