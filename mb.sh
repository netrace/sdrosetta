#!/bin/zsh
# builds the recogniser's test bench
cd "${0:A:h}"; Libraries/codec2.sh; Libraries/radio.sh; nice swift build -j 4 -c release --product modebench -Xswiftc -enable-testing 2>&1 | grep -E "error:|Build" | sort -u | head -20
[[ ${pipestatus[1]} == 0 ]]      # if the build fails, the old program is not tested by mistake
