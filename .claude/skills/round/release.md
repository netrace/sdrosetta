# Letting a version out

Asked for by IU2VTP on 30 December 2026: versions go out by themselves, the project is an experiment. Installed copies on Mac and Windows update themselves, so **a mistake reaches real people the same day**: `scripts/ship.sh` checks everything and is the only way. A check that stops it is never loosened, skipped or worked round to get a version out: the version waits.

1. `python3 -I scripts/board.py next` says RELEASE when three tickets, or one P1, are in `main` since the last version, or when something has waited a week. At most one version a day, none with an open COE that blocks versions: one whose mistake is in what would be published, or in the way of publishing (`.claude/coe/README.md`).
2. Notes in a file outside the repository, for people who use the app and have never seen a ticket: `## What is new` (each ticket: what changes for them, which system, its number `#N`), `## Not tried` (from the tickets and `docs/WINDOWS.md`, never from memory; real radio, stick and Windows computer if they were not used). No promise, no callsigns.
3. A **new** agent reads them against the tickets and the changes since the last version, with this question only: is there anything false, exaggerated or left out? Correct what it finds.
4. `scripts/ship.sh NOTES.md` in the background (up to an hour and a half): it raises the version, pushes, waits for Windows, runs every test, tries the update of an installed copy, signs, publishes, downloads again and compares. Only `PUBLISHED X.Y` as its last line means published.
5. `NOT PUBLISHED`: read why. A defect in the product is a ticket P1; the version already raised is used again next time.
6. After a version: the first `users` round uses the published copy, downloaded, not the one built here.
7. **A bad version** (it does not open, loses data, reports what it must not, updates badly): `scripts/ship.sh --withdraw X.Y` at once, then a P1 ticket and a COE. Copies already updated stay as they are until the next version: the repair is urgent.

Only IU2VTP changes the first number of the version, the signing key, and these rules. The key stays in its place on this Mac: never read it, print it or copy it.
