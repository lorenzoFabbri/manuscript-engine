# Changelog

Changes to the engine. A paper carries this file at `engine/CHANGELOG.md`; it is how you see what a `git submodule update --remote` moved you across.

Releases are tagged from 2.3.0 onwards. The entries below that predate the split, when this repository was the paper template rather than the engine, have no tag and nothing pins them.

## Unreleased

- `make submit` stops, naming both files, when a profile's names would give two files one name, as a checklist name without `{std}` does for a paper with two checklists. The second file was copied over the first, so the journal received one checklist and the summary listed the same name twice.
- A file a journal profile names keeps its own extension in the bundle, as figures and tables already did. A `cover-letter.pdf` packaged for a profile naming `cover-letter.docx` reached the journal as a `.docx` holding a PDF, and a name given without an extension, such as `main_docx: Main`, left the manuscript with none.
- `make submit` leaves the supplementary file out of the bundle of a paper with no supplement, one without a `{#sec:supp}` heading. The build writes a supplementary DOCX for every paper, and the bundle carried it, holding only the byline's affiliation and correspondence lines.
- `make bib` writes `references.bib` with the mode a new file gets under the umask, usually readable by everyone. It kept the owner-only mode, 0600, of the temporary file it wrote first.
- `make bib` stops with "Zotero with Better BibTeX is not answering" when something answers on Zotero's port but Better BibTeX does not, as `make docx-live` does. It took any answer for Better BibTeX and then blamed the collection path.
- A live build that stops on citations Word cannot refresh no longer leaves the pandoc log in the system's temporary folder.
- The live lane escapes a double quote in a style's id the same way under every bash. Under bash 5.2, the default on current Linux, the escape wrote `"quot;` and left `ZOTERO_PREF_1` malformed. No style shipped here has a quote in its id.
- With no `build.csl`, `make docx-live` tells the author to install `engine/styles/apa.csl`, the style the build used, where it named `engine/styles/.csl`.
- The driver stops when the `--metadata-file` it is given does not exist. It built without it, so the document lost its title and authors, and a document with numbers from the analysis stopped blaming `paper.yml` for declaring no `build.results-file`, a file it had never read. `make` checks for `paper.yml` before it calls the driver, so this reaches only a caller of the driver itself.
- The PDF builds with an image in any folder of the document, as the DOCX does. Typst saw only `figures/` and `tables/`, linked beside the `.typ`, so `![](img/x.png)` built the DOCX and stopped the PDF with "file not found". The driver also compiles a PDF written outside the document's `build/`, which stopped with "source file must be contained in project root". A Typst error now names the line in `<stdin>`, which is the `.typ` beside the PDF.
- Under a numeric style, an in-text citation that ends a sentence, `@smith2020.`, is reported with its line, as every other in-text citation is. The full stop was read as part of the key, so the build stopped naming the key with no line to find it on.
- Two authors are joined with "and" alone, in the byline and in the DOCX's Author property: "Grace Hopper and Katherine Johnson", where the vendored byline filter wrote "Grace Hopper, and Katherine Johnson". Three or more keep the serial comma.
- `abstract-title`, `toc`, `toc-depth` and `toc-title` in `paper.yml` take effect, and `header-includes` reaches the PDF. The step that keeps build settings out of the DOCX dropped them before the writers read them, so the abstract was headed "Abstract" whatever `abstract-title` said, no table of contents was written, and raw Typst in `header-includes` never reached the PDF, without a message. In the DOCX the four settings are stored as custom properties, holding what `paper.yml` says.
- A group that mixes citations with references to tables or supplementary items keeps the author's order. `[@smith2020; @tbl:a]` printed "Table 1; (Smith, 2020)", every reference moved ahead of every citation; it now prints "(Smith, 2020); Table 1".
- A reference to a table, or to a supplementary figure or table, takes pandoc-crossref's other two forms. `[-@tbl:x]` prints the number alone, so `Tables [-@tbl:a] and [-@tbl:b]` reads "Tables 1 and 2" where it read "Tables Table 1 and Table 2"; and `@Tbl:x` resolves as `@tbl:x` does, where it stopped the build as an undefined cross-reference to a label the manuscript declares. `make submit` no longer counts `@Tbl:x` as a citation.
- A table written in the manuscript, `: Caption {#tbl:label}`, and a table placeholder are numbered in one sequence, in document order. pandoc-crossref numbered the written tables in a sequence of their own, so the first of them and the first placeholder both printed as "Table 1", and a reference to either could not say which it meant. The packager numbers placeholder files in the same sequence, so the file a manuscript calls Table 2 is packaged as `Table2`, and a written table counts towards a journal's table limit.
- `.claude/settings.json`, which every paper carries inside its engine, allows only commands that read or check: the engine's own `make check`, `make lint` and `make help`, its test scripts, and read-only `unzip`, `pdfinfo`, `diff` and `git`. It allowed `pandoc`, `typst`, `yq`, `xmllint`, `pdftotext`, the packager and `refresh-bib.sh` with any arguments, each of which can write files or run a Lua filter without asking.
- **The PDF is set in Libertinus Serif, on every machine.** The theme asked for Times New Roman, then Liberation Serif, so the PDF used Times on macOS and Liberation Serif on Linux, and every build warned about the family the machine lacked. Libertinus Serif ships inside Typst, so the PDF no longer depends on the fonts installed and the warning is gone. The PDF looks different; the DOCX does not change.
- **A profile that states no figure format no longer asks for PDF.** The packager took PDF as every journal's figure format when a profile named none and warned about every PNG, though most journals accept PNG and IJE refuses PDF. A profile that states no format now checks none.
- **A table reaches the bundle in the format it was written in.** The packager looked for `tables/<id>.docx`, or the one extension a profile named, and stopped on any other; it now takes the one file `tables/<id>.<ext>` holds, keeps its extension, and warns only when the profile names formats that exclude it. A table format may be a list, as a figure format may.
- **Over a limit, `make submit` says how to proceed in terms it accepts.** It told the author to re-run with `--ignore-limits`, which `make submit` cannot pass. It now says to cut the text or, where the journal's page allows more, raise the limit under `build.limits` in `paper.yml`, and the packager's `--ignore-limits` option, which nothing passed, is gone.
- `make submit` says when a profile names no files and the bundle holds the engine's names.
- **Every journal profile holds only what its journal's page states.** Each profile was read again on 30 November 2026 against its publisher's page. No page read names the files it wants or a bundle form, so every profile lost its file names, and the PDF figure format most profiles asked for went with them. AJE accepts EPS, PDF, TIFF and Office files and wants tables in the manuscript; AJPM's four tables and figures are one limit; Research Synthesis Methods is published by Cambridge. Fourteen publishers refuse automated requests, so their profiles hold only the journal's name and page and stay unverified. `ajpm` alone is verified, read word for word from the publisher's guide; the other pages were read through a fetcher that summarises them. New profiles for the British Journal of Cancer, the Journal of Epidemiology and Community Health and Diabetes, Obesity and Metabolism.

