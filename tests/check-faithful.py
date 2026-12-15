#!/usr/bin/env python3
"""Check that a built paper is faithful to the manuscript it came from.

The recorded renderings answer "did this change?". These checks answer "is
this right?", by comparing the built documents against the source rather than
against a recording. They need no recorded expectation, so a regenerated
rendering cannot make a bug into the expectation.

Usage:
    check-faithful.py <paper-dir>

The paper must already be built into <paper-dir>/build.
"""

from __future__ import annotations

import html
import itertools
import json
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import zipfile
import zlib
from pathlib import Path
from urllib.parse import unquote

ENGINE = Path(__file__).resolve().parent.parent
STATS_FILTER = ENGINE / "filters" / "manuscript-stats.lua"

# Legitimate additions: text the build creates that the source never had.
ADDED_MARKERS = (
    "These authors contributed equally",
    "Correspondence:",
    "ORCID:",
)

# [primary.rr]{.result digits=2}: the key, then the attribute block.
RESULT_SPAN = re.compile(r"\[([^\[\]]*)\]\{([^}]*\.result\b[^}]*)\}")

# Caption text that may hold a bracketed span, such as a result, one level deep.
CAPTION = r"(?:[^\[\]]|\[[^\[\]]*\])*"

# A note to a co-author: the span's text, then its attribute block. With a
# `note` attribute the text is the manuscript's and the note is the attribute.
NOTE = re.compile(rf"\[({CAPTION})\]\{{(\.coauthor-comment\b[^}}]*)\}}")


class Report:
    def __init__(self, paper: str) -> None:
        self.paper = paper
        self.failures: list[str] = []
        self.checks = 0

    def check(self, ok: bool, name: str, detail: str = "") -> bool:
        self.checks += 1
        if ok:
            print(f"[faithful] PASS {self.paper}: {name}")
        else:
            print(f"[faithful] FAIL {self.paper}: {name}")
            if detail:
                for line in detail.splitlines()[:6]:
                    print(f"           {line}")
            self.failures.append(name)
        return ok


def pandoc_text(path: Path, *extra: str) -> str:
    """Plain text of a built document, unwrapped so nothing straddles a line."""
    out = subprocess.run(
        ["pandoc", str(path), "--to", "plain", "--wrap=none", *extra],
        capture_output=True,
        text=True,
        check=False,
    )
    # Every check searches this text for a defect, so an unreadable document
    # has to stop the run: returning "" would report each check as passing.
    if out.returncode != 0:
        sys.stderr.write(f"[faithful] could not read {path}: {out.stderr.strip()}\n")
        sys.exit(2)
    return out.stdout


def pdf_text(path: Path) -> str:
    """Plain text of a built PDF, read with pdftotext.

    Pandoc writes PDF and cannot read it, so the PDF is the one output whose
    text does not come from pandoc_text.
    """
    out = subprocess.run(
        ["pdftotext", "-layout", str(path), "-"],
        capture_output=True,
        text=True,
        check=False,
    )
    if out.returncode != 0:
        sys.stderr.write(f"[faithful] could not read {path}: {out.stderr.strip()}\n")
        sys.exit(2)
    return out.stdout


def cited_from_source(paper: Path) -> list[str]:
    """The keys the manuscript cites, in order of first use, read from main.md.

    Read here rather than from the engine's measurement filter, which the
    packager counts references with: a check that asked the filter would pass
    without looking whenever the filter found no citation at all. Code is left
    out, and so is a cross-reference label, which shares the @ syntax.
    """
    return cited_keys((paper / "main.md").read_text())


def cited_keys(text: str) -> list[str]:
    """The keys a piece of the manuscript cites, in order of first use."""
    text = re.sub(r"^```.*?^```", " ", text, flags=re.DOTALL | re.MULTILINE)
    text = re.sub(r"`[^`\n]*`", " ", text)
    keys = re.findall(r"(?<![\w@])-?@([A-Za-z][\w:.#$%&+?<>~/-]*\w)", text)
    return [
        key
        for key in dict.fromkeys(keys)
        if not re.match(r"(?:fig|tbl|sec|eq|lst):", key, re.IGNORECASE)
    ]


def first_author(paper: Path, key: str) -> str:
    """The surname of a work's first author, as references.bib gives it."""
    bib = (paper / "references.bib").read_text()
    entry = re.search(r"@\w+\{" + re.escape(key) + r",(.*?)\n\}", bib, flags=re.DOTALL)
    author = entry and re.search(r"author\s*=\s*\{([^,}]+)", entry.group(1))
    return author.group(1).strip() if author else key


def content_words(text: str) -> list[str]:
    """Words that carry meaning, normalised so a rewrite does not look like a loss.

    Smart quotes, dashes and case are normalised away; short words are dropped
    because they are too common to locate anything.
    """
    text = text.replace("’", "'").replace("“", '"').replace("”", '"')
    text = text.replace("–", "-").replace("—", "-").replace("…", "...")
    words = re.findall(r"[^\W\d_]{4,}", text.lower(), flags=re.UNICODE)
    return words


def split_source(paper: Path) -> tuple[str, str]:
    """The source as two halves, using the same boundary the filters use."""
    text = (paper / "main.md").read_text()
    marker = re.search(r"^#+\s.*\{#sec:supp[^}]*\}\s*$", text, re.MULTILINE)
    if not marker:
        return text, ""
    return text[: marker.start()], text[marker.start() :]


def strip_syntax(markdown: str) -> str:
    """Source text with the markup that legitimately disappears removed."""
    out = markdown
    out = re.sub(
        r"^```.*?^```", " ", out, flags=re.DOTALL | re.MULTILINE
    )  # code blocks
    out = re.sub(r"^:::+.*$", " ", out, flags=re.MULTILINE)  # div fences
    # A note's own text goes to a Word comment, out of the document's text; a
    # span that gives its note as an attribute holds the manuscript's text.
    out = NOTE.sub(lambda m: m.group(1) if 'note="' in m.group(2) else " ", out)
    # Footnote labels become numbers in the output; the note's prose does not,
    # and is still checked.
    # A result span's key becomes the number it points at, which
    # check_results looks for.
    out = RESULT_SPAN.sub(" ", out)
    out = re.sub(r"^\[\^[^\]]+\]:", " ", out, flags=re.MULTILINE)
    out = re.sub(r"\[\^[^\]]+\]", " ", out)
    out = re.sub(r"\[-?@[^\]]*\]", " ", out)  # bracketed citations
    out = re.sub(r"(?<![\w])@[\w:.#-]+", " ", out)  # in-text cites and refs
    out = re.sub(r"\{[^}]*\}", " ", out)  # attribute blocks
    out = re.sub(r"\$\$.*?\$\$", " ", out, flags=re.DOTALL)  # display maths
    out = re.sub(r"\$[^$]*\$", " ", out)  # inline maths
    out = re.sub(r"!\[[^\]]*\]\([^)]*\)", " ", out)  # images
    out = re.sub(r"\]\([^)]*\)", "] ", out)  # link targets
    return out


def check_prose_kept(report: Report, paper: Path, built: Path, side: str) -> None:
    """No prose is lost: source words reach the document that should hold them."""
    main_src, supp_src = split_source(paper)
    source = strip_syntax(main_src if side == "main" else supp_src)
    expected = content_words(source)
    if not expected:
        return

    produced = set(content_words(pandoc_text(built)))
    missing = [w for w in expected if w not in produced]
    ratio = 1 - len(missing) / len(expected)
    report.check(
        ratio >= 0.99,
        f"{side} keeps the manuscript's prose",
        f"{len(missing)} of {len(expected)} words missing, e.g. {sorted(set(missing))[:8]}",
    )


def check_no_unresolved(report: Report, built: Path, label: str) -> None:
    text = pdf_text(built) if built.suffix == ".pdf" else pandoc_text(built)
    found = re.findall(r"¿[^?]*\?", text)
    report.check(
        not found, f"{label} has no unresolved cross-reference", ", ".join(found[:5])
    )


def check_reference_forms(report: Report, built: Path, label: str) -> None:
    """A reference prints its label's word once.

    `Tables [-@tbl:a]` asks for the number alone, so "Tables Table 1" means
    the form was ignored.
    """
    text = pdf_text(built) if built.suffix == ".pdf" else pandoc_text(built)
    doubled = re.findall(r"\b(?:Tables?|Figures?)\s+(?:Table|Figure)\s+S?\d+", text)
    report.check(
        not doubled,
        f"{label} prints each reference's word once",
        ", ".join(doubled[:5]),
    )


def check_group_order(report: Report, paper: Path, built: Path, label: str) -> None:
    """A group that opens with a citation still opens with it.

    Each such group in the source that also refers to a table or figure is
    found in the output by the word before it, which must not be followed by
    the reference.
    """
    source = (paper / "main.md").read_text()
    text = pandoc_text(built)
    moved = []
    for m in re.finditer(r"(\w+:?)\s*\[@([^\];\s]+)[^\]]*;[^\]]*@(?:tbl|fig):", source):
        if re.match(r"(?:fig|tbl|sec|eq|lst):", m.group(2), re.IGNORECASE):
            continue
        word = re.escape(m.group(1))
        if re.search(rf"{word}\s+(?:Table|Figure)\b", text):
            moved.append(m.group(0))
    report.check(
        not moved,
        f"{label} keeps the order of a group that opens with a citation",
        "; ".join(moved[:3]),
    )


def check_no_source_syntax(report: Report, built: Path, label: str) -> None:
    text = pandoc_text(built)
    for marker in ADDED_MARKERS:
        text = text.replace(marker, " ")
    leaks = re.findall(r"\[-?@[\w:.#-]+[^\]]*\]|(?<![\w@])@[a-zA-Z][\w:.#-]{3,}", text)
    report.check(
        not leaks, f"{label} carries no unrendered source syntax", ", ".join(leaks[:5])
    )


