#!/usr/bin/env bash
# run-pipeline.sh — manuscript-engine pipeline driver
#
# Reads pipeline.yml, invokes Pandoc with each filter in declared order, halts
# on the first non-zero exit. Supports two output shapes:
#   --format docx  : --out-main + --out-supplement (two pandoc invocations)
#   --format typst : --out (single PDF)
#
# DOCX builds run pandoc twice on the full document:
#   Build 1: all filters + split with --metadata=include-supplement:false → main.docx
#   Build 2: all filters + split with --metadata=include-main:false → supplement.docx
#
# Every filter sees the full document before the split filter removes sections.
# crossref-preprocess.lua handles supplementary numbering (Figure S1, Table S1)
# and cross-references between main and supplement before pandoc-crossref runs.
# Citeproc runs AFTER all cross-reference filters so @fig: refs are not
# confused with bibliographic citations.
#
# Dependencies: pandoc ≥ 3.1, pandoc-crossref, yq, typst (for --format typst).

set -euo pipefail

# Defaults
INPUT=""
METADATA_FILE=""
PIPELINE_YML=""
FORMAT=""
REFERENCE_DOC=""
BIBLIOGRAPHY=""
CSL=""
THEME=""
OUT=""
OUT_MAIN=""
OUT_SUPPLEMENT=""
BIB_MODE=""

# Parse args
while [[ $# -gt 0 ]]; do
    case "$1" in
        --input) INPUT="$2"; shift 2 ;;
        --metadata-file) METADATA_FILE="$2"; shift 2 ;;
        --pipeline) PIPELINE_YML="$2"; shift 2 ;;
        --format) FORMAT="$2"; shift 2 ;;
        --reference-doc) REFERENCE_DOC="$2"; shift 2 ;;
        --bibliography) BIBLIOGRAPHY="$2"; shift 2 ;;
        --csl) CSL="$2"; shift 2 ;;
        --theme) THEME="$2"; shift 2 ;;
        --bib-mode) BIB_MODE="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --out-main) OUT_MAIN="$2"; shift 2 ;;
        --out-supplement) OUT_SUPPLEMENT="$2"; shift 2 ;;
        *) echo "[driver] ERROR: unknown arg: $1" >&2; exit 2 ;;
    esac
done

# Validate
[[ -z "$INPUT" ]] && { echo "[driver] ERROR: --input required" >&2; exit 2; }
[[ ! -f "$INPUT" ]] && { echo "[driver] ERROR: --input $INPUT not found" >&2; exit 2; }
[[ -z "$PIPELINE_YML" ]] && { echo "[driver] ERROR: --pipeline required" >&2; exit 2; }
[[ ! -f "$PIPELINE_YML" ]] && { echo "[driver] ERROR: --pipeline $PIPELINE_YML not found" >&2; exit 2; }
[[ -z "$FORMAT" ]] && { echo "[driver] ERROR: --format required (docx | typst)" >&2; exit 2; }

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Collect filters from pipeline.yml, honouring `target:`, `scope:`, and `type:` fields.
# The pandoc-crossref entry (type: external) is a position marker — lua filters
# before it are pre-crossref, lua filters after it are post-crossref.
# Returns filter args in COLLECTED_FILTERS with --filter pandoc-crossref at the
# declared position.
# Usage: collect_filters <format> <scope>
#   scope: "main" | "supplement" | "all"
collect_filters() {
    local fmt="$1"
    local scope="$2"
    local names=()
    local args=()

    while IFS= read -r _name; do names+=("$_name"); done < <(yq '.filters[].name' "$PIPELINE_YML")

    for name in "${names[@]}"; do
        local filter_type target filter_scope path
        filter_type=$(yq ".filters[] | select(.name == \"${name}\") | .type // \"\"" "$PIPELINE_YML")

        # pandoc-crossref position marker — insert the external binary filter
        if [[ "$filter_type" == "external" ]] && [[ "$name" == "pandoc-crossref" ]]; then
            args+=(--filter pandoc-crossref)
            echo "[driver] filter pandoc-crossref (external binary)"
            continue
        fi

        path=$(yq ".filters[] | select(.name == \"${name}\") | .path" "$PIPELINE_YML")
        target=$(yq ".filters[] | select(.name == \"${name}\") | .target // \"\"" "$PIPELINE_YML")
        filter_scope=$(yq ".filters[] | select(.name == \"${name}\") | .scope // \"\"" "$PIPELINE_YML")

        # Skip if format doesn't match
        if [[ -n "$target" ]] && [[ "$target" != "$fmt" ]]; then
            echo "[driver] skip filter $name (target=$target, format=$fmt)"
            continue
        fi

        # Skip if scope doesn't match
        if [[ -n "$filter_scope" ]] && [[ "$filter_scope" != "$scope" ]] && [[ "$scope" != "all" ]]; then
            echo "[driver] skip filter $name (scope=$filter_scope, building=$scope)"
            continue
        fi

        local filter_abs="$ENGINE_ROOT/$path"
        if [[ ! -f "$filter_abs" ]]; then
            echo "[driver] ERROR: filter not found: $filter_abs" >&2
            exit 3
        fi

        args+=(--lua-filter "$filter_abs")
        echo "[driver] filter $name → $path"
    done

    # Return via global variable (bash can't return arrays)
    COLLECTED_FILTERS=("${args[@]+"${args[@]}"}")
}

