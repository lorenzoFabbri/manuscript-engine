"""check-landscape.py: what a .landscape div sets on pages turned on their side.

The document this builds holds three landscape divs: one in the main text
around a table written in the manuscript and a grid table with a list in a
cell, one inside a div of a Word style around a table read from tables/,
and one that ends the supplement around a table taller than a page. Every word
inside a landscape div starts with "inside" and every word of prose outside
one with "outside", so where each word lands says whether the pages turned
are exactly the ones marked. The DOCX pair is read section by section, the
PDF page by page with pdfinfo and pdftotext, and every expectation comes
from the document written here or from the built file itself.

Usage: check-landscape.py
Exit codes: 0 passed, 1 a failure, 2 the harness could not run.
"""

from __future__ import annotations

import html
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from typing import NamedTuple

ENGINE = Path(__file__).resolve().parent.parent

# The theme's 2.5 cm margins, in points.
MARGIN = 70.87
# pdftotext takes a word's box from its font's ascent and descent, which run
# a little past the line Typst sets.
SLACK = 3.0
LONG_ROWS = 40
HEAD = "Runninghead"

# The words of each landscape div, in the order the divs are written, and
# the half each is in.
DIVS = {
    "insideone": "main",
    "insideplaced": "main",
    "insidelong": "supplement",
}


def long_table() -> str:
    lines = ["| insidelonghead | A | B | C | D | E |", "|---|---|---|---|---|---|"]
    lines += [
        f"| insidelong{n:02d} | {n} | {n} | {n} | {n} | {n} |"
        for n in range(1, LONG_ROWS + 1)
    ]
    return "\n".join(lines)


def grid_table() -> str:
    """A grid table whose second cell opens with a list, its first item long
    enough to wrap in the .typ."""
    left = ["insideonegridrow", "", "", ""]
    right = [
        "- insideonegridstart insideonewraps",
        "  insideoneover insideonelines insideonegridend",
        "- insideonegridsecond",
        "",
    ]
    a, b = 20, 50
    rule = f"+{'-' * a}+{'-' * b}+"
    out = [
        rule,
        f"| {'insideonegridhead':<{a - 2}} | {'insideonegridnotes':<{b - 2}} |",
    ]
    out.append(f"+{'=' * a}+{'=' * b}+")
    out += [f"| {x:<{a - 2}} | {y:<{b - 2}} |" for x, y in zip(left, right)]
    out.append(rule)
    return "\n".join(out)


WIDE_HEAD = " | ".join(f"insideonewidehead{n}" for n in range(1, 9))
WIDE_ROW = " | ".join(f"insideonewidecell{n}" for n in range(1, 9))

MAIN = f"""# Outsideintro

Outsideone outsidebefore. See @tbl:wide, @tbl:grid, @tbl:placed and @tbl:long.

::: {{.landscape}}
Insideone insideoneprose.

| {WIDE_HEAD} |
|---|---|---|---|---|---|---|---|
| {WIDE_ROW} |

: The insideonewidecaption. {{#tbl:wide}}

{grid_table()}

: The insideonegridcaption. {{#tbl:grid}}
:::

Outsidetwo outsideafter.

::: {{.style-body-text}}
Outsidethree outsidewrapped.

::: {{.landscape}}
::: {{#tbl:placed}}
The insideplacedcaption.
:::
:::

Outsidefour outsidewrapped.
:::

# Outsidesupplement {{#sec:supp}}

Outsidefive outsidesupplementbefore.

::: {{.landscape}}
{long_table()}

: The insidelongcaption. {{#tbl:long}}
:::
"""


def write_document(doc: Path) -> None:
    (doc / "tables").mkdir(parents=True)
    subprocess.run(
        ["pandoc", "--from", "markdown", "--output", doc / "tables/placed.docx"],
        input="| insideplacedhead | B |\n|---|---|\n| insideplacedcell | 1 |\n",
        text=True,
        check=True,
    )
    (doc / "main.md").write_text(MAIN)
    (doc / "paper.yml").write_text(
        f'title: "Landscape pages"\nshort-title: "{HEAD}"\n'
        "build:\n  line-spacing: single\n"
    )
    (doc / "references.bib").write_text("")


