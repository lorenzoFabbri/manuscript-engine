#!/usr/bin/env python3
"""Give a DOCX that ends in a landscape section that section's page.

Word sets a page's size per section, and filters/landscape.lua ends the
landscape section after a .landscape div with an empty paragraph whose
properties describe it. The section after that takes the properties pandoc
writes at the end of the body, from the reference document. When the
landscape div is the last thing in the document, that last section holds
nothing, and Word and LibreOffice print it as a blank portrait page. So
where the body's last paragraph ends a section, the section's properties
move to the end of the body, where they describe the last section, and the
paragraph stays, empty, since Word wants one after a table.

The driver calls this on each DOCX it writes. A document whose last
paragraph ends no section is left byte for byte as it was.

Usage:
    last_section.py <document.docx>

Exit codes:
    0  done, whether or not the document changed
    2  the arguments are wrong
    3  the file cannot be read as a Word document
"""

from __future__ import annotations

import re
import sys
import zipfile
from pathlib import Path

SECTPR = re.compile(r"<w:sectPr\b(?:[^>]*/>|[^>]*>.*?</w:sectPr>)", re.DOTALL)


def moved(document: str) -> str | None:
    """document.xml with its last section's properties at the end of the body,
    or None where the last paragraph ends no section."""
    body_end = document.rindex("</w:body>")
    own = document.rfind("<w:sectPr", 0, body_end)
    last = max(document.rfind("<w:p>", 0, own), document.rfind("<w:p ", 0, own))
    if own < 0 or last < 0:
        return None
    paragraph = document[last:own]
    if not re.fullmatch(r"<w:p\b.*</w:p>\s*", paragraph, re.DOTALL):
        return None
    section = SECTPR.search(paragraph)
    if not section or re.search(r"<w:p\b", paragraph[1:]):
        return None
    emptied = paragraph[: section.start()] + paragraph[section.end() :]
    return document[:last] + emptied + section.group() + document[body_end:]


def main() -> None:
    if len(sys.argv) != 2:
        print("usage: last_section.py <document.docx>", file=sys.stderr)
        sys.exit(2)
    path = Path(sys.argv[1])
    try:
        with zipfile.ZipFile(path) as archive:
            entries = [(info, archive.read(info)) for info in archive.infolist()]
        document = next(
            data for info, data in entries if info.filename == "word/document.xml"
        )
    except (OSError, zipfile.BadZipFile, StopIteration) as err:
        print(
            f"last_section.py: cannot read {path} as a Word document: {err}",
            file=sys.stderr,
        )
        sys.exit(3)
    changed = moved(document.decode("utf-8"))
    if changed is None:
        return
    tmp = path.with_name(path.name + ".tmp")
    with zipfile.ZipFile(tmp, "w") as archive:
        for info, data in entries:
            if info.filename == "word/document.xml":
                data = changed.encode("utf-8")
            archive.writestr(info, data)
    tmp.replace(path)


if __name__ == "__main__":
    main()
