# templates/

Output templates: the Word style map and the Typst theme.

## reference-doc.docx

Pandoc's `--reference-doc` decides which Word styles the DOCX writer applies — how Heading 1 looks, what "Abstract" means, where captions sit. The build resolves it in this order:

1. `reference-doc.docx` beside `paper.yml`, for a journal-specific style map. In a study repository each document folder has its own `paper.yml`, so the protocol can carry a funder's or a regulator's template while the manuscript carries a journal's.
2. `templates/reference-doc.docx` in the engine, if you want one shared across papers. Commit it to the engine repository and release it, then move each paper's pin; a file added inside a paper's `engine/` checkout is not recorded by the pin. A reference-doc for one paper goes beside its `paper.yml`.
3. Pandoc's built-in styles.

No reference-doc is committed, so a fresh clone builds on pandoc's defaults. A reference-doc is for when a journal supplies a template or you want the output to match house style.

To make one, start from pandoc's own and edit it in Word:

```sh
pandoc --print-default-data-file reference.docx > reference-doc.docx
```

Whichever reference-doc is in force, the DOCX is built against a copy of it, `build/reference-layout.docx`, holding the line numbers, line spacing and page numbers `paper.yml` asks for (`README.md`, under "Page layout"); the reference-doc itself is only read. The copy differs from it in four places, and in a fifth for a document with `toc: true`. Its section numbers every line, counting on through the document, or numbers none. Its section names a page size, A4, the size of the PDF, where the reference-doc names none, which would leave the page to the reader's Word, Letter in some places and A4 in others; and it numbers footnotes on through the document where the reference-doc, as pandoc's own does, numbers them afresh in each section, so a landscape section (`README.md`, under "Landscape pages") does not start them again at 1. Its line spacing is set in the default paragraph properties and in every style that sets a line height of its own, as pandoc's Title does, so every paragraph takes it. When no header or footer already prints the page number, a centred page number closes the default footer, which is added when there is none; with page numbers off, each header or footer paragraph that prints the page number is emptied, so "Page 3 of 9" goes whole and the rest of the footer stays. With `toc: true` in `paper.yml`, its settings ask Word to update the document's fields when it opens it: pandoc writes the table of contents as a field for Word to fill, which otherwise opens empty, so Word asks once on opening whether to update the fields, and Yes fills the contents.

The `::: {.style-abstract}` divs in `main.md` map onto the paragraph styles in whichever reference-doc is in force, so a style map can restyle a whole section without touching the source.

A figure's caption takes the "Image Caption" style and a table placeholder's the "Table Caption" style. Both are based on "Caption", which is italic in pandoc's built-in styles, so the two look alike, and a reference-doc that changes "Caption" changes both. Under the built-in styles, emphasis an author writes inside a caption is set in the same italic as the rest of it; a reference-doc whose "Caption" is upright shows it again.

## typst/

`typst/default.typ` is the theme for `make pdf`. It is a pandoc template, so pandoc reads dollar-delimited names in it as variables before Typst sees the file, and Typst maths has to be escaped by doubling its delimiter.

The default is shaped for review rather than for print: A4, 12pt Libertinus Serif, double-spaced, numbered lines, wide margins. Libertinus Serif ships inside Typst, so a paper's PDF is set in the same font on every machine. A symbol it lacks, such as the correspondence mark ✉, comes from DejaVu Sans Mono, which ships inside Typst as well, rather than from a system font, which on macOS is the colour emoji font. These are the conditions most journals ask for at first submission, and they are what lets a reviewer say "line 214".

The line numbers, the spacing and the page numbers follow `paper.yml`'s layout settings, which the driver hands the theme as three template variables: `line-spacing`, always set, to `single`, `1.5` or `double`, and `line-numbers` and `page-numbers`, each set only when it is on. Double spacing is the theme's leading of 1.5em, single is Typst's own default of 0.65em, and 1.5 puts the distance from one line to the next halfway between the two. Paragraphs are not indented, so a paragraph is set apart from the next by one more line of the 12pt type, under every spacing, as pandoc's Word styles set paragraphs apart by space. A theme of your own should read the same three variables, or `paper.yml`'s settings will reach the DOCX alone.

The PDF's document metadata, which a PDF viewer shows as its title and author, holds the title from `paper.yml` and the authors' names without the byline's marks, joined as the byline joins them, "A and B" or "A, B, and C", as the DOCX's Title and Author properties do. The theme reads the names back from the byline as plain text, leaving out every superscript, because Typst takes an author only as text.

Figure and table numbering comes from pandoc-crossref, which writes the label into the caption, so the theme suppresses Typst's own figure numbering to avoid stating it twice.

A table, a figure or a displayed equation that fits on a page is kept whole, and one taller than a page breaks: a table between or within its rows, with its header row repeated on each page, a figure in panels between its panels, and an equation between its lines. A single image cannot break, so one too tall is made smaller until its caption fits under it. A table's caption stays with its first rows, for a table written in the manuscript and for a placeholder's alike. Typst by default breaks none of these, and prints what does not fit over the foot of the page or loses it below, so a theme that does not start from a copy of the default needs rules of its own for them.

An abstract given in `paper.yml` as `abstract:` is printed after the byline under the heading `abstract-title` names, as the DOCX prints it; without `abstract-title`, pandoc chooses the heading from `lang`, "Abstract" in English and "Résumé" in French. With `toc: true` the table of contents is titled with `toc-title`, or, without it, with Typst's own word for the document's language.

Select a theme in `paper.yml`:

```yaml
build:
  typst-theme: default
```

`typst-theme` is either the name of a theme the engine ships, the filename under `typst/` without the extension, or the path to a `.typ` file of the paper's own, from the folder `paper.yml` is in, as `build.csl` takes a style:

```yaml
build:
  typst-theme: themes/my-journal.typ   # or a name: default
```

A theme for one paper is kept beside its `paper.yml` and committed with the paper. Start from a copy of the engine's, `cp engine/templates/typst/default.typ themes/my-journal.typ`, so that it reads the three layout variables and prints the title, the byline, the abstract and the body as the default does. A theme meant for every paper goes in the engine repository as `typst/<name>.typ`, released and reached by moving each paper's pin; a theme added inside a paper's `engine/` checkout is not recorded by the pin and is missing from every fresh clone.

A name the engine does not ship, a path to a file that is not there, or a value with a slash that does not end in `.typ` stops `make pdf` with exit 3 before it builds, naming what `typst-theme` gave and the themes the engine ships, rather than falling back to pandoc's own template.
