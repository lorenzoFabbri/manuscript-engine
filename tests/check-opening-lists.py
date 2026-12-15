"""check-opening-lists.py: a list that opens a table cell, a footnote or a figure.

Pandoc writes a table cell's content, a footnote's and a figure's on the line
of the bracket that opens it, and indents a list's wrapped lines from the
start of that line rather than from the list's marker, so Typst can read a
wrapped line as a paragraph after the item. The document this builds holds
little but such lists: bullet, ordered, definition, nested and
multi-paragraph lists, each long enough to wrap,
opening a cell of a header row, a body row, a footer row, a row's one cell
spanning both columns and a table inside a cell, in a table written in the
manuscript and in one shown from tables/; a footnote that opens with a list;
a figure made of a list; and a list after a paragraph in a cell, which pandoc
already writes on a line of its own. The supplement repeats the written
table, the footnote and the figure.

Every item's text runs from a word ending in "start" to one ending in "end".
Each list item's content is read from the PDF build's .typ by Typst itself,
and the item that holds an item's first word must hold its last. Where a cell
opens with a list, its first word must also sit level with the word in the
cell beside it, so what the build puts before the list adds no space.

Usage: check-opening-lists.py
Exit codes: 0 passed, 1 a failure, 2 the harness could not run.
"""

from __future__ import annotations

import html
import json
import re
import subprocess
import sys
import tempfile
import textwrap
from pathlib import Path

ENGINE = Path(__file__).resolve().parent.parent

WORDS = "one two three four five six seven eight nine ten eleven twelve"
# pdftotext takes a word's box from its font, so two words set on one line
# share a top to well within this.
LEVEL = 1.0
# Typst reads each item's content back from the document as text.
SHOW_ITEMS = """\
#show list.item: it => { metadata(repr(it.body)); it }
#show enum.item: it => { metadata(repr(it.body)); it }
#show terms.item: it => { metadata(repr(it.description)); it }
"""


def text(tag: str) -> str:
    return f"{tag}start {WORDS} {tag}end"


def wrap(words: str, width: int, first: str, rest: str) -> list[str]:
    """Words over as many source lines as the width takes, under a marker."""
    lines = textwrap.wrap(words, width - len(first), break_long_words=False)
    return [first + lines[0]] + [rest + line for line in lines[1:]]


def bullet(tags: list[str], width: int) -> list[str]:
    return [line for tag in tags for line in wrap(text(tag), width, "- ", "  ")]


def ordered(tags: list[str], width: int) -> list[str]:
    return [line for tag in tags for line in wrap(text(tag), width, "1. ", "   ")]


def definition(tag: str, width: int) -> list[str]:
    return ["Term", *wrap(text(tag), width, ":   ", "    ")]


def nested(tag: str, width: int) -> list[str]:
    """An item holding a list, and an item whose first block is a list."""
    return [
        *wrap(text(tag), width, "- ", "  "),
        *wrap(text(f"{tag}child"), width, "  - ", "    "),
        *wrap(text(f"{tag}first"), width, "- - ", "    "),
    ]


def paragraphs(tag: str, width: int) -> list[str]:
    """An item of two paragraphs, its first word in one and its last in the other."""
    words = text(tag).split()
    return [
        *wrap(" ".join(words[:7]), width, "- ", "  "),
        "",
        *wrap(" ".join(words[7:]), width, "  ", "  "),
        *wrap(text(f"{tag}next"), width, "- ", "  "),
    ]


