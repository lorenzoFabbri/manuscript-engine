# tests/

The suite has thirteen parts, and `make check` runs them all in about 220 seconds. The complete papers under `papers/` are built through `document.mk`, the targets a paper's own Makefile includes, then checked two ways. A study of two documents is built from an engine one level up, each on its own and then all from the study's root through `study.mk`, and checked for any build that reaches outside its document. Eleven documents under `results-cases/` test numbers that cannot be traced: ten must stop and one must build. Three under `citation-cases/` test citations: an in-text citation must stop the build under a numeric style and build under an author-date style, and a citation of a work `references.bib` lacks must stop it. Thirteen under `source-cases/` hold mistakes in the source: nine must stop the build and four must build and warn. One document under `live/` holds Zotero fields and is built for `make docx-live` once per citation style, and further live builds cite works from the library of a stand-in server answering over HTTP in Zotero's place. `check-driver.sh` calls the driver with one thing wrong at a time and asserts how it stops. `check-make.sh` runs each target of `document.mk` and `study.mk` with one thing missing and asserts what it says. `check-pandoc-version.sh` runs a filter's branch for a pandoc other than the one installed. `check-authors.sh` builds the byline from each form of author and institute `paper.yml` may take. `check-page-breaks.py` builds one document of tables, figures and an equation around and over a page's height and reads where each row sits. `check-opening-lists.py` builds one document of lists that open table cells, footnotes and figures and reads each item back from the PDF build. `check-landscape.py` builds one document with landscape divs in the main text, inside a style div and at the end of the supplement, and reads which section of the DOCX and which page of the PDF holds each word.

## Why two ways

Each paper's built DOCX is compared with its recorded rendering, `expected-main.md` and `expected-supplement.md`, a golden test. It answers "did this change?" and cannot answer "is this right?", because the answer it compares against is a recording of the code's own output. Regenerate a rendering while a bug is live and the bug becomes the expectation.

So the recorded renderings are joined by `check-faithful.py`, which compares the built documents against the manuscript they came from. Those checks derive their expectations from the source, so regenerating a rendering cannot change what they expect.

A source the checker cannot read a number from must fail a check rather than end the checker in a traceback, which would hide every check after it. So after the papers, the harness runs `check-faithful.py` on a copy of the built `kitchen-sink` whose manuscript has lost one result span's `digits` and names a key its results file lacks, and the checker must fail with both spans named.

## The papers

Each of `papers/<name>/` is a paper: `paper.yml`, `main.md` and `references.bib` always, then `figures/`, `tables/` and `checklists/` as that paper needs them; `editorial` has none of the last three, which is the point of it. They are built into `papers/<name>/build/`, which is not tracked.

| Paper | Holds against |
|---|---|
| `causal-cohort` | the ordinary case at realistic scale: five main figures, four main tables, a supplement with its own, cross-references between the two, checklist anchors on headings and divs, a bibliography long enough for an off-by-one to show, and a supplement citing a work the main text cites and one it does not |
| `systematic-review` | each layout setting written out, with 1.5 spacing, ordered and bullet lists, block quotes, an inline table alongside placeholder divs, `@sec:` references, a required PRISMA checklist, and no `{#refs}` div, so the engine places the bibliography, under the heading its `reference-section-title` gives, while the supplement's citation gets a list of its own |
| `editorial` | the short path: one author, no supplement, no figures, no tables, absent directories, an abstract given in `paper.yml` under its own `abstract-title`, and every layout setting turned off against a `reference-doc.docx` that turns each on: its section numbers lines, its styles set 1.5 spacing, and its footer holds a running line and "Page N of M" as Word writes the page field |
| `skeleton` | what a paper is the moment it is cloned: headings, the supplement marker with nothing after it, no citations, an empty bibliography, no figures or tables. The state every paper passes through, and the one a fixture is least likely to have. |
| `kitchen-sink` | everything hostile at once — maths inline and display, the display equation labelled, footnotes, links, code, accented and non-Latin text, a citation with a locator, a mixed cross-reference and citation group, one in each order, a table written in the manuscript before a table placeholder, number-only and capitalised references to a table and to a supplementary figure, a group of three consecutive section references and a reference to a supplementary heading, an unlabelled figure, an image with no caption, a div spanning the supplement boundary, co-author comments with and without attributes, one quoting a number, one holding a double quote and the backslashes of a path, one anchored over the manuscript text it is about with its note given as `note`, and dates as a day, as a date and time, and in words, a two-word style name, a checklist anchor on a paragraph, three authors with ORCIDs in both accepted forms, a table of contents with its own title, an image in a folder other than `figures/`, a raw Typst `header-includes`, and numbers filled from `results/results.json` in the abstract, a footnote, a caption, a co-author comment and the supplement, among them a negative value, an exact tie and a narrow no-break space as the thousands separator |

`study/` holds the parts of a study repository, one that keeps several documents beside a single engine: two documents, `manuscript/` and `protocol/`; `document.mk`, which `check-study.sh` copies into each as its Makefile; and `root.mk`, which it copies to the root as the study's Makefile. Both are the Makefiles a study carries, word for word. The script assembles them in a temporary directory whose name contains a space, with a copy of the engine at its root as `engine/`, and builds each document from the root with `make -C <document>` for `docx`, `pdf` and, when its `paper.yml` names a journal, `submit`. While one document builds, the script removes permissions so that the build cannot read the other document or the files at the root, cannot list or write the root, and cannot write the engine. The root holds a `paper.yml`, a `references.bib` and a `README.md`, so a build that looks for any of them above its own folder fails. The protocol alone has a `reference-doc.docx`, which the script generates with a font name of its own, so a check can tell which documents were styled by it.

Figures are small generated PNGs, each with different bytes, so a check can ask whether `Figure1` is the figure the manuscript calls Figure 1 rather than merely whether a file of that name exists. `causal-cohort` gives two of its figures as a journal may want them, `dag.tif`, an uncompressed TIFF written by hand, and `calibration.pdf`, a page Typst compiled, each with its PNG beside it.

The files under `tables/` are Word documents, each a table of two rows whose cells hold the table's own name, such as `rowbaseline`, written with pandoc. The build sets each under its placeholder's caption, so a check can ask whether Table 2's caption is followed by the words of the file the manuscript calls Table 2, and the bundle check can tell `Table1` from `Table2` by content.

## What is checked

Per paper, against the source rather than a recording:

