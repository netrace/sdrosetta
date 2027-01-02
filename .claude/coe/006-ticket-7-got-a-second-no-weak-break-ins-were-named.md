# COE 006: Ticket 7 got a second no: weak break-ins were named by the review and left untried

Date: 2027-01-02 · Status: open · Blocks versions: no (nothing of ticket #7 was merged; it stays on its branch and goes on in #44) · Part of the team: `dsp` · Tickets: #7, #44

**What happened.** Ticket #7 stops false text made by noise in an open PACTOR-3 link. Its first version got a "no" from the test because repeated ARQ packets were read less often than on `main`. The repair fixed that, but the second test found another loss: weak break-ins (the other station taking over) in a link above level 1, and level-6 packets after them. Two "no", and the ticket stopped.

**Who was affected, how much.** No user: nothing was merged, no version holds it. The false text of #7 is still possible in the app.

**How it was noticed.** By the `tester`, with a bench patch of their own (`--turn`). It should have been the developer's check: the first review had already written "weak break-ins above level 1: not measured, doubt for the tester".

**Facts in order.**
- 9a9adb2: review "yes"; its "Left for another ticket" point 2 names weak break-ins at other levels as unmeasured.
- 9a9adb2: test "no" for repetitions (`--rep`).
- b582dc3, 48cd7a6: repetitions repaired; the bench gets `--rep` and `--long`, not break-ins. The "Ready for the judges" comment lists weak break-ins under "Not tried". The `pm`, asked about another limit, wrote that the review's points 2 to 4 do not block.
- 48cd7a6: review "yes"; test "no": level 2 fading weak 208 → 204, level 3 fading weak 172 → 170, level 6 weaker 64 → 62, with a break-in in the link.

**Why.**
1. Why were break-ins lost? The gate takes a badly fitting packet in an open link only if it is in step at the link's level; a break-in is always level 0 (likely cause, read in the code).
2. Why was it not seen before the second test? The developer measured what the last "no" named (repetitions), not the doubts every judge had left.
3. Why? The bench could not make a break-in inside an open link, so trying it meant writing a new option, and "Not tried" on the ticket felt like enough.
4. Why did "Not tried" seem enough? The `pm`'s answer said the review's points did not block the review; nobody asked whether they would block the test, whose condition 2 covers every cell of right packets.
5. Why is that possible? The open check of the bench covers the packets its author thought of (levels, fading, then repetitions after a "no"), not every kind of packet the generator can make (level changes, break-ins), the same gap as lesson 005.

**Why nobody noticed before.** The first review named it but only as a doubt; the developer's own attempt to refuse the work (developer.md step 7) tried the case of the last "no" first, not the case the judges feared.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| `--holes --open --weak` gets `--turn` (a break-in inside the link) and `--change` (level change), so the check covers every kind of packet `GenPactor3` makes; #44 is done only when they pass against `main` | #44 | the tester's same patch on 48cd7a6 shows the three lower cells; to be run again when #44 is merged |

**Lesson.** A doubt a judge leaves under "not measured" is measured before asking again, when the ticket's condition says "not fewer in any cell": the bench must make every kind of packet its generator can, not only those of the last "no".
