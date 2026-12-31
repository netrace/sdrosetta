# Notes: shared logic, callsign list, reports, CAT
One line each: date, ticket, what was learnt, how it is known. Rules in `.claude/skills/round/developer.md`.

- 2026-12-30 #5: a text that grows always has a last word that may be cut, and a cut callsign usually looks valid. Who takes callsigns from a growing text uses `Streamed.heard`: only a sign received after the word closes it, never idle, silence or time (decided by `pm` on #5). Codes of the end that the text does not show (CR, EOT, end of a PACTOR link) go through `Closing` and `Reading.ended`.
- 2026-12-30 #5: `modebench --holes` damages a callsign at every place, through every reader. Run it with several `--base N` too: faults that one set of instants did not show came out at others. `--loss --fine` loses the signal at every instant of the text, not only after idle. Measured.
- 2026-12-30 #4: text that must give no callsign (military) enters a `Signal` with `show`, never with `read` or `replace`: those parse it, even at a window that brings nothing. Measured on STANAG 4285.
- 2026-12-30 #4: `corebench --check` alone compares the list with the texts and cannot see a callsign that should not be there, nor one that is missing from both: with a generated signal add `--expect CALL,CALL`. Measured.
