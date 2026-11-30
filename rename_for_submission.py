#!/usr/bin/env python3
"""Package a built manuscript for submission to a named journal.

Copies the built DOCX, the figures, the tables, the cover letter and the
checklists into one bundle, under the names the journal's profile gives or,
where it gives none, the engine's own.

Usage:
    rename_for_submission.py --paper-root <dir> --journal <key> --out <path>

The packager reads two files. The journal's profile,
styles/submission-rules/<journal>.yml, holds what the journal's page states
about the files: their names, formats and caps, and the checklists it
requires. The paper's own paper.yml holds the word and reference limits under
build.limits, and may name its own checklists; the README beside the profiles
says why the limits live there.

The limits are read and checked before any file is copied: the limits that
cannot be read are reported together, and so are those exceeded. The figure
and table caps, a missing figure, table or checklist file, and two files given
one name stop packaging at the first one found, part way through copying into
a temporary folder, so no bundle is written.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import shutil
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

    @classmethod
    def load(cls, journal_key: str) -> JournalRules:
        path = STYLES_DIR / f"{journal_key}.yml"
        if not path.exists():
            available = sorted(p.stem for p in STYLES_DIR.glob("*.yml"))
            sys.stderr.write(
                f"[packager] ERROR: no rules for journal {journal_key!r}.\n"
                f"[packager]        Expected {path}\n"
                f"[packager]        Available: {', '.join(available)}\n"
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


def read_limits(build: dict) -> dict:
    """The journal's limits, as recorded by the author in paper.yml.

    A limit the packager cannot read stops it: one under a key it does not
    know, such as main-text, or one that is not a whole number, such as
    "4,000", would otherwise be skipped and a paper over the journal's limit
    packaged without a word.
    """
    limits = build.get("limits") or {}
    if not isinstance(limits, dict):
        sys.stderr.write(
            "[packager] ERROR: build.limits in paper.yml must map each limit to a "
            "number, such as main_text: 4000.\n"
        )
        sys.exit(9)
    problems = []
    unknown = sorted(set(limits) - set(LIMIT_KEYS))
    if unknown:
        problems.append(
            f"build.limits in paper.yml has unrecognised keys: {', '.join(unknown)}; "
            f"the limits read are {', '.join(LIMIT_KEYS)}."
        )
    for key in LIMIT_KEYS:
        value = limits.get(key)
        whole = isinstance(value, int) and not isinstance(value, bool) and value >= 0
        if value is not None and not whole:
            problems.append(
                f"build.limits.{key} in paper.yml is {value!r}; write a whole "
                f"number without separators, such as 4000, or ~ for no limit."
            )
    for problem in problems:
        sys.stderr.write(f"[packager] ERROR: {problem}\n")
    if problems:
        sys.exit(9)
    return {k: limits[k] for k in LIMIT_KEYS if limits.get(k)}


def read_checklists(build: dict, rules: JournalRules) -> list[str]:
    """The reporting checklists this paper sends.

    A journal's profile names the checklists its usual article needs, but which
    apply depends on the study's design: IJE wants STROBE for an observational
    study and RECORD as well when the data were routinely collected. So a list
    under build.checklists in paper.yml, the one file a paper edits, replaces
    the profile's.
    """
    own = build.get("checklists")
    if own is None:
        return list(rules.checklist_required)
    if isinstance(own, str):
        own = [own]
    if not isinstance(own, list) or not all(isinstance(s, str) for s in own):
        sys.stderr.write(
            "[packager] ERROR: build.checklists in paper.yml must be a list of "
            "checklist names, such as [strobe, record].\n"
        )
        sys.exit(6)
    if sorted(own) != sorted(rules.checklist_required):
        profile = ", ".join(rules.checklist_required) or "none"
        sys.stderr.write(
            f"[packager] checklists from paper.yml: {', '.join(own) or 'none'} "
            f"(the {rules.journal_key} profile names {profile})\n"
        )
    return [s.lower() for s in own]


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


# ---------- collection ----------


def profile_name(rules: JournalRules, key: str, default: str, src: Path) -> str:
    """The name a profile gives a file, keeping the file's own extension.

    Only the stem is taken from the profile, as it is for figures and tables:
    the packager converts nothing, so a cover letter written as a PDF has to
    reach the bundle as a .pdf whatever the profile calls it.
    """
    return f"{Path(rules.file_naming.get(key, default)).stem}{src.suffix}"


# The source of each file in the bundle, by the name it was packaged under.
PLACED: dict[str, Path] = {}


def place(src: Path, out_dir: Path, name: str, rules: JournalRules) -> Path:
    """Copy a file into the bundle, never over one already packaged.

    A profile's name that lacks the placeholder telling files apart, such as
    a checklist name without {std}, gives two files one name, and copying the
    second over the first would send the journal one of them without a word.
    Names are compared ignoring case, as macOS's file system and an editorial
    office's upload form compare them.
    """
    earlier = PLACED.get(name.lower())
    if earlier is not None:
        sys.stderr.write(
            f"[packager] ERROR: {earlier.name} and {src.name} would both be packaged "
            f"as {name}.\n"
            f"[packager]        file_naming in {rules.journal_key}.yml must give each "
            f"file its own name, with {{i}} in a figure or table name and {{std}} in "
            f"a checklist name.\n"
        )
        sys.exit(3)
    PLACED[name.lower()] = src
    dst = out_dir / name
    shutil.copy2(src, dst)
    return dst


def collect_main_docx(paper_root: Path, rules: JournalRules, out_dir: Path) -> Path:
    src = paper_root / "build" / "main.docx"
    if not src.exists():
        sys.stderr.write(f"[packager] ERROR: {src} missing — run `make docx` first.\n")
        sys.exit(4)
    name = profile_name(rules, "main_docx", "manuscript", src)
    return place(src, out_dir, name, rules)


def collect_supplement_docx(
    paper_root: Path, rules: JournalRules, out_dir: Path, stats: dict
) -> Path | None:
    # A paper without a supplement has no supplementary DOCX to send. The
    # driver writes none, and one left in build/ by an older engine, holding
    # only the byline's lines, is not packaged.
    if not stats.get("supplement"):
        return None
    src = paper_root / "build" / "supplement.docx"
    if not src.exists():
        sys.stderr.write(
            f"[packager] WARN: {src} missing; proceeding without supplement.\n"
        )
        return None
    name = profile_name(rules, "supplement_docx", "supplementary-material", src)
    return place(src, out_dir, name, rules)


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


def warn_format(src: Path, accepted: list[str], rules: JournalRules) -> None:
    fmt = src.suffix.lstrip(".")
    if accepted and fmt.lower() not in accepted:
        sys.stderr.write(
            f"[packager] WARN: {src.name} is .{fmt}; {rules.display_name} asks for "
            f"{' or '.join(f'.{f}' for f in accepted)}.\n"
        )


def collect_figures(
    paper_root: Path, rules: JournalRules, out_dir: Path, stats: dict
) -> list[Path]:
    """Copy figures as Figure1, Figure2 … in the order the manuscript uses them.

    Journals number figures by where they are cited, so the order comes from
    the document. Sorting filenames would make a supplementary figure Figure1
    whenever its name sorts first.
    """
    unlabelled = [
        f["src"] for f in (stats.get("figures") or []) if not f.get("labelled")
    ]
    if unlabelled:
        sys.stderr.write(
            f"[packager] WARN: {len(unlabelled)} figure(s) carry no {{#fig:…}} label, so the "
            f"manuscript does not number them and they are not packaged: "
            f"{', '.join(unlabelled)}\n"
        )

    numbered = [f for f in (stats.get("figures") or []) if f.get("labelled")]
    packaged = {f["src"] for f in numbered}
    loose = list(
        dict.fromkeys(
            i["src"] for i in (stats.get("images") or []) if i["src"] not in packaged
        )
    )
    if loose:
        sys.stderr.write(
            f"[packager] WARN: {len(loose)} image(s) sit in the text rather than in a "
            f"figure, so the manuscript does not number them and they are not "
            f"packaged: {', '.join(loose)}\n"
        )

    main_figures = [f["src"] for f in numbered if not f["supplement"]]
    supp_figures = [f["src"] for f in numbered if f["supplement"]]
    if not main_figures and not supp_figures:
        return []

    max_figs = rules.figure_rules.get("max_figures")
    if max_figs and len(main_figures) > max_figs:
        sys.stderr.write(
            f"[packager] ERROR: {len(main_figures)} figures exceeds the "
            f"{rules.display_name} limit of {max_figs}.\n"
        )
        sys.exit(5)

    accepted = accepted_formats(rules.figure_rules)

    def copy_series(sources: list[str], template: str) -> list[Path]:
        collected = []
        for i, rel in enumerate(sources, start=1):
            # Pandoc percent-encodes an image path, so a filename containing a
            # space arrives as figures/my%20fig.png.
            src = (paper_root / unquote(rel)).resolve()
            if not src.exists():
                sys.stderr.write(f"[packager] ERROR: {rel} referenced but missing.\n")
                sys.exit(5)
            fmt = src.suffix.lstrip(".")
            warn_format(src, accepted, rules)
            name = _expand(template, i)
            name = f"{Path(name).stem}.{fmt}"
            collected.append(place(src, out_dir, name, rules))
        return collected

    collected = copy_series(
        main_figures, rules.file_naming.get("figure_{i}", "Figure{i}")
    )
    collected += copy_series(supp_figures, "FigureS{i}")
    return collected


def collect_tables(
    paper_root: Path, rules: JournalRules, out_dir: Path, stats: dict
) -> list[Path]:
    """Copy tables as Table1, Table2 … in the order the manuscript declares them.

    A `::: {#tbl:baseline}` placeholder names its file: `tables/baseline.<ext>`,
    in whatever format the table was written. Numbering follows the manuscript
    for the same reason it does for figures: sorting filenames would make a
    supplementary table Table 1. A table written in the manuscript itself takes
    its number in the same sequence and counts towards the limit, but has no
    file, so the placeholder after it keeps the number the manuscript prints.
    """
    tables_dir = paper_root / "tables"
    accepted = accepted_formats(rules.table_rules)

    declared = stats.get("tables") or []
    main_tables = [t for t in declared if not t["supplement"]]
    supp_tables = [t for t in declared if t["supplement"]]
    if not declared:
        return []

    max_tbls = rules.table_rules.get("max_tables")
    if max_tbls and len(main_tables) > max_tbls:
        sys.stderr.write(
            f"[packager] ERROR: {len(main_tables)} tables exceeds the "
            f"{rules.display_name} limit of {max_tbls}.\n"
        )
        sys.exit(5)

    def source_of(table_id: str) -> Path:
        found = sorted(tables_dir.glob(f"{glob.escape(table_id)}.*"))
        if len(found) != 1:
            what = "no file" if not found else ", ".join(p.name for p in found)
            sys.stderr.write(
                f"[packager] ERROR: the manuscript declares {{#tbl:{table_id}}}, so "
                f"tables/ must hold one {table_id}.<ext>; it holds {what}.\n"
            )
            sys.exit(5)
        return found[0]

    def copy_tables(tables: list[dict], template: str) -> list[Path]:
        collected = []
        for i, table in enumerate(tables, start=1):
            if table.get("inline"):
                continue
            src = source_of(table["id"])
            warn_format(src, accepted, rules)
            name = f"{Path(_expand(template, i)).stem}{src.suffix}"
            collected.append(place(src, out_dir, name, rules))
        return collected

    collected = copy_tables(main_tables, rules.file_naming.get("table_{i}", "Table{i}"))
    collected += copy_tables(supp_tables, "TableS{i}")

    if tables_dir.is_dir():
        used = {t["id"] for t in declared if not t.get("inline")}
        spare = sorted(
            p.name for p in tables_dir.iterdir() if p.is_file() and p.stem not in used
        )
        if spare:
            sys.stderr.write(
                f"[packager] WARN: {len(spare)} file(s) in tables/ are not declared by any "
                f"{{#tbl:…}} placeholder and are not packaged: {', '.join(spare)}\n"
            )
    return collected


def collect_cover_letter(
    paper_root: Path, rules: JournalRules, out_dir: Path
) -> Path | None:
    for candidate in ("cover-letter.docx", "cover-letter.pdf", "cover-letter.md"):
        src = paper_root / candidate
        if src.exists():
            name = profile_name(rules, "cover_letter", candidate, src)
            return place(src, out_dir, name, rules)
    sys.stderr.write("[packager] WARN: no cover-letter.* at the paper root.\n")
    return None


def collect_checklists(
    paper_root: Path, rules: JournalRules, out_dir: Path, wanted: list[str]
) -> list[Path]:
    collected = []
    for std in wanted:
        for ext in ("pdf", "docx", "md"):
            src = paper_root / "checklists" / f"{std}.{ext}"
            if src.exists():
                template = rules.file_naming.get("checklist", f"{std}-checklist.{ext}")
                dst_name = template.replace("{std}", std)
                dst_name = re.sub(r"\{[a-z|]+\}", std, dst_name)
                if not dst_name.endswith(f".{ext}"):
                    dst_name = f"{Path(dst_name).stem}.{ext}"
                collected.append(place(src, out_dir, dst_name, rules))
                break
        else:
            sys.stderr.write(
                f"[packager] ERROR: {rules.display_name} requires the {std.upper()} "
                f"checklist; expected checklists/{std}.(pdf|docx|md).\n"
            )
            sys.exit(6)
    return collected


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
    if bundle_format == "tar":
        shutil.make_archive(str(base), "gztar", root_dir=str(staging))
        return base.with_name(f"{base.name}.tar.gz")
    sys.stderr.write(f"[packager] ERROR: unsupported bundle_format {bundle_format!r}\n")
    sys.exit(7)


# ---------- main ----------


def main() -> None:
    p = argparse.ArgumentParser(
        description="Package a manuscript for journal submission."
    )
    p.add_argument(
        "--paper-root", required=True, type=Path, help="Directory holding main.md."
    )
    p.add_argument(
        "--journal", required=True, help="Key of a styles/submission-rules/<key>.yml."
    )
    p.add_argument("--out", required=True, type=Path, help="Where to write the bundle.")
    args = p.parse_args()

    paper_root = args.paper_root.resolve()
    if not (paper_root / "main.md").exists():
        sys.stderr.write(f"[packager] ERROR: no main.md in {paper_root}.\n")
        sys.exit(8)

    rules = JournalRules.load(args.journal)
    sys.stderr.write(f"[packager] packaging for {rules.display_name}\n")

    if not rules.verified:
        sys.stderr.write(
            f"[packager] WARN: {rules.journal_key}.yml is not marked verified. Check the "
            f"journal's current author instructions before submitting.\n"
        )
        if rules.source_url:
            sys.stderr.write(f"[packager]       {rules.source_url}\n")

    stats = measure(paper_root)
    build = read_build(paper_root)
    limits = read_limits(build)
    if not limits:
        sys.stderr.write(
            "[packager] WARN: no build.limits in paper.yml, so nothing is checked "
            "against the journal's instructions.\n"
        )

    problems = check_limits(stats, limits)
    # `make submit` is how a paper packages, and it takes no options, so the
    # way past a limit is the limit itself, which the author set in paper.yml.
    if problems:
        for problem in problems:
            sys.stderr.write(f"[packager] ERROR: {problem}\n")
        sys.stderr.write(
            "[packager]        Cut the text, or, where the journal's page allows more, "
            "raise the limit under build.limits in paper.yml.\n"
        )
        sys.exit(9)

    args.out.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        staging = Path(tmp)
        main_docx = collect_main_docx(paper_root, rules, staging)
        supp_docx = collect_supplement_docx(paper_root, rules, staging, stats)
        figures = collect_figures(paper_root, rules, staging, stats)
        tables = collect_tables(paper_root, rules, staging, stats)
        cover = collect_cover_letter(paper_root, rules, staging)
        checklists = collect_checklists(
            paper_root, rules, staging, read_checklists(build, rules)
        )
        written = bundle(staging, rules.bundle_format, args.out)

    sys.stderr.write(f"[packager] wrote {written}\n")
    sys.stderr.write(f"[packager]   main: {main_docx.name}\n")
    if supp_docx:
        sys.stderr.write(f"[packager]   supplement: {supp_docx.name}\n")
    sys.stderr.write(f"[packager]   figures: {len(figures)}\n")
    sys.stderr.write(f"[packager]   tables: {len(tables)}\n")
    if cover:
        sys.stderr.write(f"[packager]   cover: {cover.name}\n")
    if checklists:
        sys.stderr.write(
            f"[packager]   checklists: {', '.join(p.name for p in checklists)}\n"
        )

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