## 3.6.0

The build targets of a document, and of a study's root, move into the engine. A document's output does not change: paper-template, study-template's three documents and the study repository's three build the same DOCX, PDF and bundle with the new Makefiles as with the copied ones, apart from the DOCX's creation time.

- **A document's build targets live in the engine.** `document.mk` holds the targets every paper and study document had in a Makefile copied from paper-template, so a fix to them reached a paper only by hand. A document's Makefile now names the engine and includes it, and moving the pin moves the targets:

  ```make
  ENGINE := engine
  ifeq ($(wildcard $(ENGINE)/document.mk),)
  $(error $(ENGINE)/ is empty: the engine is a git submodule. Run: git submodule update --init)
  endif
  include $(ENGINE)/document.mk
  ```

  with `ENGINE := ../engine` in a study's document folder. The targets behave as paper-template 1.2.0's did. `help` is a double-colon rule, so a Makefile appends its own lines with `help::`, and `have-yq` is declared phony. The empty-submodule check moved from an `engine-present` target into the Makefile itself, as the guard above.
- **A study's root builds every document through `study.mk`.** A study's root Makefile includes it the same way, and it treats each folder directly under the root that holds a `paper.yml` as a document, where study-template's root Makefile listed them by hand: `make docs`, `make <folder>`, `make lint`, `make clean` and `make check`.
- The linter versions are pinned once, in `linters.mk`, which `document.mk` and the engine's own `Makefile` both include, so a paper lints with the versions the engine is tested against.
- `make check` builds every test paper through `document.mk`, the live-citation document through `make docx-live`, and the test study from its root through `study.mk` as well as document by document, where the harness called the driver itself. The recorded renderings are unchanged. `README.md` describes both Makefiles.

