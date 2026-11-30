# Working on the engine

This file is for developing the engine in its own repository. When the engine is read from inside a paper, none of the rules below apply. A paper carries a copy of this file wherever it mounts the engine (`engine/CLAUDE.md` in paper-template, `manuscript/engine/CLAUDE.md` in a study repository), because a submodule arrives whole, and Claude Code loads that copy as soon as it reads a file in the directory. In a paper, never edit anything under the engine directory: make the change in the manuscript-engine repository, release it, and move the paper's pin.

## What this is

The build machinery for a paper, and nothing else. The paper itself — `main.md`, `paper.yml`, `references.bib`, `figures/`, `tables/` — lives in [paper-template](https://github.com/lorenzoFabbri/paper-template), which pins this repository as a submodule at `engine/`.

Three properties are the point of the whole thing, and changes that weaken any of them are not worth making:

`paper.yml` is the only file a paper edits. If a new setting appears, it goes in `paper.yml`, read by the paper's Makefile with `yq` and handed to pandoc as `--metadata-file`. Do not add a Make variable, an environment variable or a second config file, and do not add anything to this repository that a paper would have to edit — a paper cannot commit a change here.

A build touches nothing but the local machine. No fetching styles, no checking for updates, no network. The live-citation build (`make docx-live` in a paper, `--bib-mode live` in the driver) and `refresh-bib.sh` talk to Zotero on `127.0.0.1:23119` and are the only exceptions; both fail with a clear message when it is not running. Moving a paper to a newer engine is `git submodule update --remote`, an act the author takes deliberately, never something a build does.

Every dependency is a binary on `PATH`, never a library inside an interpreter. The Python here uses the standard library only and reads YAML through `yq`, which the build already requires. A paper runs `make submit` against whatever `python3` it finds, so an interpreter upgrade that empties site-packages must not be able to stop a finished paper from building. Do not add an `import` that pip would have to satisfy.

## Where things live

| Path | What it holds |
|---|---|
| `document.mk`, `study.mk` | the build targets a document's Makefile, and a study root's, include; `linters.mk` pins the linters both they and the engine's `Makefile` run |
| `pipeline.yml` | filter order, as data. The driver reads it; a new filter is inserted where it must run, never after `main-supplement-split`. |
| `run-pipeline.sh` | invokes pandoc, once per output, twice for DOCX |
| `filters/` | one job each. `README.md` there explains each and how to add one. |
| `styles/` | CSL files, and `submission-rules/` per journal |
| `tests/` | the complete papers under `tests/papers/`, each with its recorded rendering, and checks against the source; the study under `tests/study/`, built from an engine one level up; the documents under `tests/results-cases/`, which must stop on a number they cannot trace; those under `tests/citation-cases/`, which must stop on an in-text citation a numeric style would print without its author; the live-citation document under `tests/live/`, built with a stand-in for Zotero's answer |
| `templates/` | the Typst theme, and where a Word reference-doc goes if you add one |
| `crossref.yml` | pandoc-crossref's caption settings; it reads them only from a metadata file |

## Rules that are easy to break by accident

The engine assumes nothing about where it sits. A study repository keeps several documents in folders of their own beside one engine at `../engine`, and none of those folders is the top of the git repository. So a script finds the engine's files from its own location, takes every path into the document as an argument, and writes only where it is told to; never reach for `..`, the git top level, or a file beside the document folder. `tests/check-study.sh` builds that layout with everything outside the document locked, so a change that does any of these fails `make check`.

Filters transform the document tree and nothing else. Cross-references belong to pandoc-crossref, citation rendering to citeproc. Do not reimplement either in Lua, and do not add prose-checking to a build step.

`main-supplement-split.lua` runs last of the filters in `pipeline.yml`. Every other filter must see the whole document, or a cross-reference from the main text into the supplement stops resolving.

`crossref-preprocess.lua` runs before pandoc-crossref, and citeproc runs after both. Reorder any of that and `@fig:` labels get treated as citation keys.

Two rules about filters fail silently when broken. A filter never rebuilds a caption from stringified text: it prepends to the inlines the author wrote, because a rebuilt caption loses its emphasis, maths and citations, and a citation lost there also drops out of the bibliography. And a filter walks the whole document rather than only `doc.blocks`, or anything nested inside a div is skipped.

Changing a filter means regenerating the recorded renderings, `tests/papers/*/expected-main.md` and `expected-supplement.md`, in the same commit with `make check-regenerate`, then reading the diff. A change in that diff you cannot explain is a regression.

The tests build every paper through `document.mk`, and so with `run-pipeline.sh` and `pipeline.yml`, the targets, driver and filter order a real build uses, so what is tested is what ships. A harness that assembled its own filter list would test a combination no build performs; keep the tests on `document.mk`. The cases under `tests/results-cases/` and `tests/citation-cases/` call the driver directly, since they test what the filters stop on and carry no `references.bib`.

`document.mk` and `study.mk` are an interface as well as code. Papers and studies include them by name, set `ENGINE` and nothing else, use `ROOT`, `ENGINE_DIR`, `SHELLCHECK` and `YAMLLINT` in targets of their own, and append to `help::`. Renaming any of these breaks every document that moves its pin, so it is a major version.

Alongside the recorded renderings, `tests/check-faithful.py` compares each built document against the manuscript it came from. Those checks take their expectations from the source, so regenerating a rendering cannot make a bug into the expectation. Add a check the same way the existing ones were built: reintroduce the bug it is for, and confirm it fails.

Three filters are vendored from upstream projects, all recorded in `filters/README.md`. Each has been reformatted to the layout used here and two carry behavioural changes, so refreshing one means re-applying its changes rather than taking a diff — and `zotero.lua`'s added `author_in_text_name` is the one that will be lost if you do not read that list first. `zotero.lua` also carries a vendored copy of lunajson inside it, under its own MIT notice; both notices have to travel with the file.

## Before committing

```sh
make lint    # shellcheck, ruff, yamllint
make check   # build every test paper, diff it, and check it against its source
```

`make check` takes about twenty seconds. For each paper under `tests/papers/`, and each document of the study under `tests/study/`, it builds the main DOCX, the supplementary DOCX and the PDF. Each document under `tests/results-cases/` and `tests/citation-cases/` it builds to DOCX, and each with a `fails-with` file must stop with the message that file states.

## Journal profiles

A profile holds what the journal wants a file to be called and what it requires alongside the manuscript. Word and reference limits do not belong here: they live in the paper's own `paper.yml` under `build.limits`, because a limit read from a publisher's page goes stale, and limits kept in the engine would all go stale together where the author about to submit cannot see them. The checklists a profile requires are its usual article's; a paper whose design needs others names them under `build.checklists` in its `paper.yml`, which replaces the profile's list, so no paper has to edit a profile. An unrecognised key in a profile is an error, not an ignored line.

Every profile carries `verified` and `source_url`, and a `checked` date once someone has read the publisher's page. Never write a value you have not read in the publisher's own text; where that text came from an archived copy, say so in `special_requirements`. `verified: false` with empty values is correct and useful; a plausible guess is neither. Most profiles are unverified, because most publishers refuse automated requests and a summarising fetcher does not read a page word for word; `styles/submission-rules/README.md` names those whose page could not be read at all.

## Cutting a release

Papers pin commits of this repository, so a release is a promise rather than a convenience.

```sh
make lint && make check
# in CHANGELOG.md, rename "## Unreleased" to "## X.Y.Z", commit
git tag vX.Y.Z
git branch -f release vX.Y.Z
git push origin main release vX.Y.Z
```

Three invariants hold the submodule design up:

`release` only ever points at a tagged commit. Papers follow it with `git submodule update --remote`, and a `release` that pointed at unreleased work would hand them a version nobody released.

A tag is never moved and never deleted. A paper's gitlink must stay reachable from a ref this repository advertises, or `git clone --recurse-submodules` of that paper fails with "did not contain <sha>" and the paper is unbuildable for everyone except the machine that wrote it.

Never force-push `main`. Same reason: a pin can name any commit on it.

The version number is about what a paper would notice. A filter whose output changes is a minor bump at least, because the paper's built document changes with it.
