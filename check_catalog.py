#!/usr/bin/env python3
"""Checks a freshly built catalogue before update.ps1 lets it replace v1/.

    python check_catalog.py <new v1 folder> <current v1 folder> [min share, default 0.9]

Refuses (exit 1, "Problem:" lines) a build the app could not read, or one that lost a lot of books:
- index.json must be format 1 and list only file names the app accepts (Catalog.SAFE_NAME);
- every listed file must exist, have the listed size in bytes, be format 1 of the listed language and
  hold the listed number of books, each with an id and a title; no unlisted books-*.json;
- the total, and every language that had at least BIG_LANGUAGE books, must keep at least min share of
  its current count. A smaller language that disappears is only reported.
Standard-library Python 3, like the generator.
"""
import json
import os
import re
import sys

SAFE_NAME = re.compile(r"[A-Za-z0-9._-]+\Z")  # the app's Catalog.SAFE_NAME
FORMAT = 1
BIG_LANGUAGE = 100


def read_index(folder):
    with open(os.path.join(folder, "index.json"), encoding="utf-8") as f:
        return json.load(f)


def check_files(folder, index):
    """Problems that would make the app fail to read the catalogue in [folder]."""
    problems = []
    if index.get("format") != FORMAT:
        problems.append(f"index.json: format {index.get('format')!r}, expected {FORMAT}")
    listed = set()
    for lang in index.get("languages", []):
        code, name = lang.get("code", ""), lang.get("file", "")
        if not (isinstance(code, str) and SAFE_NAME.match(code) and isinstance(name, str) and SAFE_NAME.match(name)):
            problems.append(f"index.json: unsafe language {code!r} or file name {name!r}")
            continue
        listed.add(name)
        path = os.path.join(folder, name)
        if not os.path.isfile(path):
            problems.append(f"{name}: listed but missing")
            continue
        with open(path, "rb") as f:
            raw = f.read()
        if len(raw) != lang.get("bytes"):
            problems.append(f"{name}: {len(raw)} bytes, index says {lang.get('bytes')}")
        try:
            data = json.loads(raw.decode("utf-8"))
        except ValueError as e:
            problems.append(f"{name}: not valid JSON ({e})")
            continue
        if data.get("format") != FORMAT or data.get("lang") != code:
            problems.append(f"{name}: format {data.get('format')!r} / lang {data.get('lang')!r}, expected {FORMAT} / {code}")
        books = data.get("books")
        if not isinstance(books, list):
            problems.append(f"{name}: no book list")
            continue
        if len(books) != lang.get("count"):
            problems.append(f"{name}: {len(books)} books, index says {lang.get('count')}")
        bad = [b for b in books
               if not isinstance(b, dict) or not isinstance(b.get("id"), int) or isinstance(b.get("id"), bool)
               or not isinstance(b.get("t"), str) or not b["t"].strip()]
        if bad:
            problems.append(f"{name}: {len(bad)} books without an id or title, first {bad[0]!r}")
    stray = sorted(f for f in os.listdir(folder) if f.startswith("books-") and f not in listed)
    if stray:
        problems.append(f"files not in index.json: {', '.join(stray)}")
    return problems


def counts(index):
    return {lang.get("code"): lang.get("count", 0) for lang in index.get("languages", [])}


def check_sizes(old, new, min_share):
    """(problems, warnings) comparing book counts of the current catalogue [old] and the build [new]."""
    problems, warnings = [], []
    old_total, new_total = sum(old.values()), sum(new.values())
    if new_total < old_total * min_share:
        problems.append(f"total: {old_total} -> {new_total} books (below {min_share:.0%})")
    for code, count in sorted(old.items(), key=lambda kv: -kv[1]):
        now = new.get(code, 0)
        if count >= BIG_LANGUAGE and now < count * min_share:
            problems.append(f"{code}: {count} -> {now} books (below {min_share:.0%})")
        elif now == 0:
            warnings.append(f"{code} ({count} books) is no longer in the catalogue")
    return problems, warnings


def main(argv):
    if len(argv) not in (3, 4):
        print(__doc__, file=sys.stderr)
        return 2
    new_folder, old_folder = argv[1], argv[2]
    min_share = float(argv[3]) if len(argv) == 4 else 0.9
    new_index, old_index = read_index(new_folder), read_index(old_folder)
    old, new = counts(old_index), counts(new_index)
    print(f"Books: {sum(old.values())} -> {sum(new.values())} (English {old.get('en', 0)} -> {new.get('en', 0)}), "
          f"languages {len(old)} -> {len(new)}")
    problems = check_files(new_folder, new_index)
    size_problems, warnings = check_sizes(old, new, min_share)
    for w in warnings:
        print(f"Warning: {w}")
    problems += size_problems
    for p in problems:
        print(f"Problem: {p}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
