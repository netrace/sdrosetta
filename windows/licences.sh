#!/bin/bash
# The licences that go with every copy for Windows: windows/licences.sh FOLDER
set -e; mkdir -p "$1"; O=$(cd "$1" && pwd); cd "$(dirname "$0")/.."
cp LICENSE "$O/SDRosetta (GPL 3).txt"; cp CREDITS.md "$O/Credits.txt"
cp Libraries/codec2/COPYING "$O/codec2 (LGPL 2.1).txt"; cp Libraries/mbelib/COPYRIGHT "$O/mbelib (ISC).txt"; cp Libraries/libusb/COPYING "$O/libusb (LGPL 2.1).txt"
cp Libraries/rtlsdr/COPYING "$O/rtl-sdr (GPL 2).txt"; cp Libraries/rtl_433/COPYING "$O/rtl_433 (GPL 2).txt"; cp Libraries/omnirig/LICENSE "$O/OmniRig files (MIT).txt"
