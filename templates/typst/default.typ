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

// A table, a figure or a displayed equation that fits on a page is kept
// whole, moving to the next page when it starts too low on this one. Typst
// never breaks one, and what a page cannot hold is printed over the foot of
// the page or lost below it, so one taller than a page breaks across pages.
// A table's header row is repeated on each, which is Typst's own default.
//
// The breakable setting is a show-set rule over every figure, and one that
// fits is wrapped in an unbreakable block, because Typst settles a figure's
// own block before a show function could set it by the figure's height.
#let whole-if-it-fits(it, above: 0pt) = layout(page => {
  let fits = above + measure(width: page.width, it).height <= page.height
  if fits { block(breakable: false, it) } else { it }
})
#show figure: set block(breakable: true)
#show math.equation.where(block: true): set block(breakable: true)
#show math.equation.where(block: true): whole-if-it-fits

// A single image cannot break, and Typst scales it to the page's height
// without leaving room for its caption, so one too tall gives up the height
// the caption takes. A figure in panels breaks between its panels.
#show figure.where(kind: image): it => layout(page => {
  let excess = measure(width: page.width, it).height - page.height
  if it.body.func() != image or excess <= 0pt { return whole-if-it-fits(it) }
  set image(
    height: measure(width: page.width, it.body).height - excess,
    fit: "contain",
  )
  block(breakable: false, it)
})

// A table's caption stays on the page its first rows are on. A table written
// in the manuscript carries its caption. A placeholder's caption is a block
// of its own, labelled tbl:, before a table without one, so its height is
// handed on for the table to count when it asks whether the two fit on a
// page.
#let placeholder-caption = state("placeholder-caption", 0pt)
#show figure.where(kind: table): it => {
  show figure.caption: caption => block(sticky: true, caption.body)
  context whole-if-it-fits(
    it,
    above: if it.caption == none { placeholder-caption.get() } else { 0pt },
  )
  placeholder-caption.update(0pt)
}
#show block: it => {
  let label = it.at("label", default: none)
  if it.sticky or label == none or not str(label).starts-with("tbl:") { return it }
  block(sticky: true, layout(page => {
    let height = measure(width: page.width, it).height
    placeholder-caption.update(height + par.spacing.to-absolute())
    it
  }))
}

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
