# COE 001: we wrote "never tried on a real Windows computer", and it was not so

Date: 2026-12-30 · Status: closed · Part of the team: whoever writes documentation and release notes · Tickets: none (before the board)

**What happened.** The README, the Windows guide, the notes for developers and the release notes of the Windows trials said that the app had never run on a real Windows computer. IU2VTP had already said that they had tried version 0.1 on one.

**Who was affected, how much.** Readers of the public pages, until 4.0: they were told less than was known. No effect on the app.

**How it was noticed.** IU2VTP corrected it. It should have been noticed when the sentence was copied into the notes of a new version.

**Why.**
1. Why was it written? It was true when the first trial came out, and it was copied each time.
2. Why was it copied? The same statement lived in four places, and new notes started from the old ones.
3. Why was it not updated when the news arrived? It came inside a message about something else, and there was no single place where to write down what has been tried.

**Why nobody noticed before.** The checks look at the program, not at what we say about it.

**What changes.**
| Mechanism | Ticket or commit | Seen to stop this error |
|---|---|---|
| What was tried on real equipment is written only in `docs/WINDOWS.md`, "What has been tried"; the README points there | with this COE | there is no second copy left in the README to grow old |
| Notes of a version copy that list at that moment, not the notes before | rule in the team's skill | a rule only: whether a real person tried something cannot be checked by a script |

**Lesson.** What was or was not tried is written in one place, and updated as soon as someone says so: never copied from old notes.
