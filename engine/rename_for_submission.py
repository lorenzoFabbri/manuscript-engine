#!/usr/bin/env python3
"""Package a built manuscript for submission to a named journal.

Reads engine/styles/submission-rules/<journal>.yml, checks the manuscript
against the journal's stated limits, renames the build artefacts to the
journal's required filenames, and emits a bundle.

Usage:
    rename_for_submission.py --paper-root <dir> --journal <key> --out <path>

Limits are checked before anything is copied, and every violation is reported
in one pass so a single run tells you everything that has to change.
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
import tempfile
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

try:
    import yaml
except ImportError:
    sys.stderr.write(
        "[packager] ERROR: PyYAML required. Install via `pip install pyyaml`.\n"
    )
    sys.exit(2)

ENGINE_ROOT = Path(__file__).resolve().parent
STYLES_DIR = ENGINE_ROOT / "styles" / "submission-rules"

SUPPLEMENT_MARKER = "{#sec:supp}"


# ---------- journal rules ----------


@dataclass
class JournalRules:
    journal_key: str
    display_name: str
    citation_style: str
    word_limits: dict
    reference_limit: int | None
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
        with path.open() as f:
            data = yaml.safe_load(f)
        return cls(
            journal_key=data["journal_key"],
            display_name=data["display_name"],
            citation_style=data.get("citation_style", ""),
            word_limits=data.get("word_limits") or {},
            reference_limit=data.get("reference_limit"),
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


@dataclass
class Manuscript:
    """The parts of main.md a journal imposes limits on."""

    abstract: str = ""
    main_text: str = ""
    citation_keys: set = field(default_factory=set)

    @classmethod
    def read(cls, main_md: Path) -> Manuscript:
        text = main_md.read_text()
        # Only the main body is measured; journals count the supplement separately.
        body = text.split(SUPPLEMENT_MARKER)[0]

        abstract = ""
        m = re.search(
            r"^:::+\s*\{[^}]*\.style-abstract[^}]*\}\s*$(.*?)^:::+\s*$",
            body,
            re.S | re.M,
        )
        if m:
            abstract = m.group(1)
            body = body.replace(m.group(0), "")

        # The rendered reference list is not part of a journal's word count.
        body = re.split(r"^#+\s+References\b", body, maxsplit=1, flags=re.M)[0]

        return cls(
            abstract=abstract,
            main_text=body,
            citation_keys=set(re.findall(r"@([A-Za-z][\w:.#$%&+?<>~/-]*)", body)),
        )


def count_words(markdown: str) -> int:
    """Approximate a journal's word count of a Markdown fragment.

    Journals count prose. Fenced code, div fences, image and link targets,
    citation keys and attribute blocks are markup rather than prose, so they
    are removed before counting.
    """
    text = markdown
    text = re.sub(r"^```.*?^```", " ", text, flags=re.S | re.M)  # fenced code
    text = re.sub(r"^:::+.*$", " ", text, flags=re.M)  # div fences
    text = re.sub(r"!\[[^\]]*\]\([^)]*\)", " ", text)  # images, caption and all
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", text)  # links keep their text
    text = re.sub(r"\[-?@[^\]]*\]", " ", text)  # bracketed citations
    text = re.sub(r"(?<!\w)@[A-Za-z][\w:.#-]*", " ", text)  # in-text citations
    text = re.sub(r"\{[^}]*\}", " ", text)  # attribute blocks
    text = re.sub(r"[#*_>`|]", " ", text)  # inline markup
    return len(text.split())


# ---------- limit checks ----------


def check_limits(paper_root: Path, rules: JournalRules) -> list[str]:
    """Return a list of limit violations; empty means the paper fits."""
    problems: list[str] = []

    main_md = paper_root / "main.md"
    if not main_md.exists():
        return [f"{main_md} missing"]

    ms = Manuscript.read(main_md)

    abstract_limit = rules.word_limits.get("abstract")
    if abstract_limit and ms.abstract:
        n = count_words(ms.abstract)
        if n > abstract_limit:
            problems.append(f"abstract is {n} words, limit {abstract_limit}")

    main_limit = rules.word_limits.get("main_text")
    if main_limit:
        n = count_words(ms.main_text)
        if n > main_limit:
            problems.append(f"main text is {n} words, limit {main_limit}")

    if rules.reference_limit:
        n = len(ms.citation_keys)
        if n > rules.reference_limit:
            problems.append(f"{n} references cited, limit {rules.reference_limit}")

    return problems


# ---------- collection ----------


def collect_main_docx(paper_root: Path, rules: JournalRules, out_dir: Path) -> Path:
    src = paper_root / "build" / "main.docx"
    if not src.exists():
        sys.stderr.write(f"[packager] ERROR: {src} missing — run `make docx` first.\n")
        sys.exit(4)
    dst = out_dir / rules.file_naming.get("main_docx", "manuscript.docx")
    shutil.copy2(src, dst)
    return dst


def collect_supplement_docx(
    paper_root: Path, rules: JournalRules, out_dir: Path
) -> Path | None:
    src = paper_root / "build" / "supplement.docx"
    if not src.exists():
        sys.stderr.write(
            f"[packager] WARN: {src} missing; proceeding without supplement.\n"
        )
        return None
    dst = out_dir / rules.file_naming.get(
        "supplement_docx", "supplementary-material.docx"
    )
    shutil.copy2(src, dst)
    return dst


def _expand(template: str, index: int) -> str:
    return template.replace("{i}", str(index))


def collect_figures(paper_root: Path, rules: JournalRules, out_dir: Path) -> list[Path]:
    figures_dir = paper_root / "figures"
    if not figures_dir.is_dir():
        return []
    wanted = rules.figure_rules.get("format", "pdf")
    figures = sorted(figures_dir.glob(f"*.{wanted}"))
    fmt = wanted
    if not figures:
        for alt in ("pdf", "png", "tif", "tiff", "eps"):
            figures = sorted(figures_dir.glob(f"*.{alt}"))
            if figures:
                fmt = alt
                sys.stderr.write(
                    f"[packager] WARN: no .{wanted} figures; packaging .{alt} instead. "
                    f"{rules.display_name} asks for .{wanted}.\n"
                )
                break
    if not figures:
        return []

    max_figs = rules.figure_rules.get("max_figures")
    if max_figs and len(figures) > max_figs:
        sys.stderr.write(
            f"[packager] ERROR: {len(figures)} figures exceeds the "
            f"{rules.display_name} limit of {max_figs}.\n"
        )
        sys.exit(5)

    template = rules.file_naming.get("figure_{i}", "Figure{i}." + fmt)
    if not template.endswith(f".{fmt}"):
        template = f"{Path(template).stem}.{fmt}"

    collected = []
    for i, src in enumerate(figures, start=1):
        dst = out_dir / _expand(template, i)
        shutil.copy2(src, dst)
        collected.append(dst)
    return collected


def collect_tables(paper_root: Path, rules: JournalRules, out_dir: Path) -> list[Path]:
    tables_dir = paper_root / "tables"
    if not tables_dir.is_dir():
        return []
    fmt = rules.table_rules.get("format", "docx")
    tables = sorted(tables_dir.glob(f"*.{fmt}"))
    if not tables:
        return []

    max_tbls = rules.table_rules.get("max_tables")
    if max_tbls and len(tables) > max_tbls:
        sys.stderr.write(
            f"[packager] ERROR: {len(tables)} tables exceeds the "
            f"{rules.display_name} limit of {max_tbls}.\n"
        )
        sys.exit(5)

    template = rules.file_naming.get("table_{i}", "Table{i}." + fmt)
    collected = []
    for i, src in enumerate(tables, start=1):
        dst = out_dir / _expand(template, i)
        shutil.copy2(src, dst)
        collected.append(dst)
    return collected


def collect_cover_letter(
    paper_root: Path, rules: JournalRules, out_dir: Path
) -> Path | None:
    for candidate in ("cover-letter.docx", "cover-letter.pdf", "cover-letter.md"):
        src = paper_root / candidate
        if src.exists():
            dst = out_dir / rules.file_naming.get("cover_letter", candidate)
            shutil.copy2(src, dst)
            return dst
    sys.stderr.write("[packager] WARN: no cover-letter.* at the paper root.\n")
    return None


def collect_checklists(
    paper_root: Path, rules: JournalRules, out_dir: Path
) -> list[Path]:
    collected = []
    for std in rules.checklist_required:
        for ext in ("pdf", "docx", "md"):
            src = paper_root / "checklists" / f"{std}.{ext}"
            if src.exists():
                template = rules.file_naming.get("checklist", f"{std}-checklist.{ext}")
                dst_name = template.replace("{std}", std)
                dst_name = re.sub(r"\{[a-z|]+\}", std, dst_name)
                if not dst_name.endswith(f".{ext}"):
                    dst_name = f"{Path(dst_name).stem}.{ext}"
                shutil.copy2(src, out_dir / dst_name)
                collected.append(out_dir / dst_name)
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
    if bundle_format == "none":
        if out_path.exists():
            shutil.rmtree(out_path)
        shutil.copytree(staging, out_path)
        return out_path
    if bundle_format == "zip":
        with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for p in sorted(staging.rglob("*")):
                if p.is_file():
                    zf.write(p, arcname=p.relative_to(staging))
        return out_path
    if bundle_format == "tar":
        base = str(out_path).removesuffix(".tar.gz").removesuffix(".tgz")
        shutil.make_archive(base, "gztar", root_dir=str(staging))
        return Path(f"{base}.tar.gz")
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
    p.add_argument(
        "--ignore-limits",
        action="store_true",
        help="Package even if the manuscript exceeds the journal's stated limits.",
    )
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

    problems = check_limits(paper_root, rules)
    if problems:
        level = "WARN" if args.ignore_limits else "ERROR"
        for problem in problems:
            sys.stderr.write(f"[packager] {level}: {problem}\n")
        if not args.ignore_limits:
            sys.stderr.write("[packager]        Cut, or re-run with --ignore-limits.\n")
            sys.exit(9)

    args.out.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmp:
        staging = Path(tmp)
        main_docx = collect_main_docx(paper_root, rules, staging)
        supp_docx = collect_supplement_docx(paper_root, rules, staging)
        figures = collect_figures(paper_root, rules, staging)
        tables = collect_tables(paper_root, rules, staging)
        cover = collect_cover_letter(paper_root, rules, staging)
        checklists = collect_checklists(paper_root, rules, staging)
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

    if rules.special_requirements:
        sys.stderr.write("\n[packager] before you submit:\n")
        for line in rules.special_requirements.splitlines():
            sys.stderr.write(f"  {line}\n")


if __name__ == "__main__":
    main()