- no prose is lost: every content word of the manuscript reaches the document that should hold it
- no unresolved cross-reference survives, in the DOCX, the supplement or the PDF
- the PDF asks for no font the machine lacks, which Typst would warn about and replace, read from the build log
- the PDF of a paper with a corresponding author's email holds the correspondence mark ✉ and embeds no emoji font, as `pdffonts` lists them, which Typst would fall back to for a glyph Libertinus Serif lacks
- no source syntax survives: no `[@key]`, no bare `@key`
- a group that opens with a citation still opens with it when it also refers to a table or figure
- a reference prints its word once: `Tables [-@tbl:x]` must not read "Tables Table 1", in the DOCX pair or the PDF
- every work the main text cites appears in the main DOCX's reference list, matched by its author from `references.bib`, searched in the reference section alone. The cited keys are read from `main.md`, not from the filter the packager counts references with, so a filter that found no citation would not leave the check with nothing to look for
- the main text and the supplement each number their own reference list from 1, holding exactly the works that half of `main.md` cites, by first author: in the main DOCX, the supplementary DOCX and the PDF, whose supplement must have a list of its own; checked on a paper whose supplement cites
- `build/numbering.tsv` lists every figure, table and equation label of `main.md`, in its order, with the number the source implies: figures and tables counted within each half, with an S in the supplement, and equations in one sequence
- numbering is gapless and in document order, separately for the main text and the supplement, read from the captions so a number printed twice is seen twice, and counting placeholders and tables written in the manuscript as one sequence
- captions keep their inline formatting
- a supplementary figure's alt text in the DOCX is its numbered caption as plain text without the caption's citations or a space left before the punctuation that followed one; `causal-cohort`'s supplementary figure cites a work in its caption
- a figure given as PDF, EPS or TIFF with a PNG beside it shows the PNG: the main DOCX's media hold the PNG's bytes and not the original's, and the `.typ` the PDF is compiled from names the PNG; on `causal-cohort`
- each table placeholder is followed by its table, before the next caption, in the main DOCX, the supplementary DOCX and the PDF; the table's words are read from `tables/<id>.docx` itself rather than from the build
- a figure reads back with one caption after Word saves the file: the check moves every bookmark that sits between paragraphs into the next paragraph, as Word does on saving, and reads the copy back with pandoc
- without a `{#refs}` div, the bibliography closes the main text under one heading, titled as `reference-section-title` in `paper.yml` says or References, in the main DOCX and, before the supplement heading, in the PDF; the supplement's list has no such heading, in its DOCX or in the PDF
- captions take Word's caption styles: every paragraph that opens with a figure label is "Image Caption" and every one that opens with a table label "Table Caption"
- a section reference prints the heading's title: each referenced title appears once for its heading and once more per reference across the DOCX pair, and no output prints a section number, since no heading carries one
- checklist anchors reach the document as Word bookmarks named after the class, each named once, with an id no other bookmark shares; and every anchor a file in `checklists/` cites exists
- each DOCX lists the affiliations its byline marks, every institute name in `paper.yml`, in the supplement as in the main document
- each DOCX's Author property holds the authors' names alone, with none of the byline's marks, joined as in prose: "A and B", and "A, B, and C"
- the PDF's metadata, read with `pdfinfo`, holds the title from `paper.yml` and the authors' names joined the same way, and no author for `skeleton`, whose author has no name
- no affiliation mark is printed without its affiliation, which `skeleton`, whose institute has an empty name, would otherwise show
- each corresponding author with an email in `paper.yml` has a correspondence line naming the address, in the main DOCX and the supplement, and none is printed when no corresponding author has one, as for `skeleton`'s author, marked corresponding with `email: ""`
- the settings `paper.yml` gives the writers reach the output: `abstract-title` and `toc-title` in the DOCX and the PDF, an abstract given in `paper.yml` printed under its heading in both, which `editorial` has, and `header-includes` and the outline in the `.typ` the PDF is compiled from. `kitchen-sink`'s `toc-title` differs from Typst's French default, so a theme that ignored it would show
- an abstract written as a `.style-abstract` div is headed once, directly before its first words, with `abstract-title` or the word for "Abstract" in the paper's `lang`, in the DOCX in the "Abstract Title" style and in the PDF: "Abstract" on `causal-cohort` and `systematic-review`, "Résumé" on `kitchen-sink`, which is in French; and `skeleton`'s empty div has no heading in either
- the keywords `paper.yml` lists are printed once, as "Keywords: a, b, c" directly after the last words of the abstract's last paragraph, in the DOCX and the PDF, where a page may end between the two: after an abstract div on `causal-cohort`, `systematic-review` and `kitchen-sink`, and after `paper.yml`'s abstract on `editorial`; and `skeleton`'s `keywords: []` prints no such line in either
- each DOCX has the layout `paper.yml` asks for, read from its XML: continuous line numbering in its section when lines are numbered and none otherwise, a line height of 240, 360 or 480 in the default paragraph properties and in every style that sets one, and one page number field in the headers and footers its section points at when pages are numbered and none otherwise; on every paper, so the defaults are checked on three
- the PDF has the same layout, read from where each word sits: numbers in the left margin that run from 1 without starting again on a new page, each page's own number alone in its bottom margin, and the commonest distance between two lines of text within the band for its spacing, measured in multiples of the theme's 12pt type, on each paper with enough running text for that distance to recur five times, which `skeleton`, all headings, has not
- the layout script, run on copies of pandoc's reference document with one part changed, writes double spacing into a `styles.xml` without `docDefaults`, with `docDefaults` but no `pPrDefault`, and with an empty `pPrDefault`, writes numbered lines and a page-number footer into a `document.xml` without a `sectPr`, empties only the text box's paragraph of a footer whose page number sits in a text box inside the running line's paragraph, and empties the page number of a footer whose relationship names it from the package root, `/word/footer1.xml`, both copies of `editorial`'s, and stops with exit 3 on a `styles.xml` with no `w:styles` element
- each DOCX asks Word to update its fields on opening when `paper.yml` sets `toc: true`, so the contents pandoc writes as an empty field is filled, and no other DOCX does; `kitchen-sink` is the paper with a contents
- `editorial`'s `reference-doc.docx` is unchanged by the build, and its footer's running line reaches the DOCX while its page number does not. The layout script, run on the file directly, adds no second page number to a footer that prints one, and adds one to a footer that does not
- each note to a co-author in a half of `main.md` is a Word comment in that half's DOCX, read from `comments.xml` and `document.xml`: in order, with the note's author, its date as Word's date and time, midnight UTC for a bare day, or no date and the date at the end of the comment's text for a date in words, the note's words, and an anchor where the note stands, over exactly the text a span with a `note` attribute holds; and no note is left in the text as an annotation. A number a note quotes counts as printed in the DOCX when its comment holds it
- the PDF prints each note as a bracketed annotation with its author and date, after the text a span with a `note` attribute holds, and a note holding a double quote and backslashes with each as written, since the Typst string the note becomes would end at the one and read an escape from the other; a note without a date with no empty parentheses, and one without an author with a question mark for it
- nothing leaks from the main DOCX: no build settings in its document properties, no `/Users/` or `/home/` path in any of its XML parts
- the bundle numbers figures and tables as the manuscript does, compared by content, each figure keeping its own file's extension and each table a `.docx`, and carries table files only when tables take the `separate` form, so `kitchen-sink`, sent to AJE, whose profile puts tables at the end, carries none
- figures in a format the journal's own page accepts are packaged without a warning, for the journals listed with a quotation from their page in `check-faithful.py`, and no figure is warned about when the profile states no format; `causal-cohort` submits PNG figures to the International Journal of Epidemiology (IJE), its TIFF as the TIFF and its PDF as the PNG beside it, since IJE's page refuses PDF, and `systematic-review` to a profile that states none
- a figure kept as TIFF or EPS beside its PNG is sent as the original under a profile asking for `tiff`, though the file is `.tif`; as the PNG under one asking for `png` alone; as the original under one stating no format, though the manuscript names the PNG; and as the original, warned about, under one asking for `jpg`; on copies of `editorial`
- every image the bundle leaves out is named on a line of its own with its lines in `main.md`: each image in `main.md` that is not a labelled figure, which on `kitchen-sink` are an unlabelled figure and an image set in the text; and, on a copy of `editorial`, an unlabelled figure, an image in the text and an image in `paper.yml`'s abstract, named as being there
- packaging with a profile that names no files says the names are the engine's
- a file the profile names keeps its own extension: a `cover-letter.pdf` stays a `.pdf` under a profile that names `cover-letter.docx`, and `main_docx: Main` gives `Main.docx`; checked on a copy of `editorial` with a profile written into a copy of the packager
- two files given one name stop packaging, with exit 5 and both files named: a checklist name without `{std}`, for a copy of `editorial` that sends two checklists
- a limit the packager cannot read stops packaging and is named, with exit 5 and no traceback: `main-text` for `main_text`, and `"4,000"`; on copies of `editorial`
- a tar bundle is written as `submission-<journal>.tar.gz` and a folder as `submission-<journal>`, though `make submit` asks for a `.zip`; on copies of `editorial` with throwaway profiles
- a supplementary DOCX is built exactly when the manuscript labels a heading `{#sec:supp}` and writes something after it, so `editorial`, without the heading, has none, and nor has `skeleton`, with the heading alone; packaging `skeleton` sends no supplement and does not warn that the build gave none
- a paper without a supplement is packaged without a supplementary file, even when `build/` holds one left by an earlier build; checked once, on a copy of `editorial` given such a file, packaged through a copy of the packager
- over a limit, packaging stops and points at `build.limits` in `paper.yml`, the one way past it `make submit` has, on a copy of the paper with its main-text limit set to one word
- the bundle carries every checklist the paper names, from `build.checklists` in `paper.yml` or, without it, from the profile; `causal-cohort` names STROBE and RECORD
- packaging for a profile that awaits a check against its page says so: `ije`, listed in `check-faithful.py`, must print the unverified warning
- packaging stops, with its exit code and message and with no bundle written, on each of these, each a copy of `editorial` with figures and table placeholders appended where the case needs them: two figures under a profile's `max_figures: 1` and two tables under `max_tables: 1` (exit 5), a declared table or figure with no file, a declared table written as `t2.xlsx`, one written as `t2.docx` beside `t2.csv` and `t2.xlsx`, a checklist `paper.yml` names with no file and one the profile requires with no file, each message naming which of the two asked for it, and a `build.checklists` that is not a list (exit 5), a profile key the packager does not know, a profile without `display_name`, a `bundle_format` it does not know, a `placement` in the profile or in `paper.yml` with a form it does not know, a journal with no profile, and a `paper.yml` fenced with `---` (exit 3)
- packaging stops, with no bundle written, on a `paper.yml` that is not YAML and a profile without `journal_key` (exit 3), a paper without `main.md` and one whose `main.md` pandoc cannot read, being a folder (exit 8), a built manuscript that is not there, a `build.limits` that is not a mapping, a negative limit and a limit given as `true` (exit 5), and without `--out` (exit 2); each a copy of `editorial`
- packaging says, and still packages: the page of a profile awaiting a check, a supplement the manuscript has and the build did not give it, checklists `paper.yml` names that the profile does not, and a table whose file is not in the format the profile asks for; a note it cannot place on a line, because a note shown as code makes the lines and the notes disagree, is named without one
- a cover letter is taken as `.docx`, else `.pdf`, else `.md`; a checklist name gives every lowercase placeholder, such as `{std|upper}`, the standard's name and the file its own extension; and a folder bundle replaces a folder or a file of its name left by an earlier run, so nothing stale is sent
- packaging reports every problem before it stops: a copy of `editorial` with a figure and a table missing their files, a checklist missing its file and a limit exceeded must name all four and stop once, with exit 5 and no bundle
- packaging stops with exit 5 while a note to a co-author remains, naming each note's line in `main.md`: on `kitchen-sink`, whose line 34 holds three, line 36 one and line 82 two, the note anchored over text named by its note rather than by that text, before its bundle is checked on a copy with the notes deleted; and on a copy of `editorial` with a note in `main.md`, one in `paper.yml`'s abstract, named as being there, and one in a fenced code block, which must not be named
- `make submit`, run through `document.mk` on copies of `causal-cohort` with `build.placement` set to tables `end` and figures `separate`, tables `separate` and figures `end`, and both `inline`, prints each form with `paper.yml` as its source, leaves `build/main.docx` as it was, and builds `build/submission/` in that form: each table caption once, after the last reference of its half and after a page break under `end`, before it otherwise; each table on a landscape page, in a DOCX section turned on its side, under `inline` and `end` when `main.md` puts it in a `.landscape` div, as `causal-cohort` does for one table in each half, and on a portrait page when it does not; each table's words from its file under its caption except under `separate`; each figure legend after the last reference under `end` and before it otherwise, the legends starting a page; images in the DOCX only under `inline`; and the bundle carrying table files only under `separate` and figure files except under `inline`. The submitted DOCX's captions take Word's caption styles.
- `make submit` asked for figures at the end or as separate files takes a labelled figure's image out of the manuscript and leaves an unlabelled figure's in place, which the manuscript does not number and the bundle does not carry; on copies of `editorial` with one of each appended
- `make submit` treats a panel figure, a div labelled `{#fig:…}` holding two images, as the one figure the manuscript numbers: with figures at the end and as separate files, a copy of `editorial` with a figure, a panel figure and a figure after it appended is sent as `Figure1`, `Figure2a`, `Figure2b` and `Figure3`, compared by content, its legends are "Figure 1." to "Figure 3." once each, the panel figure's being its caption, "Figure 2. A figure in two panels. (a) The first panel. (b) The second panel.", with no legend for a panel, and the three figures pass a profile's `max_figures: 3` and stop one of `max_figures: 2`. In the same copy's `make docx`, the panel figure's caption reads the same in Word's "Image Caption" style, a reference to a panel prints "Figure 2a", and `build/numbering.tsv` lists `fig:panel` as Figure 2 and its panels as Figure 2a and Figure 2b. The copy has a supplement too, holding a figure and a panel figure, which must be captioned, referred to, listed and sent the same way as Figure S2, `FigureS2a` and `FigureS2b`, with each panel's image described in the DOCX as "Figure S2a." and its caption
- `make submit` reports every problem before it builds: on a copy of `causal-cohort` with a figure's file deleted and a note to a co-author added, it must name both and stop without the driver having run or `build/submission/` having been made; and in each form it warns once, not twice, that IJE's profile awaits a check
- packaging takes each kind's form from `build.placement` in `paper.yml`, else from the profile, else `separate`, says which and why, and `--check` prints the two forms; on copies of `editorial` with a profile whose `placement` names tables alone
- the profiles of the journals whose page places tables or figures, quoted in `check-faithful.py`, give that form: tables at the end for AJE and Nature Medicine, both in place for EHP, and `separate` for a kind the page does not place
- a checklist named as a string, `checklists: strobe`, is packaged as a list of one
- a `build.limits` whose every value is `~` is warned about as setting no limit, not as missing
- packaging warns, and still packages, for a figure in a format the profile does not name, a file in `tables/` no placeholder declares, though not for `.gitkeep`, a `paper.yml` without `build.limits`, a paper without a cover letter, and prints the profile's `special_requirements` before submitting
- the abstract, main-text and reference limits compare the counts the source gives: the abstract's words as `paper.yml` writes them, the main text's words as `main.md` writes them, with a figure appended whose caption counts once, an abstract written as a `.style-abstract` div, which is counted as the abstract in place of `paper.yml`'s, and a supplement, which neither count includes, and the distinct keys `main.md` cites, a word being a run between spaces that holds a letter or a digit of any script, so a dash standing alone is not one. At that count a copy of `editorial` is packaged, and one below it packaging stops with exit 5 naming the count
- every result the manuscript points at is printed in the DOCX, the supplement and the PDF. The check formats each value from the results file in Python, a second implementation of the rounding rule, so the filter is not asked about itself.

