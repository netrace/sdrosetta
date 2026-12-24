#!/bin/zsh
# Compila "Mode Finder.app" in questa cartella. Bastano i Command Line Tools di Apple.
set -e
cd "${0:A:h}"
swift build -c release --product ModeFinderApp
BIN=$(swift build -c release --show-bin-path)
APP="Mode Finder.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ModeFinderApp" "$APP/Contents/MacOS/ModeFinder"
if [[ ! -f "$APP/Contents/Resources/icon.icns" ]]; then
  mkdir -p .build/icon2.iconset
  swift icon-modi.swift .build/icon2.iconset
  iconutil -c icns .build/icon2.iconset -o "$APP/Contents/Resources/icon.icns"
fi
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Mode Finder</string>
<key>CFBundleIdentifier</key><string>local.modefinder</string>
<key>CFBundleExecutable</key><string>ModeFinder</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.3</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>CFBundleLocalizations</key><array><string>it</string><string>en</string></array>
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
codesign --force --sign - "$APP"
echo "Fatto: $PWD/$APP"
