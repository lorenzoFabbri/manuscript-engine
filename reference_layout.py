#!/usr/bin/env python3
"""Write a copy of a Word reference document with the paper's page layout.

The driver calls this before every DOCX build, with the reference document in
force (the one beside paper.yml, else the engine's, else pandoc's own) and the
layout paper.yml asks for under build: line numbers, line spacing and page
numbers. The copy goes where the driver says, in the build folder; the
author's file is only read.

Usage:
    reference_layout.py --out <copy.docx> [--source <reference.docx>]
        --line-numbers true|false --line-spacing single|1.5|double
        --page-numbers true|false [--update-fields true|false]

Without --source, pandoc's built-in reference document is the source, read
with `pandoc --print-default-data-file reference.docx`.

Pandoc takes three things from a reference document that carry the layout:
the section properties at the end of word/document.xml, which hold line
numbering and the page size and point at the footers, and where footnotes
are numbered on through every section and a page size the reference
document leaves out becomes A4, the size of the PDF; the footer parts
themselves; and
word/styles.xml, whose default paragraph properties set the line spacing of
every style that does not set its own. It also takes word/settings.xml, where
--update-fields true asks Word to update the document's fields when it opens
it, so a table of contents, which pandoc writes as an empty field, is filled. Each is rewritten as text rather than
through an XML library, because ElementTree renames namespace prefixes and
Word refuses a part whose mc:Ignorable attribute names a prefix that is gone.

Exit codes:
    0  written
    2  the arguments are wrong
    3  the source cannot be read as a Word document
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

# Word's line spacing is in 240ths of a line when lineRule is "auto".
SPACING = {"single": "240", "1.5": "360", "double": "480"}

REL_NS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
FOOTER_REL = REL_NS + "/footer"
FOOTER_TYPE = (
    "application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"
)
W_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
A4_PORTRAIT = '<w:pgSz w:w="11906" w:h="16838"/>'

# The order WordprocessingML requires of a section's children, and of a
# paragraph's properties. Word refuses a document whose elements are out of
# this order, so anything inserted goes before the first sibling that must
# follow it.
SECTPR_ORDER = [
    "headerReference",
    "footerReference",
    "footnotePr",
    "endnotePr",
    "type",
    "pgSz",
    "pgMar",
    "paperSrc",
    "pgBorders",
    "lnNumType",
    "pgNumType",
    "cols",
    "formProt",
    "vAlign",
    "noEndnote",
    "titlePg",
    "textDirection",
    "bidi",
    "rtlGutter",
    "docGrid",
    "printerSettings",
    "sectPrChange",
]
# The children of w:settings that WordprocessingML puts after updateFields.
SETTINGS_AFTER_UPDATE_FIELDS = [
    "updateFields",
    "hdrShapeDefaults",
    "footnotePr",
    "endnotePr",
    "compat",
    "docVars",
    "rsids",
    "attachedSchema",
    "themeFontLang",
    "clrSchemeMapping",
    "doNotIncludeSubdocsInStats",
    "doNotAutoCompressPictures",
    "forceUpgrade",
    "captions",
    "readModeInkLockDown",
    "smartTagType",
    "shapeDefaults",
    "doNotEmbedSmartTags",
    "decimalSymbol",
    "listSeparator",
]

PPR_ORDER = [
    "pStyle",
    "keepNext",
    "keepLines",
    "pageBreakBefore",
    "framePr",
    "widowControl",
    "numPr",
    "suppressLineNumbers",
    "pBdr",
    "shd",
    "tabs",
    "suppressAutoHyphens",
    "kinsoku",
    "wordWrap",
    "overflowPunct",
    "topLinePunct",
    "autoSpaceDE",
    "autoSpaceDN",
    "bidi",
    "adjustRightInd",
    "snapToGrid",
    "spacing",
    "ind",
    "contextualSpacing",
    "mirrorIndents",
    "suppressOverlap",
    "jc",
    "textDirection",
    "textAlignment",
    "textboxTightWrap",
    "outlineLvl",
    "divId",
    "cnfStyle",
    "rPr",
    "sectPr",
    "pPrChange",
]

# A field that prints the page number: a simple field, or the instruction of
# a complex one. PAGE must open the instruction, so NUMPAGES does not match.
PAGE_FIELD = re.compile(r'w:instr="\s*PAGE\b|<w:instrText[^>]*>\s*PAGE\b')

PAGE_PARAGRAPH = (
    '<w:p><w:pPr><w:jc w:val="center"/></w:pPr>'
    '<w:fldSimple w:instr=" PAGE "><w:r><w:t>1</w:t></w:r></w:fldSimple></w:p>'
)


def element(xml: str, tag: str, start: int = 0) -> re.Match[str] | None:
    """The first <w:tag> element at or after start, empty or with content.

    The elements this edits never nest inside one of their own kind.
    """
    return re.compile(rf"<w:{tag}\b(?:[^>]*/>|[^>]*>.*?</w:{tag}>)", re.DOTALL).search(
        xml, start
    )


def insert_child(parent: str, child: str, name: str, order: list[str]) -> str:
    """Insert child into the element parent, where order puts name."""
    open_end = parent.index(">") + 1
    if parent[open_end - 2] == "/":
        tag = parent[1 : open_end - 2].split()[0]
        return parent[: open_end - 2] + ">" + child + f"</{tag}>"
    after = set(order[order.index(name) + 1 :])
    pos = parent.rindex("</")
    for m in re.finditer(r"<w:(\w+)\b", parent[open_end:]):
        if m.group(1) in after:
            pos = open_end + m.start()
            break
    return parent[:pos] + child + parent[pos:]


def without(parent: str, tag: str) -> str:
    """parent with every child <w:tag> removed."""
    return re.sub(
        rf"<w:{tag}\b(?:[^>]*/>|[^>]*>.*?</w:{tag}>)", "", parent, flags=re.DOTALL
    )


def with_line(spacing: str, line: str) -> str:
    """A <w:spacing> element set to this line height, its other spacing kept."""
    spacing = re.sub(r'\s+w:(?:line|lineRule)="[^"]*"', "", spacing)
    return spacing.replace(
        "<w:spacing", f'<w:spacing w:line="{line}" w:lineRule="auto"', 1
    )


def set_spacing(ppr: str, line: str) -> str:
    """A <w:pPr> whose spacing sets this line height."""
    m = element(ppr, "spacing")
    if m is None:
        spacing = f'<w:spacing w:line="{line}" w:lineRule="auto"/>'
        return insert_child(ppr, spacing, "spacing", PPR_ORDER)
    return ppr[: m.start()] + with_line(m.group(0), line) + ppr[m.end() :]


def styles_with_spacing(styles: str, line: str) -> str:
    """styles.xml with every paragraph at this line height.

    The default paragraph properties carry it to each style that sets none,
    and a style that sets its own line height, as pandoc's Title does, is set
    to it too, so the setting holds throughout.
    """
    defaults = element(styles, "docDefaults")
    if defaults is None:
        block = (
            "<w:docDefaults><w:pPrDefault><w:pPr>"
            f'<w:spacing w:line="{line}" w:lineRule="auto"/>'
            "</w:pPr></w:pPrDefault></w:docDefaults>"
        )
        root = re.search(r"<w:styles\b[^>]*>", styles)
        if root is None:
            raise ValueError("word/styles.xml has no <w:styles> element")
        styles = styles[: root.end()] + block + styles[root.end() :]
    else:
        block = defaults.group(0)
        pdefault = element(block, "pPrDefault")
        if pdefault is None:
            new = block.replace(
                "</w:docDefaults>",
                "<w:pPrDefault><w:pPr>"
                f'<w:spacing w:line="{line}" w:lineRule="auto"/>'
                "</w:pPr></w:pPrDefault></w:docDefaults>",
            )
        else:
            inner = pdefault.group(0)
            ppr = element(inner, "pPr")
            if ppr is None:
                inner = insert_child(
                    inner,
                    f'<w:pPr><w:spacing w:line="{line}" w:lineRule="auto"/></w:pPr>',
                    "pPr",
                    ["pPr"],
                )
            else:
                inner = (
                    inner[: ppr.start()]
                    + set_spacing(ppr.group(0), line)
                    + inner[ppr.end() :]
                )
            new = block[: pdefault.start()] + inner + block[pdefault.end() :]
        styles = styles[: defaults.start()] + new + styles[defaults.end() :]

    return re.sub(
        r'<w:spacing\b[^>]*\bw:line="[^"]*"[^>]*/>',
        lambda m: with_line(m.group(0), line),
        styles,
    )


def innermost_paragraphs(xml: str) -> list[tuple[int, int]]:
    """The spans of the paragraphs that hold no other paragraph.

    A paragraph in a text box sits inside another, so paragraphs are found by
    depth rather than by matching the next closing tag.
    """
    spans, stack = [], []
    for m in re.finditer(r"<w:p\b[^>]*?(/?)>|</w:p>", xml):
        if m.group(0) == "</w:p>":
            start, inner = stack.pop()
            if not inner:
                spans.append((start, m.end()))
            if stack:
                stack[-1][1] = True
        elif m.group(1):
            if stack:
                stack[-1][1] = True
        else:
            if stack:
                stack[-1][1] = True
            stack.append([m.start(), False])
    return spans


def without_page_numbers(part: str) -> str:
    """A header or footer with each paragraph that prints a page number emptied.

    The paragraph goes rather than the field alone, so "Page 3 of 9" does not
    leave "Page  of " behind; it becomes an empty paragraph, since a table
    cell or a footer must keep one.
    """
    out, last = [], 0
    for start, end in innermost_paragraphs(part):
        if PAGE_FIELD.search(part, start, end):
            out += [part[last:start], "<w:p/>"]
            last = end
    return "".join(out) + part[last:]


class Package:
    """The parts of a .docx, read whole and written back in the same order."""

    def __init__(self, path: Path) -> None:
        with zipfile.ZipFile(path) as archive:
            self.infos = archive.infolist()
            self.parts = {i.filename: archive.read(i.filename) for i in self.infos}

    def text(self, name: str) -> str:
        return self.parts[name].decode("utf-8")

    def put(self, name: str, text: str) -> None:
        if name not in self.parts:
            self.infos.append(zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0)))
        self.parts[name] = text.encode("utf-8")

    def write(self, path: Path) -> None:
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
            for info in self.infos:
                archive.writestr(info, self.parts[info.filename], zipfile.ZIP_DEFLATED)


def relationships(rels: str) -> dict[str, tuple[str, str]]:
    """Each relationship's id, with its type and target."""
    found = {}
    for m in re.finditer(r"<Relationship\b[^>]*>", rels):
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', m.group(0)))
        found[attrs.get("Id", "")] = (attrs.get("Type", ""), attrs.get("Target", ""))
    return found


