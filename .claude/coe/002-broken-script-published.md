# COE 002: a script that did not start was published on main

Date: 2026-12-30 · Status: closed · Part of the team: `sdm` (who leads the round) · Tickets: none

**What happened.** While the COEs were being added to `scripts/board.py`, a block ended up in the wrong place. The script no longer started, and it was committed and published like that.

**Who was affected, how much.** The board, for a few minutes, while a simulated user was at work and could have needed it. Not the app.

**How it was noticed.** The error was on the screen, in the output of the same command that published it.

**Facts in order.** Change with a script of replacements; trial of the script: error; commit and push all the same (cec41e2); repaired right after.

**Why.**
1. Why was it published? The commit came in the same command as the trial.
2. Why did the failed trial not stop it? The steps followed each other without depending on one another.
3. Why did nothing else stop it? `scripts/publish.sh` looked only for recordings: it did not check that the scripts of the project can be read.

**Why nobody noticed before.** The Mac and Windows builds do not use the team's scripts, so no check touches them.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| `scripts/publish.sh` reads every Python and zsh script of the commit and refuses to push if one is broken | with this COE | yes: run on the broken commit, it refused |

**Lesson.** A trial and what depends on it are joined by `&&`: nothing is committed or published after a failed check.
