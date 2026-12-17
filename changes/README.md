# Changes waiting for the next build

Every pull request adds its changelog entries here, as a new file of its own, instead of editing `CHANGELOG.md`. Name it after the change, such as `licence-buying.md`. Two pull requests never write the same file, so they never conflict.

Write the entries as `- ` bullets for players, the same way as in `CHANGELOG.md` (see `CLAUDE.md`). When the pull request merges, the release workflow uses the waiting files as the build's release notes, adds their entries to `CHANGELOG.md` under `## Build N · date` and deletes the files.

This file is not a change and is never published.
