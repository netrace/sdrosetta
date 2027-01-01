# COE 005: the check of #8 looked only at what had been reported

Date: 2026-12-31 · Status: open · Blocks versions: no (what was wrong was never merged, and #21 came in with a yes from review and test) · Part of the team: `dsp` · Tickets: #8, #21, #29

**What happened.** Ticket #8 was to stop areas called "Unknown signal" from covering signals already recognised. That worked, but each of the two versions judged made something else worse: in the first, signals still on the air went out and came back; in the second, the edges of NAVTEX and RTTY were shown as unknown signals. Two "no", and the ticket stopped.

**Who was affected, how much.** No user: nothing was merged, and version 4.1 does not hold it. The defect reported by IU2VTP is still there.

**How it was noticed.** The first by the `tester`, the second by the third `reviewer`, with signals of their own. Two reviews had said "yes" before. It should have been the developer's check.

**Facts in order.**
- e1c4841 and 9e8bf90: "yes" from two reviews. 0 areas over recognised signals.
- 9e8bf90: "no" from the test. On 67 recordings signals change state 55 times, 10 on `main`.
- 9d31d2f: that is repaired. "No" from the review: with one signal alone on the air, 571 seconds of 4542 with an unknown area at its edges, none on `main`.

**Why.**
1. Why did signals go out? The unknown area drawn over a named signal was also what kept it active. The change took the area away and with it that effect, which nobody had written down.
2. Why was it not seen? The check counted areas, not whether the named signals stayed.
3. Why did edges appear? The new code decides what is an edge by width and slope. The rule was fitted to CW and RTTY 45, where the developer had seen it fail, and not tried on wider keying.
4. Why was that not seen? The scenes held seven known signals chosen by the developer, without NAVTEX, RTTY 75 and RTTY 50/450.
5. Why did the check not warn? It printed "looks with an area where there is nothing unknown", but that figure never made it fail. The developer looked at three modes, explained the figure with signals not yet recognised, and went on.

**Why nobody noticed before.** The check proved that the reported fault was gone, and the figures were good. Nobody asked what else depended on the thing that was removed. The lesson of COE 003, every case and not chosen ones, was followed for distances and strengths, not for modes.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| `modebench --areas --steady`, run by `scripts/all.sh`: a signal that is on the air must stay active | in `main` with #21 | yes: it fails on 9e8bf90 |
| `modebench --areas --alone`, run by `scripts/all.sh`: every mode that the bench can generate, alone; an area beside it is a fault with its exit code | in `main` with #21 | yes: at 15 dB it fails on 9d31d2f, naming RTTY 75, NAVTEX and PSK250 among others |
| A fault found by these checks stops `scripts/ship.sh`: today the full run only prints "WRONG", seen by the tester of #21 | #29, not done | not yet: this COE stays open until then |

**Lesson.** A check asks two things: is the fault gone, and is everything that depended on the removed part still there. It takes every mode the bench can make, and a figure that can be bad makes it fail.