# Build input args (before filters) and citation args (after filters).
# Pandoc processes filters in command-line order. Cross-reference filters
# (crossref-preprocess, pandoc-crossref) must run BEFORE citeproc —
# otherwise citeproc treats @fig:label as a bibliographic citation.
#
# Final pandoc invocation order:
#   INPUT_ARGS → COLLECTED_FILTERS (includes pandoc-crossref) → CITE_ARGS → output
build_input_args() {
    local args=()
    [[ -n "$METADATA_FILE" ]] && [[ -f "$METADATA_FILE" ]] && args+=("$METADATA_FILE")
    local input_dir
    input_dir="$(cd "$(dirname "$INPUT")" && pwd)"
    local paper_root
    paper_root="$(cd "$input_dir/.." && pwd)"
    args+=(
        "$INPUT"
        --resource-path "$input_dir:$paper_root"
        --from markdown+smart+tex_math_dollars+yaml_metadata_block
    )
    INPUT_ARGS=("${args[@]}")
}

build_cite_args() {
    local args=()
    if [[ "$BIB_MODE" == "live" ]] && [[ -f "$ENGINE_ROOT/filters/zotero.lua" ]]; then
        args+=(--lua-filter "$ENGINE_ROOT/filters/zotero.lua")
        echo "[driver] citations: live Zotero (zotero.lua)"
    else
        args+=(--citeproc)
        echo "[driver] citations: static (citeproc)"
    fi
    [[ -n "$BIBLIOGRAPHY" ]] && args+=(--bibliography "$BIBLIOGRAPHY")
    [[ -n "$CSL" ]] && [[ -f "$CSL" ]] && args+=(--csl "$CSL")
    CITE_ARGS=("${args[@]}")
}

case "$FORMAT" in
    docx)
        [[ -z "$OUT_MAIN" ]] && { echo "[driver] ERROR: --out-main required for --format docx" >&2; exit 2; }
        [[ -z "$OUT_SUPPLEMENT" ]] && { echo "[driver] ERROR: --out-supplement required for --format docx" >&2; exit 2; }

        # Build 1: main document (all filters except supp-numbering, split excludes supplement)
        echo "[driver] === Building main document ==="
        collect_filters docx main
        MAIN_FILTERS=("${COLLECTED_FILTERS[@]+"${COLLECTED_FILTERS[@]}"}")
        build_input_args
        build_cite_args

        pandoc "${INPUT_ARGS[@]}" \
            "${MAIN_FILTERS[@]+"${MAIN_FILTERS[@]}"}" \
            "${CITE_ARGS[@]}" \
            --metadata=include-supplement:false \
            ${REFERENCE_DOC:+"--reference-doc"} ${REFERENCE_DOC:+"$REFERENCE_DOC"} \
            --to docx \
            --output "$OUT_MAIN"

        # Build 2: supplement document (all filters including supp-numbering, split excludes main)
        echo "[driver] === Building supplement document ==="
        collect_filters docx supplement
        SUPP_FILTERS=("${COLLECTED_FILTERS[@]+"${COLLECTED_FILTERS[@]}"}")
        build_input_args
        build_cite_args

        pandoc "${INPUT_ARGS[@]}" \
            "${SUPP_FILTERS[@]+"${SUPP_FILTERS[@]}"}" \
            "${CITE_ARGS[@]}" \
            --metadata=include-main:false \
            ${REFERENCE_DOC:+"--reference-doc"} ${REFERENCE_DOC:+"$REFERENCE_DOC"} \
            --to docx \
            --output "$OUT_SUPPLEMENT"
        ;;

    typst)
        [[ -z "$OUT" ]] && { echo "[driver] ERROR: --out required for --format typst" >&2; exit 2; }
        THEME_PATH="$ENGINE_ROOT/../typst-themes/${THEME:-minimal}.typ"

        echo "[driver] === Building typst PDF ==="
        collect_filters typst all
        TYPST_FILTERS=("${COLLECTED_FILTERS[@]+"${COLLECTED_FILTERS[@]}"}")
        build_input_args
        build_cite_args

        TYP_INTERMEDIATE="${OUT%.pdf}.typ"
        pandoc "${INPUT_ARGS[@]}" \
            "${TYPST_FILTERS[@]+"${TYPST_FILTERS[@]}"}" \
            "${CITE_ARGS[@]}" \
            --to typst \
            --output "$TYP_INTERMEDIATE"

        # Typst resolves relative image paths from the .typ file's directory.
        # The .typ is in manuscript/build/ but images reference paths like
        # figures/fig-01.png relative to the paper root. Symlink directories
        # that the .typ references into the build dir before compiling.
        TYPST_BUILD_DIR="$(dirname "$TYP_INTERMEDIATE")"
        TYPST_ROOT="$(cd "$(dirname "$INPUT")" && pwd)"
        for img_dir in figures tables; do
            if [[ -d "$TYPST_ROOT/$img_dir" ]] && [[ ! -e "$TYPST_BUILD_DIR/$img_dir" ]]; then
                ln -s "$TYPST_ROOT/$img_dir" "$TYPST_BUILD_DIR/$img_dir"
            fi
        done

        if [[ -f "$THEME_PATH" ]]; then
            typst compile --root "$TYPST_ROOT" "$TYP_INTERMEDIATE" "$OUT"
        else
            echo "[driver] WARN: typst theme $THEME_PATH not found; compiling without theme" >&2
            typst compile --root "$TYPST_ROOT" "$TYP_INTERMEDIATE" "$OUT"
        fi
        ;;

    *)
        echo "[driver] ERROR: --format must be docx or typst (got $FORMAT)" >&2
        exit 2
        ;;
esac

echo "[driver] done"