Per document of the study, with the rest of the repository locked:

- every target succeeds and writes its outputs into the document's own `build/`: a supplementary DOCX for `manuscript`, which has a supplement and whose bundle carries it, and none for `protocol`, which has none
- nothing outside the document changed, compared by checksum, which catches a write the permissions did not stop, as when the suite runs as root
- the document carries its own title and not its neighbour's
- only the document with a `reference-doc.docx` is styled by it
- no path into the study, absolute or `../engine`, reaches the DOCX or the PDF, and the check finds a path at the start of a document longer than a pipe's buffer

From the study's root, through `study.mk`:

- `make clean` removes every document's `build/`, and `make docs` builds each document's DOCX and PDF again
- `make help` lists exactly the folders that hold a `paper.yml`, and nothing at the root or inside the engine
- a `help::` rule added after the include extends the list in a document's Makefile and in the root's
- with no `typst` on `PATH`, `make pdf` in a document stops before the driver runs and says where to install Typst
- with a `paper.yml` that is not YAML, `make docx`, `make pdf`, `make submit` and `make bib` each stop with yq's own error, which names the line and column
- with the engine an empty folder, as a clone without `--recurse-submodules` leaves it, `make` in a document and at the root stops and says to run `git submodule update --init`

`make bib` talks to Zotero, so `check-live.sh` runs it, and `refresh-bib.sh` behind it, against the stand-in for Better BibTeX.

## The live-citation build

`make docx-live` asks Better BibTeX for each citation, so a real build depends on Zotero and on its library. `check-live.sh` builds without either: `bbt-standin.py`, a server written with Python's standard library, answers the three requests the engine makes, the driver's probe, the lookup in `zotero.lua` and the collection export behind `make bib`, with the status, content type and body Better BibTeX 9.0.77 under Zotero 10.0.9 gives, from the library in `live/library.json`. Its docstring lists each answer. Every request reaches it through the real `curl`, with `http_proxy` naming an address nothing answers and `no_proxy` unset, so a request sent without `--noproxy '*'` fails as one sent to a proxy would.

A Zotero running on the machine holds `127.0.0.1:23119`, the address the engine asks unless `paper.yml` names Juris-M, which listens on 24119. So the stand-in listens on a port the system chooses, and a `curl` placed first on `PATH` changes the port in the address, 23119, or 24119 in the steps that stand in for Juris-M, to the stand-in's and hands every other argument to the real `curl` unchanged; a request for any other address fails. The engine is not told about the port, and a paper has nothing to set. Binding a port on `127.0.0.1` is the one thing in the suite a sandbox may refuse, and the live part then fails, saying the stand-in could not listen.

What the driver writes around the fields does not depend on the library. The document under `live/` holds three Zotero fields as raw OpenXML in one paragraph and cites nothing, and it is built through `make docx-live` on a copy whose `paper.yml` names each style in `../styles/` in turn. Each build is checked for three things:

- `ZOTERO_PREF_1` names the style by the id its Citation Style Language (CSL) file declares, read from the file with an XML parser. Zotero fetches a style it does not have from zotero.org on the first Refresh, so a guessed id would format the document in whatever that address serves.
- the build log counts every field, three, though pandoc writes all three on one line of `document.xml`
- the `{#refs}` div becomes a Zotero bibliography field, one Bibliography paragraph with the code the Word plugin writes, so the first Refresh fills the reference list

Three builds around the fields follow. One uses a copy of a style whose id holds a double quote, which must reach `ZOTERO_PREF_1` escaped under any bash. One holds a citation escaped in the source, which reaches the DOCX as text Word cannot refresh, so the driver must stop with exit 6, naming it, and leave none of the temporary files it made, recorded by a stand-in `mktemp`. The last leaves `build.csl` empty, and the advice `make docx-live` prints after it must name `apa.csl`, the style the driver falls back to.

Then the lookups, each a document of one paragraph under APA:

- an item cited in brackets and in the text must become two fields naming the item's Zotero URI, the in-text one preceded by the author's name; the build must make the probe and one request for citations and nothing else, that request must ask `item.pandoc_filter` for the cited key under the id APA's CSL file declares, and the build log must not print the address it asked
- a citation under Vancouver must ask for the id `vancouver.csl` declares, `http://www.zotero.org/styles/nlm-citation-sequence`, which is the style Zotero holds once the engine's file is installed in it, and must build; the stand-in's Zotero has no style under the name `vancouver`
- a document whose `build.csl` is `styles/my-journal.csl`, a copy of APA declaring the id `http://www.zotero.org/styles/my-journal`, must name that id in `ZOTERO_PREF_1` and in its request for citations, and the advice after the build must name `styles/my-journal.csl`
- in-text citations of works by two and by three authors must be preceded by the name Better BibTeX gives as `custom.author`, which it fills under an author-date style
- with the stand-in leaving `custom.author` empty, as Better BibTeX does under a numeric style, in-text citations of works by one, two and three authors and by an institution must be preceded by the name `author_in_text_name` builds from the item's authors
- a key the library lacks, cited on two lines, and one it holds twice must stop the build with exit 6, naming each with its lines, and not the item it has
- a request for citations Better BibTeX answers with HTTP 500, with a body that is not JSON, or with the JSON-RPC error it gives for a style Zotero has not installed must stop the build with exit 6, saying Better BibTeX did not answer and giving its reason, and must not name the cited keys as missing from the library; for the style, it must name the CSL file to install in Zotero

With `zotero: client: jurism` in `paper.yml`, and the stand-in answering only on Juris-M's port, `make docx-live` must make the probe and the one lookup there and build, and `make bib`, and `refresh-bib.sh` given `jurism`, must write the collection's entry.

`make bib`, run through `document.mk` on a document whose `paper.yml` names the collection `Projects/Test`, must write that collection's entry into the document's `references.bib`. `refresh-bib.sh`, behind it, runs against the same stand-in on its own as well. A probe answered with anything but `ready`, as a server on Zotero's port without Better BibTeX would answer, must stop it with exit 4 and write nothing. A refresh that succeeds must write the collection's entry and report its count, leaving `references.bib` with the mode the umask gives a new file, not the owner-only mode of the temporary file it was written to. A refresh of `Projects/Reports`, which holds a report whose type is "PASS Protocol", read back through citeproc, must print "PASS Protocol" and no brace; the stand-in answers a request for the BibTeX export with `{{PASS}} Protocol`, as Better BibTeX does, so a refresh asking for that export fails. A collection with no entries must stop it with exit 6, and a path Better BibTeX has no collection for, which it answers with HTTP 404, with exit 5, each leaving the existing `references.bib` byte for byte as it was.