def grid(
    widths: list[int], rows: list[list[tuple[int, list[str]]]], foot: int = 0
) -> str:
    """A grid table whose first row is its header and last `foot` rows its
    footer; a cell is (columns, lines)."""

    def rule(char: str) -> str:
        return "+" + "+".join(char * (w + 2) for w in widths) + "+"

    out = [rule("-")]
    for number, row in enumerate(rows):
        height = max(len(lines) for _, lines in row)
        for n in range(height):
            cells, column = [], 0
            for span, lines in row:
                width = sum(widths[column : column + span]) + 3 * (span - 1)
                line = lines[n] if n < len(lines) else ""
                if len(line) > width:
                    raise ValueError(f"{line!r} is wider than its cell")
                cells.append(f" {line.ljust(width)} ")
                column += span
            out.append("|" + "|".join(cells) + "|")
        # A rule of = closes the header, and opens and closes the footer.
        footer = foot > 0 and number >= len(rows) - foot - 1
        out.append(rule("=" if number == 0 or footer else "-"))
    return "\n".join(out)


def lists_table(p: str) -> str:
    """Each list opening a cell, beside a label word, prefixed p."""
    w = 52
    rows = [
        [(1, ordered([f"{p}hord"], 22)), (1, bullet([f"{p}hbul"], w))],
        [(1, [f"{p}labelbul"]), (1, bullet([f"{p}bul", f"{p}bultwo"], w))],
        [(1, [f"{p}labelord"]), (1, ordered([f"{p}ord", f"{p}ordtwo"], w))],
        [(1, [f"{p}labeldef"]), (1, definition(f"{p}def", w))],
        [(1, [f"{p}labelnest"]), (1, nested(f"{p}nest", w))],
        [(1, [f"{p}labelpara"]), (1, paragraphs(f"{p}para", w))],
        [(2, bullet([f"{p}span"], 22 + 3 + w))],
        [
            (1, [f"{p}labelinner"]),
            (
                1,
                grid(
                    [10, w - 17],
                    [[(1, [f"{p}labelin"]), (1, bullet([f"{p}inner"], w - 17))]],
                ).split("\n"),
            ),
        ],
        [
            (1, [f"{p}labelafter"]),
            (1, ["A paragraph first.", "", *bullet([f"{p}after"], w)]),
        ],
        [(1, [f"{p}labelfoot"]), (1, bullet([f"{p}foot"], w))],
    ]
    return grid([22, w], rows, foot=1)


def note(p: str) -> str:
    lines = bullet([f"{p}note", f"{p}notetwo"], 70)
    body = "\n".join(["    " + line for line in lines]).lstrip()
    return f"A sentence with a note.[^{p}n]\n\n[^{p}n]: {body}"


def figure(p: str) -> str:
    """A figure made of a list, as pandoc-crossref makes of a div labelled fig:."""
    lines = "\n".join(bullet([f"{p}fig"], 70))
    return f"::: {{#fig:{p}lists}}\n{lines}\n\nThe {p}figure's caption.\n:::"


# The item that opens each cell, by its tag, and the label beside it.
LEVELLED = {
    f"{p}{tag}": f"{p}label{label}"
    for p in ("", "s")
    for tag, label in (
        ("bul", "bul"),
        ("ord", "ord"),
        ("def", "def"),
        ("nest", "nest"),
        ("para", "para"),
        ("inner", "in"),
        ("foot", "foot"),
    )
}


def tags(p: str) -> list[str]:
    return [
        f"{p}{t}"
        for t in (
            "hord",
            "hbul",
            "bul",
            "bultwo",
            "ord",
            "ordtwo",
            "def",
            "nest",
            "nestchild",
            "nestfirst",
            "para",
            "paranext",
            "span",
            "inner",
            "after",
            "foot",
            "note",
            "notetwo",
            "fig",
        )
    ]


PLACED = ["pbul", "pbultwo", "pord"]


