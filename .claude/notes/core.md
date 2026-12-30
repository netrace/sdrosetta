# Notes: shared logic, callsign list, reports, CAT
One line each: date, ticket, what was learnt, how it is known. Rules in `.claude/skills/round/developer.md`.

- 2026-12-30 #4: a text that grows always has a last word that may be cut, and a cut callsign usually looks valid. Who takes callsigns from a growing text uses `Streamed.heard` and says with `ended` when the last word is finished (idle after it). Measured on 240 weak signals.
- 2026-12-30 #4: text that must give no callsign (military) enters a `Signal` with `show`, never with `read` or `replace`: those parse it, even at a window that brings nothing. Measured on STANAG 4285.
- 2026-12-30 #4: `corebench --check` alone compares the list with the texts and cannot see a callsign that should not be there, nor one that is missing from both: with a generated signal add `--expect CALL,CALL`. Measured.
