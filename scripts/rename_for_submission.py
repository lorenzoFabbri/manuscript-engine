#!/usr/bin/env python3
"""
rename_for_submission.py — submission packager for manuscript-engine.

Reads a per-journal rules file from styles/submission-rules/<journal>.yml,
gathers the paper's build artefacts, renames them per the journal's
convention, and emits a submission-ready ZIP (or tarball / unbundled
directory depending on bundle_format).

Usage:
    rename_for_submission.py \
        --paper-root /path/to/paper \
        --journal <journal-key> \
        --out /path/to/submission.zip

The paper must have been built at least once (make all | ci) so build/
contains main.docx and supplement.docx. Figures are pulled from
manuscript/figures/; tables from manuscript/tables/; cover letter and
checklist from manuscript/.

Phase 4 scope: functional stub with full rename and packaging logic. Phase 5
hooks this into /manuscript-build as a post-build step.
"""

from __future__ import annotations

import argparse
import re
import shutil
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path

try:
    import yaml
except ImportError:
    sys.stderr.write(
        "[packager] ERROR: PyYAML required. Install via `pip install pyyaml`.\n"
    )
    sys.exit(2)

ENGINE_ROOT = Path(__file__).resolve().parent.parent
STYLES_DIR = ENGINE_ROOT / "styles" / "submission-rules"


# ---------- types ----------


@dataclass
class JournalRules:
    journal_key: str
    display_name: str
    citation_style: str
    word_limits: dict
    figure_rules: dict
    table_rules: dict
    file_naming: dict
    bundle_format: str
    checklist_required: list
    special_requirements: str

    @classmethod
    def load(cls, journal_key: str) -> "JournalRules":
        path = STYLES_DIR / f"{journal_key}.yml"
        if not path.exists():
            sys.stderr.write(
                f"[packager] ERROR: no rules for journal {journal_key!r}. "
                f"Expected {path}. Available: "
                f"{[p.stem for p in STYLES_DIR.glob('*.yml')]}\n"
            )
            sys.exit(3)
        with path.open() as f:
            data = yaml.safe_load(f)
        return cls(
            journal_key=data["journal_key"],
            display_name=data["display_name"],
            citation_style=data["citation_style"],
            word_limits=data.get("word_limits", {}),
            figure_rules=data.get("figure_rules", {}),
            table_rules=data.get("table_rules", {}),
            file_naming=data.get("file_naming", {}),
            bundle_format=data.get("bundle_format", "zip"),
            checklist_required=data.get("checklist_required", []),
            special_requirements=data.get("special_requirements", "").strip(),
        )


# ---------- rename-template resolver ----------


_INDEX_TOKEN = re.compile(r"\{i\}")


def expand_template(template: str, *, index: int | None = None) -> str:
    """Expand {i} to the given index; leave other tokens untouched."""
    if index is not None:
        template = _INDEX_TOKEN.sub(str(index), template)
    return template


# ---------- collection + rename ----------


def collect_main_docx(paper_root: Path, rules: JournalRules, out_dir: Path):
    src = paper_root / "manuscript" / "build" / "main.docx"
    if not src.exists():
        sys.stderr.write(
            f"[packager] ERROR: {src} missing — run `make all` or `make ci` first.\n"
        )
        sys.exit(4)
    dst_name = rules.file_naming.get("main_docx", "manuscript.docx")
    shutil.copy2(src, out_dir / dst_name)
    return out_dir / dst_name


def collect_supplement_docx(paper_root: Path, rules: JournalRules, out_dir: Path):
    src = paper_root / "manuscript" / "build" / "supplement.docx"
    if not src.exists():
        # Supplement is optional — warn but do not fail.
        sys.stderr.write(
            f"[packager] WARN: {src} missing; proceeding without supplement.\n"
        )
        return None
    dst_name = rules.file_naming.get(
        "supplement_docx", "supplementary-information.docx"
    )
    shutil.copy2(src, out_dir / dst_name)
    return out_dir / dst_name


def collect_figures(paper_root: Path, rules: JournalRules, out_dir: Path):
    figures_dir = paper_root / "manuscript" / "figures"
    if not figures_dir.exists():
        return []
    fig_format = rules.figure_rules.get("format", "pdf")
    figures = sorted(figures_dir.glob(f"*.{fig_format}"))
    if not figures:
        alt = "png" if fig_format == "pdf" else "pdf"
        figures = sorted(figures_dir.glob(f"*.{alt}"))
        if figures:
            fig_format = alt
            sys.stderr.write(
                f"[packager] WARN: no .{rules.figure_rules.get('format', 'pdf')} figures; "
                f"using .{alt} instead.\n"
            )
    max_figs = rules.figure_rules.get("max_figures")
    if max_figs and len(figures) > max_figs:
        sys.stderr.write(
            f"[packager] ERROR: {len(figures)} figures exceeds {rules.display_name} "
            f"limit of {max_figs}.\n"
        )
        sys.exit(5)
    template = rules.file_naming.get("figure_{i}", "Figure{i}." + fig_format)
    actual_ext = f".{fig_format}"
    if not template.endswith(actual_ext):
        template = str(Path(template).stem) + actual_ext
    collected = []
    for i, src in enumerate(figures, start=1):
        dst_name = expand_template(template, index=i)
        shutil.copy2(src, out_dir / dst_name)
        collected.append(out_dir / dst_name)
    return collected


