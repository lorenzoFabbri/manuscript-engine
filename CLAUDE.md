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
| `engine/tests/` | golden-file harness and the DOCX extractability gate |
| `engine/templates/` | Word style map and Typst theme |

## Rules that are easy to break by accident

Filters transform the document tree and nothing else. Cross-references belong to pandoc-crossref, citation rendering to citeproc. Do not reimplement either in Lua, and do not add prose-checking to a build step.

`main-supplement-split.lua` runs last. Every other filter must see the whole document, or a cross-reference from the main text into the supplement stops resolving.

`crossref-preprocess.lua` runs before pandoc-crossref, and citeproc runs after both. Reorder any of that and `@fig:` labels get treated as citation keys.

Changing a filter means updating its golden file in the same commit. Regenerate it, then read the diff — if you cannot explain the change, it is a regression.

Three filters are vendored from upstream projects and carry local modifications recorded in `engine/filters/README.md`. Do not reformat them; a future refresh from upstream has to stay diffable.

## Before committing

```sh
make lint    # shellcheck, ruff, yamllint
make check   # golden files, then the extractability gate against a real build
```

`make check` builds first, because the gate reads `build/`.

## Journal profiles

Every file in `engine/styles/submission-rules/` carries `verified`, `checked` and `source_url`. Never write a limit you have not read on the publisher's own page. `verified: false` with empty values is correct and useful; a plausible guess is neither. Four profiles are currently unverified because the publishers block automated requests.

## Testing a change to init

`make init` is destructive and removes itself. Test it on a copy:

```sh
tar --exclude=.git --exclude=build -cf - . | (mkdir -p /tmp/t && cd /tmp/t && tar -xf -)
cd /tmp/t && ./engine/init-paper.sh /tmp/t <<< $'Title\nShort\nName\nemail\norcid\nAffiliation\naje\nvancouver\n'
```
