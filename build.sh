#!/bin/zsh
# Compila "CW Decoder.app" in questa cartella. Bastano i Command Line Tools di Apple.
set -e
cd "${0:A:h}"
swift build -c release --product CWDecoderApp
BIN=$(swift build -c release --show-bin-path)
APP="CW Decoder.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/CWDecoderApp" "$APP/Contents/MacOS/CWDecoder"
if [[ ! -f "$APP/Contents/Resources/icon.icns" ]]; then
  mkdir -p .build/icon.iconset
  swift icon.swift .build/icon.iconset
  iconutil -c icns .build/icon.iconset -o "$APP/Contents/Resources/icon.icns"
fi
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>CW Decoder</string>
<key>CFBundleIdentifier</key><string>local.cwdecoder</string>
<key>CFBundleExecutable</key><string>CWDecoder</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Serve per ascoltare l'audio della radio e decodificare il CW.</string>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "Fatto: $PWD/$APP"
