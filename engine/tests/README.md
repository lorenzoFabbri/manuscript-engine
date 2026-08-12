# tests/

Two things are checked: that each filter still transforms the document the way it did, and that the built DOCX still contains the manuscript.

## Golden-file tests

`run-tests.sh` runs each filter over a fixed input and diffs the result against a committed expected output. A case is a directory:

```
cases/<filter-name>/<case-name>/
  input.md
  expected-stdout.md
```

The filter is chosen by the directory name, so `cases/docx-tweaks/basic/` runs `filters/docx-tweaks.lua`. Both files are required; a case without an expected output fails rather than silently passing.

Expected outputs are calibrated against the Pandoc version in the requirements. After a Pandoc upgrade, regenerate and read the diff before committing it — a change there is either a Pandoc behaviour change worth knowing about or a real regression:

```sh
cd cases/<filter>/<case>
pandoc input.md --from markdown --to markdown \
  --lua-filter ../../../filters/<filter>.lua > expected-stdout.md
```

`zotero.lua` has no golden test. It resolves citation keys against a running Zotero instance over HTTP, so its output depends on a library that is not in the repository. Test it by building with `make docx-live` and opening the result.

## Extractability

`docx-extractable.sh` compares the built DOCX against `main.md`. A build can succeed and still be wrong: a filter drops a section, the split keeps the wrong half, or field markup makes the text unreadable to the parsers journals run over a submission.

It checks that both documents contain extractable text, that neither has lost a substantial fraction of the source, that neither has duplicated it, and that the supplement is in `supplement.docx` and not in `main.docx`.

The bounds are asymmetric on purpose. A build legitimately adds words the source does not have — the author block, the rendered reference list, caption prefixes — so growth is expected and loss is not.

It needs a build, so `make check` builds first.

## Exit codes

`0` all passed, `1` a failure, `2` the harness could not run at all.
