# tests/

Two things are checked: that the pipeline still turns a manuscript into the same document, and that the built DOCX still holds the manuscript.

## Golden tests

`run-tests.sh` runs each case through **every filter in `pipeline.yml`, in declared order**, exactly as a build does, and diffs the result against a committed expectation.

Whole manuscripts rather than one filter at a time, because the failures that matter happen between filters: a caption rebuilt by one filter before another reads it, an item numbered in the wrong sequence, a reference that resolves only when its target sits at the top level. A per-filter suite cannot see any of those by construction.

A case is a directory:

```
cases/<case-name>/
  main.md                  the manuscript
  paper.yml                optional; metadata for this case
  expected-main.md         the main pass
  expected-supplement.md   optional; the supplement pass
```

An empty render fails rather than passing. Diffing an empty output against an empty expectation is how a crashed filter looks like a green suite.

### The cases

| Case | What it holds against |
|---|---|
| `full-manuscript` | the whole authoring surface: authors, abstract, citations, a figure, a table placeholder, a checklist class, a co-author note, a supplement |
| `rich-captions` | a caption containing emphasis, bold and a citation. A filter that rebuilds captions from plain text destroys all three, and the citation silently disappears from the bibliography |
| `nested-structure` | a table inside a styled div and another inside a blockquote. A filter that walks only top-level blocks numbers neither |
| `no-supplement` | a paper with no supplementary material — an editorial, a comment. It must build, and it must not be measured as though something is missing |

### Regenerating

Expected output is a function of the pandoc and pandoc-crossref that produced it, and those two move together. The harness prints both versions on every run, so a diff after an upgrade reads as an upgrade.

```sh
./run-tests.sh --regenerate
```

Then read the diff before committing it. If you cannot explain a change, it is a regression, not a new expectation.

## Extractability

`docx-extractable.sh` checks what the DOCX writer does after the filters: that the binary a journal receives contains readable text, and that the split put each half in the right file. The boundary heading is read from the manuscript by identifier, so renaming it or giving it attributes changes nothing.

Length is deliberately not compared. A build legitimately adds an author block and a reference list and legitimately drops the supplement, so any ratio wide enough to accept a short comment is too wide to catch anything. The golden suite is what notices missing content.

It needs a build, so `make check` builds first. `make check-filters` runs the golden suite alone, which needs neither a build nor a bibliography.

## Exit codes

`0` all passed, `1` a failure, `2` the harness could not run at all.
