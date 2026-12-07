# Releasing RetroSlim

Releases are created by GitHub Actions (`.github/workflows/release.yml`). Nobody needs to create tags or click around on GitHub.

1. On the Mac: build, then `scripts/make-release.sh` → `build/release/` has `RetroSlim-<version>.dmg` and the signed `appcast.xml`.
2. Make a branch `release/<version>` on top of the current `main` (the code for this version must already be on `main`).
3. Add the folder `release/<version>/` with exactly three files: `RetroSlim-<version>.dmg`, `appcast.xml`, `notes.md` (release text, English, Markdown). Commit and push the branch. `*.dmg` is gitignored, so add it with `git add -f`.
4. The workflow checks everything (names, version, download URL in the appcast, DMG size, EdDSA signature against `SUPublicEDKey` on `main`), tags the `main` commit as `v<version>`, publishes the release as **latest** with both files, and deletes the branch. The DMG never lands on `main`.

- Release exists already → it publishes nothing and only deletes the branch.
- Test without publishing: put an empty file `DRYRUN` into the folder. All checks run, nothing is published, branch is deleted.
- A check fails → the branch stays, the error is in the Actions log. Fix and push again.
- The app reads updates from `releases/latest/download/appcast.xml`, so the newest release must always be marked latest (the workflow does that).
