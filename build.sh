#!/bin/zsh
# Compila "SDRosetta.app" in questa cartella. Bastano i Command Line Tools di Apple.
set -e
cd "${0:A:h}"
nice swift build -j 4 -c release --product ModeFinderApp
BIN=$(swift build -c release --show-bin-path)
APP="SDRosetta.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ModeFinderApp" "$APP/Contents/MacOS/SDRosetta"
if [[ ! -f "$APP/Contents/Resources/icon.icns" ]]; then
  mkdir -p .build/icon2.iconset
  swift icon.swift .build/icon2.iconset
  iconutil -c icns .build/icon2.iconset -o "$APP/Contents/Resources/icon.icns"
fi
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>SDRosetta</string>
<key>CFBundleIdentifier</key><string>local.modefinder</string>
<key>CFBundleExecutable</key><string>SDRosetta</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.3.2</string>
<key>CFBundleVersion</key><string>13</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>CFBundleLocalizations</key><array><string>it</string><string>en</string></array>
<key>NSHumanReadableCopyright</key><string>© 2026 IU2VTP · GNU GPL 3 or later</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
<key>NSMicrophoneUsageDescription</key><string>Serve per ascoltare l'audio della radio e riconoscere i modi digitali.</string>
</dict></plist>
P
# macOS traduce da sé i suoi menu nelle lingue che trova qui; l'unico testo nostro è la richiesta del microfono
mkdir -p "$APP/Contents/Resources/it.lproj" "$APP/Contents/Resources/en.lproj"
echo '"NSMicrophoneUsageDescription" = "Serve per ascoltare l'\''audio della radio e riconoscere i modi digitali.";' > "$APP/Contents/Resources/it.lproj/InfoPlist.strings"
echo '"NSMicrophoneUsageDescription" = "Needed to listen to the radio audio and recognise digital modes.";' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
mkdir -p "$APP/Contents/Frameworks"; Librerie/codec2.sh; cp .build/libcodec2.dylib "$APP/Contents/Frameworks/"
cp Librerie/codec2/COPYING "$APP/Contents/Resources/codec2-LGPL-2.1.txt"; codesign --force --sign - "$APP/Contents/Frameworks/libcodec2.dylib"
rm -f "$APP"/Contents/Resources/{Crediti,Licenza}.txt; cp CREDITS.md "$APP/Contents/Resources/Credits.txt"; cp LICENSE "$APP/Contents/Resources/License.txt"      # le licenze vanno con ogni copia; .txt si apre ovunque
codesign --force --sign - "$APP"
echo "Fatto: $PWD/$APP"
