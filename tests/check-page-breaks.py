"""check-page-breaks.py: where tables, figures and equations break across pages.

No paper in the suite holds a table as tall as a page, so the document this
builds holds nothing else: tables of every height around a page's, each
starting low on a page, written in the manuscript and shown from tables/, in
the main text and in the supplement; a figure in panels, an image and an
equation each taller than a page. Where each word sits on the page is read
from the PDF, and the expectations are the page's own margins and the row
height of the table itself, so none of them comes from the theme.

Usage: check-page-breaks.py
Exit codes: 0 passed, 1 a failure, 2 the harness could not run.
"""

from __future__ import annotations

import html
import re
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib
from pathlib import Path
from typing import NamedTuple

ENGINE = Path(__file__).resolve().parent.parent

# A4 with the theme's 2.5 cm margins, in points.
BODY_TOP = 70.87
BODY_BOTTOM = 841.89 - 70.87
# pdftotext takes a word's box from its font's ascent and descent, which run
# a little past the line Typst sets.
SLACK = 3.0

NEW_PAGE = "```{=typst}\n#pagebreak()\n```"
PANELS = "abcd"
EQUATION_LINES = 60


class Word(NamedTuple):
    page: int
    top: float
    bottom: float


def table(name: str, rows: int) -> str:
    """A table of one-line rows, each opening with a word found nowhere else."""
    lines = [f"| {name}head | value |", "|---|---|"]
    lines += [f"| {name}row{n:02d} | {n} |" for n in range(1, rows + 1)]
    return "\n".join(lines)


def png(width: int, height: int) -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        crc = struct.pack(">I", zlib.crc32(kind + data))
        return struct.pack(">I", len(data)) + kind + data + crc

    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    pixels = zlib.compress((b"\0" + b"\x99" * width) * height)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", pixels)
        + chunk(b"IEND", b"")
    )


def filler(lines: int) -> str:
    return "\n\n".join(["Filler."] * lines)


# Each table's rows, by the name its words open with. Heights step by one row
# from well under a page to well over it, so some fall where the table fits
# alone and not with its caption.
WRITTEN = {f"written{n}x": n for n in (8, *range(32, 43), 80)}
PLACED = {f"placed{n}x": n for n in (8, *range(32, 43), 80)}
SUPP_WRITTEN = {"suppwritten8x": 8, "suppwritten80x": 80}
SUPP_PLACED = {"suppplaced8x": 8, "suppplaced80x": 80}
BARE = {"bare8x": 8, "bare80x": 80}
# Tables taller than a page, each starting lower on it than the one before, so
# that for some the caption alone would fit below it.
LOWER = range(15, 22)
LOW_WRITTEN = {f"lowwritten{n}x": 45 for n in LOWER}
LOW_PLACED = {f"lowplaced{n}x": 45 for n in LOWER}
HEADED = {"headedwrittenx": 8, "headedplacedx": 8}
CAPTIONED = (
    WRITTEN | PLACED | SUPP_WRITTEN | SUPP_PLACED | LOW_WRITTEN | LOW_PLACED | HEADED
)
TABLES = CAPTIONED | BARE


def written(name: str, rows: int) -> str:
    return f"{table(name, rows)}\n\n: The {name}caption. {{#tbl:{name}}}"


def placed(name: str) -> str:
    return f"::: {{#tbl:{name}}}\nThe {name}caption.\n:::"


