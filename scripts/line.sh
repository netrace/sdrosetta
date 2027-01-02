#!/bin/sh
# one line per recording: what the program recognises
# bytes, not letters: `cut -c` counts letters in a UTF-8 locale and bytes in C, and recordings/expected.txt is cut at 90 bytes; `sort` and `grep` the same way on every shell (#34)
export LC_ALL=C
echo "$(basename "$1"): $(${B:-.build/release/modebench} "$1" | sed '1,/fine/d' | grep -E 'CERTO|prob|Voce|Disturbo' | cut -c1-90 | sort | tr '\n' ';')"
