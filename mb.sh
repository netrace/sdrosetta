#!/bin/zsh
# builds the recogniser's test bench; ./mb.sh intel builds the one for Intel Macs in .build/intel (it runs here through Rosetta)
cd "${0:A:h}"; Libraries/codec2.sh; Libraries/radio.sh; [[ $1 == intel ]] && I=(--triple x86_64-apple-macosx14.0 --scratch-path .build/intel); nice swift build $I -j 4 -c release --product modebench -Xswiftc -enable-testing 2>&1 | grep -E "error:|Build" | sort -u | head -20
R=${pipestatus[1]}; [[ $1 == intel ]] && codesign -f -s - .build/intel/release/modebench 2>/dev/null      # unsigned Intel programs hang at launch on macOS 27
[[ $R == 0 ]]      # if the build fails, the old program is not tested by mistake