## 3.5.0

Defects found by the first real use of the engine, in Word with Zotero and in a study repository. Several change what a built document says, and one stops a build that used to finish: an in-text `@key` under a numeric style.

- **`make docx-live` names the style Zotero should use by the id in its CSL file.** It wrote `http://www.zotero.org/styles/` followed by the file's name, but `vancouver.csl`, the template's default, declares `nlm-citation-sequence`, and `ama.csl` declares `american-medical-association`. A Zotero without a style of the named id downloads, on the first Refresh and without asking, whatever zotero.org serves at that address, or shows an error and then its preferences when nothing is served there. A live build whose style file is missing or declares no `<id>` now stops. `README.md` says what Zotero does with the id, and that installing the engine's own CSL file in Zotero once, from Settings, Cite, Add from File…, is what keeps the first Refresh from fetching anything. `tests/check-live.sh` builds the live document without Zotero for each shipped style and checks the id against the file.
- The live build's log counts Zotero fields rather than lines of `document.xml`. Pandoc writes a paragraph's fields on one line, so a paragraph with three citations was reported as "1 Zotero fields".
- **A section reference prints the heading's title.** `@sec:methods` printed "Section 2", and a heading in the supplement "Section 3.1", though no heading in the DOCX or the PDF is numbered, and the supplement is not even in the main DOCX. It now prints "Methods", the title as written, and a supplementary heading prints its own title rather than a number with no S. The setting is in `crossref.yml`. `crossref-preprocess.lua` splits a group of section references into single ones, because pandoc-crossref collapses three consecutive numbers into a range and would print "Methods-Supplementary Material"; the group now reads "Methods, Results and Supplementary Material". A sentence that read "described in Section 2" reads "described in Methods", which may need rewording where the title does not read as a noun.
- **The build stops on an in-text `@key` under a numeric style.** Vancouver, AMA and Nature cite by number alone, so `@dickerman2020 applied the idea` printed "(2) applied the idea" in `make docx` and `make pdf`, while `make docx-live` printed "Dickerman et al. (2)". A style's citation layout decides the names, and the engine does not render them itself, so the build now stops, in both lanes, naming each key and its line, and says to write `Dickerman et al. [@dickerman2020]`, or `[@dickerman2020]` for the number alone. `README.md` says how to write them. Author-date styles are unaffected. A manuscript that used `@key` in the text under the template's default Vancouver style will stop until those sentences are rewritten. `tests/citation-cases/` holds a case that must stop and one that must build.
- **The supplementary DOCX lists the affiliations its byline marks.** Its byline read "A. Placeholder¹" with no "¹ Stand-in Institute" line, because the affiliation, correspondence and ORCID lines sit before the supplement heading and the split dropped them. The supplement is often read as a file of its own, so it now carries them as the main document does, and its byline is complete rather than stripped of its marks. `check-faithful.py` checks every institute named in `paper.yml` appears in both documents.
- **Word's Author property holds the authors' names alone.** Pandoc fills it from the same metadata as the byline, so it read "Lorenzo Fabbri1,2" with the affiliation marks run into the name, in both documents. The marks are now a raw superscript run in the DOCX, which pandoc sets in the byline and leaves out of the property. The byline looks as it did, and the PDF is unchanged.
- A paper just cloned, whose institute has an empty name, no longer opens with a bare "¹" in the DOCX and the PDF: an institute without a name prints neither its affiliation line nor the authors' mark for it.
- **Table captions take Word's "Table Caption" style**, as figure captions take "Image Caption". A table placeholder's caption was an ordinary body paragraph, upright, beside italic figure captions, and Word could not tell it was a caption. Both styles are based on "Caption", so they now look alike, italic under pandoc's built-in styles, and a journal's or an author's reference-doc restyles both through that one style. None of the 21 journal profiles records a rule for caption typography, so the choice follows Word's own caption styles. Where a table caption directly precedes a figure, an empty paragraph one point high separates them, because pandoc's DOCX reader would otherwise read the table caption back as the figure's and lose it from the text. `templates/README.md` describes the styles.
- **A figure reads back with one caption after Word saves the DOCX.** Pandoc wrote each figure's identifier as a hidden bookmark between paragraphs; Word moves it into the image's paragraph on saving, and `pandoc --track-changes=all`, the way to read a co-author's edits back, then read the figure's caption twice. The identifier has done its work once pandoc-crossref has numbered the figure and nothing links to it, so the DOCX no longer carries it. The recorded renderings change only in the numbers of embedded images, which share a counter with bookmarks.
- **Without a `::: {#refs}` div, the bibliography closes the main text in the DOCX and the PDF alike.** citeproc appends the list to the end of whatever it is given: the main DOCX, whose supplement is gone by then, but the whole document in the PDF, where the list came after the supplement with no heading. `references-position.lua` now writes a References heading and the div before the supplement heading, or at the end of a document without a supplement, when the manuscript cites anything and names no place itself. `reference-section-title` in `paper.yml` changes the heading's words. A document without a supplement gains the heading in both outputs. `systematic-review` lost its `{#refs}` div and renders exactly as it did with it.
- **`make docx-live` writes the reference list as a Zotero bibliography field.** `zotero.lua` replaced the `{#refs}` div only for ODT, so the live DOCX had citation fields and an empty References section until someone inserted a bibliography with the Word plugin. The div now becomes the field the plugin's Add/Edit Bibliography writes, a Bibliography paragraph with the code `ADDIN ZOTERO_BIBL {"uncited":[],"omitted":[],"custom":[]} CSL_BIBLIOGRAPHY`, which Zotero recognises by its prefix and fills on the first Refresh. Nothing is asked of Better BibTeX for it. The code matches, character for character, the one Zotero 10.0.9's plugin wrote into a test document; a Refresh of a document built this way has not been run.
- **The IJE profile asked for PDF figures, which the journal refuses.** Its page says "Please do not submit figures in PDF, docx or pptx format" and asks for eps, tiff, png or jpg. `ije.yml` now lists those, with `tif` and `jpeg` as the same formats' other extensions, and `figure_rules.format` may be such a list; `make submit` warns only about a figure in none of them. That one sentence is all that was read again, so the profile is now `verified: false`, its `checked` date stays 12 August 2026, and `make submit` warns that it needs checking against the page before a real submission. No other value changed. `causal-cohort` now submits to IJE: its PNG figures must package without a format warning, and the packaging must print the unverified warning.
- **A paper names its own reporting checklists in `paper.yml`.** A profile fixed one list, IJE's being STROBE alone, and its note said to swap the entry to match the design, which a paper could do only by editing `engine/`. `build.checklists: [strobe, record]` now replaces the profile's list, and `make submit` says which list it used beside the profile's. The IJE note says so in place of the advice to swap the entry. `causal-cohort` names STROBE and RECORD, and the check that both reach the bundle failed while the packager read only the profile.