## Results that must stop the build

A number that cannot be traced to the results file must stop the build. A paper that builds cannot show that, so `results-cases/` holds documents built to fail. Each folder holds a document next to a shared `results/` folder, laid out as a study repository is, and declares its file as `../results/…`. A folder with a `fails-with` file must fail, built as a DOCX and again as a PDF, and each build's output must contain every line of that file and no Lua stack traceback; each line names a key and its line in `main.md`. Its `exits-with` file holds the exit code the driver must stop with, the same for both: 5, pandoc's failure, for a filter's stop, 6 for a citation of a work the bibliography lacks, which the driver stops on after pandoc, and 2 for `paper-yml-absent`, which the driver refuses before pandoc runs. A folder without `fails-with` must build, and its PDF too, written to a temporary folder outside the document, where a caller may ask the driver to put it. `make check` runs them after the papers and before the study.

## Citations that must stop the build

`citation-cases/` holds documents built the same way, each with the style its `paper.yml` names and its own `references.bib`. `narrative-numeric` writes in-text citations under Vancouver, which prints each as its number alone, so it must stop and name each key with its line, including a key that ends a sentence; a key cited only in brackets on another line must not be named. `narrative-author-date` writes the same citations under APA, where the style prints the author, and must build. `key-not-in-bibliography` cites three works its `references.bib` lacks, in brackets, in the text and at the end of a sentence, one of them on two lines, and must stop naming each with its lines; an email address holding one of the keys, and a key the file has, must not be named.

## Mistakes in the source that must stop the build

`source-cases/` holds documents built the same way, each with a mistake pandoc would carry into the document with no more than a warning. `image-missing` shows a figure whose file is there, a figure whose file is not, and an image set in the text inside a div whose folder does not exist; it must stop naming the two missing paths with their lines. `image-remote` shows an image by its address, on `127.0.0.1` so that a build that downloaded it would reach nothing beyond the machine, and one carried in a `data:` URI; it must stop naming the address alone. `div-unclosed` opens a style div that is never closed, with a closed div before it and a closed one nested in it, and must stop with exit 7, which the driver gives when pandoc has written a document it refuses, naming the line of the div left open. `supplement-label` labels its supplement heading `{#sec:supplement}` and a section under it `{#sec:supp-methods}`, and must name both with the label to write. `supplement-unlabelled` has two level-one headings beginning "Supplement" without the label, a heading labelled `{#sec:supp}` whose text begins otherwise, and a level-one "Supplementary references" after it, and must name the first two alone. `table-not-word` gives one placeholder a `.xlsx` beside its `.docx`, one a `.xlsx` alone, and one a `.csv` and a `.xlsx`, beside a `.gitkeep`, and must name each file with its placeholder's line. `checklist-twice` tags a heading and a div with one class, and a paragraph and a div with another, beside a class whose name extends the first, and must name the two classes used twice with both lines of each. `landscape-in-list` puts a landscape div inside a list item and `landscape-holds-supplement` puts the heading `{#sec:supp}` inside one, and each must stop with exit 5, naming the div's line.

Four cases must build and warn. A folder with a `warns-with` file must build as a DOCX and as a PDF, and each build's output must hold every line of that file and no other warning; a case without one must warn of nothing. `figure-formats` gives figures as a PDF and a TIFF with a PNG beside each, and as a TIFF whose extension is written in capitals, `f.TIF`, with a PNG beside it, which must pass without a word, and as a TIFF, an EPS and a PDF with none, which must each be warned about naming the PNG to add; its PDF must build, which Typst does not when an EPS or a TIFF reaches it. `table-missing` has a placeholder with its file, one without in the main text and one without in the supplement, and must warn about the two without, once each, though the DOCX is built in two passes. `typed-numbers` types table and figure numbers into its prose, singly, as "Tables 1 and 2", as a range "Tables 1 to 2", as a list "Figures 4, 5 and 6", which no item prints, as `Fig.\ 1`, with Markdown's non-breaking space, as a range "Figures 1 to S3" from the main text into the supplement, which must name its two ends alone, in the supplement, and as "Figure S9", which no item prints, beside cross-references and a number in code, which must not be named. Each warning must name its line and the label of each number, or say how to write one; the DOCX's supplementary pass must not repeat them. `checklist-reserved` puts a checklist class on a heading labelled `{#sec:methods}` and on a table placeholder, beside a heading and a wrapped placeholder that carry classes of their own, and must warn about the first two, once each though it has a supplement, naming the class, the label and the line, while the references to both labels resolve.

## The driver's refusals

`check-driver.sh` calls `run-pipeline.sh` on a document of one sentence with one thing wrong, and asserts the exit code and the message. A `yq` that answers `--version` as kislyuk's does, `yq 3.4.3`, must stop the build with exit 3 and name mikefarah's. A mikefarah `yq` whose answer runs past a pipe's buffer must be accepted: the probe that reads it must read to the end, because under `pipefail` a reader that stops at the first match leaves the writer on a closed pipe, and its death fails the probe. Both are stand-ins first on `PATH` that hand every other call to the real `yq`.

The other steps hold the stops that keep a wrong document from being written, and one fallback: in a copy of the engine that holds `templates/reference-doc.docx`, a build naming a reference document that is not there must be styled by the engine's, marked with a font name of its own. Every output a build is asked to write, created beforehand as an earlier build's, must be gone after a build that stops: on a missing image, as a DOCX and as a PDF (exit 5), an undefined cross-reference (7), a citation the bibliography lacks in the main text and one only in the supplement, which stops after `main.docx` is written (6), a citation style not on disk, as a DOCX and as a PDF (3), an unknown placement (2) and Typst stopping (1); and a build that succeeds must replace them all. One build must succeed and print what no paper has: a table placeholder with no caption must print "Table 1.", and a reference to it with a prefix and a locator, `[see @tbl:bare, p. 2]`, must print both around "Table 1". And an abstract div under a heading the author wrote, `# Abstract`, must be headed by it alone, once, in the DOCX and the PDF. A document with no abstract, whose `paper.yml` gives keywords as a list and then as one string, must print "Keywords: alpha beta, gamma" after the byline's affiliation and before the first heading, in both.

| What is wrong | Exit | The message names |
|---|---|---|
| `@fig:typo`, a reference to no label, which pandoc-crossref prints as `¿fig:typo?` and builds on | 7 | `fig:typo` |
| a `pipeline.yml` that does not parse, one with no filters, and one naming a filter file that is not there | 3 | the problem |
| a citation style or a Typst theme not on disk, where pandoc's defaults would restyle the document | 3 | the missing file |
| a PDF build with no `typst` on `PATH`, which must stop before pandoc runs and say nothing of `<stdin>` | 3 | Typst and where to install it |
| raw Typst in the manuscript that does not parse, so Typst stops on its `<stdin>` | 1, Typst's | the `.typ` that `<stdin>` stands for |
| no `--input`, or one that is not there, no `--pipeline`, or one that is not there, no `--format`, or an unknown one, a DOCX build without `--out-main` or `--out-supplement`, a PDF build without `--out`, a flag without its value, and an argument the driver does not know | 2 | the argument |
| a `paper.yml` that is not YAML, and a `build.results-file` yq cannot read, played by a stand-in `yq` that fails on that question | 3 | the setting and the file |
| a reference document that is not a Word file, so the layout cannot be written into a copy of it | 3 | the file, and the layout script's reason |
| a citation in a build given no bibliography | 6 | the key, its line, and that the build was given none |
| Typst stopping on something other than the `.typ`, here a PDF it cannot write over a folder | 1, Typst's | the `.typ` it was compiling, and nothing about `<stdin>` |
| a live build in a copy of the engine without `filters/zotero.lua` | 3 | the filter |
| an image given by its absolute path, in the DOCX and in the PDF, beside a figure whose file name holds a space, written `my%20fig.png`, which both must build | 5 | the path and its line |
| a placement form other than `inline`, `end` or `separate`, and a placement asked of the PDF, which is the co-authors' copy | 2 | the argument |
| a `--bib-mode` other than `static` or `live`, and live citations asked of the PDF, whose Typst would read each citation as a missing label | 2 | the argument |
| a `line-numbers` or `page-numbers` in `paper.yml` other than `true` or `false`, or a `line-spacing` other than `single`, `1.5` or `double`, in the DOCX and in the PDF | 3 | the setting and the values it takes |
| a live build whose probe of Zotero's port is answered by something other than Better BibTeX, played by a stand-in `curl` | 4 | Better BibTeX |
| a live build whose `paper.yml` names a `zotero.client` other than `zotero` or `jurism` | 3 | the setting and the values it takes |
| a live build whose style file is not there, and one whose style declares no `<id>`, with the probe answered by a stand-in `curl` | 3 | the style file and which of the two it is |
| an in-text `@smith2020` in a live build under Vancouver, which must stop as the static build does, before `zotero.lua` asks Zotero for anything | 5 | the key |

## What make says

`check-make.sh` copies a document of one sentence, takes one thing away, and runs one target through `document.mk`, the file a document's Makefile includes. Make must fail, say what is wrong, and build no document:

