# Page67 book catalogue

Static JSON files that the [Page67](https://github.com/zlum) Android reader downloads to show its list of
free books. Served by GitHub Pages at `https://zlum.github.io/page67-catalog/v1/`.

- `v1/index.json`: format number, build date, and per language: code, book count, file name, size.
- `v1/books-<lang>.json`: that language's books, most downloaded first, one book per line:
  `{"id":1342,"t":"Pride and Prejudice","a":"Jane Austen","n":190246,"kb":24254}`
  (Project Gutenberg ebook number, title, author, downloads in the last 30 days, EPUB size in KB).

Only text books that are public domain in the USA and have an EPUB3 file are listed. The data comes from
Project Gutenberg's offline catalogue (public domain). The app downloads a book from gutenberg.org only
when its user taps it.

## Updating (about once a month)

Run `update.ps1` from PowerShell. It downloads Project Gutenberg's offline catalogue (only when it is
newer than the local copy), runs the generator from the app repository (`../page67/tools/catalog/build_catalog.py`,
standard-library Python), checks the build with `check_catalog.py`, replaces `v1/` and commits only `v1/`.
The check refuses a build the app could not read (missing or unlisted files, sizes or counts that differ
from `index.json`, invalid JSON, unsafe file names) or one that is more than 10% smaller in total or in any
language of 100+ books. It refuses to start while files are staged for commit.

    .\update.ps1            # build, check, commit locally
    .\update.ps1 -Push      # the same, then push (GitHub Pages publishes it a minute later)
    .\update.ps1 -NoCommit  # build and check only

The format number in the path (`v1`) changes only when old app versions could no longer read the files.
