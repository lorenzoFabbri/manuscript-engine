// Manuscript theme for journal submission: double-spaced, line-numbered,
// wide margins. These are the formatting conditions most journals ask for at
// first submission so that reviewers can annotate by line.
//
// The driver sets three variables from build: in paper.yml: line-spacing,
// which is always set, and line-numbers and page-numbers, each set only when
// it is on.
//
// A pandoc Typst template: pandoc reads dollar-delimited names as template
// variables before Typst ever sees the file, so Typst math must be escaped by
// doubling its delimiter.

// The PDF's own metadata, which a viewer shows as the document's title and
// author, as Word shows the DOCX's: the title, and the authors' names
// without the byline's marks. Typst takes a title as content, but an author
// only as text, so the byline is read back as plain text with every
// superscript left out.
#let plain-text(it) = {
  if type(it) == str { it }
  else if it.func() == super { "" }
  else if it.func() == smartquote { if it.double { "\"" } else { "'" } }
  else if it.has("text") { plain-text(it.text) }
  else if it.has("children") { it.children.map(plain-text).join("") }
  else if it.has("body") { plain-text(it.body) }
  else if it == [ ] { " " }
  else { "" }
}
#set document(
$if(title)$
  title: [$title$],
$endif$
$if(author)$
  author: plain-text([$author$]).trim(),
$endif$
)

// The running head is the short title, which is what journals ask for and what
// a reviewer reads at the top of every page.
#set page(
  paper: "a4",
  margin: (x: 2.5cm, y: 2.5cm),
  numbering: $if(page-numbers)$"1"$else$none$endif$,
$if(short-title)$
  header: context {
    if counter(page).get().first() > 1 [
      #set text(size: 9pt)
      $short-title$
    ]
  },
$endif$
)

// Libertinus Serif ships inside Typst, so every machine sets the PDF in the
// same font. A system font is on some platforms and not others, and Typst
// warns about each family the machine lacks. DejaVu Sans Mono, which ships
// with Typst too, supplies the symbols Libertinus Serif lacks, such as the
// correspondence mark ✉; without it Typst takes them from a system font,
// which on macOS draws ✉ as a colour emoji.
#set text(
  font: ("Libertinus Serif", "DejaVu Sans Mono"),
  size: 12pt,
  lang: "$if(lang)$$lang$$else$en$endif$",
)

// Double spacing is the leading this theme has always set. Single is Typst's
// own default leading, and 1.5 puts the distance from one line to the next
// halfway between the two. A paragraph is set apart from the next by one
// more line of the type, since without an indent nothing else shows where
// one ends; pandoc's Word styles separate paragraphs by space too.
#let leading = (single: 0.65em, "1.5": 1.08em, double: 1.5em).at("$if(line-spacing)$$line-spacing$$else$double$endif$")
#set par(justify: false, leading: leading, spacing: leading + 1em, first-line-indent: 0pt)
$if(line-numbers)$
#set par.line(numbering: "1")
$endif$

#set heading(numbering: none)
#show heading: it => block(above: 1.8em, below: 0.9em)[
  #set text(weight: "bold", size: 12pt)
  #it.body
]

#show figure.where(kind: table): set figure.caption(position: top)
#show figure.where(kind: image): set figure.caption(position: bottom)
#set figure(gap: 0.8em)
#set table(inset: 6pt, stroke: 0.5pt)

// pandoc-crossref writes the label and number into the caption text, and is
// also what numbers supplementary items S1, S2, …. Typst's own figure
// numbering would restate it, so the caption is emitted verbatim.
#set figure(numbering: none)
#show figure.caption: it => it.body

$if(title)$
#align(center)[
  #block(width: 90%)[
    #set text(size: 14pt, weight: "bold")
    #set par(leading: 0.9em)
    $title$
  ]
]
#v(0.6em)
$endif$

$if(author)$
#align(center)[
  #block(width: 90%)[
    #set text(size: 11pt)
    #set par(leading: 0.9em)
    $author$
  ]
]
#v(1.2em)
$endif$

// An abstract given in paper.yml rather than in main.md, under the heading
// abstract-title names; pandoc fills that in from lang when paper.yml does
// not, as the DOCX writer does for the same heading.
$if(abstract)$
#block(width: 100%)[
  #block(below: 0.9em)[#text(weight: "bold")[$abstract-title$]]
  $abstract$
]
#v(1.2em)
$endif$

$for(header-includes)$
$header-includes$
$endfor$

$if(toc)$
#outline(title: $if(toc-title)$[$toc-title$]$else$auto$endif$, depth: $toc-depth$)
$endif$

// Citations and the reference list are rendered by citeproc into the body, at
// the div marked `#refs` in main.md.
$body$