def marked(text: str) -> list[str]:
    return [
        w.lower() for w in re.findall(r"\b(?:inside|outside)\w*", text, re.IGNORECASE)
    ]


# The DOCX ------------------------------------------------------------------


class Section(NamedTuple):
    words: list[str]
    sectpr: str
    text: str


def sections(docx: Path) -> tuple[list[Section], str]:
    """The document's sections in order, each with its words and properties."""
    with zipfile.ZipFile(docx) as archive:
        xml = archive.read("word/document.xml").decode()
    body = xml[xml.index("<w:body>") : xml.rindex("</w:body>")]
    out, start = [], 0
    ends = re.finditer(
        r"<w:p\b(?:(?!</w:p>).)*?<w:sectPr\b.*?</w:sectPr>.*?</w:p>", body, re.DOTALL
    )
    for m in ends:
        sectpr = re.search(r"<w:sectPr\b.*?</w:sectPr>", m.group(), re.DOTALL)
        text = text_of(body[start : m.end()])
        out.append(Section(marked(text), sectpr.group() if sectpr else "", text))
        start = m.end()
    final = re.findall(r"<w:sectPr\b.*?</w:sectPr>", body[start:], re.DOTALL)
    text = text_of(body[start:])
    out.append(Section(marked(text), final[-1] if final else "", text))
    return out, xml


def text_of(xml: str) -> str:
    return " ".join(
        html.unescape(t) for t in re.findall(r"<w:t(?: [^>]*)?>([^<]*)</w:t>", xml)
    )


def attributes(element: str) -> tuple[tuple[str, str], ...]:
    return tuple(sorted(re.findall(r'([\w:]+)="([^"]*)"', element)))


def references(sectpr: str) -> list[tuple[tuple[str, str], ...]]:
    """The header and footer parts a section points at, with their types."""
    found = re.findall(r"<w:(?:header|footer)Reference\b[^>]*>", sectpr)
    return sorted(attributes(re.sub(r'\s+xmlns:\w+="[^"]*"', "", e)) for e in found)


def margins_of(sectpr: str) -> list[tuple[tuple[str, str], ...]]:
    return [attributes(e) for e in re.findall(r"<w:pgMar\b[^>]*>", sectpr)]


def size_of(sectpr: str) -> tuple[int, int] | None:
    m = re.search(r'<w:pgSz\b[^>]*w:w="(\d+)"[^>]*w:h="(\d+)"', sectpr)
    return (int(m.group(1)), int(m.group(2))) if m else None


