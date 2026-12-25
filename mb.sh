#!/bin/zsh
# compila il banco di prova del riconoscitore
cd "${0:A:h}"; nice swift build -j 4 -c release --product modebench -Xswiftc -enable-testing 2>&1 | grep -E "error:|Build" | sort -u | head -20
