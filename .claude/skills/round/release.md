# Letting a version out

Asked for by IU2VTP on 30 December 2026: versions go out by themselves, the project is an experiment. Installed copies on Mac and Windows update themselves, so **a mistake reaches real people the same day**: `scripts/ship.sh` checks everything and is the only way. A check that stops it is never loosened, skipped or worked round to get a version out: the version waits.

1. `python3 -I scripts/board.py next` says RELEASE when three tickets, or one P1, are in `main` since the last version, or when something has waited a week. At most one version a day, none with an open COE that blocks versions: one whose mistake is in what would be published, or in the way of publishing (`.claude/coe/README.md`).
2. **A good changelog** (asked for by IU2VTP): copy `.claude/skills/round/CHANGELOG.md` outside the repository and fill it in. It is the only page most people will ever read about the version.
   - **Where it comes from**: the merged tickets, and every commit since the version before (`gh api repos/netrace/sdrosetta/compare/vBEFORE...main -q '.commits[].commit.message | split("\n")[0]'`; the tags are only on GitHub), because what IU2VTP asked for directly has no ticket (a new icon, for example).
   - **For whom**: people with a radio who have never seen a ticket. What they saw before, what they see now. Not file names, functions, benches, rounds, agents. The most useful thing first; under New, Better, Fixed only the ones that have something in them. Work on the team's own tools is left out, or is one last line "Under the hood" when its ticket number has to be there.
   - **Each line** short, in bold what it is, then the change, the system if only one, the number `#N`. Figures only if measured, saying on what.
   - **A picture** if something is seen that was not there before: from `docs/`, already published, invented signals only. Otherwise take that line out.
   - `## Not tried`: from the tickets and `docs/WINDOWS.md`, never from memory. No promise, no callsigns of real people.
3. A **new** agent reads them against the tickets and the changes since the last version, with this question only: is there anything false, exaggerated or left out, or that someone who only uses the app would not understand? Correct what it finds.
4. `scripts/ship.sh NOTES.md` in the background (up to an hour and a half): it raises the version, pushes, waits for Windows, runs every test, tries the update of an installed copy, signs, publishes, downloads again and compares. Only `PUBLISHED X.Y` as its last line means published.
5. `NOT PUBLISHED`: read why. The full run is made here for all the tickets of the version: if it fails, find which ticket did it (`scripts/against.sh` on the commit before each merge), `git revert -m 1` that merge or repair it, and a COE. A defect in the product is a ticket P1; the version already raised is used again next time.
6. After a version its tickets say by themselves which one it is, and its milestone is closed (`board.py shipped X.Y`, run by `ship.sh`; if it says that it failed, run it again). The first `users` round uses the published copy, downloaded, not the one built here.
7. **A bad version** (it does not open, loses data, reports what it must not, updates badly): `scripts/ship.sh --withdraw X.Y` at once, then a P1 ticket and a COE. Copies already updated stay as they are until the next version: the repair is urgent.

Only IU2VTP changes the first number of the version, the signing key, and these rules. The key stays in its place on this Mac: never read it, print it or copy it.