| What is wrong | Targets | The message |
|---|---|---|
| `ENGINE` is empty | any | set `ENGINE` before including `document.mk` |
| `yq` is not on `PATH` | `docx`, `docx-live`, `pdf`, `submit`, `bib` | `yq` is not on `PATH`, with where to get it |
| `pandoc-crossref` is not on `PATH` | `docx`, `docx-live`, `pdf`, `submit` | `pandoc-crossref` is not on `PATH`, with where to get it |
| no `paper.yml` | `docx`, `docx-live`, `pdf`, `submit`, `bib` | `paper.yml` is missing |
| no `main.md` | `docx`, `docx-live`, `pdf`, `submit` | `main.md` is missing |
| `paper.yml` has no `build:` block | `docx`, `docx-live`, `pdf`, `submit` | there is no `build:` block |
| no `references.bib` | `docx`, `pdf`, `submit` | it is missing, and to run `make bib` |
| `build.journal` empty, or naming no profile | `submit` | no journal is named, or which has no profile, listing the keys of the paper's own profiles and of the engine's |
| `build.zotero-collection` empty | `bib` | to set it |

Then the citation style. A document without `build.csl`, and one with it empty, citing a work in its `references.bib`, must cite it as APA does, "(Lovelace, 1843)", in the DOCX and the PDF of `make docx` and `make pdf`, where pandoc's own default, Chicago author-date, prints "(Lovelace 1843)". A document whose `build.csl` is `styles/my-journal.csl`, a copy of `vancouver.csl` in its own folder, must cite "(1)" in the DOCX and the PDF and in the manuscript `make submit` builds. `make submit` must package with a profile from the document's own `submission-rules/`, both for `lancet-comment`, which the engine also has, and for `mine`, which it lacks: the output must name the profile's `display_name`, and its file exactly once as the profile used, and the bundle must be the folder the profile asks for. A document's profile holding a key the packager does not know must stop packaging, as an engine profile with such a key does.

A `build.csl` naming `harvard`, which the engine does not ship, `styles/none.csl`, which is not there, and `../styles/apa`, which is neither a name nor a path ending in `.csl`, must stop `make docx`, `make docx-live`, `make pdf` and `make submit`, each naming the value and listing the four styles shipped.

The Typst theme the same way. A document whose `build.typst-theme` is `themes/mine.typ`, a copy of `default.typ` in its own folder that prints one line more, must have that line in the PDF of `make pdf`, and so must the same document with the theme given by its absolute path. A `build.typst-theme` naming `nosuch`, which the engine does not ship, `themes/none.typ`, which is not there, and `../themes/mine`, which is neither a name nor a path ending in `.typ`, must stop `make pdf`, each naming the value and the one theme shipped, `default`.

Under each of `single`, `1.5` and `double` line spacing, the PDF of a document whose first paragraph runs over several lines must set the second paragraph apart: from the first paragraph's last line to the second's first, the distance read with `pdftotext -bbox` must exceed the distance between two lines of the first paragraph by at least 6pt, half the theme's type.

Then the targets whose work is another program's. `make lint` must run the yamllint version `linters.mk` pins, through `uvx`, with the engine's `.yamllint`, on the document's `paper.yml`, and fail when it fails; a stand-in `uvx` records each call. `make check` must run the engine's `tests/run-tests.sh`, read from `make -n`, since running the suite from inside the suite would not end, and `make clean` must remove `build/` and say so. A target the document's Makefile adds after the include must see `ROOT` as the document's folder, `ENGINE_DIR` as the engine's, and the pinned `SHELLCHECK` and `YAMLLINT`. An `ENGINE` given as an absolute path must build. `make init` in a folder that is already a document must print one line saying so and leave every file unchanged. In a folder that holds `.template/init-paper.sh`, as paper-template does before init, it must run the recipe that folder's Makefile defines after the include, and only that one, and make must not warn that it is overriding a recipe for `init`.

At the root of a study of two documents, through `study.mk`: an empty `ENGINE` must be named, `make alpha` must build that document's DOCX and PDF and not the other's, `make lint` must lint both documents and stop at the first that fails, `make check` must run the engine's suite once, and an absolute `ENGINE` must find the same documents and the same suite.

## Another pandoc

`checklist-anchor.lua` behaves differently on each side of pandoc 3.12: from 3.12 the DOCX writer hides and hashes the bookmark it makes from an identifier, so the filter writes the checklist's named bookmark itself, and before 3.12 it leaves the bookmark to the writer, which names it after the identifier. The papers exercise only the branch for the pandoc that builds them, so the other is tested twice.

`check-pandoc-version.sh` runs the filter under the installed pandoc with the version it reads, `PANDOC_VERSION`, set to 3.11.4 and then to 3.12 before the filter loads, on a heading, a paragraph and a div each tagged with a checklist class, and reads back the tree the filter returns: under either version each block carries its class as its identifier, and the filter writes a named bookmark for each under 3.12 and none under 3.11.4.

CI runs the suite a second time under pandoc 3.10.1 with pandoc-crossref 0.3.25, the last pair before 3.12, with `--skip-renderings`, so every check against the source, the checklist bookmarks among them, runs on the branch a paper still on that pandoc takes. A filter writing its own bookmark there gives every checklist bookmark a second one of the same name, which the checklist-bookmark check names.

## Authors and institutes

`scholarly-metadata.lua` reads an author's institutes in several forms, and every paper writes one of them, a list of ids. `check-authors.sh` builds a one-sentence document through the driver for each other form `paper.yml` can take, beside two declared institutes, and compares the front matter of the DOCX, read back with pandoc as Markdown, with the byline, marks and lines that form must print:

- institutes as lists of ids, an author with none, a corresponding author with an email, and two authors contributing equally
- an institute given as one id, and ids given as one string separated by commas
- an institute given by a name no declared institute has, which becomes a third numbered institute
- an institute given by its number among those declared, in a list and alone, and by the name of a declared institute, each of which must resolve to that institute and add none
- an author written as a name alone, and as a name holding its keys, `- Bob Bee: {institute: [inst2]}`

Two branches of the filter no `paper.yml` reaches are not built: an institute that is neither a list nor read as text, since the filter makes every institute a list before resolving it, and a name that is not text, since pandoc reads every scalar in `paper.yml` as text.

## Page breaks

No paper holds a table as tall as a page, so `check-page-breaks.py` writes a document that does and builds it through `document.mk`. Its tables have one-line rows, each opening with a word of its own, and the place of each word in the PDF is read with `pdftotext -bbox` and compared with the page's margins:

- tables of 8, 32 to 42 and 80 rows, each starting low on a page, written in the manuscript and shown from `tables/`, so some fit on a page alone and not with their caption; tables of 8 and 80 rows in the supplement, both ways, and without a caption; and tables of 45 rows starting at seven heights near the foot of a page
- every row is printed once, in order, inside the margins and below the row before it; the header is on each page that holds a row; the caption is on the first row's page; and a table whose own height is less than a page's is on one page
- a heading before a table that moves to the next page moves with it
- each panel of a figure in panels taller than a page, the caption of an image taller than a page, and each line of an equation taller than a page are inside the margins
- in the DOCX pair, each table has every row, its header row alone is marked to repeat, no row is kept from breaking, and its caption comes directly before it in "Table Caption", a style that keeps a paragraph with the next. How Word lays the pages out is not checked

## Lists that open a cell

No paper opens a table cell with a list, so `check-opening-lists.py` writes a document that does and builds its PDF through `document.mk`. Each list item's text runs from a word ending in `start` to one ending in `end`, and is long enough that pandoc wraps it in the `.typ`:

- bullet, ordered, definition, nested and multi-paragraph lists, the nested one with an item whose first block is itself a list, each opening a cell of a grid table's header row, body rows and footer row, a row whose one cell spans both columns, and a table inside a cell; a list after a paragraph in a cell; a footnote that opens with a list; a figure made of a list, as pandoc-crossref makes of a div labelled `fig:`; a table shown from `tables/` whose cells open with lists; and the same table, footnote and figure again in the supplement
- each item's content is read back by Typst from the build's `.typ`, with a show rule on `list.item`, `enum.item` and `terms.item` that records it, through `typst eval`; the innermost item holding an item's first word must hold its last, so an item whose wrapped line or second paragraph Typst read as a paragraph after it fails
- the first word of each list that opens a body or footer cell is printed level with the word in the cell beside it, read with `pdftotext -bbox`, so what the build puts before the list adds no space at the top of the cell

A table's caption that opens with a list is handled by the same filter and is not built, since a caption written in Markdown is a line of text.

## Landscape pages

`check-landscape.py` writes a document with three landscape divs and builds the DOCX pair and the PDF through `document.mk`: one in the main text holding a prose line, a table of eight columns and a grid table whose cell opens with a list, one inside a `.style-body-text` div around a placeholder whose table is read from `tables/`, and one ending the supplement around a table of 40 rows. Every word inside a landscape div starts with `inside`, every word of prose outside one with `outside`. From the DOCX pair, read section by section from `word/document.xml`:

- each half has one landscape section per landscape div in it, holding that div's words and no other div's, and no portrait section holds a word from inside one
- each landscape page is the first section's page with width and height swapped, every portrait section has the first section's page, and every section has the first section's margins and footers; no section after the first takes a first-page header or restarts the page numbers, and no footnote numbering restarts in a section
- no section is empty, which is how a document ending on a landscape div would show the blank portrait page Word adds after it
- the captions read Table 1, 2, 3 and S1 and the cross-references in the text read the same, and the long table holds its 40 rows in order