def write_document(doc: Path) -> None:
    (doc / "tables").mkdir(parents=True)
    (doc / "figures").mkdir()
    for name, rows in CAPTIONED.items():
        if "placed" not in name:
            continue
        subprocess.run(
            ["pandoc", "--from", "markdown", "--output", doc / f"tables/{name}.docx"],
            input=table(name, rows),
            text=True,
            check=True,
        )
    (doc / "figures" / "panel.png").write_bytes(png(600, 500))
    (doc / "figures" / "tall.png").write_bytes(png(300, 1600))

    low = filler(14)
    main = [f"{low}\n\n{written(n, r)}" for n, r in WRITTEN.items()]
    main += [f"{low}\n\n{placed(n)}" for n in PLACED]
    main += [f"{low}\n\n{table(n, r)}" for n, r in BARE.items()]
    for n in LOWER:
        main.append(f"{filler(n)}\n\n{written(f'lowwritten{n}x', 45)}")
        main.append(f"{filler(n)}\n\n{placed(f'lowplaced{n}x')}")
    # Room for the heading and the caption, and not for the table.
    main += [
        f"{filler(17)}\n\n## Headedwrittenx\n\n{written('headedwrittenx', 8)}",
        f"{filler(17)}\n\n## Headedplacedx\n\n{placed('headedplacedx')}",
    ]
    panels = "\n\n".join(
        f"![One panel.](figures/panel.png){{#fig:panel{p}}}" for p in PANELS
    )
    main.append(f"::: {{#fig:panels}}\n{panels}\n\nThe panelscaption.\n:::")
    main.append("![The tallcaption.](figures/tall.png){#fig:tall}")
    lines = " \\\\\n".join(
        f"\\text{{equation{n:02d}}} &= {n}" for n in range(1, EQUATION_LINES + 1)
    )
    main.append(f"$$\\begin{{aligned}}\n{lines}\n\\end{{aligned}}$$")
    supplement = [f"{low}\n\n{written(n, r)}" for n, r in SUPP_WRITTEN.items()]
    supplement += [f"{low}\n\n{placed(n)}" for n in SUPP_PLACED]

    between = f"\n\n{NEW_PAGE}\n\n"
    (doc / "main.md").write_text(
        f"# Methods\n\n{between.join(main)}{between}"
        f"# Supplementary Material {{#sec:supp}}\n\n{between.join(supplement)}\n"
    )
    (doc / "paper.yml").write_text(
        'title: "Page breaks"\nbuild:\n  line-spacing: "1.5"\n  line-numbers: false\n'
    )
    (doc / "references.bib").write_text("")


def words_of(pdf: Path) -> dict[str, list[Word]]:
    out = subprocess.run(
        ["pdftotext", "-bbox", pdf, "-"], capture_output=True, text=True, check=True
    ).stdout
    found: dict[str, list[Word]] = {}
    for number, page in enumerate(out.split("<page ")[1:], start=1):
        for top, bottom, text in re.findall(
            r'<word [^>]*yMin="([\d.-]+)"[^>]*yMax="([\d.-]+)">([^<]*)</word>', page
        ):
            found.setdefault(html.unescape(text).rstrip("."), []).append(
                Word(number, float(top), float(bottom))
            )
    return found


def inside(word: Word) -> bool:
    return word.top >= BODY_TOP - SLACK and word.bottom <= BODY_BOTTOM + SLACK


def check_legible(words: dict[str, list[Word]], names: list[str]) -> list[str]:
    """Each word is printed once, inside the margins, below the one before it."""
    problems = []
    previous: Word | None = None
    for name in names:
        at = words.get(name, [])
        if len(at) != 1:
            problems.append(f"{name} is printed {len(at)} times")
            continue
        here = at[0]
        if not inside(here):
            problems.append(f"{name} is outside the margins of page {here.page}")
        if previous and (
            here.page < previous.page
            or (here.page == previous.page and here.top < previous.bottom - SLACK)
        ):
            problems.append(f"{name} is printed over the line before it")
        previous = here
    return problems


def check_table(words: dict[str, list[Word]], name: str, rows: int) -> list[str]:
    labels = [f"{name}row{n:02d}" for n in range(1, rows + 1)]
    problems = check_legible(words, labels)
    if problems:
        return problems
    at = [words[label][0] for label in labels]
    pages = {word.page for word in at}
    headers = words.get(f"{name}head", [])
    if {word.page for word in headers} != pages or len(headers) != len(pages):
        problems.append(
            f"{name} has rows on pages {sorted(pages)} and its header on "
            f"{sorted(word.page for word in headers)}"
        )
        return problems
    first = min(headers)
    if name in CAPTIONED:
        captions = words.get(f"{name}caption", [])
        if len(captions) != 1 or captions[0].page != at[0].page:
            problems.append(
                f"{name}'s first row is on page {at[0].page} and its caption on "
                f"{[word.page for word in captions]}"
            )
            return problems
        first = captions[0]
    # Every row is one line, so the table's height follows from one row's.
    row = at[0].top - headers[0].top
    height = at[0].top - first.top + rows * row
    if height < BODY_BOTTOM - BODY_TOP and len(pages) > 1:
        problems.append(
            f"{name} is {height:.0f}pt high, fits on a page, and is split over "
            f"{sorted(pages)}"
        )
    return problems


