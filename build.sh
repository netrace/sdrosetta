#!/bin/zsh
# Builds "SDRosetta.app" in this folder, for Apple silicon and Intel together. Apple's Command Line Tools are enough.
# ONLY=arm64 ./build.sh (or x86_64) builds for one kind of Mac: quicker while working, never for a release.
set -e
cd "${0:A:h}"
SLICES=()
for a in ${=ONLY:-arm64 x86_64}; do
  F=(-c release --triple $a-apple-macosx12.0); [[ $a == x86_64 ]] && F+=(--scratch-path .build/intel)
  nice swift build -j 4 $F --product ModeFinderApp
  SLICES+=("$(swift build $F --show-bin-path)/ModeFinderApp")
done
APP="SDRosetta.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create $SLICES -output "$APP/Contents/MacOS/SDRosetta"
if [[ ! -f "$APP/Contents/Resources/icon.icns" || icon.png -nt "$APP/Contents/Resources/icon.icns" || icon.swift -nt "$APP/Contents/Resources/icon.icns" ]]; then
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
<key>CFBundleShortVersionString</key><string>4.1</string>
<key>CFBundleVersion</key><string>34</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>CFBundleLocalizations</key><array><string>it</string><string>en</string></array>
<key>NSHumanReadableCopyright</key><string>© 2026 IU2VTP · GNU GPL 3 or later</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoads</key><true/></dict>
<key>NSMicrophoneUsageDescription</key><string>Serve per ascoltare l'audio della radio e riconoscere i modi digitali.</string>
</dict></plist>
P
# macOS translates its own menus into the languages it finds here; our only text is the microphone request
mkdir -p "$APP/Contents/Resources/it.lproj" "$APP/Contents/Resources/en.lproj"
echo '"NSMicrophoneUsageDescription" = "Serve per ascoltare l'\''audio della radio e riconoscere i modi digitali.";' > "$APP/Contents/Resources/it.lproj/InfoPlist.strings"
echo '"NSMicrophoneUsageDescription" = "Needed to listen to the radio audio and recognise digital modes.";' > "$APP/Contents/Resources/en.lproj/InfoPlist.strings"
mkdir -p "$APP/Contents/Frameworks"; Libraries/codec2.sh; Libraries/radio.sh; mkdir -p "$APP/Contents/Helpers"; cp .build/librtlsdr.dylib .build/libmbe.dylib "$APP/Contents/Frameworks/"; cp Libraries/mbelib/COPYRIGHT "$APP/Contents/Resources/mbelib-ISC.txt"; cp .build/rtl_433 "$APP/Contents/Helpers/"; cp .build/libcodec2.dylib "$APP/Contents/Frameworks/"
cp Libraries/codec2/COPYING "$APP/Contents/Resources/codec2-LGPL-2.1.txt"; cp Libraries/rtlsdr/COPYING "$APP/Contents/Resources/rtl-sdr-GPL-2.txt"; cp Libraries/libusb/COPYING "$APP/Contents/Resources/libusb-LGPL-2.1.txt"; cp Libraries/rtl_433/COPYING "$APP/Contents/Resources/rtl_433-GPL-2.txt"
rm -rf "$APP/Contents/Resources/OmniRig"; cp -R Libraries/omnirig "$APP/Contents/Resources/OmniRig"      # descriptions of radios, with their licence
for f in Frameworks/libcodec2.dylib Frameworks/librtlsdr.dylib Frameworks/libmbe.dylib Helpers/rtl_433; do codesign --force --sign - "$APP/Contents/$f"; done
rm -f "$APP"/Contents/Resources/{Crediti,Licenza}.txt; cp CREDITS.md "$APP/Contents/Resources/Credits.txt"; cp LICENSE "$APP/Contents/Resources/License.txt"      # the licences go with every copy; .txt opens everywhere
codesign --force --sign - "$APP"
echo "Done: $PWD/$APP"
