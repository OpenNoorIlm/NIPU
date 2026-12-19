#!/usr/bin/env python3
"""Verify that files changed only in comments.

Compares each file against its git HEAD version after stripping //
and /* */ comments (string literals respected) and whitespace.

Usage: python3 scripts/check_comments_only.py [files...]
       (default: every tracked *.sv file that is modified)
Exit code 0 when all files are comment-only changes, 1 otherwise.
"""
import subprocess
import sys


def strip_comments(text):
    out = []
    i, n = 0, len(text)
    in_str, in_block, in_line = False, False, False
    while i < n:
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ''
        if in_line:
            if ch == '\n':
                in_line = False
                out.append(ch)
            i += 1
            continue
        if in_block:
            if ch == '*' and nxt == '/':
                in_block = False
                i += 2
            else:
                i += 1
            continue
        if in_str:
            out.append(ch)
            if ch == '\\' and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
        elif ch == '/' and nxt == '/':
            in_line = True
            i += 2
            continue
        elif ch == '/' and nxt == '*':
            in_block = True
            i += 2
            continue
        else:
            out.append(ch)
        i += 1
    return out


def normalize(text):
    lines = []
    for line in ''.join(strip_comments(text)).splitlines():
        line = line.rstrip()
        if line.strip():
            lines.append(line)
    return lines


def main():
    files = sys.argv[1:]
    if not files:
        diff = subprocess.run(['git', 'diff', '--name-only', 'HEAD', '--', '*.sv'],
                              capture_output=True, text=True, check=True).stdout
        files = [f for f in diff.split() if f]
    bad = 0
    for path in files:
        try:
            old = subprocess.run(['git', 'show', f'HEAD:{path}'],
                                 capture_output=True, text=True, check=True).stdout
        except subprocess.CalledProcessError:
            print(f"NEW   {path} (untracked at HEAD, nothing to compare)")
            continue
        with open(path) as fh:
            new = fh.read()
        if normalize(old) == normalize(new):
            print(f"OK    {path}")
        else:
            print(f"CODE  {path}  <-- code changed, not comments only")
            bad += 1
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
