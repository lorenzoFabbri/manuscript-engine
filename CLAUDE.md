# Working on this repository

This file is for developing the template. `make init` deletes it, so a paper cloned from here never carries it.

## What this is

A paper template. The repository root is the paper — `main.md`, `paper.yml`, `references.bib`, `figures/`, `tables/` — and `engine/` holds the machinery that builds it. Someone clones this, runs `make init`, and writes.

Two properties are the point of the whole thing, and changes that weaken either are not worth making:

**`paper.yml` is the only file a paper edits.** If a new setting appears, it goes in `paper.yml`, read by the Makefile with `yq` and handed to pandoc as `--metadata-file`. Do not add a Make variable, an environment variable or a second config file.

**A build touches nothing but the local machine.** No fetching styles, no checking for updates, no network. `make docx-live` and `make bib` talk to Zotero on `127.0.0.1:23119` and are the only exceptions; both fail with a clear message when it is not running.

## Where things live

| | |
|---|---|
| `engine/pipeline.yml` | filter order, as data. The driver reads it; adding a filter is an append. |
| `engine/run-pipeline.sh` | invokes pandoc, once per output, twice for DOCX |
| `engine/filters/` | one job each. `README.md` there explains each and how to add one. |
| `engine/styles/` | CSL files, and `submission-rules/` per journal |
| `engine/tests/` | four complete papers, a golden diff, and checks against the source |
| `engine/templates/` | the Typst theme, and where a Word reference-doc goes if you add one |

## Rules that are easy to break by accident

Filters transform the document tree and nothing else. Cross-references belong to pandoc-crossref, citation rendering to citeproc. Do not reimplement either in Lua, and do not add prose-checking to a build step.

`main-supplement-split.lua` runs last. Every other filter must see the whole document, or a cross-reference from the main text into the supplement stops resolving.

`crossref-preprocess.lua` runs before pandoc-crossref, and citeproc runs after both. Reorder any of that and `@fig:` labels get treated as citation keys.

Two rules about filters that have been broken here before, both silently. A filter never rebuilds a caption from stringified text — it prepends to the inlines the author wrote, or emphasis, maths and citations inside captions are destroyed and the citation vanishes from the bibliography. And a filter walks the whole document, not `doc.blocks`, or anything nested inside a div is skipped.

Changing a filter means regenerating the goldens in the same commit with `make check-regenerate`, then reading the diff. If you cannot explain a change, it is a regression.

The tests build four complete papers **with the driver the Makefile uses**, so what is tested is what ships. An earlier harness assembled the filter list itself, ignored `target:`, and never ran citeproc or `strip-metadata.lua` — it attested to a combination no build performed, which is how checklist anchoring came to have no coverage while its golden recorded the un-anchored heading as correct.

Alongside the goldens, `engine/tests/check-faithful.py` compares each built document against the manuscript it came from. Those checks take their expectations from the source, so regenerating a golden cannot make a bug into the expectation. Add a check the same way the existing ones were built: reintroduce the bug it is for, and confirm it fails.

Three filters are vendored from upstream projects and carry local modifications, all recorded in `engine/filters/README.md`. They have been reformatted to the layout used here, so refreshing one means re-applying its changes rather than taking a diff — and `zotero.lua`'s added `author_in_text_name` is the one that will be lost if you do not read that list first.

## Before committing

```sh
make lint    # shellcheck, ruff, yamllint
make check   # build all four test papers, diff them, and check them against their sources
```

`make check` takes about ten seconds and builds twelve documents.

## Journal profiles

A profile holds what the journal wants a file to be called and what it requires alongside the manuscript. **Word and reference limits do not belong here** — they live in the paper's own `paper.yml` under `build.limits`, because a limit read from a publisher's page goes stale and the corpus would expire all on one day. An unrecognised key in a profile is an error, not an ignored line.

Every profile carries `verified` and `source_url`, and a `checked` date once someone has read the publisher's page. Never write something you have not read on the publisher's own page. `verified: false` with empty values is correct and useful; a plausible guess is neither. Four profiles are currently unverified because the publishers block automated requests.

## Testing a change to init

`make init` is destructive, removes itself, and can rewrite git history. Test it on a copy. Answers are read from stdin in the order prompted; the last one decides whether to replace the template's history, so `n` keeps it.

```sh
rm -rf /tmp/t && git clone -q . /tmp/t && cp engine/init-paper.sh /tmp/t/engine/
cd /tmp/t && ./engine/init-paper.sh /tmp/t <<< $'Title\nShort\nName\nemail\norcid\nAffiliation\naje\nvancouver\ncollection\nn\n'
```

Clone rather than copy, or the git-history branch is never reached. Copy the working-tree `init-paper.sh` over the clone's, or you will be testing the committed version instead of your change. Answering `y` discards the clone's remote along with its history.