def check_docx(docx: Path, half: str) -> list[str]:
    name = docx.name
    found, xml = sections(docx)
    problems = []
    turned = [s for s in found if 'w:orient="landscape"' in s.sectpr]
    upright = [s for s in found if 'w:orient="landscape"' not in s.sectpr]
    wanted = [div for div, h in DIVS.items() if h == half]
    if len(turned) != len(wanted):
        problems.append(
            f"{name} has {len(turned)} landscape sections, not {len(wanted)}"
        )
    for section, div in zip(turned, wanted):
        others = sorted({w for w in section.words if not w.startswith(div)})
        if others:
            problems.append(
                f"{name}: the landscape section for {div} also holds {others}"
            )
        if not section.words:
            problems.append(f"{name}: the landscape section for {div} is empty")
    for section in upright:
        inside = sorted({w for w in section.words if w.startswith("inside")})
        if inside:
            problems.append(f"{name}: a portrait section holds {inside}")
    for div in wanted:
        if not any(w.startswith(div) for s in turned for w in s.words):
            problems.append(f"{name}: {div} is not in a landscape section")

    # The document opens on a portrait page.
    portrait = size_of(found[0].sectpr)
    if portrait is None or portrait[0] > portrait[1]:
        problems.append(f"{name}: the first section's page is {portrait}, not portrait")
    for n, section in enumerate(found):
        if not section.text.strip():
            problems.append(f"{name}: section {n + 1} holds nothing, a blank page")
    for section in turned:
        if portrait and size_of(section.sectpr) != (portrait[1], portrait[0]):
            problems.append(
                f"{name}: a landscape page is {size_of(section.sectpr)}, not {portrait} turned"
            )
    for section in upright:
        if size_of(section.sectpr) != portrait:
            problems.append(f"{name}: a portrait section's page is not the document's")

    footers = references(found[0].sectpr)
    margins = margins_of(found[0].sectpr)
    for n, section in enumerate(found[1:], start=1):
        if references(section.sectpr) != footers:
            problems.append(f"{name}: section {n + 1} has other footers than the first")
        if margins_of(section.sectpr) != margins:
            problems.append(f"{name}: section {n + 1} has other margins than the first")
        if n > 0 and ("<w:titlePg" in section.sectpr or "w:start=" in section.sectpr):
            problems.append(
                f"{name}: section {n + 1} starts its page numbers or header anew"
            )
    if not footers:
        problems.append(f"{name}: the document has no footer, so no page number")
    if 'w:val="eachSect"' in xml:
        problems.append(f"{name}: footnotes are numbered afresh in each section")

    text = text_of(xml)
    captions = (
        [
            ("Table 1.", "insideonewidecaption"),
            ("Table 2.", "insideonegridcaption"),
            ("Table 3.", "insideplacedcaption"),
        ]
        if half == "main"
        else [("Table S1.", "insidelongcaption")]
    )
    for label, word in captions:
        if not re.search(re.escape(label) + r"\s*The " + word, text):
            problems.append(f"{name}: {word} is not captioned {label}")
    if half == "main" and not re.search(
        r"See Table 1, Table 2, Table 3 and Table S1\b", text
    ):
        problems.append(
            f"{name}: the cross-references do not read Table 1, 2, 3 and S1"
        )
    if half == "supplement":
        rows = [w for w in marked(text) if re.fullmatch(r"insidelong\d\d", w)]
        if rows != [f"insidelong{n:02d}" for n in range(1, LONG_ROWS + 1)]:
            problems.append(f"{name}: the long table's rows are not all there in order")
    return problems


# The PDF -------------------------------------------------------------------


class Word(NamedTuple):
    page: int
    text: str
    top: float
    bottom: float


