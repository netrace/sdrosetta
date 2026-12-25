#!/bin/zsh
# compila il banco di prova del riconoscitore
cd "${0:A:h}"; Librerie/codec2.sh; nice swift build -j 4 -c release --product modebench -Xswiftc -enable-testing 2>&1 | grep -E "error:|Build" | sort -u | head -20
[[ ${pipestatus[1]} == 0 ]]      # a compilazione fallita non si prova per sbaglio il programma vecchio