From the PDF, with each page's size read with `pdfinfo` and each word's place with `pdftotext -bbox`:

- every `inside` word is on a landscape page and every `outside` word on a portrait one, and each div's words are on consecutive pages
- the long table's rows are each printed once, in order, over at least two landscape pages, none below the bottom margin, with the header row repeated on each page
- the list that opens the grid cell is printed whole, its wrapped line included
- every page carries its own number at its foot, and every page after the first the running head
- each table's caption reads Table 1, 2, 3 or S1

## Running

```sh
make check              # run all thirteen parts
make check-regenerate   # record the renderings again, then read the diff
tests/run-tests.sh --skip-renderings   # every check but the recorded renderings
```

`--skip-renderings` runs every part and every check except the comparison of each paper's DOCX with its recorded rendering. It is for a pandoc other than the one in `papers/TOOLING`, whose renderings differ without anything being wrong, and it cannot be combined with `--regenerate`.

The harness prints the pandoc, pandoc-crossref and typst versions and compares them against those recorded in `papers/TOOLING` when the renderings were recorded. A mismatch is announced, because otherwise a version difference reads exactly like a regression.

The suite writes its temporary files in a folder of its own inside `$TMPDIR`, or `/tmp` without one, and puts a stand-in `mktemp` first on `PATH` that refuses any call whose template is not inside that folder. macOS's `mktemp` ignores `TMPDIR` when it is given no template and writes under `/var/folders`, so a bare call in the driver, `refresh-bib.sh` or a test script would fail every build in a sandbox that allows only `$TMPDIR`. On Linux the same call lands in `$TMPDIR` and nothing would notice, so the stand-in looks at the template rather than at where the file was made. When the harness cannot create a temporary file it stops with exit 2.

## Adding a check

The checks are worth having only if they fail when they should. Each one was confirmed by reintroducing the bug it exists for and watching it catch it:

