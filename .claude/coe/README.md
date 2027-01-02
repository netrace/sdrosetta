# COE: correction of errors

When a part of the team makes a mistake, it is studied once and made hard to repeat. A COE judges **the way of working, never who made it**: "pay more attention" is not a correction.

## When one is due
- something wrong reached `main`, or a published version; a merge was reverted; the Windows run failed for a merged ticket;
- the same ticket got a second "no";
- a user says that something marked done does not work, or a real person reports what our checks should have seen;
- a rule was broken (something published, written in public or reported that should not have been), even without damage;
- something false was stated: a test said to have passed, a limit or a fact that was not so;
- the same small mistake for the third time.

Not for a mistake that review or test stopped at the first try: that is what they are for.

## How
1. First stop the damage (revert, correct the text). Then, in the same round, `python3 -I scripts/board.py coe "TITLE"` makes the file here; whoever carried the ticket fills it in, from evidence: commits, tickets, outputs.
2. Ask why until you reach something that can be changed: usually five times. Two questions always: why did it happen, and why did **nobody notice before**?
3. At least one **mechanism**: a test, a check in a script, a gate, one place instead of three copies. If only a rule is possible, say why. Show that it would have stopped *this* mistake: run it on the wrong version.
4. What needs code becomes a ticket (`new team bug AREA P1|P2 …`), with its number in the COE. What changes roles or rules goes to IU2VTP (column `owner`).
5. One line below, in **Lessons**. Every role reads that list before starting. **Does it block versions?** The first lines say `Blocks versions: no (reason)` only if nothing of the mistake is in `main` and it does not concern checking, signing or publishing; otherwise `yes`. Without that line it blocks. Status `closed` only when the mechanism is in `main` and has been seen to work.
6. If the same error comes back, the old COE is reopened: its mechanism was not enough.

They are public and in English: no callsigns, no folders, no names. A hole in the security of the app is not described here before it is repaired and published: tell IU2VTP.

## Lessons
- **001** What was or was not tried is written in one place (`docs/WINDOWS.md`) and updated as soon as someone says so: never copied from old notes.
- **002** A trial and what depends on it are joined by `&&`: nothing is committed or published after a failed check. But in a script with `set -e` a check is a command on its own, never `check && next`: what fails on the left of `&&` stops nothing (`release.sh`, 01/01/2027).
- **003** A condition that says "every" is checked over every case, not on the examples of whoever repaired it; a limit that breaks a condition is a question for `pm` before the review.
- **004** Every change stated on a ticket is looked up in the final diff and has a check that fails without it; an edit made by a script stops if it does not find the text to replace.
- **005** A check asks also what depended on the part that was removed, takes every mode the bench can make and not chosen ones, and fails on every figure that can be bad: a printed number stops nobody.
- **006** A doubt a judge leaves as "not measured" is measured before asking again when the condition covers every cell: the check makes every kind of signal its generator can, not only those of the last "no".
- **007** "In this case nothing is shown", written on a ticket, is a trial of that case made before writing it: every sideband, offset and detector a receiver can use.