def collect_tables(paper_root: Path, rules: JournalRules, out_dir: Path):
    tables_dir = paper_root / "manuscript" / "tables"
    if not tables_dir.exists():
        return []
    tbl_format = rules.table_rules.get("format", "docx")
    tables = sorted(tables_dir.glob(f"*.{tbl_format}"))
    max_tbls = rules.table_rules.get("max_tables")
    if max_tbls and len(tables) > max_tbls:
        sys.stderr.write(
            f"[packager] ERROR: {len(tables)} tables exceeds {rules.display_name} "
            f"limit of {max_tbls}.\n"
        )
        sys.exit(5)
    template = rules.file_naming.get("table_{i}", "Table{i}." + tbl_format)
    collected = []
    for i, src in enumerate(tables, start=1):
        dst_name = expand_template(template, index=i)
        shutil.copy2(src, out_dir / dst_name)
        collected.append(out_dir / dst_name)
    return collected


def collect_cover_letter(paper_root: Path, rules: JournalRules, out_dir: Path):
    src = paper_root / "manuscript" / "cover-letter.docx"
    if not src.exists():
        sys.stderr.write(
            f"[packager] WARN: {src} missing; proceeding without cover letter.\n"
        )
        return None
    dst_name = rules.file_naming.get("cover_letter", "cover-letter.docx")
    shutil.copy2(src, out_dir / dst_name)
    return out_dir / dst_name


def collect_checklist(paper_root: Path, rules: JournalRules, out_dir: Path):
    # checklist_required is a list of standard keys (strobe, record, consort, tripod, prisma).
    # For each required standard, look for manuscript/checklists/<standard>.pdf or .md.
    collected = []
    for std in rules.checklist_required:
        for ext in ("pdf", "md"):
            src = paper_root / "manuscript" / "checklists" / f"{std}.{ext}"
            if src.exists():
                # file_naming["checklist"] may carry tokens like {strobe|consort|...};
                # simple strategy: substitute {std} for the standard, else use default.
                template = rules.file_naming.get(
                    "checklist", f"{std}-checklist.{ext}"
                )
                dst_name = template.replace("{std}", std)
                # Token of the form {strobe|consort|...} → use the actual std.
                dst_name = re.sub(r"\{[a-z|]+\}", std, dst_name)
                # Respect extension.
                if not dst_name.endswith(f".{ext}"):
                    dst_name = f"{Path(dst_name).stem}.{ext}"
                shutil.copy2(src, out_dir / dst_name)
                collected.append(out_dir / dst_name)
                break
        else:
            sys.stderr.write(
                f"[packager] ERROR: required checklist {std!r} not found at "
                f"manuscript/checklists/{std}.(pdf|md).\n"
            )
            sys.exit(6)
    return collected


# ---------- bundling ----------


def bundle(out_dir: Path, bundle_format: str, out_path: Path):
    if bundle_format == "none":
        # Copy out_dir to out_path as a directory.
        if out_path.exists():
            shutil.rmtree(out_path)
        shutil.copytree(out_dir, out_path)
        return out_path
    if bundle_format == "zip":
        with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
            for p in sorted(out_dir.rglob("*")):
                if p.is_file():
                    zf.write(p, arcname=p.relative_to(out_dir))
        return out_path
    if bundle_format == "tar":
        shutil.make_archive(str(out_path).removesuffix(".tar.gz"), "gztar", root_dir=str(out_dir.parent), base_dir=out_dir.name)
        return out_path
    sys.stderr.write(
        f"[packager] ERROR: unsupported bundle_format {bundle_format!r}\n"
    )
    sys.exit(7)


# ---------- main ----------


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    p.add_argument("--paper-root", required=True, type=Path,
                   help="Path to the paper repo root (the directory containing manuscript/).")
    p.add_argument("--journal", required=True,
                   help="Journal key (matches styles/submission-rules/<key>.yml).")
    p.add_argument("--out", required=True, type=Path,
                   help="Output path for the submission bundle.")
    args = p.parse_args()

    paper_root = args.paper_root.resolve()
    if not (paper_root / "manuscript").exists():
        sys.stderr.write(
            f"[packager] ERROR: {paper_root}/manuscript missing; is this a paper repo?\n"
        )
        sys.exit(8)

    rules = JournalRules.load(args.journal)
    sys.stderr.write(f"[packager] packaging for {rules.display_name}\n")

    with tempfile.TemporaryDirectory() as tmp:
        staging = Path(tmp)

        main_docx = collect_main_docx(paper_root, rules, staging)
        supp_docx = collect_supplement_docx(paper_root, rules, staging)
        figures = collect_figures(paper_root, rules, staging)
        tables = collect_tables(paper_root, rules, staging)
        cover = collect_cover_letter(paper_root, rules, staging)
        checklists = collect_checklist(paper_root, rules, staging)

        bundle(staging, rules.bundle_format, args.out)

    sys.stderr.write(f"[packager] wrote {args.out}\n")
    sys.stderr.write(f"[packager]   main: {main_docx.name}\n")
    if supp_docx:
        sys.stderr.write(f"[packager]   supplement: {supp_docx.name}\n")
    sys.stderr.write(f"[packager]   figures: {len(figures)}\n")
    sys.stderr.write(f"[packager]   tables: {len(tables)}\n")
    if cover:
        sys.stderr.write(f"[packager]   cover: {cover.name}\n")
    sys.stderr.write(f"[packager]   checklists: {[p.name for p in checklists]}\n")

    if rules.special_requirements:
        sys.stderr.write("\n[packager] special requirements:\n")
        for line in rules.special_requirements.splitlines():
            sys.stderr.write(f"  {line}\n")


if __name__ == "__main__":
    main()