## 3.4.0

Numbers filled from the analysis's exported results, several documents of a study built from one engine, and checklist anchors that reach the DOCX under pandoc 3.12 and later.

- **Checklist anchors reach the DOCX again under pandoc 3.12 and later.** From 3.12 pandoc's DOCX writer starts every bookmark name with `_`, which hides it in Word, and replaces a name containing `-` with a hash, so `checklist-strobe-2` reached the document as `_922cc66…` and a checklist entry pointing at `#checklist-strobe-2` led nowhere. `checklist-anchor.lua` now writes the named bookmark itself under those versions, inside the heading's paragraph, and leaves it to pandoc under older ones, where a second bookmark of the same name would be a duplicate. A paragraph tagged through a span at its start is anchored the same way, and `kitchen-sink` now has one.
- `check-faithful.py` also checks that each checklist bookmark is named once, has an id no other bookmark shares, and is closed, since Word drops bookmarks that collide.
- Tested against pandoc 3.14 and pandoc-crossref 0.3.26, in `tests/papers/TOOLING` and in CI. The recorded renderings changed only in the names of embedded images (`media/rId15.png` became `media/rId17.png`), because pandoc 3.14 draws one more number from the counter it shares between bookmarks and relationships.
- **Adding a style, a journal profile, a reference-doc or a Typst theme is an engine release.** Four README files said to drop the file into the engine directory, which in a paper is the pinned submodule: the file worked locally, was not recorded by the pin, and was missing from every fresh clone of the paper. They now say to commit it to this repository, release, and move the paper's pin.
- The READMEs counted four test papers where there were five and twelve built documents where there were fifteen, and said `make check` compares only pandoc's version, though it compares typst's too. `filters/README.md` claimed the tests exercise every filter (they never run `zotero.lua`), described `main-supplement-split` as running last of everything (citations and `strip-metadata.lua` run after it, and it runs for the DOCX only), gave the wrong lines for lunajson, and told a new filter to be appended after the one that must run last. The submission-rules schema implied figures and checklists are converted to PDF; only the file's stem is taken from the profile.
- `CLAUDE.md` opens by saying that none of its rules apply when the engine is read from inside a paper, where Claude Code loads the copy every paper carries; there the change belongs in this repository and a release. Its counts no longer name a number of test papers, and the release recipe renames this file's Unreleased heading. `.claude/settings.json` allows `make check`, `make lint` and `make help` and the two Python entry points by name, rather than any `make`, `python3` or `uvx` command, so `make check-regenerate` asks before it rewrites the recorded renderings.
- `filters/README.md` now records the three upstream changes of October 2026 to Better BibTeX's `zotero.lua`, and why none is taken: two touch only the ODT writer, and the third fixes an option the driver never sets and removes a debug line this copy had already removed.
- **A study repository can build several documents from one engine.** The protocol, the analysis plan and the manuscript each live in a folder of their own with their own `paper.yml`, and share one engine submodule at the repository root, built with `make -C protocol docx`. The engine needed no change for it, since every script finds its own files from where it sits and takes every path into the document as an argument; `README.md` says what a document's Makefile has to set. `make check` now holds the engine to it: `tests/check-study.sh` builds a protocol and a manuscript from an engine one level up, with everything outside the document being built made unreadable and unwritable, and fails on any build that reaches outside its document's folder, carries its neighbour's title or reference document, or records a path into the study.
- **A number in the text can be a pointer to the computation that produced it.** `[primary.rr]{.result digits=2}` prints the value the results file declared in `paper.yml` as `build.results-file` holds under `primary.rr`, rounded to two decimal places as R's `formatC(format = "f")` and `sprintf` round it. The file is one JSON object of unrounded numbers, and the path is relative to the folder `paper.yml` is in. Negative values carry the minus sign, U+2212, and `build.results-big-mark` sets an optional thousands separator. The rules are in `README.md`.
- **A pointer that resolves to nothing stops the build**, as do a missing or malformed `digits`, a value that is not a number, a results file that cannot be read or parsed, and result spans with no file declared. Each problem is reported with its key and its line in `main.md`. A document with no result spans builds whether or not its declared file exists.
- `kitchen-sink` fills numbers in the abstract, body, a footnote, a figure caption, a co-author comment and the supplement, including a negative value, an exact tie and a narrow no-break space as the thousands separator. `check-faithful.py` formats each expected value independently in Python and looks for it in the DOCX, the supplement and the PDF. Eight documents under `tests/results-cases/` must stop with the expected message, or build.

