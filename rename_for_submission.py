#!/usr/bin/env python3
"""Package a built manuscript for submission to a named journal.

Copies the built DOCX, the figures, the tables, the cover letter and the
checklists into one bundle, under the names the journal's profile gives or,
where it gives none, the engine's own.

Usage:
    rename_for_submission.py --paper-root <dir> --journal <key> --out <path>

The packager reads two files. The journal's profile, the paper's own
submission-rules/<journal>.yml beside paper.yml or else the engine's
styles/submission-rules/<journal>.yml, holds what the journal's page states
about the files: their names, formats and caps, and the checklists it
requires. The paper's own paper.yml holds the word and reference limits under
build.limits, and may name its own checklists; the README beside the profiles
says why the limits live there.

Every check runs before any file is copied: the limits, the notes to a
co-author left in the manuscript, the figure and table caps, each figure,
table and checklist the paper needs, and the names the files would take. Every problem found is reported, and then packaging stops
with one exit code and writes no bundle.

`make submit` calls it twice. With --check it runs every check that does
not need the built DOCX, reports what it finds, stops on a problem, and
prints the form for tables and for figures, which the build then takes;
after the build, --checked packages without printing those findings again.

Exit codes:
    0  packaged
    2  the arguments are wrong
    3  the profile or paper.yml cannot be used: no profile for the journal, a
       key the packager does not know, no display_name, a bundle_format it
       does not know, or a paper.yml that is not one YAML document
    5  the paper is not ready to send; every problem is listed above it
    8  main.md is missing, or pandoc cannot measure it
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import shutil
import string
import subprocess
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import unquote

ENGINE_ROOT = Path(__file__).resolve().parent
STYLES_DIR = ENGINE_ROOT / "styles" / "submission-rules"

ENGINE_ROOT_FILTER = ENGINE_ROOT / "filters" / "manuscript-stats.lua"


def read_yaml(path: Path) -> dict:
    """Parse a YAML file through yq.

    The packager depends on nothing beyond the standard library, so a paper's
    `make submit` survives an interpreter upgrade that empties site-packages.
    yq is already required by every build.
    """
    out = subprocess.run(
        ["yq", "-o=json", ".", str(path)],
        capture_output=True,
        text=True,
        check=False,
    )
    if out.returncode != 0:
        sys.stderr.write(
            f"[packager] ERROR: cannot read {path}\n"
            f"[packager]        {out.stderr.strip()}\n"
        )
        sys.exit(3)
    try:
        return json.loads(out.stdout or "null") or {}
    except json.JSONDecodeError:
        # A file fenced with `---`, as pandoc metadata blocks are, is several
        # YAML documents: yq emits one JSON value per document and the stream
        # no longer parses as one. Pandoc accepts such a file, so the build
        # succeeds and only this fails — it has to say which file and why.
        sys.stderr.write(
            f"[packager] ERROR: {path} holds more than one YAML document.\n"
            f"[packager]        Remove the leading '---' and trailing '---'; this\n"
            f"[packager]        file is read directly, not as a metadata block.\n"
        )
        sys.exit(3)


# ---------- journal rules ----------

BUNDLE_FORMATS = ("zip", "tar", "none")

# Where the manuscript the journal receives holds its tables and figures:
# in place, at the end after the references, or as captions in place with
# the content in files of its own. README.md beside the profiles says what
# each means for tables and for figures.
PLACEMENT_FORMS = ("inline", "end", "separate")
PLACEMENT_RULE = (
    "placement takes tables and figures, each inline, end or separate, such as "
    "{tables: end, figures: separate}."
)


def problem_with_placement(placement: dict) -> bool:
    return bool(set(placement) - {"tables", "figures"}) or any(
        value not in PLACEMENT_FORMS for value in placement.values()
    )


@dataclass
class JournalRules:
    """What a journal needs that does not change: names, bundling, checklists."""

    journal_key: str
    display_name: str
    figure_rules: dict
    table_rules: dict
    file_naming: dict
    bundle_format: str
    checklist_required: list
    special_requirements: str
    verified: bool
    source_url: str
    placement: dict
    path: Path

    @classmethod
    def load(cls, journal_key: str, paper_root: Path) -> JournalRules:
        """The profile for a journal: the paper's own, else the engine's.

        A paper keeps a profile for a journal the engine has none for, or one
        it reads differently, in submission-rules/ beside paper.yml, where it
        is committed with the paper; it is read and checked as the engine's
        are.
        """
        own_dir = paper_root / "submission-rules"
        own = own_dir / f"{journal_key}.yml"
        path = own if own.exists() else STYLES_DIR / f"{journal_key}.yml"
        if not path.exists():

            def keys(folder: Path) -> str:
                return ", ".join(sorted(p.stem for p in folder.glob("*.yml"))) or "none"

            sys.stderr.write(
                f"[packager] ERROR: no profile for journal {journal_key!r}: neither\n"
                f"[packager]        {own} nor\n"
                f"[packager]        {path} is there.\n"
                f"[packager]        This paper's own profiles: {keys(own_dir)}\n"
                f"[packager]        The engine's profiles: {keys(STYLES_DIR)}\n"
                f"[packager]        Set build.journal to one of these, or write "
                f"submission-rules/{journal_key}.yml\n"
                f"[packager]        beside paper.yml, as the engine's "
                f"styles/submission-rules/README.md describes.\n"
            )
            sys.exit(3)
        data = read_yaml(path)

        unknown = set(data) - {
            "journal_key",
            "display_name",
            "figure_rules",
            "table_rules",
            "file_naming",
            "bundle_format",
            "checklist_required",
            "special_requirements",
            "verified",
            "checked",
            "source_url",
            "placement",
        }
        if unknown:
            sys.stderr.write(
                f"[packager] ERROR: {path.name} has unrecognised keys: "
                f"{', '.join(sorted(unknown))}\n"
                f"[packager]        Limits belong in paper.yml under build.limits.\n"
            )
            sys.exit(3)

        for required in ("journal_key", "display_name"):
            if required not in data:
                sys.stderr.write(f"[packager] ERROR: {path.name} has no {required}.\n")
                sys.exit(3)

        if data.get("bundle_format", "zip") not in BUNDLE_FORMATS:
            sys.stderr.write(
                f"[packager] ERROR: {path.name} has bundle_format "
                f"{data['bundle_format']!r}; it must be one of "
                f"{', '.join(BUNDLE_FORMATS)}.\n"
            )
            sys.exit(3)

        placement = data.get("placement") or {}
        if not isinstance(placement, dict) or problem_with_placement(placement):
            sys.stderr.write(
                f"[packager] ERROR: {path.name} has placement {placement!r}; "
                f"{PLACEMENT_RULE}\n"
            )
            sys.exit(3)

        return cls(
            journal_key=data["journal_key"],
            display_name=data["display_name"],
            figure_rules=data.get("figure_rules") or {},
            table_rules=data.get("table_rules") or {},
            file_naming=data.get("file_naming") or {},
            bundle_format=data.get("bundle_format", "zip"),
            checklist_required=data.get("checklist_required") or [],
            special_requirements=(data.get("special_requirements") or "").strip(),
            verified=bool(data.get("verified", False)),
            source_url=data.get("source_url", ""),
            placement=placement,
            path=path,
        )


# ---------- manuscript measurement ----------


def measure(paper_root: Path) -> dict:
    """Measure the parsed manuscript.

    Delegated to pandoc so that a cross-reference label cannot be mistaken for
    a citation, and so figure order comes from the document rather than from
    the order filenames happen to sort in.
    """
    main_md = paper_root / "main.md"
    paper_yml = paper_root / "paper.yml"
    if not main_md.exists():
        sys.stderr.write(f"[packager] ERROR: {main_md} missing.\n")
        sys.exit(8)

    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "stats.json"
        cmd = [
            "pandoc",
            str(main_md),
            "--lua-filter",
            str(ENGINE_ROOT_FILTER),
            "--metadata",
            f"stats_out={out}",
            "--to",
            "plain",
            "--output",
            os.devnull,
        ]
        if paper_yml.exists():
            cmd[2:2] = ["--metadata-file", str(paper_yml)]
        result = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if result.returncode != 0 or not out.exists():
            sys.stderr.write(
                f"[packager] ERROR: could not measure {main_md}.\n"
                f"[packager]        {result.stderr.strip()}\n"
            )
            sys.exit(8)
        return json.loads(out.read_text())


LIMIT_KEYS = ("abstract", "main_text", "references")


def read_build(paper_root: Path) -> dict:
    """The build block of paper.yml, or nothing when there is no paper.yml."""
    paper_yml = paper_root / "paper.yml"
    if not paper_yml.exists():
        return {}
    return read_yaml(paper_yml).get("build") or {}


def read_placement(build: dict, rules: JournalRules) -> dict[str, tuple[str, str]]:
    """The form of each kind, tables and figures, and where it came from.

    build.placement in paper.yml wins, since the author knows what the journal
    wants of this article; then the profile, where the journal's page states
    a form; then separate, the form a submission took before forms were read.
    """
    own = build.get("placement")
    if own is None:
        own = {}
    if not isinstance(own, dict) or problem_with_placement(own):
        sys.stderr.write(
            f"[packager] ERROR: build.placement in paper.yml is {own!r}; "
            f"{PLACEMENT_RULE}\n"
        )
        sys.exit(3)
    forms = {}
    for kind in ("tables", "figures"):
        if own.get(kind):
            forms[kind] = (own[kind], "build.placement in paper.yml")
        elif rules.placement.get(kind):
            forms[kind] = (rules.placement[kind], f"the {rules.journal_key} profile")
        else:
            default = (
                f"the engine's default, as neither build.placement in paper.yml nor "
                f"the {rules.journal_key} profile states one"
            )
            forms[kind] = ("separate", default)
    return forms


# How each form reads, for the line make submit prints.
FORM_PHRASES = {
    ("tables", "inline"): "in place in the manuscript",
    (
        "tables",
        "end",
    ): "at the end of the manuscript, after the references, a page each",
    ("tables", "separate"): "captions in place, each table a file of its own",
    ("figures", "inline"): "in place in the manuscript",
    (
        "figures",
        "end",
    ): "legends at the end of the manuscript, each image a file of its own",
    ("figures", "separate"): "legends in place, each image a file of its own",
}


def read_limits(build: dict, problems: list[str]) -> dict:
    """The journal's limits, as recorded by the author in paper.yml.

    A limit the packager cannot read is a problem: one under a key it does not
    know, such as main-text, or one that is not a whole number, such as
    "4,000", would otherwise be skipped and a paper over the journal's limit
    packaged without a word.
    """
    limits = build.get("limits") or {}
    if not isinstance(limits, dict):
        problems.append(
            "build.limits in paper.yml must map each limit to a number, such as "
            "main_text: 4000."
        )
        return {}
    unknown = sorted(set(limits) - set(LIMIT_KEYS))
    if unknown:
        problems.append(
            f"build.limits in paper.yml has unrecognised keys: {', '.join(unknown)}; "
            f"the limits read are {', '.join(LIMIT_KEYS)}."
        )
    readable = {}
    for key in LIMIT_KEYS:
        value = limits.get(key)
        whole = isinstance(value, int) and not isinstance(value, bool) and value >= 0
        if value is not None and not whole:
            problems.append(
                f"build.limits.{key} in paper.yml is {value!r}; write a whole "
                f"number without separators, such as 4000, or ~ for no limit."
            )
        elif value:
            readable[key] = value
    return readable


def read_checklists(
    build: dict, rules: JournalRules, problems: list[str]
) -> tuple[list[str], str]:
    """The reporting checklists this paper sends, and where the list came from.

    A journal's profile names the checklists its usual article needs, but which
    apply depends on the study's design: IJE wants STROBE for an observational
    study and RECORD as well when the data were routinely collected. So a list
    under build.checklists in paper.yml, the one file a paper edits, replaces
    the profile's.
    """
    own = build.get("checklists")
    from_profile = f"checklist_required in the {rules.journal_key} profile"
    if own is None:
        return list(rules.checklist_required), from_profile
    if isinstance(own, str):
        own = [own]
    if not isinstance(own, list) or not all(isinstance(s, str) for s in own):
        problems.append(
            "build.checklists in paper.yml must be a list of checklist names, such "
            "as [strobe, record]."
        )
        return [], "build.checklists in paper.yml"
    if sorted(own) != sorted(rules.checklist_required):
        profile = ", ".join(rules.checklist_required) or "none"
        say(
            f"[packager] checklists from paper.yml: {', '.join(own) or 'none'} "
            f"(the {rules.journal_key} profile names {profile})\n"
        )
    return [s.lower() for s in own], "build.checklists in paper.yml"


def check_limits(stats: dict, limits: dict) -> list[str]:
    """Return the limits the manuscript exceeds; empty means it fits."""
    problems: list[str] = []
    checks = [
        ("abstract", stats["abstract_words"], "abstract is {n} words"),
        ("main_text", stats["main_text_words"], "main text is {n} words"),
        ("references", len(stats.get("references") or []), "{n} references cited"),
    ]
    for key, value, phrasing in checks:
        limit = limits.get(key)
        if limit and value > limit:
            problems.append(phrasing.format(n=value) + f", limit {limit}")
    return problems


# ---------- the plan ----------


# True once `make submit` has run the checks with --check and printed what
# they found, so packaging after the build does not print it a second time.
ALREADY_CHECKED = {"quiet": False}


def say(text: str) -> None:
    """Print a finding that is not a problem, unless --check printed it."""
    if not ALREADY_CHECKED["quiet"]:
        sys.stderr.write(text)


def warn(text: str) -> None:
    say(f"[packager] WARN: {text}\n")


class Plan:
    """The files packaging would copy, and every problem found on the way.

    Nothing is copied until every check has run, so a paper with three
    problems hears of all three in one run rather than of one per run, and a
    run that stops leaves no bundle behind.
    """

    def __init__(self, rules: JournalRules) -> None:
        self.rules = rules
        self.problems: list[str] = []
        # Each planned file, (source, name in the bundle), by the name in lower
        # case.
        self.files: dict[str, tuple[Path, str]] = {}

    def problem(self, text: str) -> None:
        self.problems.append(text)

    def add(self, src: Path, name: str) -> str:
        """Plan a copy, never over a file already planned under that name.

        A profile's name that lacks the placeholder telling files apart, such
        as a checklist name without {std}, gives two files one name, and
        copying the second over the first would send the journal one of them
        without a word. Names are compared ignoring case, as macOS's file
        system and an editorial office's upload form compare them.
        """
        earlier = self.files.get(name.lower())
        if earlier is not None:
            self.problem(
                f"{earlier[0].name} and {src.name} would both be packaged as {name}.\n"
                f"file_naming in {self.rules.journal_key}.yml must give each file its "
                f"own name, with {{i}} in a figure or table name and {{std}} in a "
                f"checklist name."
            )
            return name
        self.files[name.lower()] = (src, name)
        return name

    def report(self) -> None:
        """Print every problem, each continued on indented lines."""
        for problem in self.problems:
            first, *rest = problem.splitlines()
            sys.stderr.write(f"[packager] ERROR: {first}\n")
            for line in rest:
                sys.stderr.write(f"[packager]        {line}\n")

    def copy(self, out_dir: Path) -> None:
        for src, name in self.files.values():
            shutil.copy2(src, out_dir / name)


def profile_name(rules: JournalRules, key: str, default: str, src: Path) -> str:
    """The name a profile gives a file, keeping the file's own extension.

    Only the stem is taken from the profile, as it is for figures and tables:
    the packager converts nothing, so a cover letter written as a PDF has to
    reach the bundle as a .pdf whatever the profile calls it.
    """
    return f"{Path(rules.file_naming.get(key, default)).stem}{src.suffix}"


def plan_main_docx(built: Path, plan: Plan) -> str | None:
    src = built / "main.docx"
    if not src.exists():
        plan.problem(f"{src} missing; run `make submit`, which builds it.")
        return None
    return plan.add(src, profile_name(plan.rules, "main_docx", "manuscript", src))


def plan_supplement_docx(built: Path, plan: Plan, stats: dict) -> str | None:
    # A paper without a supplement has no supplementary DOCX to send. The
    # driver writes none, and one left in build/ by an older engine, holding
    # only the byline's lines, is not packaged.
    if not stats.get("supplement"):
        return None
    src = built / "supplement.docx"
    if not src.exists():
        warn(f"{src} missing; proceeding without supplement.")
        return None
    name = profile_name(plan.rules, "supplement_docx", "supplementary-material", src)
    return plan.add(src, name)


def _expand(template: str, index: int) -> str:
    return template.replace("{i}", str(index))


def accepted_formats(kind_rules: dict) -> list[str]:
    """The extensions a profile accepts for figures or tables, or none.

    A profile states one format or the list its journal's page accepts; one
    that states none checks nothing, since a format the page does not name
    would be the engine's guess presented as the journal's rule.
    """
    wanted = kind_rules.get("format")
    if not wanted:
        return []
    return [wanted.lower()] if isinstance(wanted, str) else [f.lower() for f in wanted]


def same_format(ext: str) -> str:
    """One name per format: .tif and .tiff are one, as are .jpg and .jpeg."""
    ext = ext.lstrip(".").lower()
    return {"tif": "tiff", "jpeg": "jpg"}.get(ext, ext)


def is_accepted(src: Path, accepted: list[str]) -> bool:
    return same_format(src.suffix) in {same_format(f) for f in accepted}


def warn_format(src: Path, accepted: list[str], rules: JournalRules) -> None:
    fmt = src.suffix.lstrip(".")
    if accepted and not is_accepted(src, accepted):
        warn(
            f"{src.name} is .{fmt}; {rules.display_name} asks for "
            f"{' or '.join(f'.{f}' for f in accepted)}."
        )


def warn_left_out(paper_root: Path, stats: dict, packaged: set[str]) -> None:
    """Name every image the bundle leaves out, each on a line of its own.

    Only a figure labelled {#fig:…} is numbered, so only those are packaged.
    An unlabelled figure, an image set in the text and an image in paper.yml
    are named with the line of main.md that shows them, where it can be
    found, so the author can label the one that was meant to be a figure.
    """
    left_out: list[tuple[str, str]] = []
    for figure in stats.get("figures") or []:
        if not figure.get("labelled") and figure["src"] not in packaged:
            left_out.append((figure["src"], "a figure without a {#fig:…} label"))
    for image in stats.get("images") or []:
        if image["src"] not in packaged:
            where = "in paper.yml" if image.get("metadata") else "set in the text"
            left_out.append((image["src"], f"an image {where}"))
    left_out = list(dict.fromkeys(left_out))
    if not left_out:
        return
    source = (paper_root / "main.md").read_text().splitlines()

    def line_of(src: str) -> str:
        for form in dict.fromkeys((src, unquote(src))):
            found = [str(n) for n, ln in enumerate(source, 1) if f"]({form}" in ln]
            if found:
                return (
                    f"main.md, line{'s' if len(found) > 1 else ''} {', '.join(found)}: "
                )
        return ""

    say(
        f"[packager] WARN: {len(left_out)} image(s) are not packaged, since only a "
        f"figure labelled {{#fig:…}} is numbered:\n"
    )
    for src, why in left_out:
        shown = "" if why.endswith("paper.yml") else line_of(src)
        say(f"[packager]       {shown}{unquote(src)}, {why}\n")


# The formats a journal may ask for that Word or Typst cannot show, which an
# author keeps beside a PNG of the same name, as README.md describes.
ORIGINAL_FORMATS = (".tif", ".tiff", ".eps", ".pdf")


def figure_file(src: Path, accepted: list[str]) -> Path:
    """The file to send for a figure: the format the journal asks for.

    A figure kept as PDF, EPS or TIFF has a PNG of the same name beside it for
    the DOCX and the PDF, so either may be the one the manuscript names. The
    original is sent when the profile accepts it or states no format, the PNG
    when only it is accepted, and the original, warned about, when neither is.
    """
    candidates = [src] + [
        src.with_suffix(ext)
        for ext in (*ORIGINAL_FORMATS, ".png")
        if ext != src.suffix.lower() and src.with_suffix(ext).is_file()
    ]
    originals = [p for p in candidates if p.suffix.lower() in ORIGINAL_FORMATS]
    if not originals:
        return src
    for candidate in originals + [p for p in candidates if p.suffix.lower() == ".png"]:
        if not accepted or is_accepted(candidate, accepted):
            return candidate
    return originals[0]


def panel_letter(index: int) -> str:
    """The letter of a panel, a for the first, as pandoc-crossref letters it."""
    return string.ascii_lowercase[index] if index < 26 else str(index + 1)


def plan_figures(paper_root: Path, plan: Plan, stats: dict, carry: bool) -> list[str]:
    """Plan figures as Figure1, Figure2 … in the order the manuscript uses them.

    Journals number figures by where they are cited, so the order comes from
    the document. Sorting filenames would make a supplementary figure Figure1
    whenever its name sorts first. Every figure is checked whether or not
    its file is carried, since a figure shown in the manuscript needs its
    file to have been there for the build.

    A panel figure is one figure, as the manuscript numbers it, and counts
    once against the journal's cap; its images are sent as Figure2a,
    Figure2b … in the order the manuscript shows them, and the figures after
    it keep the numbers the manuscript prints.
    """
    rules = plan.rules
    numbered = [f for f in (stats.get("figures") or []) if f.get("labelled")]

    def panels(figure: dict) -> list[str]:
        return figure.get("panels") or [figure["src"]]

    warn_left_out(paper_root, stats, {src for f in numbered for src in panels(f)})

    main_figures = [panels(f) for f in numbered if not f["supplement"]]
    supp_figures = [panels(f) for f in numbered if f["supplement"]]

    max_figs = rules.figure_rules.get("max_figures")
    if max_figs and len(main_figures) > max_figs:
        plan.problem(
            f"{len(main_figures)} figures exceeds the {rules.display_name} limit of "
            f"{max_figs}."
        )

    accepted = accepted_formats(rules.figure_rules)

    def plan_series(figures: list[list[str]], template: str) -> list[str]:
        planned = []
        for i, sources in enumerate(figures, start=1):
            for k, rel in enumerate(sources):
                # Pandoc percent-encodes an image path, so a filename
                # containing a space arrives as figures/my%20fig.png.
                src = (paper_root / unquote(rel)).resolve()
                if not src.exists():
                    plan.problem(f"{rel} referenced but missing.")
                    continue
                if not carry:
                    continue
                src = figure_file(src, accepted)
                warn_format(src, accepted, rules)
                letter = panel_letter(k) if len(sources) > 1 else ""
                name = f"{Path(_expand(template, i)).stem}{letter}{src.suffix}"
                planned.append(plan.add(src, name))
        return planned

    planned = plan_series(
        main_figures, rules.file_naming.get("figure_{i}", "Figure{i}")
    )
    planned += plan_series(supp_figures, "FigureS{i}")
    return planned


def plan_tables(paper_root: Path, plan: Plan, stats: dict, carry: bool) -> list[str]:
    """Plan tables as Table1, Table2 … in the order the manuscript declares them.

    A `::: {#tbl:baseline}` placeholder names its file, `tables/baseline.docx`:
    a table is a Word table, as R writes one, and any other file for it is a
    problem. Numbering follows the manuscript for the same reason it does for
    figures: sorting filenames would make a supplementary table Table 1. A
    table written in the manuscript itself takes its number in the same
    sequence and counts towards the limit, but has no file, so the placeholder
    after it keeps the number the manuscript prints.
    """
    rules = plan.rules
    tables_dir = paper_root / "tables"
    accepted = accepted_formats(rules.table_rules)

    declared = stats.get("tables") or []
    main_tables = [t for t in declared if not t["supplement"]]
    supp_tables = [t for t in declared if t["supplement"]]
    if not declared:
        return []

    max_tbls = rules.table_rules.get("max_tables")
    if max_tbls and len(main_tables) > max_tbls:
        plan.problem(
            f"{len(main_tables)} tables exceeds the {rules.display_name} limit of "
            f"{max_tbls}."
        )

    # Any other file for a declared table is a problem, whether or not the
    # Word file is there too: of two files for one table only the author
    # knows which is current.
    def source_of(table_id: str) -> Path | None:
        src = tables_dir / f"{table_id}.docx"
        others = sorted(
            f"tables/{p.name}"
            for p in tables_dir.glob(f"{glob.escape(table_id)}.*")
            if p.is_file() and p != src and not p.name.startswith(".")
        )
        if others:
            what = " is not a Word file" if len(others) == 1 else " are not Word files"
            plan.problem(
                f"{' and '.join(others)}{what}; the manuscript declares "
                f"{{#tbl:{table_id}}}, so its table is tables/{table_id}.docx alone.\n"
                f"Save the table from R as a Word document under that name, and keep "
                f"any other file for it outside tables/."
            )
        elif src.is_file():
            return src
        else:
            plan.problem(
                f"the manuscript declares {{#tbl:{table_id}}}, so tables/ must hold "
                f"{table_id}.docx; it does not."
            )
        return None

    def plan_series(tables: list[dict], template: str) -> list[str]:
        planned = []
        for i, table in enumerate(tables, start=1):
            if table.get("inline"):
                continue
            src = source_of(table["id"])
            if src is None or not carry:
                continue
            warn_format(src, accepted, rules)
            name = f"{Path(_expand(template, i)).stem}{src.suffix}"
            planned.append(plan.add(src, name))
        return planned

    planned = plan_series(main_tables, rules.file_naming.get("table_{i}", "Table{i}"))
    planned += plan_series(supp_tables, "TableS{i}")

    if tables_dir.is_dir():
        used = {t["id"] for t in declared if not t.get("inline")}
        # A dotfile is not a table: every template ships tables/.gitkeep.
        spare = sorted(
            p.name
            for p in tables_dir.iterdir()
            if p.is_file() and not p.name.startswith(".") and p.stem not in used
        )
        if spare:
            warn(
                f"{len(spare)} file(s) in tables/ are not declared by any "
                f"{{#tbl:…}} placeholder and are not packaged: {', '.join(spare)}"
            )
    return planned


def plan_cover_letter(paper_root: Path, plan: Plan) -> str | None:
    for candidate in ("cover-letter.docx", "cover-letter.pdf", "cover-letter.md"):
        src = paper_root / candidate
        if src.exists():
            return plan.add(
                src, profile_name(plan.rules, "cover_letter", candidate, src)
            )
    warn("no cover-letter.* at the paper root.")
    return None


NOTE_ATTRIBUTES = re.compile(r"\{[^}]*\.coauthor-comment\b")


def note_lines(main_md: Path) -> list[int]:
    """The line of main.md that closes each note to a co-author, in order.

    Pandoc's Markdown reader keeps no source positions, so a note is found by
    the attribute block that makes it one, which ends the note. Fenced code is
    skipped, since a note there is an example rather than a note.
    """
    lines: list[int] = []
    fence = ""
    for number, line in enumerate(main_md.read_text().splitlines(), start=1):
        marker = re.match(r"\s*(`{3,}|~{3,})", line)
        if marker and (not fence or marker.group(1).startswith(fence)):
            fence = "" if fence else marker.group(1)[:3]
            continue
        if not fence:
            lines += [number] * len(NOTE_ATTRIBUTES.findall(line))
    return lines


def check_notes(paper_root: Path, plan: Plan, stats: dict) -> None:
    """Refuse to send a manuscript that still holds a note to a co-author.

    The DOCX carries a note as a Word comment, so the journal would read it;
    there is no override, since a note is resolved by deleting it.
    """
    notes = stats.get("notes") or []
    if not notes:
        return
    in_text = [n for n in notes if not n.get("metadata")]
    lines = note_lines(paper_root / "main.md")
    if len(lines) != len(in_text):
        lines = []

    def shown(note: dict) -> str:
        who = f"{note['author']}: " if note.get("author") else ""
        return f"[{who}{note['text']}]"

    listed = [
        f"main.md, line {lines[i]}: {shown(n)}" if lines else f"main.md: {shown(n)}"
        for i, n in enumerate(in_text)
    ]
    listed += [f"paper.yml: {shown(n)}" for n in notes if n.get("metadata")]
    plan.problem(
        f"{len(notes)} note(s) to a co-author remain, and the journal would read "
        f"each one as a comment in the manuscript:\n"
        + "\n".join(listed)
        + "\nResolve each note and delete it."
    )


def plan_checklists(
    paper_root: Path, plan: Plan, named: tuple[list[str], str]
) -> list[str]:
    """Plan each checklist the paper sends; one without its file is a problem.

    The problem names where the list came from, paper.yml or the profile,
    since that is where the author either adds the file or changes the list.
    """
    rules = plan.rules
    wanted, source = named
    planned = []
    for std in wanted:
        for ext in ("pdf", "docx", "md"):
            src = paper_root / "checklists" / f"{std}.{ext}"
            if src.exists():
                template = rules.file_naming.get("checklist", f"{std}-checklist.{ext}")
                dst_name = template.replace("{std}", std)
                dst_name = re.sub(r"\{[a-z|]+\}", std, dst_name)
                if not dst_name.endswith(f".{ext}"):
                    dst_name = f"{Path(dst_name).stem}.{ext}"
                planned.append(plan.add(src, dst_name))
                break
        else:
            plan.problem(
                f"{source} names the {std.upper()} checklist, and checklists/ holds no "
                f"{std}.pdf, {std}.docx or {std}.md."
            )
    return planned


# ---------- bundling ----------


def bundle(staging: Path, bundle_format: str, out_path: Path) -> Path:
    """Write the bundle in the profile's form, beside --out and under its name.

    `make submit` asks for submission-<journal>.zip whatever the profile says,
    so the suffix is the form's: a tar bundle is .tar.gz and a folder has none.
    """
    base = out_path
    for suffix in (".zip", ".tar.gz", ".tgz"):
        if out_path.name.endswith(suffix):
            base = out_path.with_name(out_path.name.removesuffix(suffix))
            break
    if bundle_format == "none":
        if base.is_dir():
            shutil.rmtree(base)
        elif base.exists():
            base.unlink()
        shutil.copytree(staging, base)
        return base
    if bundle_format == "zip":
        target = base.with_name(f"{base.name}.zip")
        with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for p in sorted(staging.rglob("*")):
                if p.is_file():
                    zf.write(p, arcname=p.relative_to(staging))
        return target
    shutil.make_archive(str(base), "gztar", root_dir=str(staging))
    return base.with_name(f"{base.name}.tar.gz")


# ---------- main ----------


def main() -> None:
    p = argparse.ArgumentParser(
        description="Package a manuscript for journal submission."
    )
    p.add_argument(
        "--paper-root", required=True, type=Path, help="Directory holding main.md."
    )
    p.add_argument(
        "--journal",
        required=True,
        help="Key of a submission-rules/<key>.yml beside paper.yml, else of the "
        "engine's styles/submission-rules/<key>.yml.",
    )
    p.add_argument("--out", type=Path, help="Where to write the bundle.")
    p.add_argument(
        "--built",
        type=Path,
        help="The folder holding the built main.docx and supplement.docx; "
        "<paper-root>/build without it.",
    )
    p.add_argument(
        "--check",
        action="store_true",
        help="Run every check that does not need the built DOCX, report what it "
        "finds, and print the form for tables and for figures, such as "
        "'end separate'; package nothing.",
    )
    p.add_argument(
        "--checked",
        action="store_true",
        help="An earlier --check has reported its findings; check again, but "
        "print only problems and what packaging adds.",
    )
    args = p.parse_args()
    if not args.check and args.out is None:
        p.error("--out is required to package")
    ALREADY_CHECKED["quiet"] = args.checked

    paper_root = args.paper_root.resolve()
    if not (paper_root / "main.md").exists():
        sys.stderr.write(f"[packager] ERROR: no main.md in {paper_root}.\n")
        sys.exit(8)

    rules = JournalRules.load(args.journal, paper_root)
    build = read_build(paper_root)
    forms = read_placement(build, rules)
    built = (args.built or paper_root / "build").resolve()
    say(f"[packager] packaging for {rules.display_name}\n")
    say(f"[packager] profile: {rules.path}\n")
    for kind in ("tables", "figures"):
        form, source = forms[kind]
        say(f"[packager] {kind} {form}: {FORM_PHRASES[(kind, form)]}; from {source}\n")

    if not rules.verified:
        warn(
            f"{rules.journal_key}.yml is not marked verified. Check the journal's "
            f"current author instructions before submitting."
        )
        if rules.source_url:
            say(f"[packager]       {rules.source_url}\n")

    stats = measure(paper_root)

    # Every check runs before anything is copied, and every problem is
    # reported before packaging stops, with one exit code.
    plan = Plan(rules)
    limits = read_limits(build, plan.problems)
    if build.get("limits") is None:
        warn(
            "no build.limits in paper.yml, so nothing is checked against the "
            "journal's instructions."
        )
    elif not limits and not plan.problems:
        warn(
            "build.limits in paper.yml sets no limit, every one being empty or ~, "
            "so nothing is checked against the journal's instructions."
        )
    over = check_limits(stats, limits)
    for problem in over:
        plan.problem(problem)
    check_notes(paper_root, plan, stats)
    # `make submit` checks before it builds, so --check skips the built DOCX.
    main_docx = None if args.check else plan_main_docx(built, plan)
    supp_docx = None if args.check else plan_supplement_docx(built, plan, stats)
    # A table or figure is sent as a file of its own exactly when the
    # manuscript does not hold it: a table in the separate form, a figure in
    # the end or separate form, whose image the manuscript leaves out.
    carry_tables = forms["tables"][0] == "separate"
    carry_figures = forms["figures"][0] != "inline"
    figures = plan_figures(paper_root, plan, stats, carry_figures)
    tables = plan_tables(paper_root, plan, stats, carry_tables)
    cover = plan_cover_letter(paper_root, plan)
    checklists = plan_checklists(
        paper_root, plan, read_checklists(build, rules, plan.problems)
    )

    if plan.problems:
        plan.report()
        # `make submit` is how a paper packages, and it takes no options, so
        # the way past a limit is the limit itself, which the author set in
        # paper.yml.
        if over:
            sys.stderr.write(
                "[packager]        Cut the text, or, where the journal's page allows "
                "more, raise the limit under build.limits in paper.yml.\n"
            )
        sys.stderr.write(
            f"[packager] {len(plan.problems)} problem(s), so nothing was packaged.\n"
        )
        sys.exit(5)

    # make submit builds the manuscript in these forms next.
    if args.check:
        print(f"{forms['tables'][0]} {forms['figures'][0]}")
        return

    args.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        staging = Path(tmp)
        plan.copy(staging)
        written = bundle(staging, rules.bundle_format, args.out)

    sys.stderr.write(f"[packager] wrote {written}\n")
    sys.stderr.write(f"[packager]   main: {main_docx}\n")
    if supp_docx:
        sys.stderr.write(f"[packager]   supplement: {supp_docx}\n")
    sys.stderr.write(
        f"[packager]   figures: {len(figures)} file(s)\n"
        if carry_figures
        else "[packager]   figures: in the manuscript\n"
    )
    sys.stderr.write(
        f"[packager]   tables: {len(tables)} file(s)\n"
        if carry_tables
        else "[packager]   tables: in the manuscript\n"
    )
    if cover:
        sys.stderr.write(f"[packager]   cover: {cover}\n")
    if checklists:
        sys.stderr.write(f"[packager]   checklists: {', '.join(checklists)}\n")

    # Journals rarely name the files they want, and a profile holds only what
    # its journal's page states, so the reader is told which names are ours.
    if not rules.file_naming:
        sys.stderr.write(
            f"[packager]   {rules.journal_key}.yml names no files, so these are the "
            f"engine's names.\n"
        )

    if rules.special_requirements:
        sys.stderr.write("\n[packager] before you submit:\n")
        for line in rules.special_requirements.splitlines():
            sys.stderr.write(f"  {line}\n")


if __name__ == "__main__":
    main()
