# manuscript-engine

The machinery that turns a Markdown manuscript into a submission-ready DOCX, a Typst PDF, and a journal-shaped bundle. It is not a paper and it is not a template: it is the engine a paper pins.

To write a paper, clone [paper-template](https://github.com/lorenzoFabbri/paper-template) instead. It carries this repository as a submodule at `engine/`, and everything below describes what it finds there.

Cloning this repository on its own gives you the machinery and no manuscript to run it against. That is the right thing to clone to work *on* the engine, since `make check` builds the complete papers under `tests/papers/`, and the wrong thing to clone to write a paper.

## How a paper consumes it

A paper records the engine as a git submodule pinned to one commit, so the same source and the same pin produce the same document whenever it is rebuilt:

```
[submodule "engine"]
	path = engine
	url = https://github.com/lorenzoFabbri/manuscript-engine.git
	branch = release
```

`release` only ever points at a tagged release, so a paper that asks for a newer engine gets one that was tagged rather than whatever `main` happened to be:

```sh
git submodule update --remote engine
git -C engine describe --tags        # what you moved to
git add engine && git commit -m "Engine $(git -C engine describe --tags)"
```

`CLAUDE.md`, under "Cutting a release", gives the rules that keep every pinned commit reachable. A paper that never runs that update stays on the commit its gitlink records. Nothing here checks for updates, and no build reaches the network except the two that say so: the live-citation build, `make docx-live`, and `refresh-bib.sh`, both of which talk to Zotero on `127.0.0.1` and nowhere else.

What a rebuild cannot promise is that a *different* pandoc gives the same bytes. The pin fixes the engine, not the toolchain around it; `tests/papers/TOOLING` records the pandoc, pandoc-crossref and typst versions the recorded renderings of the test papers were made with, and `make check` says so when yours differ.

## A study with several documents

A study repository holds one folder per document, such as `protocol/`, `analysis-plan/` and `manuscript/`, each with its own `paper.yml`, `main.md`, `references.bib`, `figures/` and `tables/`, and one engine submodule at its root, `engine/`. Every document therefore builds against the same pinned commit. A document is built from the study root with `make -C protocol docx`, and every other target the same way, and its outputs go to its own `build/`.

The engine relies on one thing only: that it runs with the document folder as the working directory, which `make -C` arranges. Each script finds its own files from where it sits, and every path into the document reaches it as an argument, so the engine can sit inside the document folder, as it does in a single paper, or one level above it, as it does in a study, and the document folder need not be the top of the git repository.

## A document's Makefile

The build targets live in the engine, in `document.mk`, so moving a document's pin moves its build logic with it and a fix reaches every document that moves. A document's Makefile names the engine and includes that file:

```make
ENGINE := engine
ifeq ($(wildcard $(ENGINE)/document.mk),)
$(error $(ENGINE)/ is empty: the engine is a git submodule. Run: git submodule update --init)
endif
include $(ENGINE)/document.mk
```

`ENGINE` is `engine` for a paper at the root of its repository and `../engine` for a document in a study. It must hold no space, since make splits an `include` on whitespace; the folders above the document may. The guard is in the document's own Makefile because an engine that was never checked out cannot report its own absence. `make help` lists the targets: `docx`, `docx-live`, `pdf`, `bib`, `submit`, `check`, `lint` and `clean`. A Makefile may add its own targets after the include, and a `help::` rule there appends to the list. `make init`, which turns a fresh clone of paper-template into a paper, belongs to the template; run in a document, it says in one line that the folder is already a document and changes nothing.

A paper made from paper-template before engine 3.6.0 has a Makefile that defines `docx`, `pdf` and the other targets itself and never includes `document.mk`. Moving that paper's pin brings it the engine's filters, driver and packager, but the targets stay as they were copied, so a fix to `document.mk` never reaches it. Replace that Makefile with the five lines above, keeping any target of its own after the include, and run `make help` to see the targets it now has.

`make docx` writes `build/main.docx`, and `build/supplement.docx` when the manuscript has a supplement: everything from the heading labelled `{#sec:supp}` on. A document without that heading, such as a protocol or an editorial, gets no supplementary DOCX, and nor does one with nothing after it, as a paper just cloned has; the build says which in one line; a supplementary DOCX left in `build/` by an earlier build is removed, and `make submit` packages none.

## Numbers between builds

Each `make docx` and `make docx-live` also writes `build/numbering.tsv`: every figure, table and equation label, in document order, with the number the document prints for it, separated by a tab.

```
fig:flow	Figure 1
tbl:baseline	Table 1
fig:balance	Figure 4
tbl:sensitivity-supp	Table S1
eq:model	Equation 1
```

Keep the file from the build a revision starts from, and compare it with the new one, `diff old.tsv build/numbering.tsv`, to write "Figure 3 is now Figure 4" in a response to reviewers. A section label is not listed, since a section reference prints the heading's title rather than a number.

The root of a study includes `study.mk` the same way, with `ENGINE := engine` and `study.mk` in place of `document.mk`. It treats every folder directly under the root that holds a `paper.yml` as a document, so there is no list of documents to keep: `make docs` builds the DOCX and the PDF of each, `make <folder>` one of them, `make lint` and `make clean` run in each, and `make check` runs the engine's suite once. A document folder's name must hold no space.

`tests/study/document.mk` and `tests/study/root.mk` are those two Makefiles as a study carries them, and `make check` builds every test paper through `document.mk` and the test study from its root through `study.mk`.

## Page layout

The DOCX and the PDF are laid out for review unless `paper.yml` says otherwise: lines numbered continuously through the document, double spacing, and the page number at the foot of every page, so a reviewer can cite "page 4, line 112" in either file. Three settings under `build:` change that, and each applies to both outputs:

```yaml
build:
  line-numbers: true     # or false
  line-spacing: double   # single, 1.5 or double
  page-numbers: true     # or false
```

Any other value stops `make docx`, `make pdf`, `make docx-live` and `make submit` with exit 3, naming the setting and the values it takes. The pages are A4 in both, unless a Word reference document names another size for the DOCX. In the DOCX the layout is written into a copy of the reference document in force, `build/reference-layout.docx`, and the DOCX is built against the copy; a `reference-doc.docx` beside `paper.yml` is read and never changed. `templates/README.md` says what the copy changes. In the PDF the Typst theme sets the layout.

A table of contents, `toc: true` in `paper.yml`, is a field in the DOCX that Word fills. Word asks on opening whether to update the document's fields; Yes fills the contents, and No leaves it empty until it is updated from its right-click menu.

## Citation style

`build.csl` in `paper.yml` names the citation style, for every build. It is either one of the four styles the engine ships, `ama`, `apa`, `nature` and `vancouver`, which `styles/README.md` describes, or the path to a `.csl` file of the paper's own, from the folder `paper.yml` is in:

```yaml
build:
  csl: styles/my-journal.csl     # or a name: vancouver
```

Without `build.csl`, or with it empty, the paper cites in APA. A name the engine does not ship, or a path to a file that is not there, stops the build with exit 3 before anything is built, naming what `build.csl` gave and the four names.

## The abstract and the keywords

An abstract is written at the top of `main.md` as a div, or given in `paper.yml` as `abstract:`:

```markdown
::: {.style-abstract}
**Background.** …
:::
```

Either is headed in the DOCX and the PDF with `abstract-title` from `paper.yml`, or without it with the word for "Abstract" in the document's `lang`, such as "Résumé" under `lang: fr`. In the DOCX the heading is a paragraph in Word's "Abstract Title" style rather than a heading, so it takes no section number and no place in a table of contents, and `make submit`, which counts the words `main.md` and `paper.yml` hold, counts none of its words. A heading you write directly above the div is taken as the abstract's own, and no second one is added; an empty div, as in a paper just cloned, has no heading.

The keywords `paper.yml` lists are printed as the abstract's last line, "Keywords: air pollution, bladder cancer, cohort study", in the DOCX and the PDF:

```yaml
keywords: [air pollution, bladder cancer, cohort study]
```

The line closes the abstract div, or the abstract given in `paper.yml`, and takes the abstract's style. In a document without an abstract it follows the byline. `keywords: []` prints no line, and `make submit` counts none of its words as the abstract's. The label is "Keywords:" whatever the document's language, as the byline's "Correspondence:" is.

## In-text citations under a numeric style

`@key showed` asks for the author's name in the sentence. An author-date style such as APA prints it, "Dickerman et al. (2020) showed", but a numeric style's citation has no names in it, so citeproc prints "(2) showed". Under a numeric style, which includes Vancouver, AMA and Nature, write the name yourself before a bracketed citation, in the form the journal uses:

```markdown
Dickerman et al. [@dickerman2020] applied the idea.
```

and bracket the key, `[@dickerman2020]`, where the sentence needs only the number. The build stops on an in-text `@key` under a style whose Citation Style Language (CSL) file declares `citation-format="numeric"`, in `make docx`, `make pdf` and `make docx-live` alike, and names each key with its line, so a sentence that stops one of the three builds stops the other two.

## Citations in the supplement

The main text and the supplement number their citations separately, each from 1, and each has its own reference list holding the works it cites, in the DOCX pair and in the PDF alike. The main text's list stands where `::: {#refs}` stands, or where the engine places one, before the supplement heading; the supplement's closes the supplement. A work cited in both halves is in both lists, with a number in each.

## Tables

A table made in R goes into the manuscript as a placeholder, a div holding the table's caption and labelled with the table's name:

```markdown
::: {#tbl:baseline}
Baseline characteristics of the analytic sample.
:::
```

The placeholder names its file, `tables/baseline.docx`, a Word table written from R. `make docx` and `make pdf` set the table's content under its caption, so co-authors read every table in place; save the table without a caption of its own, since the caption is the placeholder's. A placeholder whose file is not there yet is warned about, naming the file to add, and printed as its caption alone. A table written in the manuscript, `: Caption {#tbl:label}`, needs no file, and is numbered in one sequence with the placeholders.

A table taller than a page continues on the next, in the DOCX and the PDF, with its header row repeated on each page and its caption above its first rows. In the PDF, a table that fits on a page is kept whole, and moves to the next page when it starts too low on this one.

## Landscape pages

A table too wide for a portrait page goes on landscape pages inside a div of the class `landscape`, which may hold a placeholder, a table written in the manuscript, several tables, figures or prose:

```markdown
::: {.landscape}
::: {#tbl:effects}
Associations by year of follow-up.
:::
:::
```

What the div holds starts on a new page turned on its side, in the DOCX and the PDF, and the page after it is portrait again. Captions, labels, cross-references and numbering are as they would be without the div, and a table taller than a page continues on more landscape pages, its header row repeated. The page numbers, the running head and the line numbers go on across the landscape pages. A landscape div works in the main text and in the supplement, and inside a div of a Word style, such as `::: {.style-discussion}`, which is split around it. One inside a list, a block quote, a table, a figure, a footnote or another landscape div stops the build with exit 5, naming its line, and so does one holding the heading `{#sec:supp}`, since the main text and the supplement are separate files. In the manuscript `make submit` builds with tables at the end, a table from a landscape div is set at the end on a landscape page.

In the DOCX the div becomes a section of its own, between section breaks, whose page is the reference document's turned, with the same margins and footers. Its last section, after the last landscape pages, takes the reference document's settings as they stand, so a reference document whose first page has a header of its own, or which restarts the page numbers, does that again there.

## Figures in a journal's format

A journal may ask for figures as EPS, PDF or TIFF. Keep that file as the figure, `![…](figures/dag.tif){#fig:dag}`, and save a PNG of it beside it under the same name, `figures/dag.png`. Word may not display a PDF or an EPS, and Typst reads neither an EPS nor a TIFF, so `make docx` and `make pdf` show the PNG. Without a PNG beside it the build warns, naming the PNG to add; the DOCX keeps the original, and the PDF prints a line naming the PNG in place of an EPS or a TIFF.

`make submit` sends the journal the format its profile asks for, whichever of the two files the manuscript names: the original when the profile accepts it or names no format, the PNG when the profile accepts the PNG and not the original, and the original, with a warning, when it accepts neither. `.tif` and `.tiff` count as one format, as do `.jpg` and `.jpeg`.

## The manuscript a journal receives

`make submit` builds the manuscript again for the journal named in `paper.yml`, into `build/submission/`, and packages it with the figures, tables, cover letter and checklists the journal needs; `build/main.docx` stays as co-authors read it. A journal may want tables at the end of the manuscript or as files of their own, and figure legends in place or after the references, so the manuscript is built with tables and figures each in place, at the end, or as captions with separate files. `build.placement` in `paper.yml` chooses, else the journal's profile where its page says, else captions with separate files. `styles/submission-rules/README.md` describes the three forms, and `make submit` prints the one it used for each kind and where it came from.

`build.journal` names the journal's profile: one of the engine's, in `styles/submission-rules/`, or one the paper keeps in `submission-rules/<journal>.yml` beside `paper.yml`, which is used before the engine's of the same name. `make submit` prints which file it used, and a journal with neither stops it, listing the names in both folders. `styles/submission-rules/README.md` gives a profile's schema.

The journal's word and reference limits are the paper's to record, under `build.limits` in `paper.yml`, as `styles/submission-rules/README.md` describes. Over a limit `make submit` stops and packages nothing; the way past it is to cut the text or, where the journal's page allows more, to raise the limit there, and no option skips the check.

A figure in several panels is a div labelled as the figure, holding its panels, each an image, and closing with the figure's caption:

```markdown
::: {#fig:exposure}
![Men.](figures/exposure-men.png){#fig:exposure-men}

![Women.](figures/exposure-women.png){#fig:exposure-women}

Exposure by year of follow-up.
:::
```

The manuscript prints it as one figure, with its panels lettered a and b under their images and its caption reading "**Figure 2.** Exposure by year of follow-up. (a) Men. (b) Women.", so end the caption you write with its full stop. `@fig:exposure-men` prints "Figure 2a", and `build/numbering.tsv` lists the figure and each panel. In the supplement the same div is Figure S2, its panels Figure S2a and S2b. `make submit` treats it as one figure: it counts once against the journal's figure limit, its images are sent as `Figure2a` and `Figure2b`, in the order the manuscript shows them, and the figures after it keep the numbers the manuscript prints. Where the journal wants figures at the end or as separate files, the figure's caption is its legend, and its panels have none of their own.

## What stops the build

A mistake in `main.md` that pandoc would carry into the document with no more than a warning stops `make docx`, `make pdf` and `make docx-live` alike. Each problem is named with its line in `main.md` where the line can be found, and every problem of the kind is reported before the build stops.

A `paper.yml` that is not valid YAML stops every target with yq's own message, which names the line and the column. The usual cause is a title holding a colon, `title: Statins: a target trial`, which YAML reads as a second key; quote it, `title: "Statins: a target trial"`.

A build that stops, for any of the reasons below or because pandoc or Typst failed, deletes the files it was asked to write: `build/main.docx`, `build/supplement.docx` and `build/numbering.tsv`, or `build/main.pdf`, and in `make submit` the manuscript in `build/submission/`. So `build/` never holds a document that looks current but comes from an earlier build, or one written before the check that stopped the build. The intermediate `build/main.typ` stays, since Typst's messages point into it.

A citation of a work the bibliography lacks stops the build with exit 6, naming the key. citeproc prints such a citation as the bare key, "(smith2020)". In `make docx` and `make pdf` the bibliography is `references.bib`; in `make docx-live` it is your Zotero library, where a key that matches two items stops the build too.

An image whose file is not there stops the build with exit 5, naming the path as written. The DOCX would otherwise print the caption with no picture, and Typst stops on a line of the intermediate `.typ`. A path is read from the folder `main.md` is in, and an absolute path, `![](/Users/me/paper/figures/flow.png)`, stops the build with exit 5 too: Typst reads it from the top of the document's folder, so the PDF cannot show it, and a co-author's machine has no file there. An image given by an address, `![](https://…)`, stops the build in the same way, since pandoc would download it while writing the DOCX; save the image in the document's folder instead.

A `:::` div that is never closed stops the build with exit 7, naming the line that opens it. Pandoc closes it at the end of the document, so everything after it, the supplement heading included, would fall inside it.

The supplement starts at the heading labelled exactly `{#sec:supp}`. Two near misses stop the build with exit 5, each named with the label to write. One is a label that starts with `sec:supp` but is not `sec:supp`, such as `{#sec:supplement}` or `{#sec:supp-methods}`. The other is a level-one heading whose text begins "Supplement" and lacks that label, when it comes before the heading labelled `{#sec:supp}`. Left alone, either would put the supplement in the main text, numbered with the main figures and tables. A section of the supplement takes a label of its own that does not start with `sec:supp`, such as `{#sec:extra-figures}`.

Any file in `tables/` for a placeholder other than its Word file, such as `tables/baseline.xlsx`, stops the build with exit 5, naming the file and its placeholder's line, whether or not `tables/baseline.docx` is there too. A spreadsheet's cells would reach neither the DOCX nor the PDF, and of two files for one table only the author knows which is current; keep a table's data outside `tables/`.

A reporting-checklist class, such as `{.checklist-strobe-2}`, on two blocks stops the build with exit 5, naming the class and both lines. The class becomes a Word bookmark, and Word keeps only one of two bookmarks with the same name, so a checklist entry would send the reader to whichever it kept.

A checklist class on a heading or div whose label a cross-reference needs, such as `# Methods {#sec:methods .checklist-strobe-5}`, gets no anchor, since the anchor would take the label's place; the build warns, naming the class, the label and the line. Wrap the block in a div that carries the class, `::: {.checklist-strobe-5}`, to anchor it.

A figure or table number typed into the prose, such as "Table 3", "Figure S2" or "Tables 2 and 3", is warned about without stopping the build, with its line and the label to write, `@tbl:sensitivity`, when an item of the document prints that number. A typed number stays as written when the item it meant moves, where `@tbl:sensitivity` follows it. The build only warns, because "Table 2 of Smith et al." means another paper's table. Code, maths and cross-references are not read.

## Notes to co-authors

A note to a co-author is a span with the class `coauthor-comment`, and may give its author and the date it was written:

```markdown
[check the 2024 wave]{.coauthor-comment author="AL" date="2026-08-12"}
```

A note about a passage holds the passage and gives the note as `note`:

```markdown
The cohort was followed [until the end of 2024]{.coauthor-comment author="AL" note="or 2023?"}.
```

In the DOCX each note is a Word comment with that author and date, anchored where the note stands, or over the passage the span holds, so co-authors reply to it in Word's comment thread. Word wants a date and time, so a bare day is given as midnight UTC; a date in any other form, such as `date="next week"`, is kept at the end of the comment's text. A note without an author has an empty author in Word. In the PDF a note is printed as highlighted bracketed text, `[AL: or 2023? (2026-08-12)]`, after the passage, which is highlighted too; a note without a date has no parentheses, and one without an author has a question mark in the author's place. `make submit` stops while any note remains.

## Live citations in Word

`make docx-live` writes each citation as a Zotero field and names the citation style in the document's preferences, the custom property `ZOTERO_PREF_1` that Zotero's Word plugin reads on the first Refresh. The style is named by the id its CSL file in `styles/` declares, which need not match the file's name: `vancouver.csl` is `http://www.zotero.org/styles/nlm-citation-sequence`, and `ama.csl` is `http://www.zotero.org/styles/american-medical-association`.

Zotero formats the document with its installed style of that id. When it has none, Zotero downloads the style published at that address on zotero.org, without asking, as Zotero 10.0.9's integration code does for any id on zotero.org or citationstyles.org, and the document may then be formatted by a different revision of the style from the one `make docx` used. Opening the document preferences in Word first does not prevent the download, because Zotero checks the style before it shows them. To refresh with the engine's own style and nothing fetched, install its file in Zotero once, before the first `make docx-live`: in Zotero's Settings, Cite, choose Add from File… and pick `engine/styles/<name>.csl`. Every later document in that style then refreshes directly. The build needs the style installed as well, because it asks Better BibTeX for the citations under the same id, and Better BibTeX refuses a style Zotero does not have; the build then stops with exit 6, naming the file to install.

The reference list is a Zotero field as well, written where the manuscript's `::: {#refs}` div stands, or where the engine places one, with the same code the Word plugin writes when a bibliography is inserted by hand, which Zotero fills on Refresh in the document's style. The build itself reaches nothing but Zotero on `127.0.0.1`, and asks it directly even when `http_proxy` names a proxy.

Juris-M, the Zotero variant for legal citation, listens on port 24119 where Zotero listens on 23119. A paper that uses it says so at the top level of `paper.yml`, and `make docx-live` and `make bib` then ask Juris-M's port alone:

```yaml
zotero:
  client: jurism     # or zotero, the default
```

Any other client stops `make docx-live` with exit 3 and `make bib` with exit 2.

## Numbers from the analysis

A number the study reports is written in the manuscript as a pointer into the analysis's output, with the number of decimal places to print, and the build writes the value:

```markdown
The risk ratio was [primary.rr]{.result digits=2} (95% confidence interval [primary.ci_low]{.result digits=2} to [primary.ci_high]{.result digits=2}).
```

The analysis writes its results, after disclosure control, as one JSON object of unrounded numbers. A key is a dotted path into nested objects, so `primary.rr` reads 0.87136 from `{"primary": {"rr": 0.87136}}`; a name that itself contains a dot cannot be reached, so the analysis nests or uses underscores. From R, `jsonlite::write_json(results, path, auto_unbox = TRUE, digits = NA)` writes such a file. Without `auto_unbox` every number becomes a one-element list, which the build rejects, and without `digits = NA` jsonlite rounds every value to four decimal places before the engine sees it.

`paper.yml` names the file, relative to the folder `paper.yml` is in, which in a study repository is usually beside the documents:

```yaml
build:
  results-file: ../results/results.json
  results-big-mark: ","      # optional; without it, no thousands separator
```

`digits` counts decimal places, and the value is rounded as C's `printf("%.*f")` rounds it. R's `formatC(x, format = "f", digits = d)` and `sprintf("%.2f", x)` call the same function, so a table the analysis formats with either prints the same digits as the text. The rule rounds the value stored in the double, not the decimal the analysis printed: 2.675 prints 2.67, because the stored double lies just below 2.675, and 0.125, which is stored exactly, prints 0.12, the tie going to the even digit. `formatC` without `format = "f"` counts significant digits instead, and does not match.

A negative value is written with the minus sign, U+2212, rather than the hyphen R writes, so the DOCX, the PDF and the bundle, which packages the DOCX, all carry the same character. A value that rounds to zero keeps its sign, −0.00, as R prints it. A table formatted in R carries the hyphen unless the analysis replaces it.

`results-big-mark` groups the integer part in threes, as `formatC(big.mark = )` does, so 1234567 prints 1,234,567 with `","`. It is declared once per document because it is the journal's house style rather than a property of any one number; set it to the same string the analysis passes to `big.mark`, and a narrow no-break space, `" "`, works as well as a comma.

In the DOCX a co-author sees the number as ordinary text, with nothing marking it as filled, because the journal receives the same file. A number corrected in Word therefore changes nothing in the source: the correction belongs in the analysis.

The build stops when a key resolves to nothing in the file, when `digits` is missing or is not a whole number from 0 to 99, when the value is not a number (a string, `null`, a list or an object), when the file cannot be read or is not a JSON object, and when the manuscript holds result spans but `paper.yml` declares no file. Every problem in the document is reported before the build stops, each with its line in `main.md`, found by searching for the span as written; a span broken across two lines is reported without one. A document that declares a file but holds no result span builds whether or not the file exists yet, so a protocol or an early draft can carry the declaration before the analysis has run.

## What is here

| | |
|---|---|
| `pipeline.yml` | the filter order, as data. The driver reads it; a filter is added by inserting it where it must run, never after `main-supplement-split`, which is last. |
| `run-pipeline.sh` | invokes pandoc, once per output, twice for DOCX |
| `filters/` | one job each. `filters/README.md` explains each, and how to add one. |
| `styles/` | CSL files, and `submission-rules/` — one profile per journal |
| `templates/` | the Typst theme, and where a Word reference-doc goes if you add one |
| `tests/` | the test suite `make check` runs, which `tests/README.md` describes |
| `rename_for_submission.py` | packages the journal bundle behind a paper's `make submit` |
| `reference_layout.py` | writes the layout `paper.yml` asks for into a copy of the Word reference document, before every DOCX build |
| `last_section.py` | after every DOCX build, gives a document that ends on landscape pages that page as its last, where Word would add a blank portrait page |
| `refresh-bib.sh` | rebuilds `references.bib` from a Zotero collection, as Better BibTeX's BibLaTeX export writes it, behind a paper's `make bib` |
| `crossref.yml` | pandoc-crossref's caption settings, which it reads only from a metadata file |
| `document.mk` | the build targets a document's Makefile includes |
| `study.mk` | the targets a study's root Makefile includes, which build every document |
| `linters.mk` | the pinned linter versions, shared by `document.mk` and the engine's own `Makefile` |
| `Makefile` | `check`, `check-regenerate` and `lint`, for working on the engine itself |

Each directory documents itself: `filters/README.md`, `styles/README.md`, `styles/submission-rules/README.md`, `templates/README.md`, `tests/README.md`.

## Developing it

```sh
make check    # run the test suite
make lint     # shellcheck, ruff, pyright, yamllint
```

`tests/README.md` describes what `make check` builds and checks, and how long it takes. `CLAUDE.md` holds the rules that are easy to break by accident, and how to cut a release.

## Requirements

`pandoc`, `pandoc-crossref`, [`yq`](https://github.com/mikefarah/yq) (mikefarah's, v4 — Debian and Ubuntu ship a different tool under that name), `typst` for the PDF and for `make check`, `pdftotext` from poppler, `unzip`, `curl`, and `python3`. Nothing needs installing with pip: the packager uses the standard library and reads YAML through `yq`. `make lint` uses `uvx`, which fetches its linters from PyPI; pyright also fetches its own package from npm on its first run. `make docx-live` and `refresh-bib.sh` need Zotero, or Juris-M, with Better BibTeX. `make docx`, `make docx-live`, `make pdf` and `make submit` check for `yq` and `pandoc-crossref` before they build anything, and `make pdf` also checks for `typst`; each names what is missing and where to get it.

Tested against pandoc 3.14 with pandoc-crossref 0.3.26 and typst 0.15.1, the versions CI installs. `tests/papers/TOOLING` records the pandoc, pandoc-crossref and typst versions the recorded renderings were made with, and `make check` compares against them: pandoc and pandoc-crossref are compiled against each other and upgrade together, and typst renders the PDF the cross-reference check reads, so a version difference otherwise reads exactly like a regression. CI also runs every check except the comparison with the recorded renderings under pandoc 3.10.1 with pandoc-crossref 0.3.25, the last pair before pandoc 3.12 changed how the DOCX writer names bookmarks; nothing older is tested.

## Credits

`filters/` vendors three third-party filters, each recorded with its source and licence in `filters/README.md`: `scholarly-metadata.lua` and `author-info-blocks.lua` from pandoc's Lua filter collection, and `zotero.lua` from [Better BibTeX](https://retorque.re/zotero-better-bibtex/exporting/pandoc/). The citation styles under `styles/` come from the [Citation Style Language](https://github.com/citation-style-language/styles) project and are licensed CC BY-SA 3.0.

This engine was built with [Claude Code](https://claude.com/claude-code), which wrote much of the pipeline, the tests and this documentation under review.

That applies to the tool, not to anything you write with it. Nothing in a built manuscript, a PDF or a submission bundle records how the tool was made: the engine strips its own metadata from the output.

The engine's own code is MIT — see `LICENSE`.