## 3.3.0

A fifth test paper, and a golden that cannot be recorded from a broken build.

- **`skeleton` is what a paper is the moment it is cloned**: headings, the supplement marker, an empty bibliography, no figures or tables. No fixture had zero citations or an empty `references.bib`, so the state every paper passes through on its first build was the one state never built here.
- **`check-faithful.py` runs before the goldens, and gates them.** A rendering is recorded only if it was faithful to its source. The word floor added in 3.2.0 is gone: it could not tell a document whose body was lost from a paper that has just been started, and it refused the skeleton.

## 3.2.0

Eleven defects from a bug audit, every one reproduced before it was fixed and after. Four changed what reaches a journal.

- **The bibliography moved to the end of the document.** `main-supplement-split` drops a div with no surviving children, and `::: {#refs}` is still empty when it runs because citeproc comes after it. A paper with acknowledgements or a data-availability section after its references got a `main.docx` with the whole reference list past them, while `make pdf` put it where the author did. The suite could not have caught it: all three test papers with `::: {#refs}` had it as the last block of its region, so the fallback and authored positions coincided. `causal-cohort` has end matter now.
- **`make submit` refused manuscripts that were under the limit.** Pandoc's `Figure` carries its caption twice — as the `Caption` and as the `Image` alt text — and the word count walked both. 5.8% over on `causal-cohort`, and it scales with figure count.
- **An empty `orcid` or `email` reached the submitted bundle** as `Correspondence: <>` and an ORCID line linking to `https://orcid.org/` with no iD. `email: ""` is empty Inlines, which is truthy.
- **A note to a co-author containing a citation key killed `make pdf`.** `[is @key right?]{.coauthor-comment}` became a Typst reference to a label not in the document. The annotation is a string literal now; enumerating active characters cannot be got right.
- **Three checks could not fail.** `check_bundle` asked the engine's own filter what figures the manuscript declares, and the packager numbers from the same filter — both sides were one answer, and a six-figure paper could package zero with the suite green. The caption check asked whether the document held any emphasis anywhere, which the filter's own `**Figure 1.**` label guarantees. `--regenerate` guarded with a byte test that a one-newline render passes. All three now fail on the defect they exist for, and `check-faithful.py` runs in regenerate mode, before a rendering becomes truth.
- A `paper.yml` fenced with `---` is several YAML documents; `make submit` died with a raw traceback where every other path names the file and the problem.

