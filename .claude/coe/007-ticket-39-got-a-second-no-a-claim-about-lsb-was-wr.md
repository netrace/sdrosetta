# COE 007: Ticket 39 got a second no: a claim about LSB was written without a check

Date: 2027-01-02 · Status: open · Blocks versions: no (nothing of ticket #39 was merged; it stays on its branch and goes on in #46) · Part of the team: `dsp` · Tickets: #39, #46

**What happened.** Ticket #39 names DRM broadcasts instead of three "steady carriers". The test said "no" because in USB the signal page gave the middle of the heard half channel as "On air" (13826.78 kHz for a channel at 13825). The repair found the true centre from the three DRM pilots. The second review said "no": in LSB, with the dial above the channel, the mirrored pilots fit two of the three places, and the page would say "On air 13830.25 kHz". The repair's comment had stated "in LSB the pilots are mirrored and do not fit the pattern: no centre".

**Who was affected, how much.** No user: nothing was merged, no version holds it. DRM is still called "steady carrier" in the app until #46.

**How it was noticed.** By the `reviewer`, who mirrored the trial recording as an LSB receiver would hear it. It should have been the developer's check: the claim about LSB was written on the ticket from reasoning, not from a trial.

**Facts in order.**
- 1a437c4: review "yes", test "no": the centre and "On air" were those of the heard half (a number as false as the width the `pm` had forbidden).
- 5a09972: centre from the pilots (`Nomi.reference`), accepted with two pilots when the third is outside the passband. `--drm` checks the centre on USB, USB 400 Hz off centre, and AM; not LSB. The "Ready for the judges" comment says "in LSB … no centre".
- 5a09972: review "no": a mirrored real recording gives "centro -1251".

**Why.**
1. Why a false centre in LSB? Two pilots are accepted alone, and the mirrored pattern (x, x+750, x+2250) contains a pair with the 750 Hz step of the pilots 2250/3000.
2. Why was it not seen? The bench generates only the sidebands the developer thought of (USB, off centre, AM), and the LSB case was judged by reasoning ("the pattern does not fit"), which looked at the three pilots together and not at a pair.
3. Why was a claim without a trial written on the ticket? The repair was made late in the round, after one "no", and the new acceptance rule (two of three) was not tried against every way the same signal can reach the audio.
4. Why did the first "no" not lead there? The first "no" was about a false number in USB; the repair checked that number, not every place the new number would come from: the same gap as lessons 003 and 005.
5. Why is that possible? The check of a number shown to the user covers the generator's cases, and the generator did not make every sideband a receiver can use.

**Why nobody noticed before.** The first review and the test did not ask about the centre, which did not exist yet; the developer's own attempt to refuse the work (developer.md step 7) tried the case of the "no" (USB) and the AM case, and wrote LSB under "seen" without a trial.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| `modebench --drm` generates DRM in every sideband (USB, LSB with the dial above and below, AM, several offsets) and counts wrong centres over every case; #46 is done only when it fails on `ticket/39` and gives 0 after the repair | #46 (condition 2) | to be seen in #46: the reviewer's mirrored recording gives "centro -1251" on 5a09972 |

**Lesson.** 007: a statement on a ticket of the form "in this case, nothing is shown" is a trial of that case, made before it is written: every sideband, offset and detector a receiver can use.
