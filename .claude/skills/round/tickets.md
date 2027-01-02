# How a ticket is treated

For every role. **Tickets are touched only through `python3 -I scripts/board.py`**, never by hand with `gh` or on the site: it moves the label, brings the state that GitHub shows on top of the ticket up to date, and redraws the kanban and the Project. People follow the work from those pages, so a ticket must say the truth at every moment, not at the end of the round.

| What happens | Command | Column | GitHub shows |
|---|---|---|---|
| Something is found | `new …` | new | Backlog |
| `pm`: worth doing, with its conditions | `say`, `move N ready` | ready | Todo |
| Someone takes it | `start N` | doing | In progress |
| The developer expects a "yes" | `say`, with "Ready for the judges" and why | doing | In progress |
| The work is handed to who judges | `ask N review`, `ask N test` | review, testing | In review |
| A "no" | done by `verdict` | doing | In progress |
| In `main` | `merge N`, then `move N done` | closed | Done |
| It was already done, by someone directly on `main` | `say` in which commit, `move N done` | closed | Done |
| The same as M, or M goes on with it | `replace N M` | closed | Duplicate, with the link to M |
| It will not be done | `refuse N WHO FILE` | closed | Not planned |
| Nobody goes on now, but it may come back | `say` why, `move N parked` | parked | Backlog |
| Only IU2VTP can decide | `say` one question, `move N owner` | owner | Backlog |

- **Take it before working on it**, and one developer has one ticket. **Half done at the end of a round**: commit on its branch, `say` exactly what the next one must do, and leave it where it is: `next` gives it out first. `parked` is for what nobody will go on with soon, because `next` never looks there.
- **"Done" means in `main`**, or done and seen where there is no code. The script refuses it while the branch holds work that is not there. After a second "no", in this order: the smaller ticket, `replace N M`, the COE, `drop N`.
- **`drop N` when a ticket is closed, parked or waiting**: only two worktrees fit. The branch stays, and `start N` brings it back.
- **What is done first** (asked for by IU2VTP, 02/01/2027) is worked out by the script, the same for everybody: `order` shows it, `next` follows it, the kanban draws `ready` in that order. What is already under way is finished first. Then, among the `ready`:
  1. how serious it is: P1, P2, P3, as the `pm` judged it (what they mean: `.claude/agents/pm.md`);
  2. nearly finished: work that a second "no" stopped and that goes on in a new ticket. `replace` gives it the label `begun`, once: stopped again, it waits its turn;
  3. who asked: IU2VTP, then real people (`from people`), then the team and its simulated users;
  4. a fault before something new, but after two repairs comes something new, unless what is first is a P1, nearly finished or asked for by a person;
  5. the oldest. A P3 of more than 7 days counts as a P2, so nothing waits for ever.

  Nobody jumps the queue by hand: who disagrees says it on the ticket, and the `pm` changes the P.
- **`owner`**: at the start of a round look whether IU2VTP has answered (a comment there that begins with no role in bold, or their words in the session), then `move` it on.
- **Before opening one**, look for its twin with `list`. One fault, one ticket. The title says what the user sees, not the function.
- **Every change of hands leaves a comment** that a stranger understands: what was done, what was seen, what is missing. Not two comments where one is enough.
- **Opened by hand by IU2VTP on GitHub** (#25): it carries no label, so `list` and `next` do not see it. A small program on the team's computer looks every minute and gives it `team`, `new` and `from IU2VTP`; then a build round begins, as soon as the team is free and the day still has one. It is sorted before the others in `new`. Its text stays as it was written: the `pm` puts a clear English description in a comment. "Bug" on it is a guess of the program, unless IU2VTP chose: the `pm` checks it. An issue by anybody else gets no label and is never touched (`.claude/agents/pm.md`).
- **Whose it is, and who does it** (#26, asked for by IU2VTP, 01/01/2027). The **assignee** is the owner of the project, on every ticket: GitHub accepts nobody else here, and it does not say who works. The field **Developer** says who of the team does the work: `start` writes the developer of the ticket's area, and it stays after the verdicts and the closing. **Agent** in the Project is who has it at this moment. An empty Developer on a closed ticket: it is not known for certain, or it was done in a session with IU2VTP.
- **Version and who has it are written by the script.** `start` puts the ticket in the milestone of the version that is coming, parking or refusing it takes it out; each move brings the [Project](https://github.com/users/netrace/projects/1) up to date, with the role that has it under Agent. When a version is out `ship.sh` closes its milestone, writes "It is in version X.Y." on its tickets and moves what was not in it to the next one. Nothing of this is done by hand.
- In public: no word about the computer used, its folders or its people. The callsign IU2VTP is allowed.