## 3.1.0

The packager needs nothing installed with pip, and three defects a stranger would meet before the author would.

- **PyYAML is no longer a dependency.** `make submit` runs whatever `python3` is on `PATH`, so an interpreter upgrade that empties site-packages used to stop a finished paper from building. The packager reads YAML through `yq`, which every build already requires, and imports only the standard library. `pyproject.toml`, `uv.lock` and `.python-version` are gone with it; nothing invoked them.
- **The driver assumed mikefarah's `yq`.** Debian and Ubuntu ship kislyuk's jq wrapper under the same name, which quotes scalars, so the filter list resolved to a raw `jq` parse error with nothing to say which `yq` was wrong. It now names the problem.
- **`make docx-live` failed silently on any document with no Zotero fields** — every paper without a supplement — because `grep` exits non-zero when it matches nothing and `pipefail` treated that as fatal.
- **The PDF cross-reference check could not fail.** It read the PDF through pandoc, which writes PDF and cannot read it, so the check searched an empty string and passed on everything. It reads the PDF with `pdftotext`, and an unreadable document now stops the run rather than reporting success.
- `tests/papers/TOOLING` records the typst version alongside pandoc and pandoc-crossref, since typst renders the PDF that check reads. The harness preflight covers `typst` and `pdftotext`.
- Documentation: absolutes that the code does not keep, build targets that belong to the paper rather than to this repository, and the Typst font warning that every build prints and no file explained.

## 3.0.1

Documentation corrections found by auditing both repositories before making them public. No build behaves differently.

- **Four journal profiles and `submission-rules/README.md` still described limits as living in the profile.** They moved to the paper's `paper.yml` in 2.1.0, and the packager now rejects a `limits` key outright — so `research-synthesis-methods` was telling a reader to add three keys that would make the build exit 3, and `ejc` named a fourth.
- **Two example ORCID iDs resolved to living people.** They are the iDs used throughout ORCID's own API documentation, which is how they reached the test papers, where they were attributed to Charles Babbage and Grace Hopper. Both are replaced with iDs that fail ORCID's MOD 11-2 checksum and so can never be issued to anyone. The one that stays is Josiah Carberry's, ORCID's own fictional persona, which exists to be used this way.
- `CLAUDE.md` said three vendored filters carry local modifications, which `filters/README.md` had already been corrected to deny — three are reformatted, two carry behavioural changes.
- `tests/README.md` said every test paper has `figures/`, `tables/` and `checklists/`, three lines above the row explaining that `editorial` exists because it has none; and it explained the one-pixel-PNG trick without mentioning that the table fixtures are eleven-byte files reading `placeholder`.
- `crossref.yml`, the `Makefile` and the `uv` files were tracked and named in no listing. The packager example in `submission-rules/README.md` could not run as written. The driver's citation-style error named a path that is right for a paper and wrong for the engine's own harness. The example Zotero collection named an institution.
- `.claude/settings.local.json` is ignored by this repository rather than by one machine's global file.

