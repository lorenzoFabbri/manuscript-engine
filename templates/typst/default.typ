// Manuscript theme for journal submission: double-spaced, line-numbered,
// wide margins. These are the formatting conditions most journals ask for at
// first submission so that reviewers can annotate by line.
//
// A pandoc Typst template: pandoc reads dollar-delimited names as template
// variables before Typst ever sees the file, so Typst math must be escaped by
// doubling its delimiter.

// The running head is the short title, which is what journals ask for and what
// a reviewer reads at the top of every page.
#set page(
  paper: "a4",
  margin: (x: 2.5cm, y: 2.5cm),
  numbering: "1",
$if(short-title)$
  header: context {
    if counter(page).get().first() > 1 [
      #set text(size: 9pt)
      $short-title$
    ]
  },
$endif$
)

// Three families because no one of them is on every platform: Times New Roman
// on macOS and Windows, Liberation Serif on Linux (metrically identical to it),
// and New Computer Modern, which ships with Typst, as the floor. Typst warns
// about whichever of the three the current machine lacks, so one warning per
// build is expected; shortening the list to silence it would drop the correct
// font on some other platform.
#set text(
  font: ("Times New Roman", "Liberation Serif", "New Computer Modern"),
  size: 12pt,
  lang: "$if(lang)$$lang$$else$en$endif$",
)

#set par(justify: false, leading: 1.5em, spacing: 1.5em, first-line-indent: 0pt)
#set par.line(numbering: "1")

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

$for(header-includes)$
$header-includes$
$endfor$

$if(toc)$
#outline(title: auto, depth: $toc-depth$)
$endif$

// Citations and the reference list are rendered by citeproc into the body, at
// the div marked `#refs` in main.md.
$body$