def write_document(doc: Path) -> None:
    (doc / "tables").mkdir(parents=True)
    w = 52
    placed = grid(
        [12, w],
        [
            [(1, ["Kind"]), (1, ["Items"])],
            [(1, ["pbullabel"]), (1, bullet(["pbul", "pbultwo"], w))],
            [(1, ["pordlabel"]), (1, ordered(["pord"], w))],
        ],
    )
    subprocess.run(
        ["pandoc", "--from", "markdown", "--output", doc / "tables/placed.docx"],
        input=placed,
        text=True,
        check=True,
    )
    (doc / "main.md").write_text(
        "# Methods\n\n"
        f"{lists_table('')}\n\n: The lists. {{#tbl:lists}}\n\n"
        "::: {#tbl:placed}\nThe placed lists.\n:::\n\n"
        f"{note('')}\n\n{figure('')}\n\n"
        "# Supplementary Material {#sec:supp}\n\n"
        f"{lists_table('s')}\n\n: The supplement's lists. {{#tbl:slists}}\n\n"
        f"{note('s')}\n\n{figure('s')}\n"
    )
    (doc / "paper.yml").write_text(
        'title: "Opening lists"\nbuild:\n  line-numbers: false\n'
    )
    (doc / "references.bib").write_text("")


def items_of(doc: Path) -> list[str]:
    """The content of every list, enum and terms item, as Typst reads it."""
    probe = doc / "build" / "items.typ"
    probe.write_text(SHOW_ITEMS + (doc / "build" / "main.typ").read_text())
    out = subprocess.run(
        ["typst", "eval", "query(metadata).map(it => it.value)"]
        + ["--in", probe, "--root", doc],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return json.loads(out)


def check_items(items: list[str], names: list[str]) -> list[str]:
    problems = []
    for name in names:
        holding = [item for item in items if re.search(rf"\b{name}start\b", item)]
        if not holding:
            problems.append(f"{name} is in no list item")
            continue
        own = min(holding, key=len)
        if not re.search(rf"\b{name}end\b", own):
            problems.append(f"{name}'s item is split: it holds {own}")
    return problems


def tops_of(pdf: Path) -> dict[str, list[tuple[int, float]]]:
    out = subprocess.run(
        ["pdftotext", "-bbox", pdf, "-"], capture_output=True, text=True, check=True
    ).stdout
    found: dict[str, list[tuple[int, float]]] = {}
    for number, page in enumerate(out.split("<page ")[1:], start=1):
        for top, word in re.findall(
            r'<word [^>]*yMin="([\d.-]+)"[^>]*>([^<]*)</word>', page
        ):
            found.setdefault(html.unescape(word), []).append((number, float(top)))
    return found


def check_level(tops: dict[str, list[tuple[int, float]]]) -> list[str]:
    problems = []
    for tag, label in LEVELLED.items():
        # A footer row is printed again on each page the table reaches.
        first, beside = tops.get(f"{tag}start", []), tops.get(label, [])
        if not first or len(first) != len(beside):
            problems.append(
                f"{tag}start is printed {len(first)} times and {label} {len(beside)}"
            )
            continue
        for (page, top), (label_page, label_top) in zip(first, beside):
            if page != label_page or abs(top - label_top) > LEVEL:
                problems.append(
                    f"{tag}start is at {top:.1f}pt on page {page}, and {label} "
                    f"beside it at {label_top:.1f}pt on page {label_page}"
                )
    return problems


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="engine-lists.") as tmp:
        doc = Path(tmp).resolve() / "document"
        write_document(doc)
        built = subprocess.run(
            ["make", "--no-print-directory", "-C", doc, "-f", ENGINE / "document.mk"]
            + [f"ENGINE={ENGINE}", "pdf"],
            capture_output=True,
            text=True,
            check=False,
        )
        if built.returncode != 0:
            print("[lists] the document did not build", file=sys.stderr)
            print(built.stdout + built.stderr, file=sys.stderr)
            sys.exit(1)
        try:
            items = items_of(doc)
        except subprocess.CalledProcessError as failed:
            print(
                f"[lists] typst could not read the items: {failed.stderr}",
                file=sys.stderr,
            )
            sys.exit(2)
        problems = check_items(items, tags("") + tags("s") + PLACED)
        problems += check_level(tops_of(doc / "build/main.pdf"))
    for problem in problems:
        print(f"[lists] FAIL {problem}")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
