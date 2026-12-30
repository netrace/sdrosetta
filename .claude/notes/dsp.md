# Notes: recognition and decoding below 30 MHz
One line each: date, ticket, what was learnt, how it is known. Rules in `.claude/skills/round/developer.md`.

- 2026-12-30 #4: STANAG 4285 text needs a clean start: a few seconds of noise read before the first character count as wrong characters, and 5 bit text stays "no recognisable characters" for a long time. Seen on a generated signal with 3 seconds of noise in front; not repaired.
