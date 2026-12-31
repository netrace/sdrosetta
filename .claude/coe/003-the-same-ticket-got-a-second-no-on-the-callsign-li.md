# COE 003: the same ticket got a second "no" on the callsign list

Date: 2026-12-30 · Status: open · Blocks versions: no (nothing of it was merged) · Part of the team: `core` · Tickets: #4, #5, #6, #10

**What happened.** Ticket #4 was to keep cut callsigns out of the list without losing whole ones. The first version lost some whole ones; the repair let some cut ones back in, and left out a case that the first review had named.

**Who was affected, how much.** No user: nothing was merged. The defect that #4 describes is still in the published version.

**How it was noticed.** By the `reviewer`, both times, with signals of its own. It should have been the developer's check.

**Facts in order.**
- e2c5dc1: first "no". Three regressions: military text in the list, PACTOR callsigns before idle, callsigns after a hole.
- e111c50: the three signals named by the review pass. Second "no": a PACTOR packet with idle inside a callsign, followed by lost packets, lists the cut callsign; one unread character after "DE" loses a whole one.
- 773b903 (#5): first "no" there. The bench of #5 damages the text at every position, but in the signals it lost the reception only after idle. Losing it in the middle of a word still gives a cut callsign, a few in each run of the review's sweep. The same error again, stopped by the review.

**Why.**
1. Why did a cut callsign come back? Five seconds without new text were taken for five seconds of idle, though nothing had been heard in the meantime.
2. Why was that not tried? The check held one signal for each remark of the review, and each showed the case that works.
3. Why only those? The conditions speak of every callsign and every hole, but were turned into a few examples chosen by the person who wrote the repair.
4. Why did the named case stay out? The developer decided that a hole after "DE" justifies leaving the callsign out, and wrote the choice as a rule of the code, without saying that it went against the review.
5. Why was a known breach handed over? The pause of five seconds was written on the ticket as a "known limit". It broke a condition, and only `pm` can change one: it should have been asked first.

**Why nobody noticed before.** 432 generated signals were played again and gave good figures, but none had idle inside a callsign, lost packets, or a single unread character after "DE". Many signals of the same kind looked like proof. The ticket also said that PACTOR-1 with Huffman was repaired: it had only been written, never run through the list.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| A bench that damages a known sentence at every position (character, block, idle, pause, lost packets) and asks both conditions each time, run by `scripts/log.sh` | #5 | as a prototype, not in the repository: on e111c50 it finds both faults, 8 cut callsigns in 18 PACTOR trials and the callsign lost after "DE" |
| `board.py ask` refuses while the developer states a "known limit" and nobody in the role `pm` has answered since | with this file | yes: tried on #4 as it was, refused |
| The same bench must also lose the signal at every instant of the text, not only after idle, in every mode | written on the branch of #5, not in `main`: comes with #10 | yes: it fails on 773b903 |

**Lesson.** A condition that says "every" is checked over every case, not on the examples of whoever repaired it; a limit that breaks a condition is a question for `pm` before the review, not a line on the ticket.
