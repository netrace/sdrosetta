#!/bin/sh
# una riga per registrazione: che cosa riconosce il programma
echo "$(basename "$1"): $(.build/release/modebench "$1" | sed '1,/fine/d' | grep -E 'CERTO|prob|Voce' | cut -c1-90 | sort | tr '\n' ';')"
