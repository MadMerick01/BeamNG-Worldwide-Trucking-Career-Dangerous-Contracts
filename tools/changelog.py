#!/usr/bin/env python3
"""Turn the waiting changelog entries into a numbered build.

Each pull request adds its entries as a file of its own in changes/, so two
pull requests never edit the same lines and never conflict. Entries still
written under "Coming next" in CHANGELOG.md work too.

The release workflow runs this after a push to main. It takes the change files
and "Coming next" entries that were in the released commit and are still there
on main, writes them as the release notes, followed by every earlier build in a
collapsed "Earlier builds" block, puts them under "## Build N · date" in
CHANGELOG.md and deletes the change files. Entries merged after the released
commit wait for the next build.
"""
import argparse
import datetime
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHANGELOG = ROOT / 'CHANGELOG.md'
CHANGES = ROOT / 'changes'
# The folder's own explanation, which is not a change.
CHANGES_README = 'README.md'
NEXT_HEADING = '## Coming next'
NO_CHANGES = 'No changes were listed for this build.'
# GitHub refuses release notes over 125,000 characters. The newest entries and
# the workflow's own lines need room too, so the earlier builds get this much.
HISTORY_LIMIT = 90_000
MORE_IN_CHANGELOG = '_Older builds are in CHANGELOG.md._'


def split(text):
    """Return (head, intro, entries, tail) around the Coming next section.

    head ends with the Coming next heading line, intro is any text before the
    first bullet, entries are the top-level bullets (each with its indented
    continuation lines) and tail starts at the next "## " heading.
    """
    lines = text.splitlines(keepends=True)
    try:
        start = next(i for i, line in enumerate(lines) if line.rstrip() == NEXT_HEADING)
    except StopIteration:
        raise SystemExit(f'CHANGELOG.md has no "{NEXT_HEADING}" section')
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith('## ')), len(lines))
    intro, found = _bullets(lines[start + 1:end])
    return ''.join(lines[:start + 1]), ''.join(intro).strip(), found, ''.join(lines[end:])


def _bullets(lines):
    """Return (the lines before the first bullet, the top-level bullets with their indented lines)."""
    intro, found = [], []
    for line in lines:
        if line.startswith('- '):
            found.append(line)
        elif found and (line.startswith((' ', '\t')) and line.strip()):
            found[-1] += line
        elif not found:
            intro.append(line)
    return intro, [e.rstrip('\n') for e in found]


def entries(text):
    return split(text)[2]


def bullets(text):
    """The top-level bullets of a change file."""
    return _bullets(text.splitlines(keepends=True))[1]


def read_changes(folder):
    """Map each change file in folder to its bullets, by file name. Empty when there is no folder."""
    folder = Path(folder) if folder else None
    if not folder or not folder.is_dir():
        return {}
    return {path.name: bullets(path.read_text(encoding='utf-8'))
            for path in sorted(folder.glob('*.md')) if path.name != CHANGES_README}


def shipped_files(released_changes, changes):
    """The change files that were in the released commit and are still waiting, in name order."""
    return [name for name in sorted(changes) if name in released_changes]


def release(released, current, build, date, released_changes=None, changes=None):
    """Return (notes, new changelog). The changelog is unchanged when nothing is released.

    released_changes and changes map change file names to their bullets (read_changes), as they were
    in the released commit and as they are now.
    """
    waiting = entries(current)
    from_files = [e for name in shipped_files(released_changes or {}, changes or {}) for e in changes[name]]
    shipped = [e for e in entries(released) if e in waiting]
    if not shipped and not from_files:
        return NO_CHANGES + '\n', current
    head, intro, _, tail = split(current)
    left = [e for e in waiting if e not in shipped]
    shipped = from_files + shipped
    section = head + '\n'
    if intro:
        section += intro + '\n\n'
    if left:
        section += '\n'.join(left) + '\n\n'
    label = f'{date.day} {date:%b %Y}'
    section += f'## Build {build} · {label}\n\n' + '\n'.join(shipped) + '\n\n'
    return '\n'.join(shipped) + '\n' + earlier(tail), section + tail


def earlier(tail, limit=HISTORY_LIMIT):
    """Fold the earlier builds into a collapsed block, one heading level down.

    Only the newest builds that fit in limit characters are listed, so the
    notes stay under GitHub's size limit; the rest are left to CHANGELOG.md.
    """
    sections = []
    for line in tail.strip().splitlines(keepends=True):
        if line.startswith('## ') or not sections:
            sections.append('')
        sections[-1] += '#' + line if line.startswith('## ') else line
    history, used = '', 0
    for section in sections:
        if used + len(section) > limit and history:
            history = history.rstrip() + '\n\n' + MORE_IN_CHANGELOG
            break
        history += section
        used += len(section)
    if not history.strip():
        return ''
    return f'\n<details>\n<summary>Earlier builds</summary>\n\n{history.rstrip()}\n\n</details>\n'


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--build', type=int, required=True, help='build number, as in the release name')
    parser.add_argument('--date', type=datetime.date.fromisoformat, default=datetime.date.today(),
                        help='YYYY-MM-DD, default today')
    parser.add_argument('--released', type=Path, required=True,
                        help='CHANGELOG.md as it was in the released commit')
    parser.add_argument('--changelog', type=Path, default=CHANGELOG, help='CHANGELOG.md to update in place')
    parser.add_argument('--notes', type=Path, required=True, help='where to write the release notes')
    parser.add_argument('--released-changes', type=Path,
                        help='a copy of the changes/ folder as it was in the released commit')
    parser.add_argument('--changes', type=Path, default=CHANGES,
                        help='the changes/ folder; its released files are deleted')
    args = parser.parse_args(argv)
    released_changes, changes = read_changes(args.released_changes), read_changes(args.changes)
    notes, updated = release(args.released.read_text(encoding='utf-8'),
                             args.changelog.read_text(encoding='utf-8'), args.build, args.date,
                             released_changes, changes)
    args.notes.write_text(notes, encoding='utf-8')
    args.changelog.write_text(updated, encoding='utf-8')
    for name in shipped_files(released_changes, changes):
        (args.changes / name).unlink()
    print(notes, end='')
    return 0


if __name__ == '__main__':
    sys.exit(main())