| Reintroduce | Caught by |
|---|---|
| rebuilding captions with `stringify` | source syntax, and the recorded rendering |
| cataloguing only top-level blocks | numbering |
| dropping `numbering` from the pipeline, or the driver not passing it the path | the numbering record, on every paper |
| numbering only table placeholders, so a table written in the manuscript is numbered apart and shares "Table 1" | numbering, on `systematic-review` and `kitchen-sink` |
| the packager numbering table placeholders without the tables written in the manuscript | the bundle, on `kitchen-sink` |
| ignoring the number-only form, `[-@tbl:x]`, for a table or supplementary item | a reference prints its word once, on `kitchen-sink` |
| `crossref-preprocess.lua` printing no number for a placeholder without a caption, or dropping the prefix or the locator of a reference it resolves | the captionless-placeholder step in `check-driver.sh` |
| `crossref-preprocess.lua` keeping a caption's citation in a supplementary figure's alt text, or the space before the punctuation after it | the alt-text check, on `causal-cohort` |
| looking up a capitalised reference, `@Tbl:x`, as written | the build of `kitchen-sink`, which stops on the undefined reference |
| `manuscript-stats.lua` counting `@Tbl:x` as a citation | the reference list, on `kitchen-sink` |
| writing a group's resolved references before its citations | group order, on `kitchen-sink` |
| returning a bare label from the `Cite` handler | the reference list |
| running citeproc once over the whole PDF, so the supplement's citations continue the main text's numbers and its works join the main text's list | the reference lists check, on `causal-cohort`'s PDF |
| `manuscript-stats.lua` recording no citation while the reference list is dropped | the reference list, on every paper that cites |
| pandoc-crossref's default section references, "Section 2" | section references |
| handing a group of section references to pandoc-crossref whole | section references |
| leaving an in-text citation under a numeric style to citeproc | `citation-cases/narrative-numeric` |
| reading the full stop after `@key.` as part of the key, so its line is not found | `citation-cases/narrative-numeric` |
| letting the split drop the affiliation lines from the supplement | affiliations |
| writing the byline's marks as a `Superscript` in a DOCX | the Author property |
| joining two authors as "A, and B", as upstream `author-info-blocks.lua` does | the Author property, on `systematic-review` |
| `scholarly-metadata.lua` not splitting institutes given as one string separated by commas, not adding an institute given by a name no declared one has, or misreading an author written as a name holding its keys | `check-authors.sh` |
| `scholarly-metadata.lua` looking an institute's number up as a Lua number, or matching a declared institute by its id alone, as upstream does, so each adds an institute | `check-authors.sh` |
| the Typst theme setting no title or author in the PDF's metadata, or reading the byline into the author with its marks | the PDF metadata check, on every paper |
| printing a line and a mark for an institute with an empty name | bare affiliation marks, on `skeleton` |
| printing "Correspondence:" for an author marked corresponding with `email: ""` | the correspondence check, on `skeleton` |
| leaving a table placeholder in the body-text style | caption styles |
| keeping a figure's identifier in the DOCX | figures after Word saves |
| a system font in the Typst theme | the font check, on every paper |
| the Typst theme naming Libertinus Serif alone, so ✉ falls back to a system font | the envelope check, on every paper with a corresponding author's email, on a machine with an emoji font, as macOS has and CI installs |
| leaving the bibliography's place to citeproc when the manuscript names none | the bibliography's position |
| `references-position.lua` titling the list it places References whatever `reference-section-title` says, or leaving the setting to citeproc, which then heads the supplement's list with it too | the bibliography's position, on `systematic-review` |
| a table caption directly before a figure, with no spacer between | numbering and prose kept, since pandoc reads the table caption back as the figure's |
| walking the split bottom-up | prose kept |
| dropping `strip-metadata.lua` | leakage |
| `strip-metadata.lua` dropping `abstract-title`, `toc`, `toc-title` or `header-includes` | writer settings, on `editorial` and `kitchen-sink` |
| dropping `front-matter` from the pipeline, so an abstract div has no heading | the abstract heading check, on `causal-cohort`, `systematic-review` and `kitchen-sink` |
| `front-matter.lua` heading an empty abstract div, or one under a heading the author wrote | the abstract heading check, on `skeleton`, and the headed-abstract step in `check-driver.sh` |
| `front-matter.lua` printing no keywords line, or none after an abstract given in `paper.yml` | the keywords check, on every paper with keywords, and on `editorial` |
| `front-matter.lua` reading only a list of keywords, or running after `author-info-blocks.lua`, so the line comes before the byline | the keywords step in `check-driver.sh` |
| the Typst theme printing no abstract from `paper.yml`, or titling its outline `auto` whatever `toc-title` says | writer settings, on `editorial` and `kitchen-sink` |
| writing `{.consort-6a}` instead of `{.checklist-consort-6a}` | the checklist contract |
| leaving the named bookmark to pandoc 3.12 or later, which hides and hashes it | the checklist contract |
| giving every checklist bookmark the same id | checklist bookmarks |
| `checklist-anchor.lua` writing its own bookmark under a pandoc before 3.12, or leaving it to the writer from 3.12 | `check-pandoc-version.sh`, and under pandoc 3.10.1 checklist bookmarks, in CI's second run |
| sorting packaged figures by filename | the bundle |
| IJE's profile asking for PDF figures, which its page refuses | the figure-format check, on `causal-cohort` |
| the packager sending the file the manuscript names, whatever format the profile asks for, or reading `.tif` as outside a profile's `tiff` | the bundle, on `causal-cohort`, and the kept-beside-its-PNG checks, on `editorial` |
| the packager asking for PDF figures when a profile states no format | the figure-format check, on `systematic-review` |
| the packager taking a table file other than `tables/<id>.docx`, or warning about `tables/.gitkeep` | the spreadsheet stop and the warnings check, on `editorial` |
| the packager taking `tables/<id>.docx` while another file for the same table sits beside it | the two-other-files stop, on `editorial` |
| packaging with the engine's names without saying so | the engine's-names check |
| the packager copying an unlabelled figure as well | the bundle, on `kitchen-sink` |
| `crossref-preprocess.lua` numbering a supplementary panel figure's panels as figures, so pandoc-crossref numbers the figure in the main sequence | the panel-figure checks, on `editorial` |
| pandoc-crossref's own caption for a panel figure, "Figure 2. Caption.. a — Panel., b — Panel.", without the bold label, or `numbering.lua` leaving a panel figure's panels out of `build/numbering.tsv` | the panel-figure checks, on `editorial` |
| `manuscript-stats.lua` recording each panel of a panel figure as a figure, the packager sending only a panel figure's first image or numbering its panels as figures, or `placement.lua` giving each panel a legend of its own | the panel-figure checks, on `editorial` |
| the packager leaving out an image set in the text without a word | the left-out image check, on `kitchen-sink` |
| the packager naming a left-out image without its line, or leaving out an image in `paper.yml` without a word | the left-out image checks, on `kitchen-sink` and `editorial` |
| the packager taking a profile's whole file name, extension and all | the extension check, on `editorial` |
| the packager copying a file over one already packaged under that name | the one-name check, on `editorial` |
| the packager reading only the limit keys it knows, or comparing a limit that is not a number | the unreadable-limit checks, on `editorial` |
| the packager keeping the `.zip` that `make submit` passes for a tar or folder bundle | the bundle-name checks, on `editorial` |
| the packager shipping `supplement.docx` for a paper without a supplement | the supplement check, on `editorial` |
| the driver writing `supplement.docx` for a manuscript with no `{#sec:supp}` heading | the supplementary-DOCX check, on `editorial`, and the study's outputs check, on `protocol` |
| the driver writing `supplement.docx` for a `{#sec:supp}` heading with nothing after it, or `manuscript-stats.lua` counting that heading alone as a supplement, so the packager warns of a supplement the build did not give | the supplementary-DOCX check and the empty-supplement packaging check, on `skeleton` |
| telling the author to re-run with `--ignore-limits` | the over-a-limit check |
| the packager reading only the profile's checklists | the bundle's checklists, on `causal-cohort` |
| the packager ignoring `max_figures` or `max_tables`, or skipping a table or figure whose file is missing | the packaging stops, on `editorial` |
| the packager skipping a checklist with no file, taking a `build.checklists` that is not a list, or refusing one given as a string | the packaging stops and the string check, on `editorial` |
| the packager ignoring an unknown profile key, reading a profile without `display_name`, or ending in a traceback on a fenced `paper.yml` | the packaging stops, on `editorial` |
| the packager reading only the engine's profiles, preferring the engine's to the paper's own, not saying which file it used, or `make submit` refusing a journal the engine has no profile for before the packager looks | the own-profile and no-profile steps in `check-make.sh` |
| the packager stopping at the first problem it finds, or with a different exit code for each kind | the every-problem check and the packaging stops, on `editorial` |
| the packager reading a `paper.yml` yq cannot read or a `main.md` pandoc cannot, a profile without `journal_key`, a missing `main.md` or built manuscript, or a limit that is not a mapping, is negative or is `true`, without stopping, or packaging without `--out` | the packaging stops, on `editorial` |
| the packager not printing a profile's page, not warning of a supplement it was not given or of a table file in another format, not saying which checklists `paper.yml` names, or naming a note on the wrong line | the says-without-stopping and note-line checks, on `editorial` |
| the packager preferring another cover letter to the `.docx`, leaving a placeholder in a checklist name, or a stale folder or file where a folder bundle goes | the cover-letter, checklist-name and folder-bundle checks, on `editorial` |
| dropping any of the packager's warnings, or the profile's `special_requirements` | the warnings check, on `editorial` |
| the packager calling a `build.limits` of empty values missing | the empty-limits check, on `editorial` |
| the packager not saying whether `paper.yml` or the profile asked for a checklist it cannot find | the two checklist stops, on `editorial` |
| `placement.lua` leaving tables and figures in place whatever form the driver asks for, or setting a table's content under `separate` | the `make submit` placement checks, on `causal-cohort` |
| `placement.lua` moving an unlabelled figure with the labelled ones | the unlabelled-figure check, on `editorial` |
| the packager carrying table and figure files whatever the form, or `make submit` packaging the co-authors' `build/main.docx` | the `make submit` placement checks, on `causal-cohort` |
| `make submit` building before the packager has checked, or printing the packager's findings twice | the before-the-build check and the warn-once check, on `causal-cohort` |
| the packager taking a kind's form from the profile over `paper.yml`, not saying where it came from, or accepting a form it does not know | the form-source checks and the placement stops, on `editorial` |
| the driver accepting an unknown placement, or one for the PDF | the placement steps in `check-driver.sh` |
| the driver building statically for a `--bib-mode` it does not know, or writing a PDF with live citations | the citation-mode steps in `check-driver.sh` |
| a profile without the `placement` its journal's page states, or with one the page does not | the page-placement checks, on `editorial` |
| the packager sending a manuscript that still holds a note to a co-author, or naming a note without its line | the notes stop, on `kitchen-sink` and `editorial` |
| the packager naming a note given as `note` by the text it is about | the notes stop, on `kitchen-sink` |
| `coauthor-comments.lua` writing a note into the DOCX's text, as highlighted runs, rather than as a Word comment | the comment check, on `kitchen-sink` |
| giving a Word comment a bare day as its date, which is not an `xsd:dateTime` | the comment check, on `kitchen-sink` |
| leaving the text a note is about out of the PDF's highlight, or printing it in the note's place | the PDF note check, on `kitchen-sink` |
| printing empty parentheses after a PDF note without a date, or no question mark for a note without an author | the PDF note checks, on `kitchen-sink` |
| writing a note into the PDF's Typst string without escaping its double quotes, or its backslashes | the PDF build of `kitchen-sink`, which Typst stops, and the PDF note checks, on `kitchen-sink` |
| counting the abstract, the main text or the references one off | the limit-boundary checks, on `editorial` |
| `manuscript-stats.lua` counting a dash standing alone as a word, as Lua's `%w` does with any byte outside ASCII, or a figure's caption twice | the main-text limit-boundary check, on `editorial` |
| `manuscript-stats.lua` counting an abstract div as main text, adding `paper.yml`'s abstract to it, or counting the supplement as main text | the limit-boundary checks, on `editorial` |
| the packager reading `paper.yml` from the folder above the document | the study's lock |
| the driver writing a log beside the document's folder | the study's lock, and its snapshot when the lock is removed |
| the driver writing a file into the engine | the study's lock |
| naming the live document's style `http://www.zotero.org/styles/` followed by the file's name | the live-citation build's style id |
| leaving the `{#refs}` div empty in the live DOCX, as upstream `zotero.lua` does | the live-citation build's bibliography field |
| counting Zotero fields with `grep -c`, which counts lines | the live-citation build's field count |
| the driver removing its pandoc log only when it reaches the end of `run_pandoc` | the live-citation build's stopped build |
| `refresh-bib.sh` taking any answer to its probe for Better BibTeX | the probe step for `refresh-bib.sh` in `check-live.sh` |
| the stand-in for Better BibTeX unable to listen, as in a sandbox that forbids binding a port | the live-citation build, which fails saying so rather than passing or skipping |
| `refresh-bib.sh` moving its owner-only temporary file into place | the mode step for `refresh-bib.sh` in `check-live.sh` |
| `refresh-bib.sh` writing an export with no entries, or one answered with an HTTP error, over `references.bib` | the export steps for `refresh-bib.sh` in `check-live.sh` |
| `make docx-live` naming `styles/.csl` when `build.csl` is empty | the live-citation build's no-style build |
| the driver leaving a DOCX or PDF without a style to pandoc's default, Chicago author-date | the no-style steps in `check-make.sh` |
| the driver reading a `build.csl` ending in `.csl` as a name in `styles/`, or from anywhere but the folder `paper.yml` is in, or taking a name with a slash in it | the own-style and bad-style steps in `check-make.sh`, and the own-style live build |
| the driver reading a `build.typst-theme` ending in `.typ` as a name in `templates/typst/`, or from anywhere but the folder `paper.yml` is in, or taking a name with a slash in it | the own-theme and bad-theme steps in `check-make.sh` |
| escaping the style id with `${1//\"/&quot;}`, which bash 5.2 writes as `"quot;` | the live-citation build's quoted-id build, under bash 5.2 as CI runs it; bash 3.2 writes `&quot;` either way |
| the driver dropping `--metadata-file` | the study's own-title check |
| the driver making only `figures/` and `tables/` visible to Typst | the PDF build of `kitchen-sink` |
| the driver compiling the PDF with the document's folder as the root and the `.typ` outside it | every case that builds, whose PDF goes to a temporary folder |
| the driver dropping `--reference-doc` | the study's reference-document check |
| the driver leaving out `--update-fields` for a document with `toc: true` | the update-fields check, on `kitchen-sink`'s main and supplementary DOCX |
| the driver building the DOCX against the reference document as it is, without the layout | the DOCX layout check, on every paper |
| the Typst theme ignoring the layout settings | the PDF layout check, on `editorial` and `systematic-review` |
| the driver writing the layout into the author's `reference-doc.docx` | the reference-document check, on `editorial` |
| the layout script adding a page number to a footer that prints one, or emptying the whole footer when page numbers are off | the reference-document check, on `editorial` |
| the layout script leaving the spacing out of a `styles.xml` without `docDefaults`, `pPrDefault` or its `pPr`, the line numbers out of a `document.xml` without a `sectPr`, emptying a text box's outer paragraph, missing a footer named from the package root, or ending in a traceback on a `styles.xml` it cannot read | the layout-script check, on `editorial` |
| the driver taking a layout value it does not know | the layout steps in `check-driver.sh` |
| the driver putting the document's folder into the DOCX's `subject` | the study's path check |
| `help:` instead of `help::` in `document.mk` or `study.mk` | the study's `help::` check |
| `study.mk` finding no documents, or `make clean` at the root cleaning none | the study's root checks |
| a document's or the root's Makefile without its guard | the study's empty-engine check |
| `grep -q` in the study's path check, which under `pipefail` misses a path found early in a long document | the path check's probe |
| dropping `fill-results` from the pipeline | results printed, and every case in `results-cases/` |
| rounding half up instead of as `printf` | results printed |
| a hyphen-minus for negative values, or no thousands separator | results printed |
| accepting a missing or malformed `digits`, a key that resolves to nothing, a value that is not a number, or a file that is not JSON | the matching case in `results-cases/` |
| `fill-results.lua` not saying where a key resolves to nothing: at the top level, in an empty object, or in one of more than eight members, which it names eight of | `results-cases/key-resolves-to-nothing` |
| looking up a span that holds no key, `[]{.result digits=2}`, as a key | `results-cases/key-empty` |
| reading a results file whose top level is a JSON array as an object | `results-cases/results-file-array` |
| reading the results file when no span needs it | `results-cases/no-spans-file-absent` |
| resolving `results-file` against the working directory instead of `paper.yml`'s folder | `results-cases/` |
| the driver building on without a `--metadata-file` it was given | `results-cases/paper-yml-absent` |
| the driver stopping without deleting the DOCX, supplement, numbering file or PDF it was asked to write | the stopped-build steps in `check-driver.sh` |
| the driver stopping on pandoc's failure with exit 1 instead of 5 | every case with an `exits-with` file, and `check-driver.sh` |
| a filter stopping the build with `error()`, which pandoc follows with a Lua stack traceback | every case with a `fails-with` file |
| the live build asking Better BibTeX for its style by the file's name, `vancouver`, rather than the id the file declares, which is the style Zotero has installed | the live-citation build's lookup step under Vancouver |
| `zotero.lua` asking Better BibTeX through `pandoc.mediabag.fetch`, which sends the request through `$http_proxy` whatever `no_proxy` says | the live-citation build's lookup step |
| `zotero.lua` writing upstream's `custom.author` before an in-text citation, which Better BibTeX leaves empty under a numeric style | the live-citation build's step with `custom.author` empty |
| the driver reporting a request for citations that failed as keys missing from the library | the live-citation build's failed-request steps |
| the driver advising a refused style be fixed by bringing Zotero to the front, rather than by installing the style's file | the live-citation build's failed-request step for the style |
| `zotero.lua` calling `curl` without `-f`, so an HTTP error reads as a body that is not JSON | the live-citation build's failed-request step for HTTP 500 |
| `zotero.lua` printing the address it requests, as upstream's debug line did | the live-citation build's lookup step |
| the driver's probe, `make bib` or `refresh-bib.sh` asking Zotero's port when `paper.yml` names Juris-M, whose port `zotero.lua` asks, or the driver taking a client `zotero.lua` would stop on with a Lua traceback | the Juris-M steps in `check-live.sh`, and the client step in `check-driver.sh` |
| the driver's probe, or a `curl` in `refresh-bib.sh`, without `--noproxy '*'` | every live-citation build, and the steps for `refresh-bib.sh` in `check-live.sh` |
| leaving citeproc's "citation … not found" as a warning, so the document prints the bare key | `citation-cases/key-not-in-bibliography`, as a DOCX and as a PDF |
| the live build listing the keys Zotero lacks without the lines that cite them | the live-citation build's unresolved step |
| dropping `image-files` from the pipeline, so the DOCX prints a caption where the image's file is missing | `source-cases/image-missing` |
| `image-files.lua` passing an image given by an address, which the DOCX writer downloads | `source-cases/image-remote` |
| `image-files.lua` passing an image given by an absolute path, which Typst cannot read, or looking up a path without undoing its percent-encoding | the image-path steps in `check-driver.sh` |
| the driver building on after pandoc warns of a div it closed at the end of the document | `source-cases/div-unclosed` |
| dropping `supplement-marker` from the pipeline, so a supplement labelled `{#sec:supplement}`, or headed "Supplementary Material" with no label, is built as main text | `source-cases/supplement-label` and `source-cases/supplement-unlabelled` |
| anchoring a checklist class on every block that carries it, so the DOCX holds two bookmarks of one name | `source-cases/checklist-twice` |
| `checklist-anchor.lua` leaving a class on a block with a reserved label without an anchor and without a word, or warning in the DOCX's supplementary pass too | `source-cases/checklist-reserved` |
| dropping `typed-numbers` from the pipeline, so a typed "Table 3" passes unremarked | `source-cases/typed-numbers` |
| `figure-formats.lua` reading an extension as written, so `f.TIF` reaches Typst, which stops on it | `source-cases/figure-formats`, whose PDF does not build |
| dropping `figure-formats` from the pipeline, so the DOCX embeds a TIFF or PDF figure and Typst stops on a TIFF as an unknown image format | the stand-in check and the PDF build, on `causal-cohort`, and `source-cases/figure-formats` |
| dropping `placement` from the pipeline, so a placeholder prints its caption alone | tables in place, on `causal-cohort`, `systematic-review` and `kitchen-sink` |
| `placement.lua` taking `tables/<id>.docx` while another file for the table sits beside it, or a spreadsheet alone without a word | `source-cases/table-not-word` |
| `placement.lua` warning in the DOCX's supplementary pass as well as the main one | `source-cases/table-missing`, whose count of warnings doubles |
| warning in the supplementary DOCX pass as well as the main one | `source-cases/typed-numbers`, whose count of warnings doubles |
| `typed-numbers.lua` reading a number joined to its word by a non-breaking space, `Fig.\ 1`, as no typed number, or not finding its line, reading only the first number of a list, or filling in a range whose ends are in different halves | `source-cases/typed-numbers` |
| `check-faithful.py` reading `digits` from a result span without asking whether it has one | the checker's own check, on a copy of `kitchen-sink` |
| a value the Python here may not have, such as a regex match that can be `None`, used as if it were there | `make lint`, whose pyright step checks `tests/` and the packager |
| a bare `mktemp` in the driver, which macOS answers with a file under `/var/folders` whatever `TMPDIR` says | the suite's stand-in `mktemp`, on every paper, case, study document and live build |
| the driver's `yq` probe reading with `grep -q`, which under `pipefail` fails on a long answer | the long-version step in `check-driver.sh` |
| the driver taking any `yq` | the kislyuk step in `check-driver.sh` |
| the driver building on after pandoc-crossref reports an undefined reference | the undefined-reference step in `check-driver.sh` |
| the driver building with no filters, or without one it cannot find, or reading an unreadable `pipeline.yml` as having none | the three pipeline steps in `check-driver.sh` |
| the driver handing pandoc a citation style or Typst theme it has not found | the style and theme steps in `check-driver.sh` |
| the driver finding typst missing only when it compiles, and blaming `<stdin>` | the missing-typst step in `check-driver.sh` |
| the driver saying what `<stdin>` is without naming the `.typ` | the Typst step in `check-driver.sh` |
| the driver building on without an argument it needs, or with one it does not know, or blaming `<stdin>` when Typst stops on something else | the argument and Typst steps in `check-driver.sh` |
| the driver reading the layout or the results file from a `paper.yml` yq cannot read, building on when the layout cannot be written, or not saying a build was given no bibliography | the matching steps in `check-driver.sh` |
| the driver running a live build without `zotero.lua`, or ignoring the engine's `templates/reference-doc.docx` | the engine-copy steps in `check-driver.sh` |
| `make pdf` without its check for `typst` | the study's missing-typst check |
| any check of `document.mk` or `study.mk` before a target runs, its guard on `ENGINE`, or `make bib` without its check for a collection | `check-make.sh`, which then sees another program's error or a build that succeeds |
| `make lint` without the engine's `.yamllint`, `study.mk`'s `make lint` carrying on past a document that fails, or `make <document>` building the DOCX alone | `check-make.sh` |
| `document.mk` or `study.mk` joining an absolute `ENGINE` to the document's folder | `check-make.sh`'s absolute-`ENGINE` steps |
| renaming `ROOT`, `ENGINE_DIR`, `SHELLCHECK` or `YAMLLINT`, which a document's own targets use | `check-make.sh`'s own-target step |
| `document.mk` without its `init`, or defining it where paper-template's Makefile defines its own | `check-make.sh`'s two init steps |
| `make bib` reading the collection or the bibliography's path from anywhere but `paper.yml` and the document's folder | the `make bib` step in `check-live.sh` |
| `document.mk` discarding yq's error on a `paper.yml` that is not YAML, or `make submit` and `make bib` reading it unchecked | the study's invalid-`paper.yml` check |
| the live build taking any answer to its probe | the probe step in `check-driver.sh` |
| the live build naming its style to Zotero without an id read from the style's file | the two live style steps in `check-driver.sh` |
| the live build checking in-text citations only for a style given by its file | the live Vancouver step in `check-driver.sh` |
| a tool CI downloads whose bytes differ from the SHA-256 its release publishes | that download's `sha256sum -c` line in `.github/workflows/check.yml`, which stops the job before anything is installed |
| the Typst theme leaving a table, a figure or an equation unbreakable, so what a page cannot hold is printed over its foot or lost below it | `check-page-breaks.py` |
| the theme breaking a table that fits on a page | `check-page-breaks.py` |
| the theme leaving a caption, written in the manuscript or a placeholder's, or a heading, on the page before its table | `check-page-breaks.py` |
| the theme measuring a placeholder's table without its caption, or without the space between the two | `check-page-breaks.py`, on the placeholder's tables of 33 and 34 rows |
| the theme leaving an image as tall as the page, with its caption over the page number | `check-page-breaks.py` |
| the PDF build without `typst-opening-lists.lua`, so a list that opens a table cell, a footnote or a figure is split after its first line | `check-opening-lists.py`, on every list that opens a cell, a footnote or a figure |
| `typst-opening-lists.lua` putting space before the list it moves | the level check in `check-opening-lists.py` |
| dropping `landscape` from the pipeline for the DOCX, so its pages stay portrait | `check-landscape.py`, whose DOCX pair has no landscape section |
| `landscape.lua` writing a page Typst does not turn | `check-landscape.py`, which finds every `inside` word on a portrait page |
| `landscape.lua` keeping the reference document's page size for a landscape section instead of swapping its width and height | `check-landscape.py`, on every landscape section |
| the driver leaving a DOCX that ends on a landscape div with an empty last section, which Word prints as a blank page | `check-landscape.py`, on the supplement |
| `placement.lua` setting a table from a landscape div at the end on a portrait page | `make submit` with tables at the end, on `causal-cohort` |
| `landscape.lua` building on with a landscape div in a list, or around the supplement's heading | `source-cases/landscape-in-list` and `source-cases/landscape-holds-supplement` |

Do the same for anything you add. A check that has never failed has not been tested.