def set_update_fields(pkg: Package, update: bool) -> None:
    """Ask Word to update fields on opening, or not."""
    name = "word/settings.xml"
    if name not in pkg.parts:
        if not update:
            return
        raise ValueError(f"{name} is missing")
    text = pkg.text(name)
    settings = element(text, "settings")
    if settings is None:
        raise ValueError(f"{name} has no w:settings element")
    edited = without(settings.group(0), "updateFields")
    if update:
        edited = insert_child(
            edited,
            '<w:updateFields w:val="true"/>',
            "updateFields",
            SETTINGS_AFTER_UPDATE_FIELDS,
        )
    pkg.put(name, text[: settings.start()] + edited + text[settings.end() :])


def apply_layout(
    pkg: Package, line_numbers: bool, spacing: str, page_numbers: bool
) -> None:
    document = pkg.text("word/document.xml")
    rels_name = "word/_rels/document.xml.rels"
    rels = pkg.text(rels_name)
    rel_map = relationships(rels)

    def referenced(sectpr: str) -> list[str]:
        """The header and footer parts a section points at."""
        names = []
        for m in re.finditer(r"<w:(?:header|footer)Reference\b[^>]*>", sectpr):
            rid = re.search(r'r:id="([^"]*)"', m.group(0))
            if rid and rid.group(1) in rel_map:
                target = rel_map[rid.group(1)][1].lstrip("/")
                names.append(target if target.startswith("word/") else "word/" + target)
        return [n for n in names if n in pkg.parts]

    sections = list(
        re.finditer(r"<w:sectPr\b(?:[^>]*/>|[^>]*>.*?</w:sectPr>)", document, re.DOTALL)
    )
    if not sections:
        body_end = document.rindex("</w:body>")
        document = document[:body_end] + "<w:sectPr/>" + document[body_end:]
        sections = list(re.finditer(r"<w:sectPr\b[^>]*/>", document))

    edited = []
    for m in sections:
        sectpr = without(m.group(0), "lnNumType")
        # A landscape section makes a document of several sections, and
        # footnotes numbered afresh in each would start again at 1 after it.
        sectpr = re.sub(r'<w:numRestart\s+w:val="eachSect"\s*/>', "", sectpr)
        sectpr = re.sub(r"<w:(footnotePr|endnotePr)>\s*</w:\1>", "", sectpr)
        # A section that names no page size takes the reader's default,
        # Letter in some places and A4 in others, while a landscape section
        # has to name its own. A4 is the size of the PDF.
        if element(sectpr, "pgSz") is None:
            sectpr = insert_child(sectpr, A4_PORTRAIT, "pgSz", SECTPR_ORDER)
        if line_numbers:
            sectpr = insert_child(
                sectpr,
                '<w:lnNumType w:countBy="1" w:restart="continuous"/>',
                "lnNumType",
                SECTPR_ORDER,
            )
        parts = referenced(sectpr)
        if page_numbers:
            if not any(PAGE_FIELD.search(pkg.text(n)) for n in parts):
                footer = None
                default = re.search(
                    r'<w:footerReference\b[^>]*w:type="default"[^>]*>', sectpr
                )
                if default:
                    footer = (referenced(default.group(0)) or [None])[0]
                if footer is None:
                    footer, sectpr, rels = add_footer(pkg, sectpr, rels)
                    rel_map = relationships(rels)
                else:
                    text = pkg.text(footer)
                    end = text.rindex("</w:ftr>")
                    pkg.put(footer, text[:end] + PAGE_PARAGRAPH + text[end:])
        else:
            for name in parts:
                pkg.put(name, without_page_numbers(pkg.text(name)))
        edited.append((m.start(), m.end(), sectpr))

    for start, end, sectpr in reversed(edited):
        document = document[:start] + sectpr + document[end:]
    pkg.put("word/document.xml", document)
    pkg.put(rels_name, rels)
    pkg.put(
        "word/styles.xml",
        styles_with_spacing(pkg.text("word/styles.xml"), SPACING[spacing]),
    )


