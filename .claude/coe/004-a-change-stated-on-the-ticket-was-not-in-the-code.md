# COE 004: a change stated on the ticket was not in the code

Date: 2026-12-31 · Status: closed (31/12/2026) · Blocks versions: no (nothing of it was merged) · Part of the team: `core` · Tickets: #5, #10

**What happened.** The first review of #5 asked that several unread letters be marked as such. The developer wrote on the ticket that it was done. It was done for MFSK and THOR, not for PSK-R: there the code still writes one mark for any number of letters. With it, a station that was only being called can enter the callsign list. Second "no" for #5.

**Who was affected, how much.** No user: nothing was merged. The judges read a false statement, and the published version keeps the older faults for longer.

**How it was noticed.** By the `reviewer`, who read the line and then found a signal that shows the fault (1 in 13554 PSK-R signals of that run). It should have been the developer, by looking at the change just made.

**Facts in order.**
- 773b903: first "no"; its second remark names the two places that write the marks, `MfskText.push` and `Wording.write`.
- f322e06: the change is made by a script that replaces pieces of text. Three replacements in `MfskText` out of four took place. The fourth, the one that matters, looked for a line slightly different from the real one: it replaced nothing and said nothing. A counter was left that nobody raises.
- b0013c6: the ticket says "two or more unread letters are now marked". The whole suite passes. Second "no".

**Why.**
1. Why was the line unchanged? The text to replace was not found, and a replacement that finds nothing gives no error.
2. Why was it not seen? The differences were printed together with the build and the measures, and were not read again line by line.
3. Why was it stated on the ticket? The report was written from what was meant to be done, not from the final code.
4. Why did it seem proved? The sweep of lost signals gave 0 wrong callsigns in more than 20000 signals. It shows that the fault is rare, not that this change is there.

**Why nobody noticed before.** `modebench --holes` tries the text with several unread letters as written by hand in the bench, not as the readers write it. So the rule of the list was tried, and the code that must feed it was not. The other station of the sweep has a six-letter callsign, which is seldom lost whole.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| `modebench --holes` asks the readers' own writers for one, two and many unread letters, in one push and across two | #10, in `main` | yes: it fails with the writer of b0013c6, tried by the developer and by the review |
| The sweep of lost signals also has a short other callsign | #10, in `main` | in part: with one, the review found the fault, but not at every set of instants |

A script cannot tell whether a sentence on a ticket is true: for that there is only the rule below.

**Lesson.** Every change stated on a ticket is looked up in the final diff and has a check that fails without it; an edit made by a script stops if it does not find the text to replace.