## 3.0.0

The engine is its own repository. A paper pins it as a submodule rather than copying it, so a fix reaches papers already written.

- **The paper moved out.** `main.md`, `paper.yml`, `references.bib`, `figures/`, `tables/`, `checklists/` and the paper's Makefile now live in [paper-template](https://github.com/lorenzoFabbri/paper-template), which carries this repository at `engine/`. Starting a paper is `git clone --recurse-submodules` of that repository; the GitHub template route is gone.
- **A paper opts into a fix.** `git submodule update --remote engine` follows the `release` branch, which only ever points at a tagged release. A paper that never runs it stays reproducible at the commit its gitlink records. Nothing checks for updates and no build reaches the network.
- **The engine has a Makefile.** `make check` and `make check-regenerate` run from inside this repository, so a filter change and its regenerated goldens land in one commit again — which stopped being expressible once the harness lived across a repository boundary. `make lint` names its shell scripts rather than globbing them.
- **Its own `.gitignore`.** A superproject's ignore rules do not reach inside a submodule, so `__pycache__/` and `.ruff_cache/` — previously covered by the paper root's file — would have made the engine read as dirty in every paper.
- `LICENSE`: the engine's own code is MIT. The vendored filters' ISC and MIT notices and the CSL styles' CC BY-SA stay in `filters/README.md` and `styles/README.md`, and the credits that used to sit in a README `make init` overwrote now ship with the engine, inside every paper.
- Corrected the documentation that only made sense from the paper root: a packager example that reached out of the repository, paths written `engine/…` from inside `engine/`, a test directory renamed two versions ago, and a claim of local modifications to three vendored filters where two are listed.
- `.claude/settings.json` no longer allows a script deleted in 2.3.0.

## 2.3.0

Tests that check the output against the manuscript, rather than against a recording of themselves.

- **The suite now builds with the driver the Makefile uses.** The old harness assembled its own filter list, ignored `target:`, and ran neither citeproc nor `strip-metadata.lua` — it attested to a combination no build performed. That is how checklist anchoring came to have no coverage at all while its golden recorded the un-anchored heading as correct.
- **Four complete papers** replace five fixtures of 28 to 51 words: a cohort study at realistic scale, a systematic review, an editorial, and a deliberately hostile document. Between them they exercise maths, footnotes, lists, quotes, inline tables, locators, mixed citation groups, non-Latin text, unlabelled figures, and a div spanning the supplement boundary — none of which anything tested before.
- **`check-faithful.py` compares each built document against its source**: no prose lost, no unresolved reference, no source syntax surviving, every cited work in the reference list, gapless numbering, captions keeping their formatting, checklist anchors landing, nothing leaking into document properties, and a bundle that numbers figures the way the manuscript does.
- Every check was confirmed by reintroducing the bug it exists for. Two were strengthened when that showed they did not fail: the reference-list check was matching an author's surname anywhere in the document, including the byline, and the checklist check took its expectations from the same manuscript it was checking.
- `docx-extractable.sh` is absorbed and deleted; its assertions are checks with a wider reach.
- The harness compares the pandoc and pandoc-crossref versions against those recorded with the goldens, rather than printing them and hoping.

## 2.2.0

A second review round, verifying the 2.1.0 fixes and hunting what they missed. Four more silent corruptions, all reproduced before being fixed.

