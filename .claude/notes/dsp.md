# Notes: recognition and decoding below 30 MHz
One line each: date, ticket, what was learnt, how it is known. Rules in `.claude/skills/round/developer.md`.

- 2026-12-30 #4: STANAG 4285 text needs a clean start: a few seconds of noise read before the first character count as wrong characters, and 5 bit text stays "no recognisable characters" for a long time. Seen on a generated signal with 3 seconds of noise in front; not repaired.
- 2026-12-31 #5: where the signal is lost the K=7 code goes on giving bits, and they make letters and spaces that look read, also just before the loss. `Stanag.margins` says how sure each bit is; `ConvStream.push` gives the unsure ones as `blank`, and a reader that joins text must write "·" or " … " there, or the word before looks whole. Judging from the strength of the pairs around a bit (first version) let one cut callsign in 200 to 500 losses through. Raising the threshold from 0.5 to 1 costs PSK125R 2 to 5 points of right text in fading. Measured.
- 2026-12-30 #5: PACTOR-3, with a link open, takes any packet with a right CRC: in 7.5 s of weak noise false text came out in 2 of 198 generated signals. Measured, old, not repaired.