def pages_of(pdf: Path) -> list[tuple[float, float]]:
    info = subprocess.run(
        ["pdfinfo", "-f", "1", "-l", "999", pdf],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return [
        (float(w), float(h))
        for w, h in re.findall(r"Page\s+\d+ size:\s+([\d.]+) x ([\d.]+)", info)
    ]


def words_of(pdf: Path) -> list[Word]:
    out = subprocess.run(
        ["pdftotext", "-bbox", pdf, "-"], capture_output=True, text=True, check=True
    ).stdout
    found = []
    for number, page in enumerate(out.split("<page ")[1:], start=1):
        for top, bottom, text in re.findall(
            r'<word [^>]*yMin="([\d.-]+)"[^>]*yMax="([\d.-]+)">([^<]*)</word>', page
        ):
            found.append(
                Word(
                    number, html.unescape(text).rstrip(".,"), float(top), float(bottom)
                )
            )
    return found


def check_pdf(pdf: Path) -> list[str]:
    pages = pages_of(pdf)
    words = words_of(pdf)
    problems = []
    if not pages:
        return ["main.pdf: pdfinfo gave no page sizes"]
    turned = {n for n, (w, h) in enumerate(pages, start=1) if w > h}
    if not turned:
        problems.append("main.pdf has no landscape page")
    for word in words:
        low = word.text.lower()
        if low.startswith("inside") and word.page not in turned:
            problems.append(f"main.pdf: {word.text} is on portrait page {word.page}")
        if low.startswith("outside") and word.page in turned:
            problems.append(f"main.pdf: {word.text} is on landscape page {word.page}")
    # Each div starts a run of landscape pages of its own.
    for div in DIVS:
        on = sorted({w.page for w in words if w.text.lower().startswith(div)})
        if not on:
            problems.append(f"main.pdf: {div} is missing")
            continue
        if on != list(range(on[0], on[-1] + 1)):
            problems.append(f"main.pdf: {div} is on pages {on}, which do not run on")

    # The long table runs over landscape pages, each row once, within the
    # page's margins, its header row repeated.
    rows = [w for w in words if re.fullmatch(r"insidelong\d\d", w.text)]
    if [w.text for w in rows] != [
        f"insidelong{n:02d}" for n in range(1, LONG_ROWS + 1)
    ]:
        problems.append(
            "main.pdf: the long table's rows are not each there once, in order"
        )
    spread = sorted({w.page for w in rows})
    if len(spread) < 2:
        problems.append(
            f"main.pdf: the long table is on pages {spread}, not broken across pages"
        )
    for w in rows:
        height = pages[w.page - 1][1]
        if w.bottom > height - MARGIN + SLACK:
            problems.append(f"main.pdf: {w.text} runs into the foot of page {w.page}")
    heads = {w.page for w in words if w.text == "insidelonghead"}
    if heads != set(spread):
        problems.append(
            "main.pdf: the long table's header row is not repeated on each page"
        )

    # The list that opens a grid cell is printed whole, its wrapped line
    # included, on the page with its table.
    grid = [
        "insideonegridstart",
        "insideonewraps",
        "insideoneover",
        "insideonelines",
        "insideonegridend",
        "insideonegridsecond",
    ]
    seen = [w.text for w in words if w.text in grid]
    if seen != grid:
        problems.append(f"main.pdf: the list in the grid cell reads {seen}")

    # Page numbers and the running head go on over every page, turned or not.
    for n, (_, height) in enumerate(pages, start=1):
        foot = [w.text for w in words if w.page == n and w.top > height - MARGIN]
        if str(n) not in foot:
            problems.append(
                f"main.pdf: page {n} is not numbered {n} (its foot reads {foot})"
            )
        head = [w.text for w in words if w.page == n and w.bottom < MARGIN]
        if n > 1 and HEAD not in head:
            problems.append(f"main.pdf: page {n} has no running head")

    for label, word in [
        ("1", "insideonewidecaption"),
        ("2", "insideonegridcaption"),
        ("3", "insideplacedcaption"),
        ("S1", "insidelongcaption"),
    ]:
        at = [i for i, w in enumerate(words) if w.text == word]
        if not at or [w.text for w in words[at[0] - 3 : at[0] - 1]] != ["Table", label]:
            problems.append(f"main.pdf: {word} is not captioned Table {label}")
    return problems


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="engine-landscape.") as tmp:
        doc = Path(tmp).resolve() / "document"
        try:
            write_document(doc)
        except (OSError, subprocess.CalledProcessError) as err:
            print(f"[landscape] cannot write the document: {err}", file=sys.stderr)
            sys.exit(2)
        built = subprocess.run(
            ["make", "--no-print-directory", "-C", doc, "-f", ENGINE / "document.mk"]
            + [f"ENGINE={ENGINE}", "docx", "pdf"],
            capture_output=True,
            text=True,
            check=False,
        )
        if built.returncode != 0:
            print("[landscape] the document did not build", file=sys.stderr)
            print(built.stdout + built.stderr, file=sys.stderr)
            sys.exit(1)
        problems = check_docx(doc / "build/main.docx", "main")
        problems += check_docx(doc / "build/supplement.docx", "supplement")
        problems += check_pdf(doc / "build/main.pdf")
    for problem in problems:
        print(f"[landscape] FAIL {problem}")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
