#!/bin/sh
# one line per recording: what the program recognises
echo "$(basename "$1"): $(${B:-.build/release/modebench} "$1" | sed '1,/fine/d' | grep -E 'CERTO|prob|Voce|Disturbo' | cut -c1-90 | sort | tr '\n' ';')"