def add_footer(pkg: Package, sectpr: str, rels: str) -> tuple[str, str, str]:
    """Add a footer that prints the page number, and point the section at it."""
    n = 1
    while f"word/footer{n}.xml" in pkg.parts:
        n += 1
    name = f"word/footer{n}.xml"
    ids = set(relationships(rels))
    k = 1
    while f"rIdLayoutFooter{k}" in ids:
        k += 1
    rid = f"rIdLayoutFooter{k}"
    pkg.put(
        name,
        f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<w:ftr xmlns:w="{W_NS}">{PAGE_PARAGRAPH}</w:ftr>',
    )
    rels = rels.replace(
        "</Relationships>",
        f'<Relationship Id="{rid}" Type="{FOOTER_REL}" Target="footer{n}.xml"/></Relationships>',
    )
    types = pkg.text("[Content_Types].xml")
    types = types.replace(
        "</Types>",
        f'<Override PartName="/{name}" ContentType="{FOOTER_TYPE}"/></Types>',
    )
    pkg.put("[Content_Types].xml", types)
    reference = f'<w:footerReference xmlns:r="{REL_NS}" w:type="default" r:id="{rid}"/>'
    return name, insert_child(sectpr, reference, "footerReference", SECTPR_ORDER), rels


def boolean(value: str) -> bool:
    if value not in ("true", "false"):
        raise argparse.ArgumentTypeError(f"must be true or false, not {value!r}")
    return value == "true"


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Write a copy of a Word reference document with the paper's page layout."
    )
    parser.add_argument("--source", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--line-numbers", type=boolean, required=True)
    parser.add_argument("--line-spacing", choices=sorted(SPACING), required=True)
    parser.add_argument("--page-numbers", type=boolean, required=True)
    parser.add_argument("--update-fields", type=boolean, default=False)
    args = parser.parse_args()

    with tempfile.TemporaryDirectory(dir=args.out.parent) as tmp:
        source = args.source
        if source is None:
            source = Path(tmp) / "pandoc-reference.docx"
            with source.open("wb") as handle:
                subprocess.run(
                    ["pandoc", "--print-default-data-file", "reference.docx"],
                    stdout=handle,
                    check=True,
                )
        try:
            pkg = Package(source)
            apply_layout(pkg, args.line_numbers, args.line_spacing, args.page_numbers)
            set_update_fields(pkg, args.update_fields)
        except (zipfile.BadZipFile, KeyError, ValueError, UnicodeDecodeError) as err:
            sys.stderr.write(
                f"[layout] ERROR: {source} cannot be read as a Word document: {err}\n"
            )
            sys.exit(3)
        written = Path(tmp) / "layout.docx"
        pkg.write(written)
        os.replace(written, args.out)


if __name__ == "__main__":
    main()