def references_title(paper: Path) -> str:
    """The heading over the reference list: paper.yml's reference-section-title,
    or References."""
    out = subprocess.run(
        [
            "yq",
            "-r",
            '.["reference-section-title"] // "References"',
            str(paper / "paper.yml"),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    return out.stdout.strip()


def reference_section(text: str, title: str) -> str:
    """The reference list alone, after the heading `title`.

    Searched rather than the whole document, because an author of the paper may
    share a surname with an author of a cited work, and a match in the byline
    would hide a citation missing from the list.
    """
    match = re.search(rf"^\s*{re.escape(title)}\s*$", text, flags=re.MULTILINE)
    return text[match.end() :] if match else text


def check_references_position(
    report: Report, paper: Path, main_docx: Path, pdf: Path
) -> None:
    """Without a {#refs} div, the bibliography closes the main text in both outputs.

    It sits under one heading, titled as reference-section-title in paper.yml
    says or References, before the supplement heading in the PDF, where the
    main DOCX also has it.
    """
    source = (paper / "main.md").read_text()
    if "{#refs}" in source or not cited_from_source(paper):
        return
    heading = re.compile(r"^#+\s+(.*?)\s*\{[^}]*#sec:supp\b[^}]*\}\s*$", re.MULTILINE)
    supp = heading.search(source)
    shown = references_title(paper)
    title = re.escape(shown)
    problems = []
    headings = re.findall(rf"^\s*{title}\s*$", pandoc_text(main_docx), re.MULTILINE)
    if len(headings) != 1:
        problems.append(
            f"the main DOCX has {len(headings)} headings {shown!r}, not one"
        )
    # The supplement's list closes it without a heading, in its DOCX and in
    # the PDF, whose one heading is the main text's.
    supplement = main_docx.with_name("supplement.docx")
    if supplement.exists() and re.search(
        rf"^\s*{title}\s*$", pandoc_text(supplement), re.MULTILINE
    ):
        problems.append(f"the supplementary DOCX has a heading {shown!r}")
    if pdf.exists():
        # The PDF numbers its lines, so a heading's line may open with one.
        text = pdf_text(pdf)
        found = list(re.finditer(rf"^\s*(?:\d+\s+)?{title}\s*$", text, re.MULTILINE))
        refs = found[0] if len(found) == 1 else None
        if not refs:
            problems.append(f"the PDF has {len(found)} headings {shown!r}, not one")
        elif supp:
            title = re.search(
                rf"^\s*(?:\d+\s+)?{re.escape(supp.group(1))}\s*$", text, re.MULTILINE
            )
            if title and title.start() < refs.start():
                problems.append("the PDF puts the bibliography after the supplement")
    report.check(
        not problems,
        "the bibliography closes the main text in the DOCX and the PDF",
        "; ".join(problems),
    )


def check_bibliography(report: Report, paper: Path, built: Path) -> None:
    """Every key the main text cites is represented in its reference list.

    The supplement's citations have a list of their own, which
    check_reference_lists reads.
    """
    cited = cited_keys(split_source(paper)[0])
    if not cited:
        return
    bib = (paper / "references.bib").read_text()
    text = reference_section(pandoc_text(built), references_title(paper))

    missing = []
    for key in cited:
        entry = re.search(
            r"@\w+\{" + re.escape(key) + r",(.*?)\n\}", bib, flags=re.DOTALL
        )
        if not entry:
            missing.append(f"{key} (not in references.bib)")
            continue
        author = re.search(r"author\s*=\s*\{([^,}]+)", entry.group(1))
        if author and author.group(1).strip() not in text:
            missing.append(f"{key} ({author.group(1).strip()} absent)")
    report.check(
        not missing,
        "every cited work appears in the reference list",
        "; ".join(missing[:5]),
    )


def numbered_entries(text: str) -> list[tuple[int, str]]:
    """The entries of a numbered reference list: each number and first word.

    The PDF numbers its lines, so an entry's line may open with that number
    before the entry's own.
    """
    return [
        (int(m.group(1)), m.group(2))
        for m in re.finditer(
            r"^\s*(?:\d+\s+)?(\d+)\.\s+([^\W\d_]+)", text, re.MULTILINE
        )
    ]


def check_reference_lists(report: Report, paper: Path, built: Path, label: str) -> None:
    """The main text and the supplement each number their own reference list.

    Each list holds the works its half cites, numbered from 1, so a work the
    supplement alone cites is not in the main text's list, and the
    supplement's first citation is 1. Read from the source's two halves and
    the first authors in references.bib, for a paper whose supplement cites.
    """
    main_src, supp_src = split_source(paper)
    supp_keys = cited_keys(supp_src)
    if not supp_keys:
        return
    main_keys = cited_keys(main_src)
    text = pdf_text(built) if built.suffix == ".pdf" else pandoc_text(built)
    title = re.search(r"^#+\s+(.*?)\s*\{#sec:supp\}", supp_src, re.MULTILINE)
    boundary = title and re.search(
        rf"^\s*(?:\d+\s+)?{re.escape(title.group(1))}\s*$", text, re.MULTILINE
    )
    halves = {"main": "", "supplement": ""}
    if label == "supplement":
        halves["supplement"] = text
    else:
        heading = re.escape(references_title(paper))
        refs = re.search(rf"^\s*(?:\d+\s+)?{heading}\s*$", text, re.MULTILINE)
        end = boundary.start() if boundary and label == "pdf" else len(text)
        halves["main"] = text[refs.end() : end] if refs else ""
        if label == "pdf" and boundary:
            halves["supplement"] = text[boundary.end() :]
    problems = []
    for half, keys in (("main", main_keys), ("supplement", supp_keys)):
        if label != "pdf" and half != label:
            continue
        entries = numbered_entries(halves[half])
        want = sorted(first_author(paper, key) for key in keys)
        if sorted(name for _, name in entries) != want:
            problems.append(
                f"the {half} list holds {[n for _, n in entries]}, not {want}"
            )
        elif [n for n, _ in entries] != list(range(1, len(entries) + 1)):
            problems.append(f"the {half} list is numbered {[n for n, _ in entries]}")
    report.check(
        not problems,
        f"{label}: the main text and the supplement each number their own reference list",
        "; ".join(problems),
    )


def check_numbering_record(report: Report, paper: Path) -> None:
    """build/numbering.tsv lists every label with the number it printed.

    The expectation is read from main.md: each figure, table and equation
    label in document order, figures and tables numbered within the main text
    and, with an S, within the supplement, tables placeholder and written in
    one sequence, and equations in one sequence throughout, as pandoc-crossref
    numbers them.
    """
    main_src, supp_src = split_source(paper)
    want, counts = [], {"fig": 0, "tbl": 0, "eq": 0}
    for half, text in (("", main_src), ("S", supp_src)):
        counts["fig"] = counts["tbl"] = 0
        for label in re.findall(r"\{#((?:fig|tbl|eq):[^\s}]+)", text):
            kind = label.split(":")[0]
            counts[kind] += 1
            if kind == "eq":
                want.append(f"{label}\tEquation {counts[kind]}")
            else:
                word = "Figure" if kind == "fig" else "Table"
                want.append(f"{label}\t{word} {half}{counts[kind]}")
    record = paper / "build" / "numbering.tsv"
    got = record.read_text().splitlines() if record.exists() else None
    report.check(
        got == want,
        "build/numbering.tsv lists each label with the number it printed",
        f"want {want[:4]}...; got {got[:4] if got else got}",
    )


def check_numbering(report: Report, paper: Path, built: Path, side: str) -> None:
    """Every caption carries its own number, gapless and in document order.

    Read from the caption lines, so a number printed twice is seen twice. The
    tables declared are counted from the source, placeholders and tables
    written in the manuscript alike, since they share one sequence.
    """
    text = pandoc_text(built)
    supplement = side == "supplement"
    main_figures, supp_figures = figures_from_source(paper)
    main_tables, supp_tables = tables_from_source(paper)

    for kind, prefix, declared in (
        ("figure", "Figure", supp_figures if supplement else main_figures),
        ("table", "Table", supp_tables if supplement else main_tables),
    ):
        if not declared:
            continue
        number = r"S(\d+)" if supplement else r"(\d+)"
        # A real table's caption reads back from the DOCX as ": Table 1. …",
        # and a figure as its image, "[Figure 1. …]".
        seen = [
            int(n)
            for n in re.findall(
                rf"^\s*(?::\s*|\[)?{prefix} {number}\.", text, flags=re.MULTILINE
            )
        ]
        report.check(
            seen == list(range(1, len(declared) + 1)),
            f"{side} numbers its {kind}s 1..{len(declared)} once each, in order",
            f"declared {len(declared)}, captions numbered {seen}",
        )


def check_section_references(report: Report, paper: Path, built: list[Path]) -> None:
    """A section reference prints the heading's title, since no heading is numbered.

    Each referenced title must appear once for its heading and once more for
    every reference to it, across the DOCX pair; and no output may print a
    section number, which nothing in it shows.
    """
    source = (paper / "main.md").read_text()
    titles = {
        m.group(2): re.sub(r"[*_`]", "", m.group(1)).strip()
        for m in re.finditer(
            r"^#+\s+(.*?)\s*\{[^}]*#(sec:[\w-]+)[^}]*\}\s*$", source, re.MULTILINE
        )
    }
    refs: list[str] = re.findall(r"@(sec:[\w-]+)", source)
    if not refs:
        return

    texts = [pdf_text(b) if b.suffix == ".pdf" else pandoc_text(b) for b in built]
    numbered = [
        m.group(0)
        for text in texts
        for m in re.finditer(r"\b(?:[Ss]ections?|secs?\.)\s+S?\d[\d.]*", text)
    ]
    docx_text = " ".join(t for t, b in zip(texts, built) if b.suffix == ".docx")
    short = [
        f"{titles.get(ref, ref)} ({docx_text.count(titles.get(ref, ref))} of {1 + refs.count(ref)})"
        for ref in sorted(set(refs))
        if docx_text.count(titles.get(ref, ref)) < 1 + refs.count(ref)
    ]
    report.check(
        not numbered and not short,
        "section references print the heading's title",
        f"numbers printed: {numbered[:4]}; titles missing: {short[:4]}",
    )


def check_affiliations(report: Report, paper: Path, built: Path, label: str) -> None:
    """Each document whose byline carries affiliation marks lists the affiliations."""
    out = subprocess.run(
        ["yq", "-r", ".institute[].name", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=False,
    )
    names = [n.strip() for n in out.stdout.splitlines() if n.strip()]
    if out.returncode != 0 or not names:
        return
    # Pandoc's smart punctuation curls the apostrophe the source wrote.
    text = pandoc_text(built).replace("’", "'")
    missing = [n for n in names if n not in text]
    report.check(
        not missing,
        f"{label} lists the affiliations its byline marks",
        f"missing: {missing}",
    )


def check_correspondence(report: Report, paper: Path, built: Path, label: str) -> None:
    """Each corresponding author with an email has a correspondence line.

    And there is none when no corresponding author has an email, as in a paper
    just cloned, whose author is marked corresponding with `email: ""`: a line
    reading "Correspondence:" with no address would reach the journal.
    """
    out = subprocess.run(
        ["yq", "-o=json", ".author // []", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    )
    authors = [a for a in json.loads(out.stdout) if isinstance(a, dict)]
    marked = [str(a.get("email") or "") for a in authors if a.get("correspondence")]
    if not marked:
        return
    emails = [e for e in marked if e]
    lines = re.findall(r"Correspondence:.*", pandoc_text(built))
    missing = [e for e in emails if not any(e in line for line in lines)]
    report.check(
        not missing and (bool(lines) == bool(emails)),
        f"{label} prints a correspondence line for each address, and none without one",
        f"addresses {emails}; lines {lines[:3]}",
    )


# The layout a paper gets when paper.yml says nothing, and the line height
# Word gives each spacing, in 240ths of a line.
LAYOUT_DEFAULTS = {"line-numbers": True, "line-spacing": "double", "page-numbers": True}
WORD_LINE = {"single": "240", "1.5": "360", "double": "480"}
# The distance from one line to the next in the PDF, in multiples of the
# theme's 12pt type: single spacing below 1.5, double from 1.95.
PDF_PITCH = {"single": (1.1, 1.5), "1.5": (1.5, 1.95), "double": (1.95, 2.6)}
PAGE_FIELD = re.compile(r'w:instr="\s*PAGE\b|<w:instrText[^>]*>\s*PAGE\b')
LAYOUT_SCRIPT = ENGINE / "reference_layout.py"


def layout_of(paper: Path) -> dict:
    """The layout paper.yml asks for, with the defaults filled in."""
    build = json.loads(
        subprocess.run(
            ["yq", "-o=json", ".build // {}", str(paper / "paper.yml")],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
    )
    layout = dict(LAYOUT_DEFAULTS)
    for key in layout:
        if build.get(key) is not None:
            layout[key] = build[key] if key != "line-spacing" else str(build[key])
    return layout


def word_layout(docx: Path) -> dict:
    """What a DOCX's own XML says of its layout.

    The section's line numbering, the line height of the default paragraph
    properties and of every style that sets one, the page number fields of
    the headers and footers the section points at, and their text.
    """
    with zipfile.ZipFile(docx) as archive:
        names = set(archive.namelist())

        def read(name: str) -> str:
            return archive.read(name).decode("utf-8") if name in names else ""

        document, styles = read("word/document.xml"), read("word/styles.xml")
        rels = read("word/_rels/document.xml.rels")
        sections = re.findall(
            r"<w:sectPr\b.*?</w:sectPr>|<w:sectPr\b[^>]*/>", document, re.DOTALL
        )
        last = sections[-1] if sections else ""
        targets = dict(re.findall(r'Id="([^"]+)"[^>]*Target="([^"]+)"', rels))
        targets |= {
            k: v for v, k in re.findall(r'Target="([^"]+)"[^>]*Id="([^"]+)"', rels)
        }
        parts = [
            read("word/" + targets.get(rid, "").lstrip("/").removeprefix("word/"))
            for rid in re.findall(
                r'<w:(?:header|footer)Reference\b[^>]*r:id="([^"]+)"', last
            )
        ]
    defaults = re.search(r"<w:pPrDefault>.*?</w:pPrDefault>", styles, re.DOTALL)
    lines = re.findall(
        r'<w:spacing\b[^>]*\bw:line="(\d+)"', defaults.group(0) if defaults else ""
    )
    return {
        "lnNumType": re.findall(r"<w:lnNumType\b[^>]*>", last),
        "default line": lines[0] if lines else None,
        "style lines": set(re.findall(r'<w:spacing\b[^>]*\bw:line="(\d+)"', styles)),
        "rules": set(re.findall(r'<w:spacing\b[^>]*\bw:lineRule="(\w+)"', styles)),
        "page fields": sum(len(PAGE_FIELD.findall(part)) for part in parts),
        "footer text": " ".join(re.sub(r"<[^>]+>", " ", part) for part in parts),
    }


def check_word_layout(report: Report, paper: Path, docx: Path, label: str) -> None:
    """A DOCX has the line numbers, spacing and page numbers paper.yml asks for."""
    want = layout_of(paper)
    got = word_layout(docx)
    problems = []
    numbered = [
        'w:countBy="1"' in t and 'w:restart="continuous"' in t for t in got["lnNumType"]
    ]
    if want["line-numbers"] and numbered != [True]:
        problems.append(
            f"no continuous line numbering in its section: {got['lnNumType']}"
        )
    if not want["line-numbers"] and got["lnNumType"]:
        problems.append(
            f"line numbering, though paper.yml turns it off: {got['lnNumType']}"
        )
    line = WORD_LINE[want["line-spacing"]]
    if (
        got["default line"] != line
        or got["style lines"] != {line}
        or got["rules"] != {"auto"}
    ):
        problems.append(
            f"{want['line-spacing']} spacing is w:line={line}; the default paragraph has "
            f"{got['default line']}, the styles {sorted(got['style lines'])}, rules {sorted(got['rules'])}"
        )
    if want["page-numbers"] and got["page fields"] != 1:
        problems.append(
            f"{got['page fields']} page number fields in its headers and footers, not 1"
        )
    if not want["page-numbers"] and got["page fields"]:
        problems.append("a page number field, though paper.yml turns page numbers off")
    report.check(
        not problems,
        f"{label} has the line numbers, spacing and page numbers paper.yml asks for",
        "; ".join(problems),
    )


def check_update_fields(report: Report, paper: Path, docx: Path, label: str) -> None:
    """A DOCX asks Word to update its fields on opening exactly when paper.yml
    asks for a table of contents, which pandoc writes as an empty field."""
    toc = (
        subprocess.run(
            ["yq", "-r", ".toc // false", str(paper / "paper.yml")],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        == "true"
    )
    with zipfile.ZipFile(docx) as archive:
        settings = archive.read("word/settings.xml").decode("utf-8")
    asks = re.findall(r"<w:updateFields\b[^>]*>", settings)
    report.check(
        (
            len(asks) == 1
            and re.fullmatch(r'<w:updateFields w:val="true"\s*/>', asks[0]) is not None
        )
        if toc
        else not asks,
        f"{label} asks Word to update its fields on opening "
        + ("as toc: true needs" if toc else "only with toc: true"),
        f"settings.xml has {asks or 'no updateFields'}",
    )


def check_reference_doc_kept(report: Report, paper: Path) -> None:
    """The author's reference document is read, never written, and only the
    paragraph that prints the page number leaves its footer.

    editorial's reference-doc.docx has numbered lines, 1.5 spacing, and a
    footer of two paragraphs, a running line and "Page N of M", against a
    paper.yml that turns all three off. The layout script is also run on it
    directly, for the two cases the build does not reach: a footer that
    already prints the page number gains no second one, and a footer that
    does not gains one.
    """
    ref = paper / "reference-doc.docx"
    if not ref.exists():
        return
    own = word_layout(ref)
    built = word_layout(paper / "build" / "main.docx")
    problems = []
    if not own["lnNumType"] or own["page fields"] != 1 or own["default line"] != "360":
        problems.append(f"reference-doc.docx was changed by the build: {own}")
    if "Example running footer" not in built["footer text"]:
        problems.append("the footer's running line did not reach main.docx")
    with tempfile.TemporaryDirectory() as tmp:
        on, off, back = (Path(tmp) / n for n in ("on.docx", "off.docx", "back.docx"))

        def layout(source: Path, out: Path, pages: str) -> dict:
            subprocess.run(
                [
                    sys.executable,
                    str(LAYOUT_SCRIPT),
                    "--source",
                    str(source),
                    "--out",
                    str(out),
                    "--line-numbers",
                    "true",
                    "--line-spacing",
                    "double",
                    "--page-numbers",
                    pages,
                ],
                check=True,
            )
            return word_layout(out)

        kept = layout(ref, on, "true")
        removed = layout(ref, off, "false")
        added = layout(off, back, "true")
    if kept["page fields"] != 1:
        problems.append(
            f"a footer that prints the page number has {kept['page fields']} after the script"
        )
    if removed["page fields"] or "Example running footer" not in removed["footer text"]:
        problems.append(f"page numbers off left {removed['footer text']!r}")
    if (
        added["page fields"] != 1
        or "Example running footer" not in added["footer text"]
    ):
        problems.append(f"a footer without a page number gained {added['page fields']}")
    report.check(
        not problems,
        "the reference document is only read, and its footer keeps all but the page number",
        "; ".join(problems),
    )


def check_layout_script(report: Report, paper: Path) -> None:
    """The layout script writes the layout into reference documents shaped
    unlike pandoc's and editorial's, and refuses one it cannot read.

    Each is pandoc's own reference document, or editorial's, with one part
    changed: styles.xml without docDefaults, with docDefaults but no
    pPrDefault, and with an empty pPrDefault, each of which must gain double
    spacing; document.xml without a sectPr, which must gain numbered lines and
    a footer with the page number; a footer whose page number sits in a text
    box inside the paragraph of its running line, of which only the text
    box's paragraph may go when page numbers are off; a relationship naming
    the footer from the package root, /word/footer1.xml, whose page number
    must go too; and a styles.xml with
    no w:styles element, which must stop the script with exit 3.
    """
    ref = paper / "reference-doc.docx"
    if not ref.exists():
        return
    problems = []
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        default = work / "pandoc.docx"
        with default.open("wb") as handle:
            subprocess.run(
                ["pandoc", "--print-default-data-file", "reference.docx"],
                stdout=handle,
                check=True,
            )

        def variant(source: Path, name: str, part: str, change) -> Path:
            with zipfile.ZipFile(source) as archive:
                parts = {n: archive.read(n) for n in archive.namelist()}
            changed = change(parts[part].decode())
            if changed == parts[part].decode():
                problems.append(f"{name}: the change to {part} did not apply")
            parts[part] = changed.encode()
            out = work / f"{name}.docx"
            with zipfile.ZipFile(out, "w") as archive:
                for n, data in parts.items():
                    archive.writestr(n, data)
            return out

        def layout(source: Path, pages: str) -> tuple[int, str, dict]:
            out = source.with_name(source.stem + "-out.docx")
            result = subprocess.run(
                [
                    sys.executable,
                    str(LAYOUT_SCRIPT),
                    "--source",
                    str(source),
                    "--out",
                    str(out),
                    "--line-numbers",
                    "true",
                    "--line-spacing",
                    "double",
                    "--page-numbers",
                    pages,
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            found = word_layout(out) if result.returncode == 0 else {}
            return result.returncode, result.stderr, found

        dropped = {
            "no docDefaults": r"<w:docDefaults>.*?</w:docDefaults>",
            "no pPrDefault": r"<w:pPrDefault>.*?</w:pPrDefault>",
        }
        for name, pattern in dropped.items():
            styles = variant(
                default,
                name.replace(" ", "-"),
                "word/styles.xml",
                lambda xml, pattern=pattern: re.sub(pattern, "", xml, flags=re.DOTALL),
            )
            code, err, found = layout(styles, "true")
            if code != 0 or found.get("default line") != "480":
                problems.append(
                    f"{name}: exit {code}, default line {found.get('default line')}"
                )
        empty = variant(
            default,
            "empty-pPrDefault",
            "word/styles.xml",
            lambda xml: re.sub(
                r"<w:pPrDefault>.*?</w:pPrDefault>",
                "<w:pPrDefault></w:pPrDefault>",
                xml,
                flags=re.DOTALL,
            ),
        )
        code, err, found = layout(empty, "true")
        if code != 0 or found.get("default line") != "480":
            problems.append(
                f"an empty pPrDefault: exit {code}, default line {found.get('default line')}"
            )

        sectionless = variant(
            default,
            "no-sectPr",
            "word/document.xml",
            lambda xml: re.sub(
                r"<w:sectPr\b.*?</w:sectPr>|<w:sectPr\b[^>]*/>",
                "",
                xml,
                flags=re.DOTALL,
            ),
        )
        code, err, found = layout(sectionless, "true")
        if code != 0 or not found.get("lnNumType") or found.get("page fields") != 1:
            problems.append(f"no sectPr: exit {code}, {found}")

        boxed = variant(
            ref,
            "text-box",
            "word/footer1.xml",
            lambda xml: re.sub(
                r"(<w:t>Example running footer</w:t></w:r>)</w:p>(<w:p>.*?</w:p>)",
                r"\1<w:r><w:pict><w:txbxContent>\2</w:txbxContent></w:pict></w:r></w:p>",
                xml,
                flags=re.DOTALL,
            ),
        )
        code, err, found = layout(boxed, "false")
        if (
            code != 0
            or found.get("page fields")
            or "Example running footer" not in found.get("footer text", "")
        ):
            problems.append(
                f"a page number in a text box: exit {code}, {found.get('footer text')!r}"
            )

        # A relationship may name its part from the package root, as some
        # programs write it.
        rooted = variant(
            ref,
            "rooted-target",
            "word/_rels/document.xml.rels",
            lambda xml: xml.replace(
                'Target="footer1.xml"', 'Target="/word/footer1.xml"'
            ),
        )
        code, err, found = layout(rooted, "false")
        if (
            code != 0
            or found.get("page fields")
            or "Example running footer" not in found.get("footer text", "")
        ):
            problems.append(
                f"a footer named from the package root: exit {code}, {found.get('footer text')!r}"
            )

        rootless = variant(
            empty,
            "no-styles-root",
            "word/styles.xml",
            lambda xml: re.sub(
                r"<w:docDefaults>.*?</w:docDefaults>", "", xml, flags=re.DOTALL
            ).replace("<w:styles ", "<w:other "),
        )
        code, err, found = layout(rootless, "true")
        if code != 3 or "cannot be read as a Word document" not in err:
            problems.append(
                f"a styles.xml without w:styles: exit {code}, {err[-200:]!r}"
            )
    report.check(
        not problems,
        "the layout script handles reference documents unlike pandoc's, and refuses one it cannot read",
        "; ".join(problems),
    )


def check_pdf_layout(report: Report, paper: Path, pdf: Path) -> None:
    """The PDF has the line numbers, spacing and page numbers paper.yml asks for.

    Read from the position of each word: a line number is a number in the
    left margin, numbered from 1 without restarting on a new page; a page
    number is a word in the bottom margin, the page's own number; and the
    spacing is the commonest distance between two lines of text, read where
    that distance recurs at least five times.
    """
    want = layout_of(paper)
    out = subprocess.run(
        ["pdftotext", "-bbox", str(pdf), "-"],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    margin = 2.5 / 2.54 * 72  # the theme's 2.5cm
    line_numbers: list[str] = []
    footers: list[list[str]] = []
    pitches: dict[float, int] = {}
    for page in out.split("<page ")[1:]:
        size = re.search(r'height="([\d.]+)"', page)
        height = float(size.group(1)) if size else 0.0
        words = [
            (float(x0), float(y0), float(x1), float(y1), text)
            for x0, y0, x1, y1, text in re.findall(
                r'xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)">([^<]*)<',
                page,
            )
        ]
        line_numbers += [w[4] for w in words if w[2] < margin and w[4].isdigit()]
        footers.append([w[4] for w in words if w[1] > height - margin])
        rows = sorted(
            {round(w[3], 1) for w in words if w[0] >= margin and w[3] < height - margin}
        )
        for a, b in itertools.pairwise(rows):
            pitches[round(b - a, 1)] = pitches.get(round(b - a, 1), 0) + 1
    problems = []
    if want["line-numbers"] and line_numbers != [
        str(n) for n in range(1, len(line_numbers) + 1)
    ]:
        problems.append(
            f"line numbers do not run from 1 without a break: {line_numbers[:8]}"
        )
    if want["line-numbers"] and not line_numbers:
        problems.append("no line numbers")
    if not want["line-numbers"] and line_numbers:
        problems.append(
            f"line numbers, though paper.yml turns them off: {line_numbers[:5]}"
        )
    pages = [[str(n)] for n in range(1, len(footers) + 1)]
    if want["page-numbers"] and footers != pages:
        problems.append(f"the bottom margins hold {footers}, not each page's number")
    if not want["page-numbers"] and any(footers):
        problems.append(f"page numbers, though paper.yml turns them off: {footers}")
    # A paper of headings alone, as skeleton is, has no two lines of running
    # text, so its spacing cannot be read; the commonest distance must recur.
    commonest = max(pitches, key=lambda k: pitches[k]) if pitches else 0.0
    pitch = commonest / 12
    low, high = PDF_PITCH[want["line-spacing"]]
    if pitches.get(commonest, 0) >= 5 and not low <= pitch < high:
        problems.append(
            f"lines are {pitch:.2f} times the type size apart, outside {low} to {high} "
            f"for {want['line-spacing']} spacing"
        )
    report.check(
        not problems,
        "pdf has the line numbers, spacing and page numbers paper.yml asks for",
        "; ".join(problems),
    )


def notes_in(source: str) -> list[dict]:
    """Each note to a co-author in a part of main.md, in order.

    Fenced code is left out, since a note there is an example.
    """
    source = re.sub(r"^```.*?^```", " ", source, flags=re.DOTALL | re.MULTILINE)
    notes = []
    for m in NOTE.finditer(source):
        attrs = dict(re.findall(r'([\w-]+)="([^"]*)"', m.group(2)))
        given = "note" in attrs
        notes.append(
            {
                "author": attrs.get("author", ""),
                "date": attrs.get("date", ""),
                "text": attrs["note"] if given else m.group(1),
                "anchor": m.group(1) if given else "",
            }
        )
    return notes


def word_comments(docx: Path) -> list[dict]:
    """The Word comments of a DOCX, in the order the text refers to them, each
    with its author, its date, its text and the text it is anchored over."""
    with zipfile.ZipFile(docx) as archive:
        names = set(archive.namelist())
        document = archive.read("word/document.xml").decode("utf-8")
        comments = (
            archive.read("word/comments.xml").decode("utf-8")
            if "word/comments.xml" in names
            else ""
        )

    def text_of(xml: str) -> str:
        return "".join(re.findall(r"<w:t(?:\s[^>]*)?>([^<]*)</w:t>", xml))

    found = {}
    for m in re.finditer(r"<w:comment\b([^>]*)>(.*?)</w:comment>", comments, re.DOTALL):
        attrs = dict(re.findall(r'w:(\w+)="([^"]*)"', m.group(1)))
        found[attrs.get("id")] = {
            "author": attrs.get("author"),
            "date": attrs.get("date"),
            "text": text_of(m.group(2)),
        }
    ordered = []
    for cid in re.findall(r'<w:commentReference w:id="([^"]*)"', document):
        start = re.search(
            rf'<w:commentRangeStart w:id="{re.escape(cid)}"\s*/>', document
        )
        end = re.search(rf'<w:commentRangeEnd w:id="{re.escape(cid)}"\s*/>', document)
        span = document[start.end() : end.start()] if start and end else None
        ordered.append(
            found.get(cid, {}) | {"anchor": None if span is None else text_of(span)}
        )
    return ordered


def check_comments(report: Report, source: str, docx: Path, label: str) -> None:
    """Each note in this half of main.md is a Word comment in its DOCX.

    The comment carries the note's author, its date as Word's date and time,
    or, for a date in another form, no date and the date at the end of its
    text; it holds the note's words, and is anchored where the note stands,
    over the text a span with a `note` attribute holds. No note is left in
    the document's own text as an annotation.
    """
    notes = notes_in(source)
    comments = word_comments(docx)
    if not notes and not comments:
        return
    problems = []
    if len(comments) != len(notes):
        problems.append(f"{len(notes)} notes in main.md, {len(comments)} comments")
    for note, comment in zip(notes, comments, strict=False):
        date = note["date"]
        if re.fullmatch(r"\d{4}-\d\d-\d\d", date):
            want_date, suffix = date + "T00:00:00Z", ""
        elif re.match(r"\d{4}-\d\d-\d\dT\d\d:\d\d", date):
            want_date, suffix = date, ""
        else:
            want_date, suffix = None, f"({date})" if date else ""
        words = content_words(RESULT_SPAN.sub(" ", note["text"]))
        anchor = content_words(strip_syntax(note["anchor"]))
        if comment.get("author") != note["author"]:
            problems.append(f"author {comment.get('author')!r}, not {note['author']!r}")
        if comment.get("date") != want_date:
            problems.append(f"date {comment.get('date')!r}, not {want_date!r}")
        text = comment.get("text") or ""
        if not set(words) <= set(content_words(text)) or not text.endswith(suffix):
            problems.append(f"comment text {text!r} for the note {note['text']!r}")
        if comment.get("anchor") is None or content_words(comment["anchor"]) != anchor:
            problems.append(
                f"anchored over {comment.get('anchor')!r}, not {note['anchor']!r}"
            )
    printed = pandoc_text(docx)
    left = [n["text"] for n in notes if f"[{n['author'] or '?'}: " in printed]
    if left:
        problems.append(f"still printed as annotations: {left}")
    report.check(
        not problems,
        f"{label}: each note to a co-author is a Word comment, with its author, date and anchor",
        "; ".join(problems),
    )


def check_pdf_notes(report: Report, source: str, pdf: Path) -> None:
    """Each note to a co-author is a bracketed annotation in the PDF, after the
    text a span with a `note` attribute holds."""
    notes = notes_in(source)
    if not notes:
        return
    printed = content_words(pdf_text(pdf))
    missing = []
    for note in notes:
        annotation = f"{note['author'] or '?'} {RESULT_SPAN.sub(' ', note['text'])} {note['date']}"
        run = content_words(strip_syntax(note["anchor"])) + content_words(annotation)
        if not holds_run(printed, run):
            missing.append(note["text"])
    report.check(
        not missing,
        "pdf prints each note to a co-author as an annotation, after the text it is about",
        f"not printed: {missing}",
    )
    # The note's text is a Typst string, in which a double quote or a
    # backslash ends the string or starts an escape unless it is escaped, so
    # a note holding either is printed exactly as written. Markdown's own
    # escape of a punctuation mark is not part of the text.
    flat = " ".join(pdf_text(pdf).split())
    unprinted = []
    for note in notes:
        text = re.sub(r"\\([!-/:-@\[-`{-~])", r"\1", note["text"])
        if ('"' in text or "\\" in text) and " ".join(text.split()) not in flat:
            unprinted.append(text)
    report.check(
        not unprinted,
        "pdf prints a note's double quotes and backslashes as written",
        f"not printed as written: {unprinted}",
    )
    # A note without a date prints no empty parentheses, and one without an
    # author is marked by a question mark.
    unknown = sum(1 for note in notes if not note["author"])
    report.check(
        "()]" not in flat and flat.count("[?: ") == unknown,
        "pdf prints a note without a date without parentheses, and one without an author as ?",
        f"empty parentheses printed: {'()]' in flat}; [?: printed {flat.count('[?: ')} "
        f"times for {unknown} notes without an author",
    )


def check_pdf_envelope(report: Report, paper: Path, pdf: Path) -> None:
    """The PDF's correspondence mark, ✉, is set in a font, not as an emoji.

    Libertinus Serif has no ✉, and Typst then takes the glyph from a system
    font, which on macOS is Apple Color Emoji: an oversized colour picture
    beside the author's name. pdffonts lists every font the PDF embeds, so
    an emoji font among them is that fallback.
    """
    out = subprocess.run(
        ["yq", "-o=json", ".author // []", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    )
    authors = [a for a in json.loads(out.stdout) if isinstance(a, dict)]
    if not any(a.get("correspondence") and a.get("email") for a in authors):
        return
    fonts = subprocess.run(
        ["pdffonts", str(pdf)], capture_output=True, text=True, check=True
    ).stdout.splitlines()[2:]
    emoji = [line.split()[0] for line in fonts if "emoji" in line.lower()]
    report.check(
        "✉" in pdf_text(pdf) and not emoji,
        "pdf sets the correspondence mark in a font, not as an emoji",
        f"emoji fonts embedded: {emoji}",
    )


def check_no_bare_marks(report: Report, built: Path, label: str) -> None:
    """No line of the byline is an affiliation mark with nothing after it.

    A paper just cloned has an institute with an empty name, which must print
    neither its line nor its mark.
    """
    bare = [
        line
        for line in pandoc_text(built).splitlines()
        if re.fullmatch(r"\s*[¹²³⁴⁵⁶⁷⁸⁹⁰,*✉]+\s*", line)
    ]
    report.check(
        not bare,
        f"{label} prints no affiliation mark without its affiliation",
        f"lines: {bare[:3]}",
    )


def authors_in_prose(paper: Path) -> str:
    """The authors' names in paper.yml, joined as the byline joins them.

    A serial comma only in a list of three or more; "" without a named author.
    """
    out = subprocess.run(
        ["yq", "-r", ".author[].name", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=False,
    )
    names = [n.strip() for n in out.stdout.splitlines() if n.strip()]
    if out.returncode != 0 or not names:
        return ""
    if len(names) <= 2:
        return " and ".join(names)
    return ", ".join(names[:-1]) + ", and " + names[-1]


def check_author_property(report: Report, paper: Path, built: Path, label: str) -> None:
    """Word's Author property holds the authors' names and nothing else.

    The byline's affiliation, equal-contribution and correspondence marks
    belong to the page, not to the metadata a reader sees in Word's Info pane.
    """
    expected = authors_in_prose(paper)
    if not expected:
        return
    with zipfile.ZipFile(built) as archive:
        core = archive.read("docProps/core.xml").decode("utf-8", "replace")
    match = re.search(r"<dc:creator>(.*?)</dc:creator>", core, re.DOTALL)
    creator = match.group(1) if match else ""
    report.check(
        bool(match) and creator == expected,
        f"{label}'s Author property holds the names alone, joined as in prose",
        f"dc:creator is {creator!r}",
    )


def check_pdf_metadata(report: Report, paper: Path, pdf: Path) -> None:
    """The PDF's metadata holds the title and the authors' names.

    A viewer shows them as the DOCX's Title and Author properties are shown,
    so they hold the same: the title as paper.yml gives it, and the names
    without the byline's marks, joined as in prose. A paper without a named
    author has no author in its metadata.
    """
    title = subprocess.run(
        ["yq", "-r", '.title // ""', str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    info = subprocess.run(
        ["pdfinfo", str(pdf)], capture_output=True, text=True, check=True
    ).stdout
    fields = {
        key: value.strip()
        for key, _, value in (line.partition(":") for line in info.splitlines())
    }
    expected = authors_in_prose(paper)
    report.check(
        fields.get("Title", "") == " ".join(title.split())
        and fields.get("Author", "") == expected,
        "pdf metadata holds the title and the authors' names alone",
        f"Title is {fields.get('Title')!r}, expected {title!r}; "
        f"Author is {fields.get('Author')!r}, expected {expected!r}",
    )


def captions_from_source(paper: Path) -> list[str]:
    """The caption text of every labelled figure and table, from the source."""
    text = (paper / "main.md").read_text()
    captions = [
        m.group(1)
        for m in re.finditer(rf"!\[({CAPTION})\]\([^)]*\)\{{#(?:fig|tbl):", text)
    ]
    for m in re.finditer(
        r"^::: \{#(?:fig|tbl):[^}]*\}\s*$(.*?)^:::\s*$",
        text,
        flags=re.MULTILINE | re.DOTALL,
    ):
        captions.append(m.group(1))
    return captions


def check_caption_formatting(report: Report, paper: Path, built: Path) -> None:
    """A caption written with emphasis or maths still has it after the build.

    Asserts the specific words the author emphasised, found inside an Emph,
    Strong or Math node. Asking only whether the document contains any emphasis
    anywhere cannot fail: crossref-preprocess prepends a Strong `Figure 1.` to
    every caption, so the answer is yes even when every caption has been
    flattened to plain text.
    """
    wanted: set[str] = set()
    for caption in captions_from_source(paper):
        for m in re.finditer(r"\*\*([^*\n]+)\*\*|\*([^*\n]+)\*", caption):
            wanted.add((m.group(1) or m.group(2)).strip())
        for m in re.finditer(r"\$([^$\n]+)\$", caption):
            wanted.add(m.group(1).strip())
    if not wanted:
        return

    doc = json.loads(
        subprocess.run(
            ["pandoc", str(built), "--to", "json"],
            capture_output=True,
            text=True,
            check=False,
        ).stdout
        or "{}"
    )

    formatted: list[str] = []

    def collect(node) -> None:
        if isinstance(node, dict):
            if node.get("t") in ("Emph", "Strong", "Math"):
                formatted.append(json.dumps(node, ensure_ascii=False))
            for value in node.values():
                collect(value)
        elif isinstance(node, list):
            for item in node:
                collect(item)

    collect(doc)
    blob = " ".join(formatted)

    missing = []
    for phrase in sorted(wanted):
        # Maths reaches the DOCX as its rendered characters, so compare on the
        # words rather than on the source spelling.
        words = re.findall(r"[^\W\d_]{3,}", phrase, flags=re.UNICODE)
        needle = words[0] if words else phrase
        if needle not in blob:
            missing.append(phrase)

    report.check(
        not missing,
        "captions keep their inline formatting",
        f"flattened: {missing[:4]}",
    )


def check_caption_styles(report: Report, built: Path, label: str) -> None:
    """Figure and table captions take Word's caption styles, one each.

    A caption is the paragraph that opens with its label, "Figure 1." or
    "Table S2.". Both styles are based on Word's "Caption", so they look alike
    and a reference-doc restyles them together.
    """
    with zipfile.ZipFile(built) as archive:
        xml = archive.read("word/document.xml").decode("utf-8", "replace")
    wrong = []
    for para in re.findall(r"<w:p[ >].*?</w:p>", xml, flags=re.DOTALL):
        text = "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", para)).lstrip()
        found = re.match(r"(Figure|Table) S?\d+\.", text)
        if not found:
            continue
        style = re.search(r'<w:pStyle w:val="([^"]+)"', para)
        style = style.group(1) if style else "Normal"
        want = "ImageCaption" if found.group(1) == "Figure" else "TableCaption"
        if style != want:
            wrong.append(f"{found.group(0)} is {style}")
    report.check(
        not wrong,
        f"{label} captions take Word's caption styles",
        "; ".join(wrong[:5]),
    )


def check_alt_text(report: Report, paper: Path, built: Path) -> None:
    """A supplementary figure's alt text is its numbered caption, as plain
    text, with the caption's citations left out, since a reader of alt text
    gets the key or a number that refers to nothing."""
    if "{#fig:" not in split_source(paper)[1]:
        return
    with zipfile.ZipFile(built) as archive:
        xml = archive.read("word/document.xml").decode("utf-8")
    alts = [html.unescape(a) for a in re.findall(r'descr="([^"]*)"', xml)]
    numbered = [a for a in alts if re.match(r"Figure S\d+\. ", a)]
    keys = cited_keys((paper / "main.md").read_text())
    wrong = [
        a
        for a in numbered
        if "@" in a or "[" in a or "(" in a or " ." in a or any(k in a for k in keys)
    ]
    report.check(
        bool(numbered) and not wrong,
        "supplement: each figure's alt text is its numbered caption without citations",
        f"numbered alt texts {numbered}; with a citation or a stray space {wrong}",
    )


def check_figures_after_word(report: Report, built: Path, label: str) -> None:
    """A figure reads back with one caption after Word has saved the file.

    Word moves a bookmark that sits between paragraphs into the paragraph after
    it, and pandoc's reader then no longer sees an image paragraph followed by
    its caption, so it reads the caption a second time as a loose paragraph.
    The move is made here as Word makes it, and the copy is read back.
    """
    with zipfile.ZipFile(built) as archive:
        parts = {n: archive.read(n) for n in archive.namelist()}
    xml = parts["word/document.xml"].decode("utf-8")

    def into_next_paragraph(match: re.Match) -> str:
        marks, para = match.group(1), match.group(2)
        ppr = re.match(r"<w:p(?: [^>]*)?>(?:<w:pPr>.*?</w:pPr>)?", para, re.DOTALL)
        if ppr is None:
            return match.group(0)
        return para[: ppr.end()] + marks + para[ppr.end() :]

    moved = re.sub(
        r"((?:\s*<w:bookmarkStart [^>]*/>)+)\s*(<w:p[ >].*?</w:p>)",
        lambda m: into_next_paragraph(m) if "</w:p>" not in m.group(1) else m.group(0),
        xml,
        flags=re.DOTALL,
    )
    copy = built.parent / f"{built.stem}-as-word-saves.docx"
    with zipfile.ZipFile(copy, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, data in parts.items():
            if name == "word/document.xml":
                data = moved.encode("utf-8")
            archive.writestr(name, data)
    readback = subprocess.run(
        ["pandoc", str(copy), "--to", "markdown", "--wrap=none"],
        capture_output=True,
        text=True,
        check=False,
    ).stdout
    copy.unlink()
    loose = re.findall(r"^\*\*Figure S?\d+\.\*\*", readback, flags=re.MULTILINE)
    report.check(
        not loose,
        f"{label} figures read back with one caption after Word saves",
        f"captions read twice: {loose[:4]}",
    )


def check_checklist_anchors(report: Report, paper: Path, built: Path) -> None:
    """The checklist's promises are kept.

    Two directions. Every `checklist-` class in the manuscript becomes an anchor
    in the DOCX; and every anchor a file in checklists/ points at exists. The
    second is what notices a manuscript that stopped using the marker, which the
    first cannot see because it reads its expectations from that same manuscript.
    """
    source = (paper / "main.md").read_text()
    with zipfile.ZipFile(built) as archive:
        xml = archive.read("word/document.xml").decode("utf-8", "replace")

    tags = sorted(set(re.findall(r"\.(checklist-[\w-]+)", source)))
    if tags:
        missing = [t for t in tags if f'w:name="{t}"' not in xml]
        report.check(
            not missing, "checklist anchors reach the document", f"missing: {missing}"
        )

        # Word repairs a document whose bookmarks share a name or an id by
        # dropping some of them, so an anchor can be in the XML and still not
        # be there for the reader.
        starts = re.findall(r'<w:bookmarkStart w:id="(\d+)" w:name="([^"]*)"', xml)
        ends = set(re.findall(r'<w:bookmarkEnd w:id="(\d+)"', xml))
        names = [name for _, name in starts]
        ids = [i for i, _ in starts]
        repeated = sorted({t for t in tags if names.count(t) > 1})
        shared = sorted({i for i in ids if ids.count(i) > 1})
        unclosed = sorted(set(ids) - ends)
        report.check(
            not (repeated or shared or unclosed),
            "checklist bookmarks are unique and closed",
            f"names repeated: {repeated}; ids shared: {shared}; unclosed: {unclosed}",
        )

    cited: set[str] = set()
    for listing in sorted((paper / "checklists").glob("*.md")):
        cited |= set(re.findall(r"#(checklist-[\w-]+)", listing.read_text()))
    if cited:
        absent = sorted(a for a in cited if f'w:name="{a}"' not in xml)
        report.check(
            not absent,
            "every anchor the checklist cites exists in the document",
            f"cited but absent: {absent}",
        )


# Settings in paper.yml that a writer or the Typst theme reads, which reach
# the DOCX as custom properties holding only what the author wrote.
WRITER_SETTINGS = {"abstract-title", "toc", "toc-depth", "toc-title"}


def letter_words(text: str) -> list[str]:
    """The words of a text, letters only, so line and page numbers drop out."""
    return re.findall(r"[^\W\d_]+", text)


def holds_run(haystack: list[str], needle: list[str]) -> bool:
    """Whether needle occurs in haystack as consecutive items."""
    n = len(needle)
    return any(haystack[i : i + n] == needle for i in range(len(haystack) - n + 1))


def check_writer_settings(report: Report, paper: Path, main_docx: Path) -> None:
    """The settings paper.yml gives the writers reach the output.

    abstract-title heads the abstract and toc-title the table of contents in
    the DOCX and the PDF, and an abstract in paper.yml is printed in both;
    each line of a raw Typst header-includes reaches the .typ the PDF is
    compiled from.
    """
    meta = json.loads(
        subprocess.run(
            ["yq", "-o=json", ".", str(paper / "paper.yml")],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        or "{}"
    )
    text = pandoc_text(main_docx)
    problems = []
    if (
        meta.get("abstract")
        and meta.get("abstract-title")
        and meta["abstract-title"] not in text
    ):
        problems.append(f"no abstract headed {meta['abstract-title']!r}")
    if meta.get("toc") and meta.get("toc-title") and meta["toc-title"] not in text:
        problems.append(f"no table of contents titled {meta['toc-title']!r}")
    typ = paper / "build" / "main.typ"
    if meta.get("header-includes") and typ.exists():
        written = typ.read_text()
        lines = [
            line.strip()
            for line in str(meta["header-includes"]).splitlines()
            if line.strip() and not line.strip().startswith("```")
        ]
        problems += [
            f"header-includes line {line!r} not in main.typ"
            for line in lines
            if line not in written
        ]
    if meta.get("toc") and typ.exists() and "#outline(" not in typ.read_text():
        problems.append("no outline in main.typ")
    pdf = paper / "build" / "main.pdf"
    if pdf.exists():
        # Read in order, with the heading directly before the abstract, so a
        # word of the abstract found elsewhere in the paper does not count.
        printed = letter_words(pdf_text(pdf))
        if meta.get("abstract"):
            heading = letter_words(str(meta.get("abstract-title") or ""))
            abstract = letter_words(str(meta["abstract"]))
            if not holds_run(printed, heading + abstract):
                problems.append(
                    f"the PDF does not print the abstract under {meta.get('abstract-title')!r}"
                )
        title = str(meta.get("toc-title") or "")
        if meta.get("toc") and title and not holds_run(printed, letter_words(title)):
            problems.append(f"the PDF has no table of contents titled {title!r}")
    if problems or any(k in meta for k in WRITER_SETTINGS | {"header-includes"}):
        report.check(
            not problems,
            "settings for the writers reach the output",
            "; ".join(problems),
        )


# The word pandoc's writers head an abstract with, from pandoc's translations,
# for the languages the test papers are written in.
ABSTRACT_WORD = {"en": "Abstract", "fr": "Résumé"}


def check_abstract_heading(report: Report, paper: Path, main_docx: Path) -> None:
    """An abstract written as a .style-abstract div is headed, once.

    The heading is abstract-title from paper.yml, or the word for the
    document's language, directly before the abstract's first words: in the
    DOCX in the "Abstract Title" style an abstract in paper.yml is headed
    with, and in the PDF. An empty div, an abstract not written yet, has no
    heading in either.
    """
    source = (paper / "main.md").read_text()
    found = re.search(
        r"^:::+\s*\{\.style-abstract\}\s*\n(.*?)^:::+\s*$",
        source,
        flags=re.MULTILINE | re.DOTALL,
    )
    if not found:
        return
    meta = json.loads(
        subprocess.run(
            ["yq", "-o=json", ".", str(paper / "paper.yml")],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        or "{}"
    )
    title = str(
        meta.get("abstract-title") or ABSTRACT_WORD[str(meta.get("lang") or "en")[:2]]
    )
    paragraphs = [
        (style, text) for style, text, _ in docx_paragraphs(main_docx) if text
    ]
    headings = [
        i for i, (style, _) in enumerate(paragraphs) if style == "AbstractTitle"
    ]
    pdf = paper / "build" / "main.pdf"
    printed = letter_words(pdf_text(pdf)) if pdf.exists() else []
    first = letter_words(strip_syntax(found.group(1)))[:6]
    if not first:
        report.check(
            not headings and letter_words(title)[0] not in printed,
            "an empty abstract div has no heading, in the DOCX or the PDF",
            f"Abstract Title paragraphs: {[paragraphs[i][1] for i in headings]}",
        )
        return
    starts = [
        i for i, (_, text) in enumerate(paragraphs) if letter_words(text)[:6] == first
    ]
    problems = []
    if len(headings) != 1:
        problems.append(f"{len(headings)} Abstract Title paragraphs in the DOCX")
    if (
        not starts
        or starts[0] == 0
        or paragraphs[starts[0] - 1] != ("AbstractTitle", title)
    ):
        before = paragraphs[starts[0] - 1] if starts and starts[0] > 0 else None
        problems.append(f"the DOCX's abstract follows {before!r}")
    if pdf.exists() and not holds_run(printed, letter_words(title) + first):
        problems.append(
            f"the PDF does not print {title!r} directly before the abstract"
        )
    report.check(
        not problems,
        f"the abstract is headed {title!r} in the DOCX and the PDF",
        "; ".join(problems),
    )


def check_keywords(report: Report, paper: Path, main_docx: Path) -> None:
    """paper.yml's keywords are printed once, in a line closing the abstract.

    "Keywords: a, b, c", directly after the abstract's last words, whether the
    abstract is a .style-abstract div or given in paper.yml, in the DOCX and
    the PDF; with no keywords listed, no such line in either.
    """
    meta = json.loads(
        subprocess.run(
            ["yq", "-o=json", ".", str(paper / "paper.yml")],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        or "{}"
    )
    raw = meta.get("keywords")
    listed = raw if isinstance(raw, list) else [raw] if raw else []
    keywords = [str(k) for k in listed if str(k).strip()]
    texts = [text for _, text, _ in docx_paragraphs(main_docx) if text]
    lines = [text for text in texts if text.startswith("Keywords:")]
    pdf = paper / "build" / "main.pdf"
    printed = letter_words(pdf_text(pdf)) if pdf.exists() else []
    if not keywords:
        report.check(
            not lines and "Keywords" not in printed,
            "no keywords line when paper.yml lists none",
            f"DOCX lines: {lines}",
        )
        return
    expected = "Keywords: " + ", ".join(keywords)
    found = re.search(
        r"^:::+\s*\{\.style-abstract\}\s*\n(.*?)^:::+\s*$",
        (paper / "main.md").read_text(),
        flags=re.MULTILINE | re.DOTALL,
    )
    abstract = found.group(1) if found and found.group(1).strip() else ""
    abstract = abstract or str(meta.get("abstract") or "")
    # The last words of the abstract's last paragraph, so a short paragraph
    # is not compared with words of the one before it.
    paragraphs = [p for p in re.split(r"\n\s*\n", abstract) if letter_words(p)]
    last = letter_words(strip_syntax(paragraphs[-1]))[-6:] if paragraphs else []
    problems = []
    if lines != [expected]:
        problems.append(f"the DOCX's keywords lines are {lines}, not [{expected!r}]")
    elif last and letter_words(texts[texts.index(expected) - 1])[-len(last) :] != last:
        problems.append("the DOCX's keywords line does not follow the abstract")
    if pdf.exists():
        # A page may end between the two, and its running head and number
        # then stand between them in the text.
        head = letter_words(str(meta.get("short-title") or ""))
        line = letter_words(expected)
        if not any(holds_run(printed, last + between + line) for between in ([], head)):
            problems.append(
                "the PDF does not print the keywords line after the abstract"
            )
    report.check(
        not problems,
        "the keywords line closes the abstract, in the DOCX and the PDF",
        "; ".join(problems),
    )


def check_no_leakage(report: Report, built: Path) -> None:
    """Build settings and local paths do not travel to the journal.

    The DOCX writer stores metadata it has no core property for as a custom
    property, so the author's short title, abstract and writer settings may
    appear there; nothing else may.
    """
    allowed = {"short-title", "abstract"} | WRITER_SETTINGS
    with zipfile.ZipFile(built) as archive:
        names = archive.namelist()
        custom = (
            archive.read("docProps/custom.xml").decode("utf-8", "replace")
            if "docProps/custom.xml" in names
            else ""
        )
        blob = b"".join(archive.read(n) for n in names if n.endswith(".xml"))

    properties = set(re.findall(r'name="([^"]+)"', custom)) - {
        p for p in re.findall(r'name="(ZOTERO_PREF_\d+)"', custom)
    }
    report.check(
        properties <= allowed,
        "no build settings leak into document properties",
        f"unexpected: {sorted(properties - allowed)}",
    )
    paths = re.findall(rb"/(?:Users|home)/[\w./-]+", blob)
    report.check(not paths, "no local filesystem path leaks", str(paths[:3]))


# `![caption](path){#fig:label}` — the syntax the manuscript uses to declare a
# numbered figure.
LABELLED_FIGURE = re.compile(rf"!\[{CAPTION}\]\(([^)]+)\)\{{#(fig:[^}}\s]+)[^}}]*\}}")

# Any image, labelled or not: `![caption](path)`.
IMAGE = re.compile(rf"!\[{CAPTION}\]\(([^)\s]+)")


def figures_from_source(paper: Path) -> tuple[list[str], list[str]]:
    """Labelled figure paths in document order: main text, then supplement.

    Read from main.md, not from the engine's measurement filter. The packager
    numbers figures from that filter, so a check that also asked the filter
    would be comparing the packager against its own input and would agree with
    it however wrong both were.
    """
    main_src, supp_src = split_source(paper)

    def scan(text: str) -> list[str]:
        return [unquote(m.group(1)) for m in LABELLED_FIGURE.finditer(text)]

    return scan(main_src), scan(supp_src)


# A placeholder, `::: {#tbl:baseline}`, or a table written in the manuscript,
# whose caption line ends `{#tbl:rob}`. Both take a number in one sequence.
DECLARED_TABLE = re.compile(
    r"^(?::::*\s*\{#tbl:(?P<placeholder>[^}\s]+)"
    r"|(?::|Table:)\s.*\{#tbl:(?P<inline>[^}\s]+)[^}]*\}\s*$)",
    re.MULTILINE,
)


def tables_from_source(paper: Path) -> tuple[list[str | None], list[str | None]]:
    """The tables of the main text and the supplement, in the order numbered.

    Each is the placeholder's id, or None for a table written in the
    manuscript, which takes a number but has no file in tables/.
    """
    main_src, supp_src = split_source(paper)

    def scan(text: str) -> list[str | None]:
        return [m.group("placeholder") for m in DECLARED_TABLE.finditer(text)]

    return scan(main_src), scan(supp_src)


def table_words(path: Path) -> list[str]:
    """The words of a table's own Word file, read from its XML, not by pandoc."""
    with zipfile.ZipFile(path) as archive:
        xml = archive.read("word/document.xml").decode("utf-8", "replace")
    cells: list[str] = re.findall(r"<w:t[^>]*>([^<]*)</w:t>", xml)
    return " ".join(cells).split()


def lines_in_order(built: Path) -> list[str]:
    """A built document's text, a DOCX paragraph or a PDF line to an item.

    Read from the DOCX's XML in document order, since pandoc's plain writer
    puts a table's caption after the table, and from the PDF as pdftotext
    lays it out, with the margin's line numbers left in.
    """
    if built.suffix == ".pdf":
        return pdf_text(built).splitlines()
    with zipfile.ZipFile(built) as archive:
        xml = archive.read("word/document.xml").decode("utf-8", "replace")
    return [
        "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", para))
        for para in re.findall(r"<w:p[ >].*?</w:p>", xml, flags=re.DOTALL)
    ]


def check_tables_in_place(report: Report, paper: Path, built: Path, label: str) -> None:
    """Each placeholder's table follows its caption, before the next caption.

    The table's words are read from tables/<id>.docx itself, so the check does
    not ask the filter that copied them what it copied.
    """
    main_tables, supp_tables = tables_from_source(paper)
    halves = {
        "main": [("", main_tables)],
        "supplement": [("S", supp_tables)],
        "pdf": [("", main_tables), ("S", supp_tables)],
    }[label]
    lines = lines_in_order(built)
    caption = re.compile(r"^\s*(?:\d+\s+)?(Table|Figure) (S?\d+)\.")
    starts = [
        (i, m.group(1), m.group(2))
        for i, ln in enumerate(lines)
        if (m := caption.match(ln))
    ]
    absent = []
    for prefix, ids in halves:
        for index, table_id in enumerate(ids, start=1):
            source = paper / "tables" / f"{table_id}.docx"
            if table_id is None or not source.is_file():
                continue
            at = [
                n
                for n, (_, kind, num) in enumerate(starts)
                if kind == "Table" and num == f"{prefix}{index}"
            ]
            if not at:
                absent.append(f"no caption Table {prefix}{index}")
                continue
            first = starts[at[0]][0]
            last = starts[at[0] + 1][0] if at[0] + 1 < len(starts) else len(lines)
            between = " ".join(lines[first + 1 : last]).split()
            lost = [w for w in table_words(source) if w not in between]
            if lost:
                absent.append(
                    f"Table {prefix}{index} lacks {lost[:3]} from {source.name}"
                )
    report.check(
        not absent,
        f"{label} shows each placeholder's table under its caption",
        "; ".join(absent[:4]),
    )


def docx_paragraphs(built: Path) -> list[tuple[str, str, bool]]:
    """Each paragraph of a DOCX, a table's cells among them, in document order:
    its style, its text, and whether a new page follows it, after a page
    break or at the end of a section, since the next section starts on a
    page of its own."""
    with zipfile.ZipFile(built) as archive:
        xml = archive.read("word/document.xml").decode("utf-8", "replace")
    out = []
    for para in re.findall(r"<w:p[ >].*?</w:p>", xml, flags=re.DOTALL):
        style = re.search(r'<w:pStyle w:val="([^"]+)"', para)
        out.append(
            (
                style.group(1) if style else "Normal",
                "".join(re.findall(r"<w:t[^>]*>([^<]*)</w:t>", para)).strip(),
                'w:type="page"' in para or "<w:sectPr" in para,
            )
        )
    return out


def docx_turned(built: Path) -> list[bool]:
    """For each paragraph docx_paragraphs lists, whether its page is landscape:
    a paragraph is in the section the next w:sectPr at or after it ends."""
    with zipfile.ZipFile(built) as archive:
        xml = archive.read("word/document.xml").decode("utf-8", "replace")
    sections = [
        (m.start(), 'w:orient="landscape"' in m.group())
        for m in re.finditer(r"<w:sectPr\b.*?</w:sectPr>", xml, flags=re.DOTALL)
    ]
    return [
        next((turned for at, turned in sections if at >= m.start()), False)
        for m in re.finditer(r"<w:p[ >].*?</w:p>", xml, flags=re.DOTALL)
    ]


def landscape_tables(paper: Path) -> set[str]:
    """The ids of the tables placed inside a .landscape div in main.md."""
    found, stack = set(), []
    for line in (paper / "main.md").read_text().splitlines():
        fence = re.match(r"^\s*:::+\s*(.*?)\s*$", line)
        if fence and fence.group(1):
            stack.append("landscape" in re.findall(r"\.([\w-]+)", fence.group(1)))
            table = re.search(r"#tbl:([\w-]+)", fence.group(1))
            if table and any(stack[:-1]):
                found.add(table.group(1))
        elif fence and stack:
            stack.pop()
    return found


# The paper `make submit` is run on in each form; it has tables and figures in
# both halves and a reference list in each.
PLACEMENT_PAPER = "causal-cohort"


def check_placement(report: Report, paper: Path) -> None:
    """make submit builds the journal's manuscript in the form asked for.

    Each run is a copy of the paper with build.placement set in its paper.yml,
    built and packaged through document.mk as a paper's own `make submit`
    does. What each form means is checked on the built DOCX pair: where each
    caption stands against the reference list, whether a table's words or a
    figure's image are in the manuscript, and which files the bundle carries.
    """
    if paper.name != PLACEMENT_PAPER:
        return
    main_tables, supp_tables = tables_from_source(paper)
    main_figures, supp_figures = figures_from_source(paper)
    landscaped = landscape_tables(paper)
    report.check(
        bool(landscaped),
        "the paper submitted in each form has a table on a landscape page",
        "no table of main.md is inside a .landscape div",
    )
    journal = subprocess.run(
        ["yq", ".build.journal", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    # Every problem the packager can find is reported before the build, so
    # a missing figure, which would stop the build, and a note to a co-author,
    # which the build does not see, are named in one run.
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / paper.name
        shutil.copytree(paper, copy)
        (copy / "figures" / "flow.png").unlink()
        with (copy / "main.md").open("a") as handle:
            handle.write("\nA last [check this]{.coauthor-comment} line.\n")
        result = subprocess.run(
            [
                "make",
                "--no-print-directory",
                "-C",
                str(copy),
                "-f",
                str(ENGINE / "document.mk"),
                f"ENGINE={ENGINE}",
                "submit",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        output = result.stdout + result.stderr
        report.check(
            result.returncode != 0
            and "figures/flow.png referenced but missing" in output
            and "note(s) to a co-author remain" in output
            and "[driver]" not in output
            and not (copy / "build" / "submission").exists(),
            "make submit reports every problem before it builds anything",
            f"exit {result.returncode}\n{output[-400:]}",
        )

    for tables, figures in (
        ("end", "separate"),
        ("separate", "end"),
        ("inline", "inline"),
    ):
        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / paper.name
            shutil.copytree(paper, copy)
            coauthors = (copy / "build" / "main.docx").read_bytes()
            subprocess.run(
                [
                    "yq",
                    "-i",
                    f'.build.placement = {{"tables": "{tables}", "figures": "{figures}"}}',
                    str(copy / "paper.yml"),
                ],
                check=True,
            )
            result = subprocess.run(
                [
                    "make",
                    "--no-print-directory",
                    "-C",
                    str(copy),
                    "-f",
                    str(ENGINE / "document.mk"),
                    f"ENGINE={ENGINE}",
                    "submit",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            name = f"tables {tables}, figures {figures}"
            built = copy / "build" / "submission"
            if result.returncode != 0 or not (built / "main.docx").is_file():
                report.check(
                    False, f"make submit builds with {name}", result.stderr[-400:]
                )
                continue
            problems = []
            said = [
                f"tables {tables}: {{}}; from build.placement in paper.yml",
                f"figures {figures}: {{}}; from build.placement in paper.yml",
            ]
            for line in said:
                head, tail = line.split("{}")
                if not re.search(
                    re.escape(head) + r".*" + re.escape(tail), result.stderr
                ):
                    problems.append(f"make submit did not say: {head}…{tail}")
            if result.stderr.count("is not marked verified") != 1:
                problems.append(
                    "make submit did not warn once of the unverified profile"
                )
            if (copy / "build" / "main.docx").read_bytes() != coauthors:
                problems.append("make submit rewrote the co-authors' build/main.docx")
            with zipfile.ZipFile(
                copy / "build" / f"submission-{journal}.zip"
            ) as bundle:
                names = bundle.namelist()
            sent_tables = [n for n in names if re.match(r"TableS?\d+\.", n)]
            sent_figures = [n for n in names if re.match(r"FigureS?\d+\.", n)]
            want_tables = (
                len([t for t in main_tables + supp_tables if t])
                if tables == "separate"
                else 0
            )
            want_figures = (
                len(main_figures + supp_figures) if figures != "inline" else 0
            )
            if len(sent_tables) != want_tables:
                problems.append(
                    f"the bundle carries {len(sent_tables)} table files, not {want_tables}"
                )
            if len(sent_figures) != want_figures:
                problems.append(
                    f"the bundle carries {len(sent_figures)} figure files, not {want_figures}"
                )

            for side, prefix, table_ids, figure_srcs in (
                ("main", "", main_tables, main_figures),
                ("supplement", "S", supp_tables, supp_figures),
            ):
                docx = built / f"{side}.docx"
                paras = docx_paragraphs(docx)
                turned = docx_turned(docx)
                with zipfile.ZipFile(docx) as archive:
                    drawings = archive.read("word/document.xml").count(b"<w:drawing>")
                last_ref = max(
                    (
                        i
                        for i, (style, _, _) in enumerate(paras)
                        if style == "Bibliography"
                    ),
                    default=-1,
                )

                def at(label: str, paras: list = paras) -> list[int]:
                    return [
                        i
                        for i, (_, text, _) in enumerate(paras)
                        if text.startswith(label)
                    ]

                for index, table_id in enumerate(table_ids, start=1):
                    if table_id is None:
                        continue
                    label = f"Table {prefix}{index}."
                    where = at(label)
                    words = table_words(paper / "tables" / f"{table_id}.docx")
                    after = (
                        " ".join(text for _, text, _ in paras[where[0] + 1 :]).split()
                        if where
                        else []
                    )
                    if len(where) != 1:
                        problems.append(f"{side}: {label} printed {len(where)} times")
                        continue
                    shown = all(w in after for w in words)
                    if tables == "separate" and any(
                        w in after for w in words if w.startswith(("row", "total"))
                    ):
                        problems.append(f"{side}: {label}'s table is in the manuscript")
                    if tables != "separate" and not shown:
                        problems.append(
                            f"{side}: {label}'s table is not under its caption"
                        )
                    if tables == "end" and (
                        where[0] < last_ref or not paras[where[0] - 1][2]
                    ):
                        problems.append(
                            f"{side}: {label} is not after the references on a page of its own"
                        )
                    if tables != "end" and where[0] > last_ref >= 0:
                        problems.append(f"{side}: {label} is not in place")
                    if tables != "separate" and turned[where[0]] != (
                        table_id in landscaped
                    ):
                        problems.append(
                            f"{side}: {label} is {'' if turned[where[0]] else 'not '}"
                            "on a landscape page"
                        )
                for index, _ in enumerate(figure_srcs, start=1):
                    label = f"Figure {prefix}{index}."
                    where = at(label)
                    if len(where) != 1:
                        problems.append(f"{side}: {label} printed {len(where)} times")
                        continue
                    if figures == "end" and where[0] < last_ref:
                        problems.append(f"{side}: {label} is not after the references")
                    if figures != "end" and where[0] > last_ref >= 0:
                        problems.append(f"{side}: {label} is not in place")
                if figures == "end" and figure_srcs:
                    first = at(f"Figure {prefix}1.")[0]
                    if not paras[first - 1][2]:
                        problems.append(f"{side}: the legends do not start a page")
                want = len(figure_srcs) if figures == "inline" else 0
                if drawings != want:
                    problems.append(
                        f"{side}: {drawings} images in the manuscript, not {want}"
                    )
            report.check(
                not problems,
                f"make submit builds the journal's manuscript with {name}",
                "; ".join(problems[:5]),
            )
            check_caption_styles(report, built / "main.docx", f"submission with {name}")


# A figure the author may keep in a format Word or Typst cannot show, which
# the build shows through the PNG beside it.
STAND_IN_FORMATS = {".pdf", ".eps", ".tif", ".tiff"}


def check_unlabelled_in_place(report: Report, paper: Path) -> None:
    """A figure without a {#fig:} label stays in place in every form.

    Only a labelled figure is numbered and packaged, so make submit, asked
    for figures at the end or as separate files, takes the labelled figure's
    image out of the manuscript and leaves the unlabelled one where it
    stands, on a copy of the shortest paper with one of each appended.
    """
    if paper.name != RULES_PAPER:
        return
    source = (paper / "main.md").read_text()
    for form in ("end", "separate"):
        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / paper.name
            shutil.copytree(paper, copy)
            (copy / "main.md").write_text(
                source
                + "\n![A labelled figure.](figures/labelled.png){#fig:labelled}\n"
                + "\n![An unlabelled figure.](figures/unlabelled.png)\n"
            )
            (copy / "figures").mkdir(exist_ok=True)
            for name, colour in (
                ("labelled", (200, 20, 20)),
                ("unlabelled", (20, 20, 200)),
            ):
                (copy / "figures" / f"{name}.png").write_bytes(tiny_png(colour))
            subprocess.run(
                [
                    "yq",
                    "-i",
                    f'.build.placement = {{"figures": "{form}"}}',
                    str(copy / "paper.yml"),
                ],
                check=True,
            )
            result = subprocess.run(
                [
                    "make",
                    "--no-print-directory",
                    "-C",
                    str(copy),
                    "-f",
                    str(ENGINE / "document.mk"),
                    f"ENGINE={ENGINE}",
                    "submit",
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            built = copy / "build" / "submission" / "main.docx"
            media: list[bytes] = []
            if built.is_file():
                with zipfile.ZipFile(built) as archive:
                    media = [
                        archive.read(n)
                        for n in archive.namelist()
                        if n.startswith("word/media/")
                    ]
            report.check(
                result.returncode == 0
                and media == [(copy / "figures" / "unlabelled.png").read_bytes()],
                f"figures {form}: the unlabelled figure alone stays in the manuscript",
                f"exit {result.returncode}; {len(media)} images in the DOCX\n{result.stderr[-300:]}",
            )


# A figure, a panel figure of two images, and a figure after it, appended to
# the shortest paper; pandoc-crossref numbers them 1, 2 and 3.
PANEL_SOURCE = """
![The first figure.](figures/one.png){#fig:one}

::: {#fig:panel}
![The first panel.](figures/pa.png){#fig:pa}

![The second panel.](figures/pb.png){#fig:pb}

A figure in two panels.
:::

![The third figure.](figures/three.png){#fig:three}

As @fig:one, @fig:panel, @fig:pa and @fig:three show.

# Supplementary material {#sec:supp}

![A supplementary figure.](figures/s1.png){#fig:s1}

::: {#fig:spanel}
![The first supplementary panel.](figures/sa.png){#fig:sa}

![The second supplementary panel.](figures/sb.png){#fig:sb}

A supplementary figure in two panels.
:::

See @fig:spanel and @fig:sb.
"""
PANEL_FIGURES = {
    "one": (200, 20, 20),
    "pa": (20, 200, 20),
    "pb": (20, 20, 200),
    "three": (200, 200, 20),
    "s1": (20, 200, 200),
    "sa": (200, 20, 200),
    "sb": (90, 90, 90),
}


def check_panel_figures(report: Report, paper: Path) -> None:
    """A panel figure is one figure in make submit, as the manuscript prints it.

    Its images are sent as Figure2a and Figure2b and the figure after it as
    Figure3, compared by content; where figures go at the end or as separate
    files its legend is its caption, once, with no legend for a panel; and it
    counts once against a journal's cap. On a copy of the shortest paper.

    In the copy co-authors read, its caption opens with the bold label every
    caption has and gives each panel's caption after its letter, a reference
    to a panel prints "Figure 2a", and build/numbering.tsv lists the figure
    and each of its panels.
    """
    if paper.name != RULES_PAPER:
        return
    source = (paper / "main.md").read_text() + PANEL_SOURCE
    art = {f"figures/{name}.png": tiny_png(rgb) for name, rgb in PANEL_FIGURES.items()}
    want = {
        "Figure1.png": art["figures/one.png"],
        "Figure2a.png": art["figures/pa.png"],
        "Figure2b.png": art["figures/pb.png"],
        "Figure3.png": art["figures/three.png"],
        "FigureS1.png": art["figures/s1.png"],
        "FigureS2a.png": art["figures/sa.png"],
        "FigureS2b.png": art["figures/sb.png"],
    }
    legend = (
        "Figure 2. A figure in two panels. (a) The first panel. (b) The second panel."
    )
    supp_legends = [
        "Figure S1. A supplementary figure.",
        (
            "Figure S2. A supplementary figure in two panels. (a) The first supplementary "
            "panel. (b) The second supplementary panel."
        ),
    ]

    def captions(built: Path) -> list[str]:
        if not built.is_file():
            return []
        return [
            text.replace(" ", " ")
            for style, text, _ in docx_paragraphs(built)
            if text and (style == "ImageCaption" or text.startswith(("As ", "See ")))
        ]

    def build(
        tmp: str, form: str, target: str
    ) -> tuple[Path, subprocess.CompletedProcess]:
        copy = Path(tmp) / paper.name
        shutil.copytree(paper, copy)
        (copy / "main.md").write_text(source)
        for rel, data in art.items():
            (copy / rel).parent.mkdir(exist_ok=True)
            (copy / rel).write_bytes(data)
        subprocess.run(
            [
                "yq",
                "-i",
                f'.build.placement = {{"figures": "{form}"}}',
                str(copy / "paper.yml"),
            ],
            check=True,
        )
        result = subprocess.run(
            [
                "make",
                "--no-print-directory",
                "-C",
                str(copy),
                "-f",
                str(ENGINE / "document.mk"),
                f"ENGINE={ENGINE}",
                target,
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        return copy, result

    with tempfile.TemporaryDirectory() as tmp:
        copy, result = build(tmp, "inline", "docx")
        record = copy / "build" / "numbering.tsv"
        rows = record.read_text().splitlines() if record.is_file() else []
        main = captions(copy / "build" / "main.docx")
        supplement = captions(copy / "build" / "supplement.docx")
        alt = []
        if (copy / "build" / "supplement.docx").is_file():
            with zipfile.ZipFile(copy / "build" / "supplement.docx") as archive:
                xml = archive.read("word/document.xml").decode("utf-8", "replace")
            alt = re.findall(r'<wp:docPr [^>]*descr="([^"]*)"', xml)
        # Under each panel's image, its letter in the caption style.
        report.check(
            result.returncode == 0
            and rows
            == [
                "fig:one\tFigure 1",
                "fig:panel\tFigure 2",
                "fig:pa\tFigure 2a",
                "fig:pb\tFigure 2b",
                "fig:three\tFigure 3",
                "fig:s1\tFigure S1",
                "fig:spanel\tFigure S2",
                "fig:sa\tFigure S2a",
                "fig:sb\tFigure S2b",
            ]
            and main
            == [
                "Figure 1. The first figure.",
                "a",
                "b",
                legend,
                "Figure 3. The third figure.",
                "As Figure 1, Figure 2, Figure 2a and Figure 3 show.",
            ]
            and supplement
            == [
                supp_legends[0],
                "a",
                "b",
                supp_legends[1],
                "See Figure S2 and Figure S2b.",
            ]
            and alt[1:3]
            == [
                "Figure S2a. The first supplementary panel.",
                "Figure S2b. The second supplementary panel.",
            ],
            "a panel figure's caption, references and numbering record, "
            "in the main text and the supplement",
            f"exit {result.returncode}; numbering {rows}; main {main}; "
            f"supplement {supplement}; alt text {alt}\n{result.stderr[-300:]}",
        )
    for form in ("end", "separate"):
        with tempfile.TemporaryDirectory() as tmp:
            copy, result = build(tmp, form, "submit")
            bundles = list((copy / "build").glob("submission-*.zip"))
            sent = (
                {
                    name: data
                    for name, data in bundle_files(bundles[0]).items()
                    if name.startswith("Figure")
                }
                if bundles
                else {}
            )
            built = copy / "build" / "submission" / "main.docx"
            legends = (
                [
                    text
                    for style, text, _ in docx_paragraphs(built)
                    if style == "ImageCaption" and text
                ]
                if built.is_file()
                else []
            )
            numbers = [re.match(r"Figure (\d+)\.", text) for text in legends]
            supplement = [
                text
                for text in captions(copy / "build" / "submission" / "supplement.docx")
                if text.startswith("Figure") or len(text) == 1
            ]
            report.check(
                result.returncode == 0
                and sent == want
                and [m.group(1) if m else text for m, text in zip(numbers, legends)]
                == ["1", "2", "3"]
                and legends[1] == legend
                and supplement == supp_legends,
                f"figures {form}: a panel figure is sent as Figure2a and Figure2b, "
                "or FigureS2a and FigureS2b, its caption the one legend",
                f"exit {result.returncode}; sent {sorted(sent)}; legends {legends}; "
                f"supplement {supplement}\n{result.stderr[-300:]}",
            )
    with tempfile.TemporaryDirectory() as tmp:
        for cap, code in ((3, 0), (2, 5)):
            result, _ = package_copy(
                paper,
                Path(tmp),
                "caps",
                profile=profile_text("caps", f"figure_rules:\n  max_figures: {cap}\n"),
                files={**art, "main.md": source.encode()},
                extra=("--check",),
            )
            report.check(
                result.returncode == code
                and (
                    code == 0
                    or "3 figures exceeds the Caps limit of 2" in result.stderr
                ),
                f"a panel figure counts once against a cap of {cap} figures",
                f"exit {result.returncode}\n{result.stderr[-300:]}",
            )


def tiny_png(rgb: tuple[int, int, int]) -> bytes:
    """A PNG of four by four pixels of one colour."""
    raw = b"".join(b"\x00" + bytes(rgb) * 4 for _ in range(4))

    def chunk(kind: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(kind + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", crc)

    header = struct.pack(">IIBBBBB", 4, 4, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


def check_figure_stand_ins(report: Report, paper: Path, main_docx: Path) -> None:
    """A figure given as PDF, EPS or TIFF with a PNG beside it shows the PNG.

    Compared by content in the DOCX, whose media must hold the PNG and not
    the original, and by path in the .typ the PDF is compiled from.
    """
    main_figures, supp_figures = figures_from_source(paper)
    given = [
        f
        for f in main_figures + supp_figures
        if Path(f).suffix.lower() in STAND_IN_FORMATS
        and (paper / Path(f).with_suffix(".png")).is_file()
    ]
    if not given:
        return
    with zipfile.ZipFile(main_docx) as archive:
        media = [
            archive.read(n) for n in archive.namelist() if n.startswith("word/media/")
        ]
    typ = paper / "build" / "main.typ"
    typst = typ.read_text() if typ.is_file() else ""
    problems = []
    for f in given:
        png = Path(f).with_suffix(".png")
        if f in main_figures and (paper / png).read_bytes() not in media:
            problems.append(f"the DOCX lacks {png}")
        if f in main_figures and (paper / f).read_bytes() in media:
            problems.append(f"the DOCX embeds {f}")
        if f'image("{png}"' not in typst:
            problems.append(f"the .typ does not show {png}")
    report.check(
        not problems,
        "a figure given as PDF, EPS or TIFF shows the PNG beside it",
        "; ".join(problems),
    )


def check_bundle(report: Report, paper: Path) -> None:
    """The submission bundle carries the manuscript's own numbering.

    Figures are compared by content, not by name, because the question is
    whether Figure1 is the figure the manuscript calls Figure 1 — which is
    exactly what sorting filenames gets wrong.
    """
    journal = ""
    if (paper / "paper.yml").exists():
        match = re.search(
            r"^\s*journal:\s*(\S+)", (paper / "paper.yml").read_text(), re.MULTILINE
        )
        journal = match.group(1).strip("\"'") if match else ""
    main_figures, supp_figures = figures_from_source(paper)
    if not journal or not (main_figures or supp_figures):
        return

    # A paper with notes to a co-author must not be packaged, so the bundle
    # is checked on a copy whose notes have been resolved.
    source = (paper / "main.md").read_text()
    if not NOTE_SPAN.search(source):
        check_bundle_of(report, paper, journal)
        return
    check_notes_stop(report, paper, journal, source)
    with tempfile.TemporaryDirectory() as tmp:
        resolved = Path(tmp) / paper.name
        shutil.copytree(paper, resolved)
        (resolved / "main.md").write_text(NOTE_SPAN.sub("", source))
        check_bundle_of(report, resolved, journal)


# A note to a co-author, `[text]{.coauthor-comment …}`, whose text may hold a
# bracketed span one level deep.
NOTE_SPAN = re.compile(rf"\[{CAPTION}\]\{{\.coauthor-comment[^}}]*\}}")


def check_notes_stop(report: Report, paper: Path, journal: str, source: str) -> None:
    """Packaging stops while a note remains, naming each note's line."""
    lines = [
        number
        for number, line in enumerate(source.splitlines(), start=1)
        for _ in NOTE_SPAN.finditer(line)
    ]
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "bundle.zip"
        result = subprocess.run(
            [
                "python3",
                str(ENGINE / "rename_for_submission.py"),
                "--paper-root",
                str(paper),
                "--journal",
                journal,
                "--out",
                str(out),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        named = re.findall(r"main\.md, line (\d+): \[", result.stderr)
        # A note given as `note` is named by its note, not by the text it is about.
        unnamed = [
            n["text"]
            for n in notes_in(source)
            if n["anchor"] and f": {n['text']}]" not in result.stderr
        ]
        report.check(
            result.returncode == 5
            and named == [str(n) for n in lines]
            and not unnamed
            and not out.exists(),
            "packaging stops while a note to a co-author remains, naming each line",
            f"exit {result.returncode}; notes on lines {lines}; named {named}; "
            f"notes not named by their text: {unnamed}",
        )


def check_bundle_of(report: Report, paper: Path, journal: str) -> None:
    main_figures, supp_figures = figures_from_source(paper)
    profile = ENGINE / "styles" / "submission-rules" / f"{journal}.yml"
    out = paper / "build" / f"submission-{journal}.zip"
    result = subprocess.run(
        [
            "python3",
            str(ENGINE / "rename_for_submission.py"),
            "--paper-root",
            str(paper),
            "--journal",
            journal,
            "--out",
            str(out),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if result.returncode != 0 or not out.exists():
        report.check(False, "the submission bundle builds", result.stderr.strip())
        return

    # The formats the profile states, read here rather than asked of the
    # packager. A figure kept as PDF, EPS or TIFF is sent as the PNG beside
    # it only when the profile names formats that leave out the original and
    # take in the PNG.
    stated = {
        format_name(f)
        for f in json.loads(
            subprocess.run(
                [
                    "yq",
                    "-o=json",
                    "[.figure_rules.format // []] | flatten",
                    str(profile),
                ],
                capture_output=True,
                text=True,
                check=True,
            ).stdout
        )
    }

    def expected(src: str) -> Path:
        path = paper / src
        png = path.with_suffix(".png")
        if (
            path.suffix.lower() in STAND_IN_FORMATS
            and stated
            and format_name(path.suffix) not in stated
            and "png" in stated
            and png.is_file()
        ):
            return png
        return path

    with zipfile.ZipFile(out) as bundle:
        names = set(bundle.namelist())
        problems = []
        for prefix, sources in (("Figure", main_figures), ("FigureS", supp_figures)):
            for index, src in enumerate(sources, start=1):
                packaged = [n for n in names if n.startswith(f"{prefix}{index}.")]
                if not packaged:
                    problems.append(f"{prefix}{index} missing")
                    continue
                if bundle.read(packaged[0]) != expected(src).read_bytes():
                    problems.append(f"{prefix}{index} is not {expected(src).name}")
        extra = len([n for n in names if re.match(r"FigureS?\d+\.", n)]) - (
            len(main_figures) + len(supp_figures)
        )
        # Tables travel as files only in the separate form, read from
        # paper.yml, else the profile, else separate; the manuscript holds
        # them otherwise.
        tables_form = (
            subprocess.run(
                [
                    "yq",
                    '.build.placement.tables // ""',
                    str(paper / "paper.yml"),
                ],
                capture_output=True,
                text=True,
                check=True,
            ).stdout.strip()
            or subprocess.run(
                ["yq", '.placement.tables // "separate"', str(profile)],
                capture_output=True,
                text=True,
                check=True,
            ).stdout.strip()
        )
        main_tables, supp_tables = tables_from_source(paper)
        for prefix, ids in (("Table", main_tables), ("TableS", supp_tables)):
            for index, table_id in enumerate(ids, start=1):
                if table_id is None:
                    continue
                packaged = [n for n in names if n.startswith(f"{prefix}{index}.")]
                source = paper / "tables" / f"{table_id}.docx"
                if tables_form != "separate":
                    if packaged:
                        problems.append(
                            f"{prefix}{index} packaged, though tables are {tables_form}"
                        )
                elif not packaged or not source.is_file():
                    problems.append(f"{prefix}{index} missing")
                elif bundle.read(packaged[0]) != source.read_bytes():
                    problems.append(f"{prefix}{index} is not {source.name}")
                elif Path(packaged[0]).suffix != ".docx":
                    problems.append(f"{prefix}{index} is not a .docx")
        if extra > 0:
            problems.append(
                f"{extra} figure(s) packaged that the manuscript does not declare"
            )
    report.check(
        not problems,
        "the bundle numbers figures and tables as the manuscript does",
        "; ".join(problems),
    )

    # Only a labelled figure is packaged, so every other image in the source,
    # an unlabelled figure or one set in the text, must be named in a warning,
    # each on a line of its own with the lines of main.md that show it.
    left_out: dict[str, list[int]] = {}
    for number, line in enumerate((paper / "main.md").read_text().splitlines(), 1):
        for match in IMAGE.finditer(line):
            src = unquote(match.group(1))
            if src not in main_figures + supp_figures:
                left_out.setdefault(src, []).append(number)
    unnamed = [
        src
        for src, lines in left_out.items()
        if not re.search(
            rf"main\.md, lines? {', '.join(map(str, lines))}: {re.escape(src)}, ",
            result.stderr,
        )
    ]
    report.check(
        not unnamed,
        "every image the bundle leaves out is named on its own line, with its line",
        f"not named: {unnamed}\n{result.stderr[-400:]}",
    )

    # The checklists paper.yml names, or without that list the profile's,
    # each read from the profile and paper.yml here rather than asked of the
    # packager.
    rules = subprocess.run(
        [
            "yq",
            "-o=json",
            ".checklist_required // []",
            str(profile),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    own = subprocess.run(
        ["yq", "-o=json", ".build.checklists", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    )
    wanted = json.loads(own.stdout)
    if wanted is None:
        wanted = json.loads(rules.stdout)
    absent = [s for s in wanted if not any(n.startswith(f"{s}-") for n in names)]
    report.check(
        not absent,
        "the bundle carries every checklist the paper names",
        f"missing: {absent}",
    )

    # Over a limit, packaging stops and names the one way past it a paper has:
    # the limit in paper.yml, since `make submit` takes no options.
    with tempfile.TemporaryDirectory() as tmp:
        over = Path(tmp) / paper.name
        shutil.copytree(paper, over)
        subprocess.run(
            ["yq", "-i", ".build.limits.main_text = 1", str(over / "paper.yml")],
            check=True,
        )
        stopped = subprocess.run(
            [
                "python3",
                str(ENGINE / "rename_for_submission.py"),
                "--paper-root",
                str(over),
                "--journal",
                journal,
                "--out",
                str(over / "build" / "over.zip"),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
    report.check(
        stopped.returncode == 5
        and "build.limits in paper.yml" in stopped.stderr
        and "--" not in stopped.stderr.split("ERROR", 1)[-1],
        "over a limit, packaging stops and points at build.limits in paper.yml",
        stopped.stderr.strip()[-300:],
    )

    # A profile not checked against its page must say so when it is used.
    if journal in AWAITING_RECHECK:
        report.check(
            "is not marked verified" in result.stderr,
            f"packaging for {journal}, whose profile awaits a check, says so",
            result.stderr.strip()[:300],
        )

    # Figure formats a journal's own page names as accepted, quoted here
    # independently of its profile, for the journals the test papers submit to.
    # A profile that states no format must accept every figure: a format its
    # page does not name would be the engine's guess.
    accepted = PAGE_FIGURE_FORMATS.get(journal)
    sent = [expected(f) for f in main_figures + supp_figures]
    formats = {format_name(p.suffix) for p in sent}
    if not stated or (accepted and formats <= accepted):
        figures = {p.name for p in sent}
        warned = [
            name
            for name in re.findall(r"WARN: (\S+) is \.\w+; .* asks for", result.stderr)
            if name in figures
        ]
        report.check(
            not warned,
            f"figures in a format {journal} accepts pass without a warning",
            f"warned about {warned[:3]}",
        )

    # A profile holds only the names its journal's page states, so packaging
    # with one that states none says the names are the engine's.
    names_files = subprocess.run(
        ["yq", ".file_naming // {} | length", str(profile)],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    if names_files == "0":
        report.check(
            "names no files, so these are the engine's names" in result.stderr,
            f"packaging for {journal}, whose profile names no files, says so",
            result.stderr.strip()[-300:],
        )


def format_name(ext: str) -> str:
    """A format by one name: .tif and .tiff are one format, as are .jpg and .jpeg."""
    ext = ext.lstrip(".").lower()
    return {"tif": "tiff", "jpeg": "jpg"}.get(ext, ext)


# IJE, https://academic.oup.com/ije/pages/General_Instructions: "Please do not
# submit figures in PDF, docx or pptx format", asking for an image format such
# as eps, tiff, png or jpg.
PAGE_FIGURE_FORMATS = {"ije": {"eps", "tiff", "png", "jpg"}}

# Where a journal's own page puts tables and figures, quoted here
# independently of its profile, as the reports of reading each page returned
# the sentence. AJE, https://academic.oup.com/aje/pages/Instructions_To_Authors:
# "Tables should be submitted in the main manuscript file at the end of the
# document, after the references." Nature Medicine,
# https://www.nature.com/nm/submission-guidelines/aip-and-formatting: "Please
# include tables at the end of your text document." EHP,
# https://researcher-resources.acs.org/publish/author_guidelines?coden=evhpaz:
# "Figures, charts, tables, schemes, and equations should be embedded in the
# text at the point of relevance." A kind a page does not place is separate.
PAGE_PLACEMENT = {
    "aje": "end separate",
    "nature-medicine": "end separate",
    "ehp": "inline inline",
}

# Profiles found wrong against their page and corrected from one sentence of
# it, whose other values nobody has read again: until someone does, packaging
# for them must warn.
AWAITING_RECHECK = {"ije"}

# The packager's rules that no single paper exercises are checked once, on
# copies of the shortest paper.
RULES_PAPER = "editorial"


def package_copy(
    paper: Path,
    tmp: Path,
    journal: str,
    profile: str | None = None,
    edits: tuple[str, ...] = (),
    files: dict[str, bytes] | None = None,
    extra: tuple[str, ...] = (),
    drop: tuple[str, ...] = (),
) -> tuple[subprocess.CompletedProcess, Path]:
    """Package a copy of the paper through a copy of the packager.

    The packager reads profiles from beside itself, so a profile for a rule no
    journal's page states goes into the copy, as `profile`, saved as
    <journal>.yml. `edits` are yq expressions applied to the copy's paper.yml,
    and `files` are written into the copy, by path, before packaging, after
    the paths in `drop` are removed. `extra` are further arguments to the
    packager.
    """
    case = Path(tempfile.mkdtemp(dir=tmp))
    engine = case / "engine"
    (engine / "filters").mkdir(parents=True)
    shutil.copy2(ENGINE / "rename_for_submission.py", engine)
    shutil.copy2(STATS_FILTER, engine / "filters")
    profiles = engine / "styles" / "submission-rules"
    shutil.copytree(ENGINE / "styles" / "submission-rules", profiles)
    if profile is not None:
        (profiles / f"{journal}.yml").write_text(profile)
    copy = case / paper.name
    shutil.copytree(paper, copy)
    for expression in edits:
        subprocess.run(["yq", "-i", expression, str(copy / "paper.yml")], check=True)
    for rel in drop:
        (copy / rel).unlink()
    for rel, data in (files or {}).items():
        (copy / rel).parent.mkdir(parents=True, exist_ok=True)
        (copy / rel).write_bytes(data)
    out = copy / "build" / f"submission-{journal}.zip"
    result = subprocess.run(
        [
            "python3",
            str(engine / "rename_for_submission.py"),
            "--paper-root",
            str(copy),
            "--journal",
            journal,
            "--out",
            str(out),
            *extra,
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    return result, out


def check_empty_supplement_packaged(report: Report, paper: Path) -> None:
    """A supplement heading with nothing after it is no supplement to package.

    The build writes no supplementary DOCX for it, so the packager must
    neither send one nor warn that the build did not give it one.
    """
    with tempfile.TemporaryDirectory() as tmp:
        result, out = package_copy(paper, Path(tmp), "aje")
        sent = bundle_files(out)
        report.check(
            result.returncode == 0
            and bool(sent)
            and not any("supplement" in name for name in sent)
            and "supplement" not in result.stderr,
            "an empty supplement is packaged as none, without a word",
            f"exit {result.returncode}; sent {sorted(sent)}\n{result.stderr[-300:]}",
        )


def bundle_files(out: Path) -> dict[str, bytes]:
    if not zipfile.is_zipfile(out):
        return {}
    with zipfile.ZipFile(out) as bundle:
        return {name: bundle.read(name) for name in bundle.namelist()}


def check_packager_rules(report: Report, paper: Path) -> None:
    if paper.name != RULES_PAPER:
        return
    journal = subprocess.run(
        ["yq", ".build.journal", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    ).stdout.strip()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)

        # The bundle of a paper without a supplement leaves one out, even
        # when build/ holds a supplementary DOCX from an earlier build.
        if "{#sec:supp" not in (paper / "main.md").read_text():
            stale = b"a supplementary DOCX left by an earlier build"
            result, out = package_copy(
                paper, work, journal, files={"build/supplement.docx": stale}
            )
            shipped = [n for n, b in bundle_files(out).items() if b == stale]
            report.check(
                result.returncode == 0 and out.exists() and not shipped,
                "a paper without a supplement is packaged without one",
                f"exit {result.returncode}; shipped {shipped}\n{result.stderr[-300:]}",
            )

        # A profile names a file's stem; the file keeps its own extension, since
        # the packager converts nothing.
        letter = b"%PDF-1.4\n"
        result, out = package_copy(
            paper,
            work,
            "names",
            profile="journal_key: names\ndisplay_name: Names\nfile_naming:\n"
            "  main_docx: Main\n  cover_letter: cover-letter.docx\n",
            files={"cover-letter.pdf": letter},
        )
        files = bundle_files(out)
        main_docx = (paper / "build" / "main.docx").read_bytes()
        report.check(
            files.get("cover-letter.pdf") == letter
            and files.get("Main.docx") == main_docx,
            "a file named by the profile keeps its own extension",
            f"bundle holds {sorted(files)}\n{result.stderr[-300:]}",
        )

        # Each kind takes its form from build.placement in paper.yml, else
        # from the profile, else separate, and packaging says which and why.
        place = profile_text("place", "placement:\n  tables: end\n")
        for edits, says, prints in (
            (
                (),
                [
                    "tables end: at the end of the manuscript",
                    "; from the place profile",
                    "figures separate: legends in place",
                    "; from the engine's default, as neither build.placement",
                ],
                "end separate",
            ),
            (
                ('.build.placement = {"figures": "inline"}',),
                [
                    "tables end: at the end of the manuscript",
                    "figures inline: in place in the manuscript",
                    "; from build.placement in paper.yml",
                ],
                "end inline",
            ),
        ):
            result, out = package_copy(paper, work, "place", profile=place, edits=edits)
            asked, _ = package_copy(
                paper, work, "place", profile=place, edits=edits, extra=("--check",)
            )
            report.check(
                result.returncode == 0
                and all(s in result.stderr for s in says)
                and asked.stdout.strip() == prints,
                f"packaging names each form and its source, {prints}",
                "missing: "
                + "; ".join(s for s in says if s not in result.stderr)
                + f"\n--placement printed {asked.stdout.strip()!r}",
            )

        # The journals whose page places tables or figures get that form from
        # their profile when paper.yml asks for none.
        for key, forms in PAGE_PLACEMENT.items():
            asked, _ = package_copy(paper, work, key, extra=("--check",))
            report.check(
                asked.stdout.strip() == forms,
                f"the {key} profile places tables and figures as its page does, {forms}",
                f"--placement printed {asked.stdout.strip()!r}\n{asked.stderr[-200:]}",
            )

        # A figure kept as TIFF or EPS beside its PNG is sent in the format
        # the profile asks for, or as the original when it states none or
        # accepts neither, whichever of the two the manuscript names.
        source = (paper / "main.md").read_text()
        for name, fmt, written, sent in (
            ("the original when asked for", "[tiff]", "a.tif", "a.tif"),
            ("the PNG when only it is asked for", "[png]", "a.tif", "a.png"),
            ("the original when no format is stated", "", "a.png", "a.eps"),
            (
                "the original, warned about, when neither is asked for",
                "[jpg]",
                "a.tif",
                "a.tif",
            ),
        ):
            body = f"figure_rules:\n  format: {fmt}\n" if fmt else ""
            result, out = package_copy(
                paper,
                work,
                "formats",
                profile=profile_text("formats", body),
                files={
                    "main.md": f"{source}\n![A.](figures/{written}){{#fig:a}}\n".encode(),
                    "figures/a.png": b"png",
                    f"figures/{'a.tif' if 'tif' in written else 'a.eps'}": (
                        b"tiff" if "tif" in written else b"eps"
                    ),
                },
            )
            files = bundle_files(out)
            ext = Path(sent).suffix
            warned = f"{sent} is {ext}; Formats asks for" in result.stderr
            report.check(
                files.get(f"Figure1{ext}")
                == {".tif": b"tiff", ".png": b"png", ".eps": b"eps"}[ext]
                and warned == (fmt == "[jpg]"),
                f"a figure kept beside its PNG is sent as {name}",
                f"bundle holds {sorted(files)}\n{result.stderr[-300:]}",
            )

        # A checklist name without {std} gives two checklists one name, and
        # packaging must stop rather than send the journal one of them.
        result, out = package_copy(
            paper,
            work,
            "onename",
            profile="journal_key: onename\ndisplay_name: One name\nfile_naming:\n"
            "  checklist: reporting-summary.pdf\n",
            edits=('.build.checklists = ["strobe", "record"]',),
            files={
                "checklists/strobe.md": b"strobe",
                "checklists/record.md": b"record",
            },
        )
        report.check(
            result.returncode == 5
            and "strobe.md and record.md would both be packaged" in result.stderr
            and not out.exists(),
            "two files given one name stop packaging",
            f"exit {result.returncode}\n{result.stderr[-300:]}",
        )

        # A limit the packager cannot read must stop it and be named, never be
        # skipped: under a key it does not know, or written with a separator.
        for edit, named in (
            ('.build.limits = {"main-text": 10}', "main-text"),
            ('.build.limits.main_text = "4,000"', "4,000"),
        ):
            result, out = package_copy(paper, work, journal, edits=(edit,))
            report.check(
                result.returncode == 5
                and named in result.stderr
                and "Traceback" not in result.stderr,
                f"a limit written as {named!r} stops packaging and is named",
                f"exit {result.returncode}\n{result.stderr[-300:]}",
            )

        # `make submit` asks for a .zip whatever the profile's form, so a tar
        # bundle and a folder must take their own names.
        result, out = package_copy(
            paper,
            work,
            "tarform",
            profile="journal_key: tarform\ndisplay_name: Tar\nbundle_format: tar\n",
        )
        tar = out.with_name("submission-tarform.tar.gz")
        holds = False
        if tar.is_file():
            with tarfile.open(tar) as archive:
                holds = any(n.endswith("manuscript.docx") for n in archive.getnames())
        report.check(
            holds and not list(out.parent.glob("*.zip*")),
            "a tar bundle is written as submission-<journal>.tar.gz",
            f"build holds {sorted(p.name for p in out.parent.glob('submission-*'))}",
        )
        result, out = package_copy(
            paper,
            work,
            "dirform",
            profile="journal_key: dirform\ndisplay_name: Folder\nbundle_format: none\n",
        )
        folder = out.with_name("submission-dirform")
        report.check(
            (folder / "manuscript.docx").is_file() and not out.exists(),
            "a folder bundle is written as submission-<journal>",
            f"build holds {sorted(p.name for p in out.parent.glob('submission-*'))}",
        )


def profile_text(key: str, body: str = "") -> str:
    """A throwaway journal profile holding `body` beside the two keys required."""
    return f"journal_key: {key}\ndisplay_name: {key.title()}\n{body}"


def words_of(text: str) -> list[str]:
    """The words a reader counts: runs between spaces that hold a letter or a
    digit, in any script, so a dash standing alone is not one."""
    return [w for w in text.split() if re.search(r"[^\W_]", w)]


def main_text_words(source: str) -> list[str]:
    """The main text's words as main.md writes them: before the supplement,
    without the abstract's div or the reference list's, attribute blocks or
    the fences of divs, with a figure's caption once and not its path."""
    marker = re.search(r"^#+\s.*\{#sec:supp[^}]*\}\s*$", source, re.MULTILINE)
    main = source[: marker.start()] if marker else source
    main = re.sub(r"!\[([^\]]*)\]\([^)]*\)", r"\1", main)
    main = re.sub(
        r"^:::+ *\{[^}]*\.style-abstract[^}]*\}.*?^:::+ *$",
        " ",
        main,
        flags=re.DOTALL | re.MULTILINE,
    )
    main = re.sub(r"^:::+.*$", " ", main, flags=re.MULTILINE)
    main = re.sub(r"\{[^}]*\}", " ", main)
    return words_of(main)


def check_packager_stops(report: Report, paper: Path) -> None:
    """Packaging stops where a bundle would otherwise reach the journal wrong.

    Each case packages a copy of the shortest paper with one thing wrong and
    asserts the exit code, the message and that no bundle was written; the
    last packages one with everything the packager warns about.
    """
    if paper.name != RULES_PAPER:
        return
    source = (paper / "main.md").read_text()
    # Two figures and two table placeholders, appended to the copy's text.
    art = {
        "main.md": (
            source
            + "\n![First.](figures/a.png){#fig:a}\n\n![Second.](figures/b.png){#fig:b}\n"
            + "\n::: {#tbl:t1}\nFirst table.\n:::\n\n::: {#tbl:t2}\nSecond table.\n:::\n"
        ).encode(),
        "figures/a.png": b"a",
        "figures/b.png": b"b",
        "tables/t1.docx": b"t1",
        "tables/t2.docx": b"t2",
    }

    def without(*names: str) -> dict[str, bytes]:
        return {k: v for k, v in art.items() if k not in names}

    fenced = b"---\n" + (paper / "paper.yml").read_bytes() + b"---\n"
    cases: list[tuple[str, int, str, dict]] = [
        (
            "two figures over a cap of one",
            5,
            "2 figures exceeds the Caps limit of 1",
            {
                "journal": "caps",
                "profile": profile_text("caps", "figure_rules:\n  max_figures: 1\n"),
                "files": art,
            },
        ),
        (
            "two tables over a cap of one",
            5,
            "2 tables exceeds the Caps limit of 1",
            {
                "journal": "caps",
                "profile": profile_text("caps", "table_rules:\n  max_tables: 1\n"),
                "files": art,
            },
        ),
        (
            "a declared table with no file",
            5,
            "tables/ must hold t2.docx; it does not",
            {"files": without("tables/t2.docx")},
        ),
        (
            "a declared table written as a spreadsheet",
            5,
            "tables/t2.xlsx is not a Word file",
            {"files": {**without("tables/t2.docx"), "tables/t2.xlsx": b"t2"}},
        ),
        (
            "a declared table written as Word and as two other files",
            5,
            "tables/t2.csv and tables/t2.xlsx are not Word files",
            {"files": {**art, "tables/t2.xlsx": b"t2", "tables/t2.csv": b"t2"}},
        ),
        (
            "a figure whose file is missing",
            5,
            "figures/b.png referenced but missing",
            {"files": without("figures/b.png")},
        ),
        (
            "a checklist named in paper.yml with no file",
            5,
            "build.checklists in paper.yml names the STROBE checklist",
            {"edits": ('.build.checklists = ["strobe"]',)},
        ),
        (
            "a checklist the profile requires with no file",
            5,
            "checklist_required in the needs profile names the CONSORT checklist",
            {
                "journal": "needs",
                "profile": profile_text("needs", "checklist_required: [consort]\n"),
            },
        ),
        (
            "build.checklists that is not a list",
            5,
            "build.checklists in paper.yml must be a list",
            {"edits": ('.build.checklists = {"strobe": 1}',)},
        ),
        (
            "a profile key the packager does not know",
            3,
            "unrecognised keys: max_words",
            {
                "journal": "unknown",
                "profile": profile_text("unknown", "max_words: 10\n"),
            },
        ),
        (
            "a profile without display_name",
            3,
            "has no display_name",
            {"journal": "nameless", "profile": "journal_key: nameless\n"},
        ),
        (
            "a bundle_format the packager does not know",
            3,
            "bundle_format 'rar'",
            {
                "journal": "rar",
                "profile": profile_text("rar", "bundle_format: rar\n"),
            },
        ),
        (
            "a profile placement the packager does not know",
            3,
            "has placement {'tables': 'middle'}",
            {
                "journal": "middle",
                "profile": profile_text("middle", "placement:\n  tables: middle\n"),
            },
        ),
        (
            "a build.placement in paper.yml the packager does not know",
            3,
            "build.placement in paper.yml is {'tables': 'nowhere'}",
            {"edits": ('.build.placement = {"tables": "nowhere"}',)},
        ),
        (
            "a journal with no profile",
            3,
            "no profile for journal 'nosuch'",
            {"journal": "nosuch"},
        ),
        (
            "a paper.yml fenced with ---",
            3,
            "holds more than one YAML document",
            {"files": {"paper.yml": fenced}},
        ),
        (
            "a paper.yml that is not YAML",
            3,
            "[packager] ERROR: cannot read",
            {"files": {"paper.yml": b"build: [\n"}},
        ),
        (
            "a profile without journal_key",
            3,
            "has no journal_key",
            {"journal": "keyless", "profile": "display_name: Keyless\n"},
        ),
        (
            "a paper without main.md",
            8,
            "[packager] ERROR: no main.md in",
            {"drop": ("main.md",)},
        ),
        (
            "a main.md pandoc cannot read, being a folder",
            8,
            "could not measure",
            {"drop": ("main.md",), "files": {"main.md/notes.txt": b"a folder"}},
        ),
        (
            "a built manuscript that is not there",
            5,
            "main.docx missing; run `make submit`, which builds it.",
            {"drop": ("build/main.docx",)},
        ),
        (
            "build.limits that is not a mapping",
            5,
            "build.limits in paper.yml must map each limit to a number",
            {"edits": (".build.limits = [100]",)},
        ),
        (
            "a negative limit",
            5,
            "build.limits.abstract in paper.yml is -1; write a whole number",
            {"edits": (".build.limits.abstract = -1",)},
        ),
        (
            "a limit given as true",
            5,
            "build.limits.abstract in paper.yml is True; write a whole number",
            {"edits": (".build.limits.abstract = true",)},
        ),
    ]
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for name, code, says, case in cases:
            result, out = package_copy(
                paper,
                work,
                case.get("journal", "lancet-comment"),
                profile=case.get("profile"),
                edits=case.get("edits", ()),
                files=case.get("files"),
                drop=case.get("drop", ()),
            )
            report.check(
                result.returncode == code
                and says in result.stderr
                and "Traceback" not in result.stderr
                and not out.exists(),
                f"packaging stops on {name}, with exit {code}",
                f"exit {result.returncode}\n{result.stderr[-300:]}",
            )

        # Every problem is reported before packaging stops: a figure and a
        # table without their files, a checklist without its file and a limit
        # exceeded, all in one run with one exit code.
        result, out = package_copy(
            paper,
            work,
            "lancet-comment",
            edits=('.build.checklists = ["strobe"]', ".build.limits.main_text = 1"),
            files=without("figures/b.png", "tables/t2.docx"),
        )
        wanted = [
            "figures/b.png referenced but missing",
            "tables/ must hold t2.docx",
            "names the STROBE checklist",
            "main text is",
            "4 problem(s), so nothing was packaged",
        ]
        report.check(
            result.returncode == 5
            and all(w in result.stderr for w in wanted)
            and not out.exists(),
            "packaging reports every problem before it stops, with exit 5",
            "missing: "
            + "; ".join(w for w in wanted if w not in result.stderr)
            + f"\nexit {result.returncode}",
        )

        # An unlabelled figure and an image in the text are named with their
        # lines, and an image in paper.yml as being there.
        result, out = package_copy(
            paper,
            work,
            "lancet-comment",
            edits=('.abstract = "With ![](figures/m.png) a mark."',),
            files={
                "main.md": (
                    source
                    + "\n![Unlabelled.](figures/u.png)\n\nText ![](figures/t.png).\n"
                ).encode(),
                "figures/u.png": b"u",
                "figures/t.png": b"t",
                "figures/m.png": b"m",
            },
        )
        count = len(source.splitlines())
        wanted = [
            "3 image(s) are not packaged",
            f"main.md, line {count + 2}: figures/u.png, a figure without",
            f"main.md, line {count + 4}: figures/t.png, an image set in the text",
            "figures/m.png, an image in paper.yml",
        ]
        report.check(
            result.returncode == 0 and all(w in result.stderr for w in wanted),
            "packaging names each image it leaves out, in main.md and paper.yml",
            "missing: "
            + "; ".join(w for w in wanted if w not in result.stderr)
            + f"\nexit {result.returncode}\n{result.stderr[-300:]}",
        )

        # A note in main.md is named with its line, one in a fenced example
        # is not a note, and one in paper.yml is named as being there.
        noted = (
            source
            + '\nA claim [verify this]{.coauthor-comment author="AL"} stands.\n'
            + "\n```\n[an example]{.coauthor-comment}\n```\n"
        )
        line = len(source.splitlines()) + 2
        result, out = package_copy(
            paper,
            work,
            "lancet-comment",
            edits=('.abstract = "A [fix]{.coauthor-comment author=\\"EN\\"} one."',),
            files={"main.md": noted.encode()},
        )
        wanted = [
            f"main.md, line {line}: [AL: verify this]",
            "paper.yml: [EN: fix]",
            "2 note(s) to a co-author remain",
        ]
        report.check(
            result.returncode == 5
            and all(w in result.stderr for w in wanted)
            and "an example" not in result.stderr
            and not out.exists(),
            "packaging stops on notes in main.md and paper.yml, not on a fenced example",
            "missing: "
            + "; ".join(w for w in wanted if w not in result.stderr)
            + f"\nexit {result.returncode}\n{result.stderr[-300:]}",
        )

        # A checklist named as a string rather than a list is sent.
        result, out = package_copy(
            paper,
            work,
            "lancet-comment",
            edits=('.build.checklists = "strobe"',),
            files={"checklists/strobe.md": b"strobe"},
        )
        report.check(
            bundle_files(out).get("strobe-checklist.md") == b"strobe",
            "a checklist named as a string in paper.yml is packaged",
            f"exit {result.returncode}; bundle holds {sorted(bundle_files(out))}",
        )

        # Every warning at once: a figure in a format the profile refuses, a
        # table file no placeholder declares, no build.limits, no cover letter,
        # and the profile's requirements printed before submitting.
        result, out = package_copy(
            paper,
            work,
            "warns",
            profile=profile_text(
                "warns",
                "figure_rules:\n  format: tiff\n"
                "special_requirements: Upload the signed authorship form.\n",
            ),
            edits=("del(.build.limits)",),
            files={**art, "tables/spare.docx": b"spare", "tables/.gitkeep": b""},
        )
        wanted = [
            "a.png is .png; Warns asks for .tiff",
            "b.png is .png; Warns asks for .tiff",
            "not packaged: spare.docx",
            "no build.limits in paper.yml",
            "no cover-letter.* at the paper root",
            "before you submit:\n  Upload the signed authorship form.",
        ]
        report.check(
            result.returncode == 0
            and out.exists()
            and all(w in result.stderr for w in wanted)
            and ".gitkeep" not in result.stderr,
            "packaging warns about each thing it does not stop on, and not a dotfile",
            "missing: "
            + "; ".join(w for w in wanted if w not in result.stderr)
            + f"\nexit {result.returncode}",
        )

        # Packaging without --check needs to know where to write.
        result = subprocess.run(
            [
                "python3",
                str(ENGINE / "rename_for_submission.py"),
                "--paper-root",
                str(paper),
                "--journal",
                "lancet-comment",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        report.check(
            result.returncode == 2 and "--out is required to package" in result.stderr,
            "packaging without --out stops with exit 2",
            f"exit {result.returncode}\n{result.stderr[-200:]}",
        )

        # What packaging says and sends without stopping: the page of a
        # profile awaiting a check; a supplement it was not given, for a
        # manuscript that has one; checklists paper.yml names that the
        # profile does not; a note it cannot place on a line, because a note
        # shown as code makes the lines and the notes disagree; and a table
        # whose file is not in the format the profile asks for.
        result, out = package_copy(
            paper,
            work,
            "tablefmt",
            profile=profile_text(
                "tablefmt",
                "verified: false\nsource_url: https://example.org/authors\n"
                "table_rules:\n  format: xlsx\n",
            ),
            edits=('.build.checklists = ["strobe"]',),
            files={
                **art,
                "main.md": (
                    art["main.md"].decode()
                    + "\n# Supplementary Material {#sec:supp}\n\nMore.\n"
                ).encode(),
                "checklists/strobe.md": b"strobe",
            },
        )
        wanted = [
            "tablefmt.yml is not marked verified",
            "[packager]       https://example.org/authors",
            "supplement.docx missing; proceeding without supplement.",
            "checklists from paper.yml: strobe (the tablefmt profile names none)",
            "t1.docx is .docx; Tablefmt asks for .xlsx.",
        ]
        report.check(
            result.returncode == 0 and all(w in result.stderr for w in wanted),
            "packaging says what it sends without stopping",
            "missing: "
            + "; ".join(w for w in wanted if w not in result.stderr)
            + f"\nexit {result.returncode}\n{result.stderr[-300:]}",
        )
        result, out = package_copy(
            paper,
            work,
            "lancet-comment",
            files={
                "main.md": (
                    source
                    + '\nA claim [verify this]{.coauthor-comment author="AL"} stands,'
                    + " and `[shown]{.coauthor-comment}` is code.\n"
                ).encode()
            },
        )
        report.check(
            result.returncode == 5 and "main.md: [AL: verify this]" in result.stderr,
            "packaging names a note without a line when the lines and the notes disagree",
            f"exit {result.returncode}\n{result.stderr[-300:]}",
        )

        # A cover letter is the first of .docx, .pdf and .md, and a checklist
        # name gives every lowercase placeholder the standard's name and the
        # file its own extension.
        result, out = package_copy(
            paper,
            work,
            "names",
            profile=profile_text(
                "names", "file_naming:\n  checklist: Checklist-{std|upper}\n"
            ),
            edits=('.build.checklists = ["strobe"]',),
            files={
                "cover-letter.md": b"md",
                "cover-letter.docx": b"docx",
                "checklists/strobe.md": b"strobe",
            },
        )
        sent = bundle_files(out)
        report.check(
            sent.get("cover-letter.docx") == b"docx"
            and "cover-letter.md" not in sent
            and sent.get("Checklist-strobe.md") == b"strobe",
            "packaging takes the .docx cover letter first and fills a checklist name",
            f"exit {result.returncode}; bundle holds {sorted(sent)}",
        )
        result, out = package_copy(
            paper, work, "lancet-comment", files={"cover-letter.md": b"md"}
        )
        report.check(
            bundle_files(out).get("cover-letter.md") == b"md",
            "packaging sends a cover letter written as .md",
            f"bundle holds {sorted(bundle_files(out))}",
        )

        # A folder bundle replaces a folder or a file of its name left by an
        # earlier run, so nothing stale is sent.
        for stale in ("folder", "file"):
            folder = work / f"none-{stale}" / "submission-none"
            folder.parent.mkdir()
            if stale == "folder":
                folder.mkdir()
                (folder / "stale.docx").write_bytes(b"stale")
            else:
                folder.write_bytes(b"stale")
            result, _ = package_copy(
                paper,
                work,
                "none",
                profile=profile_text("none", "bundle_format: none\n"),
                extra=("--out", str(folder.parent / "submission-none.zip")),
            )
            report.check(
                result.returncode == 0
                and folder.is_dir()
                and not (folder / "stale.docx").exists()
                and (folder / "manuscript.docx").is_file(),
                f"a folder bundle replaces a {stale} of its name left by an earlier run",
                f"exit {result.returncode}; holds "
                f"{sorted(p.name for p in folder.iterdir()) if folder.is_dir() else 'a file'}",
            )

        # A build.limits block whose every value is empty sets no limit, and
        # the warning says so rather than that the block is missing.
        result, out = package_copy(
            paper,
            work,
            "lancet-comment",
            edits=('.build.limits = {"abstract": null, "main_text": null}',),
        )
        report.check(
            result.returncode == 0
            and "build.limits in paper.yml sets no limit" in result.stderr
            and "no build.limits in paper.yml" not in result.stderr,
            "packaging with empty build.limits says the limits are empty",
            f"exit {result.returncode}\n{result.stderr[-300:]}",
        )

        # The counts a limit is compared with, taken from the source: the
        # abstract's words as paper.yml writes them, and the distinct keys the
        # manuscript cites. At its own count the paper fits; one below, it
        # must stop and say which limit it is over.
        meta = json.loads(
            subprocess.run(
                ["yq", "-o=json", ".", str(paper / "paper.yml")],
                capture_output=True,
                text=True,
                check=True,
            ).stdout
        )
        # The main text gains a figure, whose caption is counted once though
        # pandoc holds it twice, as the caption and as the image's text.
        keys = cited_from_source(paper)
        # It also gains an abstract written as a div, which is counted as the
        # abstract in place of paper.yml's, and a supplement, which neither
        # count includes.
        abstract = "Five words of the abstract."
        figured = (
            f"::: {{.style-abstract}}\n{abstract}\n:::\n\n"
            + source
            + "\n![A caption of six words.](figures/w.png){#fig:w}\n"
            + "\n# Supplementary Material {#sec:supp}\n\nWords the main text leaves out.\n"
        )
        text_files = {"main.md": figured.encode(), "figures/w.png": b"w"}
        for limit, count, says, files in (
            (
                "abstract",
                len(words_of(str(meta["abstract"]))),
                "abstract is {n} words",
                None,
            ),
            ("abstract", len(words_of(abstract)), "abstract is {n} words", text_files),
            (
                "main_text",
                len(main_text_words(figured)),
                "main text is {n} words",
                text_files,
            ),
            ("references", len(keys), "{n} references cited", None),
        ):
            fits, _ = package_copy(
                paper,
                work,
                "lancet-comment",
                edits=(f'.build.limits = {{"{limit}": {count}}}',),
                files=files,
            )
            over, _ = package_copy(
                paper,
                work,
                "lancet-comment",
                edits=(f'.build.limits = {{"{limit}": {count - 1}}}',),
                files=files,
            )
            report.check(
                fits.returncode == 0
                and over.returncode == 5
                and says.format(n=count) in over.stderr,
                f"the {limit} limit stops packaging one below the source's count, {count}",
                f"at {count}: exit {fits.returncode}; at {count - 1}: exit "
                f"{over.returncode}\n{over.stderr[-300:]}",
            )


def expected_results(paper: Path, source: str) -> tuple[list[str], list[str]]:
    """Each result span in `source`, written as the build should write it.

    Formatted by Python rather than by the filter, so the check is a second
    implementation of the rule and not the filter asked about itself. Python's
    fixed-point formatting rounds the stored double to the nearest decimal, as
    C's printf, and therefore R's formatC and sprintf, do.

    Returns the numbers, and the spans this check cannot format: one without
    `digits`, or whose key names no number in the results file. A paper that
    built with such a span means the filter let it through, which the check
    reports as a failure rather than ending in a traceback.
    """
    spans = RESULT_SPAN.findall(source)
    if not spans:
        return [], []
    out = subprocess.run(
        ["yq", "-o=json", ".build", str(paper / "paper.yml")],
        capture_output=True,
        text=True,
        check=True,
    )
    build = json.loads(out.stdout) or {}
    if not build.get("results-file"):
        return [], ["paper.yml declares no build.results-file"]
    try:
        results = json.loads((paper / build["results-file"]).read_text())
    except (OSError, ValueError) as error:
        return [], [f"cannot read {build['results-file']}: {error}"]
    mark = build.get("results-big-mark") or ""

    written: list[str] = []
    unformatted: list[str] = []
    for key, attributes in spans:
        value = results
        for segment in key.split("."):
            value = value.get(segment) if isinstance(value, dict) else None
        digits = re.search(r"\bdigits=\"?(\d+)", attributes)
        if digits is None:
            unformatted.append(f"[{key}] has no digits")
        elif isinstance(value, bool) or not isinstance(value, (int, float)):
            unformatted.append(f"[{key}] names {value!r}, not a number")
        else:
            places = int(digits.group(1))
            text = f"{value:,.{places}f}".replace(",", mark).replace("-", "−")
            written.append(text)
    return written, unformatted


def check_results(
    report: Report, paper: Path, built: Path, label: str, source: str
) -> None:
    """Every number `source` points at reaches the document, as R prints it."""
    wanted, unformatted = expected_results(paper, source)
    if unformatted:
        report.check(
            False,
            f"{label} has a number for every result span",
            "; ".join(unformatted[:5]),
        )
    if not wanted:
        return
    if built.suffix == ".pdf":
        # pdftotext writes every space as an ASCII one, so the big mark itself
        # is checked in the DOCX, and only its position here.
        text = re.sub(r"[^\S\n]", " ", pdf_text(built))
        wanted = [re.sub(r"\s", " ", w) for w in wanted]
    else:
        # A number a note to a co-author quotes is in the note's Word comment.
        comments = " ".join(c.get("text") or "" for c in word_comments(built))
        text = pandoc_text(built) + "\n" + comments

    missing = [
        w for w in wanted if not re.search(rf"(?<![\d.]){re.escape(w)}(?![\d])", text)
    ]
    report.check(
        not missing,
        f"{label} prints every result the manuscript points at",
        f"absent: {missing[:5]}",
    )


def main() -> None:
    if len(sys.argv) != 2:
        sys.stderr.write("usage: check-faithful.py <paper-dir>\n")
        sys.exit(2)

    paper = Path(sys.argv[1]).resolve()
    build = paper / "build"
    main_docx = build / "main.docx"
    if not main_docx.exists():
        sys.stderr.write(f"[faithful] {main_docx} missing; build the paper first\n")
        sys.exit(2)

    report = Report(paper.name)

    check_prose_kept(report, paper, main_docx, "main")
    check_no_unresolved(report, main_docx, "main")
    check_no_source_syntax(report, main_docx, "main")
    check_reference_forms(report, main_docx, "main")
    check_group_order(report, paper, main_docx, "main")
    check_bibliography(report, paper, main_docx)
    check_numbering_record(report, paper)
    check_reference_lists(report, paper, main_docx, "main")
    check_numbering(report, paper, main_docx, "main")
    check_caption_formatting(report, paper, main_docx)
    check_caption_styles(report, main_docx, "main")
    check_tables_in_place(report, paper, main_docx, "main")
    check_figure_stand_ins(report, paper, main_docx)
    check_figures_after_word(report, main_docx, "main")
    check_checklist_anchors(report, paper, main_docx)
    check_no_leakage(report, main_docx)
    check_word_layout(report, paper, main_docx, "main")
    check_update_fields(report, paper, main_docx, "main")
    check_reference_doc_kept(report, paper)
    check_layout_script(report, paper)
    check_writer_settings(report, paper, main_docx)
    check_abstract_heading(report, paper, main_docx)
    check_keywords(report, paper, main_docx)
    check_affiliations(report, paper, main_docx, "main")
    check_author_property(report, paper, main_docx, "main")
    check_no_bare_marks(report, main_docx, "main")
    check_correspondence(report, paper, main_docx, "main")
    check_bundle(report, paper)
    check_placement(report, paper)
    check_unlabelled_in_place(report, paper)
    check_panel_figures(report, paper)
    check_packager_rules(report, paper)
    check_packager_stops(report, paper)
    main_src, supp_src = split_source(paper)
    check_results(report, paper, main_docx, "main", main_src)
    check_comments(report, main_src, main_docx, "main")

    supplement = build / "supplement.docx"
    # A supplement is the heading labelled {#sec:supp} and what follows it,
    # leaving out the fences of divs. A supplementary DOCX of a paper without
    # one would hold the byline and at most the heading, and could be sent
    # to a journal as the supplement.
    after = re.search(
        r"\{#sec:supp\}[^\n]*\n(.*)", (paper / "main.md").read_text(), re.DOTALL
    )
    declares_supplement = bool(
        after and re.sub(r"^:::+.*$", "", after.group(1), flags=re.MULTILINE).strip()
    )
    report.check(
        supplement.exists() == declares_supplement,
        "a supplementary DOCX is built exactly when the manuscript has a supplement",
        f"supplement.docx exists: {supplement.exists()}; "
        f"main.md has something after a heading labelled {{#sec:supp}}: {declares_supplement}",
    )
    if paper.name == "skeleton":
        check_empty_supplement_packaged(report, paper)
    if supplement.exists() and declares_supplement:
        check_prose_kept(report, paper, supplement, "supplement")
        check_no_unresolved(report, supplement, "supplement")
        check_no_source_syntax(report, supplement, "supplement")
        check_reference_forms(report, supplement, "supplement")
        check_numbering(report, paper, supplement, "supplement")
        check_alt_text(report, paper, supplement)
        check_affiliations(report, paper, supplement, "supplement")
        check_author_property(report, paper, supplement, "supplement")
        check_correspondence(report, paper, supplement, "supplement")
        check_caption_styles(report, supplement, "supplement")
        check_word_layout(report, paper, supplement, "supplement")
        check_update_fields(report, paper, supplement, "supplement")
        check_tables_in_place(report, paper, supplement, "supplement")
        check_results(report, paper, supplement, "supplement", supp_src)
        check_comments(report, supp_src, supplement, "supplement")
        check_reference_lists(report, paper, supplement, "supplement")

    pdf = build / "main.pdf"
    check_section_references(
        report,
        paper,
        [p for p in (main_docx, supplement, pdf) if p.exists()],
    )
    check_references_position(report, paper, main_docx, pdf)
    if pdf.exists():
        check_no_unresolved(report, pdf, "pdf")
        check_reference_forms(report, pdf, "pdf")
        check_results(report, paper, pdf, "pdf", main_src + supp_src)
        check_pdf_envelope(report, paper, pdf)
        check_pdf_metadata(report, paper, pdf)
        check_pdf_layout(report, paper, pdf)
        check_pdf_notes(report, main_src + supp_src, pdf)
        check_tables_in_place(report, paper, pdf, "pdf")
        check_reference_lists(report, paper, pdf, "pdf")

    print(
        f"[faithful] {report.paper}: {report.checks - len(report.failures)}/{report.checks} passed"
    )
    sys.exit(1 if report.failures else 0)


if __name__ == "__main__":
    main()