def check_pdf(pdf: Path) -> list[str]:
    words = words_of(pdf)
    problems = []
    for name, rows in TABLES.items():
        problems += check_table(words, name, rows)
    # The heights must reach both sides of a page, or the check of where a
    # table stops fitting would pass without meeting one.
    for group in (WRITTEN, PLACED):
        spans = [
            len({w.page for n in range(1, r + 1) for w in words[f"{t}row{n:02d}"]})
            for t, r in group.items()
            if all(f"{t}row{n:02d}" in words for n in range(1, r + 1))
        ]
        if spans and not (spans[1] == 1 and spans[-2] > 1):
            problems.append(f"tables of {[*group.values()]} rows span {spans} pages")
    for name in HEADED:
        heading = words.get(name.capitalize(), [])
        caption = words.get(f"{name}caption", [])
        if [w.page for w in heading] != [w.page for w in caption]:
            problems.append(f"{name}'s heading is not on the page of its table")
    problems += check_legible(words, [*PANELS, "panelscaption"])
    problems += check_legible(words, ["tallcaption"])
    problems += check_legible(
        words, [f"equation{n:02d}" for n in range(1, EQUATION_LINES + 1)]
    )
    return problems


def check_docx(docx: Path, tables: dict[str, int]) -> list[str]:
    """Word repeats a header row marked as one, and breaks between and in rows."""
    with zipfile.ZipFile(docx) as archive:
        xml = archive.read("word/document.xml").decode()
        styles = archive.read("word/styles.xml").decode()
    problems = []
    for name, rows in tables.items():
        held = [
            t for t in re.findall(r"<w:tbl>.*?</w:tbl>", xml, re.DOTALL) if name in t
        ]
        if len(held) != 1:
            problems.append(f"{docx.name} holds {name} {len(held)} times")
            continue
        row = re.findall(r"<w:tr[ >].*?</w:tr>", held[0], re.DOTALL)
        if len(row) != rows + 1:
            problems.append(f"{docx.name}: {name} has {len(row)} rows, not {rows + 1}")
        if ["w:tblHeader" in r for r in row] != [True] + [False] * (len(row) - 1):
            problems.append(f"{docx.name}: {name}'s header row does not repeat")
        if "w:cantSplit" in held[0]:
            problems.append(f"{docx.name}: {name} has a row Word may not break")
        before = re.findall(r"<w:p[ >].*?</w:p>", xml[: xml.index(held[0])], re.DOTALL)
        if name in CAPTIONED and not (
            f"{name}caption" in before[-1] and '"TableCaption"' in before[-1]
        ):
            problems.append(f"{docx.name}: {name} does not follow its caption")
    style = re.search(r'<w:style [^>]*"TableCaption".*?</w:style>', styles, re.DOTALL)
    if not style or "<w:keepNext" not in style.group():
        problems.append(f"{docx.name}: a table's caption may part from its table")
    return problems


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="engine-breaks.") as tmp:
        doc = Path(tmp).resolve() / "document"
        write_document(doc)
        built = subprocess.run(
            ["make", "--no-print-directory", "-C", doc, "-f", ENGINE / "document.mk"]
            + [f"ENGINE={ENGINE}", "docx", "pdf"],
            capture_output=True,
            text=True,
            check=False,
        )
        if built.returncode != 0:
            print("[breaks] the document did not build", file=sys.stderr)
            print(built.stdout + built.stderr, file=sys.stderr)
            sys.exit(1)
        problems = check_pdf(doc / "build/main.pdf")
        supplement = SUPP_WRITTEN | SUPP_PLACED
        main_tables = {n: r for n, r in TABLES.items() if n not in supplement}
        problems += check_docx(doc / "build/main.docx", main_tables)
        problems += check_docx(doc / "build/supplement.docx", supplement)
    for problem in problems:
        print(f"[breaks] FAIL {problem}")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
