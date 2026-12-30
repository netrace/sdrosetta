# Notes: recognition and decoding below 30 MHz
One line each: date, ticket, what was learnt, how it is known. Rules in `.claude/skills/round/developer.md`.

- 2026-12-30 #4: STANAG 4285 text needs a clean start: a few seconds of noise read before the first character count as wrong characters, and 5 bit text stays "no recognisable characters" for a long time. Seen on a generated signal with 3 seconds of noise in front; not repaired.
- 2026-12-30 #5: where the signal is lost the K=7 code goes on giving bits, and they make letters that look read, also just before the loss. `ConvStream.push` says which with `blank`; a reader that joins text must write "·" or " … " there, or the word before looks whole. Distrusting bits with half of the pairs missing cost PSK125R 16 points of right text in fading; with nearly all missing, nothing. Measured.
- 2026-12-30 #5: PACTOR-3, with a link open, takes any packet with a right CRC: in 7.5 s of weak noise false text came out in 2 of 198 generated signals. Measured, old, not repaired.