- **`make submit` crashed on any manuscript containing a list or a blockquote.** The measurement filter assumed every block held inlines. It now walks, so lists, quotes, tables and definition lists are counted, and a citation in a table cell is found.
- **A cross-reference grouped with a real citation deleted the citation.** `[@tbl:s1; @lovelace1843]` became "Table S1", losing the reference from the text and the bibliography. Prefixes and locators were dropped the same way. Anything not resolved here is now handed on untouched.
- **A div spanning the supplement boundary vanished from both documents.** The split walked bottom-up, so a heading inside a wrapper decided the fate of the wrapper. It now walks top-down and keeps a div when anything inside it is kept.
- **Tables were still packaged by filename sort**, so a supplementary table could ship as Table 1. They are numbered from the manuscript, like figures: `{#tbl:baseline}` names `tables/baseline.docx`, and a declared table with no file is an error.
- A missing citation style silently reformatted every reference in the manuscript. It is now an error.
- `make pdf` never checked for unresolved cross-references; only `make docx` did.
- Checklist classes must be written `checklist-strobe-2`. Matching by shape alone captured layout classes like `col-md-6` and could overwrite an identifier the pipeline resolves against.
- An unlabelled figure shifted the numbering of every figure after it. Only labelled figures are packaged, and the rest are reported.
- When Better BibTeX fails to answer, the error says so instead of blaming your citekeys.
- A test case with no recorded expectation, and an empty supplement, both used to pass.
- Corrected the documentation that had drifted: the vendored filters' upstreams and local changes, where limits live, what `engine/templates/` holds, and the requirement on PyYAML.

## 2.1.0

Fixes found by reviewing the template against what it claimed to do. Three of them corrupted output silently.

- **Captions keep what you wrote in them.** `crossref-preprocess.lua` rebuilt every table and supplementary figure caption from plain text, so italics, bold and maths were lost and a citation inside a caption was turned into literal `[@key]` brackets — visible in the manuscript and missing from the bibliography. Captions are now prepended to, never rebuilt.
- **Numbering reaches nested items.** The same filter walked only top-level blocks, so a table inside a styled div or a blockquote was never numbered and shipped as `¿tbl:label?`.
- **An unresolved cross-reference fails the build** instead of being reported in passing and shipped.
- **Figures are numbered by the manuscript, not by filename.** The packager sorted filenames, which made a supplementary figure `Figure1` whenever its name sorted first. Supplementary figures now package as `FigureS1`.
- **References are counted from the parsed document.** The regex counted cross-reference labels: the demo manuscript reported 9 references where it cites 3, which would false-fail against any journal with a low cap.
- **A manuscript with no authors builds** instead of crashing the author filter and producing an empty document.
- Co-author notes are annotated in every format. They were DOCX-only, so a note passed into the PDF — the review copy — as ordinary prose.
- Checklist anchors accept any standard. Four were hardcoded, so `{.consort-6a}` was silently ignored while a shipped profile required CONSORT.
- `short-title` is the PDF running head. It was written by `make init` and read by nothing.
- Journal profiles no longer carry word or reference limits; those live in `paper.yml` under `build.limits`, where the person submitting can see them. An unrecognised key in a profile is now an error.
- One golden test over the whole pipeline replaces eight per-filter ones, with fixtures for nested structure, rich captions and a paper with no supplement. An empty render fails rather than passing. Every defect above was invisible to the per-filter suite by construction.

## 2.0.0

The repository is a paper template rather than a build engine vendored into other repositories. Cloning it gives you a paper: `main.md`, `paper.yml`, and `make docx`.

- One configuration file. Title, authors, affiliations, ORCIDs, target journal, citation style and Zotero collection live in `paper.yml`. The build variables that used to be passed to `make` are gone.
- `make init` turns a clone into a paper and removes the template's own scaffolding.
- Build targets say what they produce: `docx`, `docx-live`, `pdf`, `bib`, `submit`, `check`, `lint`, `clean`.
- `make docx-live` builds the handoff document for revision in Word, with Zotero field codes instead of formatted citations, and supplies the document preferences the Word plugin needs.
- `make bib` refreshes `references.bib` from a Zotero collection over Better BibTeX's HTTP endpoint.
- `make submit` enforces the journal's word and reference limits before packaging, and warns when the journal profile has not been verified against the publisher's current instructions.
- 21 journal profiles, 17 of them verified against the publisher's own pages, each recording its source and the date it was read.
- Four CSL styles are committed, so no build fetches anything.
- `author-info-blocks.lua` renders ORCID iDs.
- `tests/docx-extractable.sh` checks that the built DOCX still contains the manuscript, catching a filter that drops a section or a split that keeps the wrong half.
- `make lint` runs shellcheck, ruff and yamllint through `uvx`.

## 1.0.0

Seven Lua filters, the pipeline driver, the golden-file harness and the submission packager.
