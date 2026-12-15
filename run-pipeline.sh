#!/usr/bin/env bash
# run-pipeline.sh — manuscript-engine pipeline driver
#
# Reads pipeline.yml, invokes Pandoc with each filter in declared order, halts
# on the first non-zero exit. Supports two output shapes:
#   --format docx  : --out-main + --out-supplement (two pandoc invocations),
#                    and --out-numbering for the labels' numbers, optionally;
#                    --placement-tables and --placement-figures, each inline
#                    (the default), end or separate, arrange the manuscript
#                    as a journal wants it, which only make submit asks for
#   --format typst : --out (single PDF)
#
# DOCX builds run pandoc twice on the full document:
#   Build 1: all filters + split with --metadata=include-supplement:false → main.docx
#   Build 2: all filters + split with --metadata=include-main:false → supplement.docx,
#            only when the manuscript has a heading labelled {#sec:supp}
#
# Every filter sees the full document before the split filter removes sections.
# crossref-preprocess.lua handles supplementary numbering (Figure S1, Table S1)
# and cross-references between main and supplement before pandoc-crossref runs.
# Citeproc runs AFTER all cross-reference filters so @fig: refs are not
# confused with bibliographic citations.
#
# Dependencies: pandoc with its matching pandoc-crossref, mikefarah's yq v4,
# typst for --format typst, and curl and unzip for --bib-mode live. README.md
# names the versions tested.

set -euo pipefail

INPUT=""
METADATA_FILE=""
PIPELINE_YML=""
FORMAT=""
REFERENCE_DOC=""
BIBLIOGRAPHY=""
CSL=""
CSL_NAME=""
THEME=""
OUT=""
OUT_MAIN=""
OUT_SUPPLEMENT=""
OUT_NUMBERING=""
PLACEMENT_TABLES=""
PLACEMENT_FIGURES=""
BIB_MODE=""
LIVE_STYLE_ID=""
LIVE_STYLE_FILE=""
PANDOC_LOG=""

# A build that stops removes every output it was asked to write, so build/
# never holds a document that looks current and is an earlier build's, or one
# half-checked: pandoc writes the DOCX before the driver reads its log, and a
# supplement can fail after the main document was written. The temporary log
# goes on every exit.
on_exit() {
    local status=$? file
    [[ -n "$PANDOC_LOG" ]] && rm -f "$PANDOC_LOG"
    if [[ $status -ne 0 ]]; then
        for file in "$OUT" "$OUT_MAIN" "$OUT_SUPPLEMENT" "$OUT_NUMBERING"; do
            [[ -n "$file" ]] && rm -f "$file"
        done
    fi
    return 0
}
trap on_exit EXIT

# An empty setting in paper.yml expands to a bare flag, which would otherwise
# consume the next flag as its value and fail somewhere unrelated. A value that
# looks like a flag is a missing value.
value_of() {
    if [[ -z "${2-}" ]] || [[ "${2-}" == --* ]]; then
        echo "[driver] ERROR: $1 needs a value" >&2
        exit 2
    fi
    printf '%s' "$2"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --input) INPUT=$(value_of "$1" "${2-}"); shift 2 ;;
        --metadata-file) METADATA_FILE=$(value_of "$1" "${2-}"); shift 2 ;;
        --pipeline) PIPELINE_YML=$(value_of "$1" "${2-}"); shift 2 ;;
        --format) FORMAT=$(value_of "$1" "${2-}"); shift 2 ;;
        --reference-doc) REFERENCE_DOC=$(value_of "$1" "${2-}"); shift 2 ;;
        --bibliography) BIBLIOGRAPHY=$(value_of "$1" "${2-}"); shift 2 ;;
        --csl) CSL=$(value_of "$1" "${2-}"); shift 2 ;;
        --csl-name) CSL_NAME=$(value_of "$1" "${2-}"); shift 2 ;;
        --theme) THEME=$(value_of "$1" "${2-}"); shift 2 ;;
        --bib-mode) BIB_MODE=$(value_of "$1" "${2-}"); shift 2 ;;
        --out) OUT=$(value_of "$1" "${2-}"); shift 2 ;;
        --out-main) OUT_MAIN=$(value_of "$1" "${2-}"); shift 2 ;;
        --out-supplement) OUT_SUPPLEMENT=$(value_of "$1" "${2-}"); shift 2 ;;
        --out-numbering) OUT_NUMBERING=$(value_of "$1" "${2-}"); shift 2 ;;
        --placement-tables) PLACEMENT_TABLES=$(value_of "$1" "${2-}"); shift 2 ;;
        --placement-figures) PLACEMENT_FIGURES=$(value_of "$1" "${2-}"); shift 2 ;;
        *) echo "[driver] ERROR: unknown arg: $1" >&2; exit 2 ;;
    esac
done

[[ -z "$INPUT" ]] && { echo "[driver] ERROR: --input required" >&2; exit 2; }
[[ ! -f "$INPUT" ]] && { echo "[driver] ERROR: --input $INPUT not found" >&2; exit 2; }
[[ -n "$METADATA_FILE" ]] && [[ ! -f "$METADATA_FILE" ]] && { echo "[driver] ERROR: --metadata-file $METADATA_FILE not found" >&2; exit 2; }
[[ -z "$PIPELINE_YML" ]] && { echo "[driver] ERROR: --pipeline required" >&2; exit 2; }
[[ ! -f "$PIPELINE_YML" ]] && { echo "[driver] ERROR: --pipeline $PIPELINE_YML not found" >&2; exit 2; }
[[ -z "$FORMAT" ]] && { echo "[driver] ERROR: --format required (docx | typst)" >&2; exit 2; }

# Static citations, rendered by citeproc, unless live Zotero fields are asked
# for, which only a DOCX can hold: the Typst writer would write each citation
# as a reference to a label the PDF does not have.
case "${BIB_MODE:=static}" in
    static) ;;
    live)
        if [[ "$FORMAT" != docx ]]; then
            echo "[driver] ERROR: --bib-mode live writes Zotero fields, which only a DOCX holds; build the PDF with --bib-mode static" >&2
            exit 2
        fi ;;
    *) echo "[driver] ERROR: --bib-mode must be static or live (got $BIB_MODE)" >&2; exit 2 ;;
esac

# The form a journal wants, read by placement.lua. The PDF is the co-authors'
# copy and never goes to a journal, so it shows everything in place.
PLACEMENT_ARGS=()
for kind in tables figures; do
    if [[ "$kind" == tables ]]; then form="$PLACEMENT_TABLES"; else form="$PLACEMENT_FIGURES"; fi
    [[ -n "$form" ]] || continue
    case "$form" in
        inline|end|separate) ;;
        *) echo "[driver] ERROR: --placement-$kind must be inline, end or separate (got $form)" >&2; exit 2 ;;
    esac
    if [[ "$FORMAT" != docx ]]; then
        echo "[driver] ERROR: --placement-$kind arranges a DOCX for a journal; the PDF shows everything in place" >&2
        exit 2
    fi
    PLACEMENT_ARGS+=(--metadata "engine-placement-$kind=$form")
    echo "[driver] $kind: $form"
done

ENGINE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The citation style, resolved before anything is built. --csl names a file
# and is taken as it is. Otherwise --csl-name is what build.csl says: a path
# ending in .csl, read from the folder paper.yml is in, or the name of a style
# in styles/. Without either every output cites in APA, the engine's apa.csl:
# left to pandoc, the DOCX and the PDF would take its own default, Chicago
# author-date, while the live build, which must name a style to Zotero, took
# APA, so one paper would cite in two styles. A style that is not there is an
# error, since falling back would restyle every reference without a word.
refuse_style() {
    local names="" file
    for file in "$ENGINE_ROOT"/styles/*.csl; do
        file=$(basename "$file" .csl)
        names="${names:+$names, }$file"
    done
    names=$(printf '%s' "$names" | sed 's/, \([^,]*\)$/ and \1/')
    echo "[driver] ERROR: build.csl in paper.yml names $CSL_NAME, $1." >&2
    echo "[driver]        The engine ships $names. For another style, give the path to its" >&2
    echo "[driver]        .csl file from the folder paper.yml is in, such as styles/my-journal.csl." >&2
    exit 3
}
refuse_theme() {
    local names="" file
    for file in "$ENGINE_ROOT"/templates/typst/*.typ; do
        file=$(basename "$file" .typ)
        names="${names:+$names, }$file"
    done
    names=$(printf '%s' "$names" | sed 's/, \([^,]*\)$/ and \1/')
    echo "[driver] ERROR: build.typst-theme in paper.yml names $THEME, $1." >&2
    echo "[driver]        The engine ships $names. For another theme, give the path to its" >&2
    echo "[driver]        .typ file from the folder paper.yml is in, such as themes/my-journal.typ." >&2
    exit 3
}
if [[ -n "$CSL" ]]; then
    if [[ ! -f "$CSL" ]]; then
        echo "[driver] ERROR: citation style not found: $CSL" >&2
        exit 3
    fi
else
    case "${CSL_NAME:=apa}" in
        *.csl)
            if [[ "$CSL_NAME" == /* ]]; then
                CSL="$CSL_NAME"
            else
                CSL="$(cd "$(dirname "${METADATA_FILE:-$INPUT}")" && pwd)/$CSL_NAME"
            fi
            [[ -f "$CSL" ]] || refuse_style "and $CSL is not there"
            ;;
        */*) refuse_style "which is neither a style the engine ships nor a path ending in .csl" ;;
        *)
            CSL="$ENGINE_ROOT/styles/$CSL_NAME.csl"
            [[ -f "$CSL" ]] || refuse_style "which is not a style the engine ships"
            ;;
    esac
fi

# The page layout paper.yml asks for under build:, applied to the DOCX and the
# PDF alike. Without a setting, each is what journals ask of a first
# submission, so reviewers can cite a line and a page: numbered lines, double
# spacing, numbered pages.
LINE_NUMBERS=true
LINE_SPACING=double
PAGE_NUMBERS=true
layout_settings() {
    [[ -n "$METADATA_FILE" ]] || return 0
    local key value where
    where=$(basename "$METADATA_FILE")
    for key in line-numbers line-spacing page-numbers; do
        if ! value=$(yq -r ".build[\"$key\"]" "$METADATA_FILE" 2>&1); then
            echo "[driver] ERROR: cannot read build.$key from $METADATA_FILE" >&2
            echo "[driver]        $value" >&2
            exit 3
        fi
        [[ "$value" == null ]] || [[ -z "$value" ]] && continue
        case "$key:$value" in
            line-numbers:true|line-numbers:false) LINE_NUMBERS=$value ;;
            page-numbers:true|page-numbers:false) PAGE_NUMBERS=$value ;;
            line-spacing:single|line-spacing:1.5|line-spacing:double) LINE_SPACING=$value ;;
            line-spacing:*)
                echo "[driver] ERROR: build.line-spacing in $where must be single, 1.5 or double (got $value)" >&2
                exit 3 ;;
            *)
                echo "[driver] ERROR: build.$key in $where must be true or false (got $value)" >&2
                exit 3 ;;
        esac
    done
    return 0
}

# Pandoc takes the DOCX's page layout from the reference document, so the
# layout goes into a copy of whichever one is in force, written beside the
# DOCX; the author's own file is only read. Pandoc writes a table of contents
# as a field for Word to fill, so a document with toc: true asks Word to
# update its fields on opening; without that the contents opens empty.
layout_reference() {
    local out toc=false
    out="$(dirname "$OUT_MAIN")/reference-layout.docx"
    if [[ -n "$METADATA_FILE" ]] && [[ "$(yq -r '.toc // false' "$METADATA_FILE" 2>/dev/null)" == true ]]; then
        toc=true
    fi
    if ! python3 "$ENGINE_ROOT/reference_layout.py" \
        ${REFERENCE_DOC:+--source} ${REFERENCE_DOC:+"$REFERENCE_DOC"} --out "$out" \
        --line-numbers "$LINE_NUMBERS" --line-spacing "$LINE_SPACING" \
        --page-numbers "$PAGE_NUMBERS" --update-fields "$toc"; then
        echo "[driver] ERROR: could not write the page layout into a copy of ${REFERENCE_DOC:-the reference document pandoc supplies}" >&2
        exit 3
    fi
    REFERENCE_DOC="$out"
}

# A DOCX whose landscape section ends the document would otherwise end on a
# blank portrait page; last_section.py moves that section's page to the end
# of the body.
last_section() {
    if ! python3 "$ENGINE_ROOT/last_section.py" "$1"; then
        echo "[driver] ERROR: could not set the last section's page in $(basename "$1")" >&2
        exit 3
    fi
}

# The reference-doc beside paper.yml wins, then the engine's, then pandoc's own
# built-in styles. Resolved here because make cannot test a path with a space
# in it.
if [[ -n "$REFERENCE_DOC" ]] && [[ ! -f "$REFERENCE_DOC" ]]; then
    if [[ -f "$ENGINE_ROOT/templates/reference-doc.docx" ]]; then
        REFERENCE_DOC="$ENGINE_ROOT/templates/reference-doc.docx"
    else
        REFERENCE_DOC=""
    fi
fi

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

    # Two unrelated programs are called yq. This wants mikefarah's Go one; the
    # `yq` in Debian and Ubuntu is kislyuk's jq wrapper, which quotes scalars,
    # so the select() below becomes a jq syntax error with no hint of the cause.
    if ! yq --version 2>&1 | grep 'mikefarah' >/dev/null; then
        echo "[driver] ERROR: this needs mikefarah/yq v4, and a different yq is on PATH:" >&2
        echo "[driver]        $(yq --version 2>&1 | head -1)" >&2
        echo "[driver]        Debian and Ubuntu ship kislyuk/yq under the same name." >&2
        echo "[driver]        See https://github.com/mikefarah/yq" >&2
        exit 3
    fi

    # yq runs in a process substitution, where a non-zero exit is invisible to
    # the shell. Reading it into a variable first means a malformed pipeline.yml
    # stops the build instead of producing a document with no filters applied.
    local yq_out
    if ! yq_out=$(yq -r '.filters[].name' "$PIPELINE_YML" 2>&1); then
        echo "[driver] ERROR: cannot read filters from $PIPELINE_YML" >&2
        echo "[driver]        $yq_out" >&2
        exit 3
    fi
    while IFS= read -r _name; do
        [[ -n "$_name" ]] && names+=("$_name")
    done <<< "$yq_out"

    if [[ ${#names[@]} -eq 0 ]]; then
        echo "[driver] ERROR: $PIPELINE_YML declares no filters" >&2
        exit 3
    fi

    for name in "${names[@]}"; do
        local filter_type target filter_scope path
        filter_type=$(yq ".filters[] | select(.name == \"${name}\") | .type // \"\"" "$PIPELINE_YML")

        if [[ "$filter_type" == "external" ]] && [[ "$name" == "pandoc-crossref" ]]; then
            args+=(--filter pandoc-crossref)
            echo "[driver] filter pandoc-crossref (external binary)"
            continue
        fi

        path=$(yq ".filters[] | select(.name == \"${name}\") | .path" "$PIPELINE_YML")
        target=$(yq ".filters[] | select(.name == \"${name}\") | .target // \"\"" "$PIPELINE_YML")
        filter_scope=$(yq ".filters[] | select(.name == \"${name}\") | .scope // \"\"" "$PIPELINE_YML")

        if [[ -n "$target" ]] && [[ "$target" != "$fmt" ]]; then
            echo "[driver] skip filter $name (target=$target, format=$fmt)"
            continue
        fi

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
    local paper_root
    paper_root="$(cd "$(dirname "$INPUT")" && pwd)"
    args+=("$INPUT")
    # paper.yml carries both manuscript metadata and the `build:` block; pandoc
    # ignores the keys its writers do not know.
    [[ -n "$METADATA_FILE" ]] && args+=(--metadata-file "$METADATA_FILE")
    args+=(
        --metadata-file "$ENGINE_ROOT/crossref.yml"
        --resource-path "$paper_root"
        --from markdown+smart+tex_math_dollars+yaml_metadata_block
    )
    results_args
    args+=("${RESULTS_ARGS[@]+"${RESULTS_ARGS[@]}"}")
    INPUT_ARGS=("${args[@]}")
}

# fill-results.lua needs the results file as a path it can open, and the big
# mark exactly as written. Both are read here rather than by the filter:
# metadata from paper.yml reaches a filter parsed as Markdown, which turns `--`
# in a path into an en dash and empties a mark that is only whitespace, while
# --metadata hands it a plain string. The path is relative to the folder that
# holds paper.yml, and is resolved but not checked: the filter reads the file
# only when the document has a number to fill.
results_args() {
    RESULTS_ARGS=()
    [[ -n "$METADATA_FILE" ]] || return 0
    local file mark meta_dir
    if ! file=$(yq -r '.build["results-file"] // ""' "$METADATA_FILE" 2>&1) \
        || ! mark=$(yq -r '.build["results-big-mark"] // ""' "$METADATA_FILE" 2>&1); then
        echo "[driver] ERROR: cannot read build.results-file from $METADATA_FILE" >&2
        echo "[driver]        ${file}${mark-}" >&2
        exit 3
    fi
    if [[ -n "$file" ]]; then
        meta_dir="$(cd "$(dirname "$METADATA_FILE")" && pwd)"
        [[ "$file" == /* ]] || file="$meta_dir/$file"
        RESULTS_ARGS+=(--metadata "engine-results-file=$file")
        echo "[driver] results → $file"
    fi
    [[ -n "$mark" ]] && RESULTS_ARGS+=(--metadata "engine-results-big-mark=$mark")
    return 0
}

# Zotero's word-processor plugin reads document preferences from a Word custom
# document property named ZOTERO_PREF_1, and refuses to refresh citations
# without one. fieldType is `Field` because that is what the Word plugin
# accepts; `ReferenceMark` is the OpenDocument equivalent.
#
# The style is named by the id its CSL file declares, which need not end in the
# file's name: vancouver.csl is nlm-citation-sequence. Zotero looks the id up
# among its installed styles, and when none has it, downloads the style
# published under that id on zotero.org on the first Refresh, without asking.
# Naming the id of the file the static build used is what lets a Zotero holding
# that file use it, rather than whatever zotero.org serves under a guessed name.
zotero_prefs() {
    # sed rather than ${1//\"/&quot;}: from bash 5.2 an unquoted & in a
    # pattern substitution's replacement stands for the match, so that form
    # writes "quot; there and &quot; under bash 3.2.
    local id
    id=$(printf '%s' "$1" | sed 's/"/\&quot;/g')
    printf '<data data-version="3" zotero-version="5.0.89">%s%s%s</data>' \
        '<session id="OGe1IYVe"/>' \
        "<style id=\"$id\" locale=\"en-US\" hasBibliography=\"1\" bibliographyStyleHasBeenSet=\"0\"/>" \
        '<prefs><pref name="fieldType" value="Field"/></prefs>'
}

# The first <id> in a CSL file is the style's own, in <info>. The text is
# already XML-escaped, as it was in the file.
csl_style_id() {
    sed -n 's:.*<id>[[:space:]]*\([^<]*[^<[:space:]]\)[[:space:]]*</id>.*:\1:p' "$1" | head -1
}

build_cite_args() {
    local args=()

    # A numeric style prints an in-text @key as its number alone, so the
    # sentence loses its subject. Checked ahead of both citation filters, so
    # the same source builds with static and live citations or with neither.
    if grep -q 'citation-format="numeric"' "$CSL"; then
        args+=(
            --metadata "engine-numeric-style=$(basename "$CSL" .csl)"
            --lua-filter "$ENGINE_ROOT/filters/narrative-citations.lua"
        )
    fi

    if [[ "$BIB_MODE" == "live" ]]; then
        [[ ! -f "$ENGINE_ROOT/filters/zotero.lua" ]] && {
            echo "[driver] ERROR: live citations need $ENGINE_ROOT/filters/zotero.lua" >&2
            exit 3
        }
        # Zotero listens on 23119 and Juris-M on 24119, and zotero.lua asks
        # the one zotero: client: in paper.yml names. The client is read here
        # and handed to zotero.lua, so the probe and the lookup ask the same
        # port.
        local client="" port app
        if [[ -n "$METADATA_FILE" ]] && ! client=$(yq -r '.zotero.client // ""' "$METADATA_FILE" 2>&1); then
            echo "[driver] ERROR: cannot read zotero.client from $METADATA_FILE" >&2
            echo "[driver]        $client" >&2
            exit 3
        fi
        case "${client:=zotero}" in
            zotero) port=23119; app=Zotero ;;
            jurism) port=24119; app=Juris-M ;;
            *)
                echo "[driver] ERROR: zotero.client in $(basename "$METADATA_FILE") must be zotero or jurism (got $client)" >&2
                exit 3 ;;
        esac
        # Better BibTeX answers this probe with the literal body "ready". Any
        # other response means the port is open but the plugin is not there,
        # which would otherwise reach zotero.lua and resolve nothing. curl
        # sends even a request for 127.0.0.1 through $http_proxy unless
        # no_proxy lists it, hence --noproxy.
        if [[ "$(curl -s --noproxy "*" -m 5 "http://127.0.0.1:$port/better-bibtex/cayw?probe=probe" || true)" != "ready" ]]; then
            echo "[driver] ERROR: live citations need $app running with Better BibTeX." >&2
            echo "[driver]        127.0.0.1:$port did not answer as Better BibTeX." >&2
            echo "[driver]        Start $app, or use 'make docx'." >&2
            exit 4
        fi
        local style_id
        style_id=$(csl_style_id "$CSL")
        if [[ -z "$style_id" ]]; then
            echo "[driver] ERROR: live citations name their style to Zotero by the id in its CSL file," >&2
            echo "[driver]        and $CSL declares no <id>." >&2
            exit 3
        fi
        # Better BibTeX formats each citation's author under the style it is
        # asked for, which Zotero must have installed, and takes a name with
        # no slash as short for http://www.zotero.org/styles/<name>. The
        # engine's file names are not its styles' ids, vancouver.csl being
        # nlm-citation-sequence, so it is asked for the id, unescaped.
        local style_request
        style_request=$(printf '%s' "$style_id" | sed -e 's/&lt;/</g' -e 's/&gt;/>/g' \
            -e 's/&quot;/"/g' -e "s/&apos;/'/g" -e 's/&amp;/\&/g')
        LIVE_STYLE_ID="$style_request"
        LIVE_STYLE_FILE="$CSL"
        args+=(
            --lua-filter "$ENGINE_ROOT/filters/zotero.lua"
            --metadata "zotero-csl-style=$style_request"
            --metadata "zotero-client=$client"
            # Without this an in-text "@key showed that" is left as literal
            # text while bracketed citations become fields.
            --metadata "zotero-author-in-text=true"
            --metadata "ZOTERO_PREF_1=$(zotero_prefs "$style_id")"
        )
        echo "[driver] citations: live Zotero fields (style: $(basename "$CSL"), Zotero id $style_id)"
    else
        # The PDF holds the main text and the supplement in one document, so
        # citeproc runs on each half, as it does on each DOCX, and each is
        # numbered from 1 with its own list. --bibliography and --csl still
        # name the files, through the metadata they set.
        if [[ "$FORMAT" == "typst" ]]; then
            args+=(--lua-filter "$ENGINE_ROOT/filters/citeproc-parts.lua")
        else
            args+=(--citeproc)
        fi
        echo "[driver] citations: citeproc against $BIBLIOGRAPHY"
        [[ -n "$BIBLIOGRAPHY" ]] && args+=(--bibliography "$BIBLIOGRAPHY")
        args+=(--csl "$CSL")
        echo "[driver] style: $CSL"
    fi
    # Metadata is stripped after the citation filters, which are the last thing
    # to read it. Declaring this in pipeline.yml would place it before them.
    args+=(--lua-filter "$ENGINE_ROOT/filters/strip-metadata.lua")
    CITE_ARGS=("${args[@]}")
}

# The lines of the manuscript that cite a key, as "line 3: " or "lines 3, 9: ",
# or nothing when the key cannot be found as written. Pandoc's Markdown
# reader keeps no source positions, so the key is searched for: after an @
# that does not continue a word, and ending where pandoc ends a key, at a
# character that cannot continue one, or at punctuation not followed by a
# letter, digit or underscore, so `@smith2020.` is the key smith2020.
lines_citing() {
    local pattern lines
    pattern=$(printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g')
    lines=$(grep -nE "(^|[^[:alnum:]_])@${pattern}(\$|[^[:alnum:]_:.#\$%&+?<>~/-]|[:.#\$%&+?<>~/-](\$|[^[:alnum:]_]))" "$INPUT" \
        | cut -d: -f1 | paste -sd, - | sed 's/,/, /g' || true)
    if [[ "$lines" == *,* ]]; then
        printf 'lines %s: ' "$lines"
    elif [[ -n "$lines" ]]; then
        printf 'line %s: ' "$lines"
    fi
}

# One line per key, each "<key> <what is wrong with it>", reported with
# the lines that cite it, in the form the filters report a problem in.
report_keys() {
    local key why
    while read -r key why; do
        [[ -n "$key" ]] || continue
        echo "[citations] ERROR $INPUT, $(lines_citing "$key")@$key $why" >&2
    done < <(printf '%s\n' "$1" | awk '!seen[$0]++')
}

# zotero.lua leaves a citation as plain text when its key is not in the
# library, and says so only on stdout. Unnoticed, that ships a manuscript whose
# citations look finished and are inert, which is the one outcome the live-citation
# build exists to prevent.
verify_live_citations() {
    local out="$1" log="$2"

    # When the request to Better BibTeX itself fails, the filter reports every
    # key as missing. Blaming the citekeys for a request that never returned
    # sends the author looking in the wrong place, so this is tested first.
    if grep -q 'could not fetch Zotero items' "$log"; then
        echo "[driver] ERROR: Better BibTeX did not answer the request for citations." >&2
        grep 'could not fetch Zotero items' "$log" \
            | while IFS= read -r line; do echo "[driver]        $line" >&2; done
        if grep 'could not fetch Zotero items' "$log" | grep -q 'CSL style .* not found'; then
            echo "[driver]        Zotero has no style installed under the id $LIVE_STYLE_ID. Install" >&2
            echo "[driver]        $LIVE_STYLE_FILE in Zotero once (Settings, Cite, Add from File…)" >&2
            echo "[driver]        and build again." >&2
        else
            echo "[driver]        The citekeys are not the problem. Bring Zotero's main window" >&2
            echo "[driver]        to the front and try again; if it persists, update Better BibTeX." >&2
        fi
        exit 6
    fi

    local unresolved
    unresolved=$(sed -n \
        -e 's/^@\(.*\): not found$/\1 is not in your Zotero library/p' \
        -e 's/^@\(.*\) not in Zotero$/\1 is not in your Zotero library/p' \
        -e 's/^@\(.*\): duplicates found$/\1 names more than one item in your Zotero library/p' \
        "$log")
    if [[ -n "$unresolved" ]]; then
        report_keys "$unresolved"
        echo "[citations]        Add each to Zotero, or correct the key; Word cannot refresh a citation Zotero does not know." >&2
        exit 6
    fi

    # Any citation still written as citation syntax is one Word will not be able
    # to refresh. The filter's own placeholder, which Word replaces on the first
    # Refresh, quotes the key it stands for, and cross-reference labels are not
    # citations; neither counts.
    local unconverted
    unconverted=$(pandoc "$out" --to plain --wrap=none 2>/dev/null \
        | sed 's/<Do Zotero Refresh:[^>]*>//g' \
        | grep -oE '\[-?@[A-Za-z][^]]*\]|(^|[[:space:]])@[A-Za-z][A-Za-z0-9_:.#-]{3,}' \
        | grep -vE '@(fig|tbl|sec|eq|lst):' | head -5 || true)
    if [[ -n "$unconverted" ]]; then
        echo "[driver] ERROR: $(basename "$out") has citations Word cannot refresh:" >&2
        while IFS= read -r line; do
            echo "[driver]        ${line# }" >&2
        done <<< "$unconverted"
        exit 6
    fi

    # Counted by occurrence rather than by line: pandoc writes a paragraph's
    # fields on one line of document.xml. `|| true`, because grep exits 1 when
    # it matches nothing and pipefail then kills the build with no message. A
    # document with no citations at all is ordinary — the supplement of a paper
    # that has none is built every time.
    local fields
    fields=$( (unzip -p "$out" word/document.xml 2>/dev/null | grep -o 'ADDIN ZOTERO_ITEM' || true) | wc -l | tr -d ' ')
    echo "[driver] $fields Zotero fields in $(basename "$out")"
}

# Pandoc writes the document to --output, so its stdout carries only filter
# diagnostics. In a live-citation build those are the difference between a usable
# handoff document and a broken one, so they are captured rather than printed.
# The log is removed on exit, by the trap set at the top, so every way the
# build stops, including those inside verify_live_citations, removes it.
run_pandoc() {
    local out="$1"; shift
    local log
    log=$(mktemp "${TMPDIR:-/tmp}/engine-pandoc.XXXXXX")
    PANDOC_LOG="$log"
    if ! pandoc "$@" --output "$out" > "$log" 2>&1; then
        cat "$log" >&2
        exit 5
    fi
    cat "$log"

    # A ::: div that is never closed swallows everything after it, and pandoc
    # closes it at the end of the document with a warning. A wrapper that
    # takes in the supplement heading moves the split, and a style div
    # restyles the rest of the paper, so it stops the build here.
    local unclosed
    unclosed=$(sed -n 's/^\[WARNING\] Div at .* line \([0-9]*\) column [0-9]* unclosed at .*/\1/p' "$log")
    if [[ -n "$unclosed" ]]; then
        while IFS= read -r line; do
            echo "[divs] ERROR $INPUT, line $line: this ::: div is never closed, so it runs to the end of the document" >&2
        done <<< "$unclosed"
        echo "[divs]        Close it with a line holding ::: alone where the div ends." >&2
        exit 7
    fi

    # pandoc-crossref reports an unresolved reference and carries on, leaving
    # ¿fig:whatever? in the text. That is a typo the author has to see, not a
    # line to lose among the filter log.
    if grep -q 'Undefined cross-reference' "$log"; then
        echo "[driver] ERROR: unresolved cross-references in $(basename "$out"):" >&2
        grep 'Undefined cross-reference' "$log" | sort -u \
            | while IFS= read -r line; do echo "[driver]        $line" >&2; done
        exit 7
    fi

    # citeproc prints a key it has no entry for as the key itself, "(smith)",
    # and only warns. The live build stops on a key Zotero lacks, below, and
    # this stops the static build on one references.bib lacks, in the same
    # terms and with the same exit.
    if [[ "$BIB_MODE" != "live" ]]; then
        local missing bib="the bibliography; the build was given none"
        [[ -n "$BIBLIOGRAPHY" ]] && bib=$(basename "$BIBLIOGRAPHY")
        missing=$(sed -n "s/^\[WARNING\] Citeproc: citation \(.*\) not found$/\1 is not in $bib/p" "$log")
        if [[ -n "$missing" ]]; then
            report_keys "$missing"
            echo "[citations]        Add each to $bib, from Zotero with 'make bib', or correct the key." >&2
            exit 6
        fi
    fi

    if [[ "$BIB_MODE" == "live" ]] && [[ "$FORMAT" == "docx" ]]; then
        verify_live_citations "$out" "$log"
    fi
    rm -f "$log"
}

# "yes" when the manuscript has a supplement: a heading labelled {#sec:supp},
# at the top level or inside a div, as main-supplement-split finds it, with
# something after it; "empty" when nothing follows the heading, as in a paper
# just cloned; "no" without the heading. The manuscript is parsed as the
# build parses it, since a search of the text would also match the label in
# a code block.
has_supplement() {
    pandoc lua -e '
        local doc = pandoc.read(io.read("a"), "markdown+smart+tex_math_dollars+yaml_metadata_block")
        local found, after = false, false
        doc:walk({
            traverse = "topdown",
            Block = function(b)
                after = after or found
                found = found or (b.t == "Header" and b.identifier == "sec:supp")
            end,
        })
        io.write(after and "yes" or found and "empty" or "no")' < "$INPUT"
}

case "$FORMAT" in
    docx)
        [[ -z "$OUT_MAIN" ]] && { echo "[driver] ERROR: --out-main required for --format docx" >&2; exit 2; }
        [[ -z "$OUT_SUPPLEMENT" ]] && { echo "[driver] ERROR: --out-supplement required for --format docx" >&2; exit 2; }

        # Build 1: every filter runs; the split drops the supplement.
        echo "[driver] === Building main document ==="
        collect_filters docx main
        layout_settings
        layout_reference
        echo "[driver] layout: line numbers $LINE_NUMBERS, $LINE_SPACING spacing, page numbers $PAGE_NUMBERS → $(basename "$REFERENCE_DOC")"
        MAIN_FILTERS=("${COLLECTED_FILTERS[@]+"${COLLECTED_FILTERS[@]}"}")
        build_input_args
        build_cite_args

        run_pandoc "$OUT_MAIN" "${INPUT_ARGS[@]}" \
            "${MAIN_FILTERS[@]+"${MAIN_FILTERS[@]}"}" \
            "${CITE_ARGS[@]}" \
            --metadata=include-supplement:false \
            "${PLACEMENT_ARGS[@]+"${PLACEMENT_ARGS[@]}"}" \
            ${OUT_NUMBERING:+--metadata} ${OUT_NUMBERING:+"engine-numbering-out=$OUT_NUMBERING"} \
            ${REFERENCE_DOC:+"--reference-doc"} ${REFERENCE_DOC:+"$REFERENCE_DOC"} \
            --to docx
        last_section "$OUT_MAIN"

        # A manuscript without a heading labelled {#sec:supp}, or with nothing
        # after it, has no supplement, and a supplementary DOCX would hold the
        # byline and at most the heading. One left by an earlier build is
        # removed, so build/ never offers a stale supplement to send.
        supplement=$(has_supplement)
        if [[ "$supplement" != yes ]]; then
            rm -f "$OUT_SUPPLEMENT"
            if [[ "$supplement" == empty ]]; then
                echo "[driver] nothing follows the heading labelled {#sec:supp}, so there is no supplement and no $(basename "$OUT_SUPPLEMENT")"
            else
                echo "[driver] no heading is labelled {#sec:supp}, so there is no supplement and no $(basename "$OUT_SUPPLEMENT")"
            fi
        else
            # Build 2: every filter runs; the split drops the main text.
            echo "[driver] === Building supplement document ==="
            collect_filters docx supplement
            SUPP_FILTERS=("${COLLECTED_FILTERS[@]+"${COLLECTED_FILTERS[@]}"}")
            build_input_args
            build_cite_args

            run_pandoc "$OUT_SUPPLEMENT" "${INPUT_ARGS[@]}" \
                "${SUPP_FILTERS[@]+"${SUPP_FILTERS[@]}"}" \
                "${CITE_ARGS[@]}" \
                --metadata=include-main:false \
                "${PLACEMENT_ARGS[@]+"${PLACEMENT_ARGS[@]}"}" \
                ${REFERENCE_DOC:+"--reference-doc"} ${REFERENCE_DOC:+"$REFERENCE_DOC"} \
                --to docx
            last_section "$OUT_SUPPLEMENT"
        fi
        ;;

    typst)
        [[ -z "$OUT" ]] && { echo "[driver] ERROR: --out required for --format typst" >&2; exit 2; }
        # --theme is what build.typst-theme says: a path ending in .typ, read
        # from the folder paper.yml is in, or the name of a theme in
        # templates/typst/, and default without either. A theme that is not
        # there is an error, since pandoc's own template would lay out every
        # page anew without a word.
        case "${THEME:=default}" in
            *.typ)
                if [[ "$THEME" == /* ]]; then
                    THEME_PATH="$THEME"
                else
                    THEME_PATH="$(cd "$(dirname "${METADATA_FILE:-$INPUT}")" && pwd)/$THEME"
                fi
                [[ -f "$THEME_PATH" ]] || refuse_theme "and $THEME_PATH is not there"
                ;;
            */*) refuse_theme "which is neither a theme the engine ships nor a path ending in .typ" ;;
            *)
                THEME_PATH="$ENGINE_ROOT/templates/typst/$THEME.typ"
                [[ -f "$THEME_PATH" ]] || refuse_theme "which is not a theme the engine ships"
                ;;
        esac
        # Checked before pandoc runs, so a missing typst is named as such and
        # not found only after the .typ is written.
        command -v typst >/dev/null || {
            echo "[driver] ERROR: typst is not on PATH, and the PDF is compiled with it." >&2
            echo "[driver]        Install Typst: https://github.com/typst/typst#installation" >&2
            exit 3
        }

        echo "[driver] === Building typst PDF ==="
        collect_filters typst all
        TYPST_FILTERS=("${COLLECTED_FILTERS[@]+"${COLLECTED_FILTERS[@]}"}")
        layout_settings
        # Template variables rather than metadata: strip-metadata.lua drops
        # the build: block before the writer runs, and an unset variable is
        # how the theme reads false.
        LAYOUT_VARS=(--variable "line-spacing=$LINE_SPACING")
        [[ "$LINE_NUMBERS" == true ]] && LAYOUT_VARS+=(--variable line-numbers=true)
        [[ "$PAGE_NUMBERS" == true ]] && LAYOUT_VARS+=(--variable page-numbers=true)
        echo "[driver] layout: line numbers $LINE_NUMBERS, $LINE_SPACING spacing, page numbers $PAGE_NUMBERS"
        build_input_args
        build_cite_args

        # The theme is a pandoc Typst template, so page setup and typography are
        # applied while writing the .typ rather than patched in afterwards.
        echo "[driver] typst theme → $THEME_PATH"
        TYP_INTERMEDIATE="${OUT%.pdf}.typ"
        run_pandoc "$TYP_INTERMEDIATE" "${INPUT_ARGS[@]}" \
            "${TYPST_FILTERS[@]+"${TYPST_FILTERS[@]}"}" \
            "${CITE_ARGS[@]}" \
            "${LAYOUT_VARS[@]}" \
            --to typst \
            --template "$THEME_PATH"

        # Image paths in the manuscript are relative to its folder, wherever
        # --out puts the .typ. Typst resolves a path against the directory of
        # the file being compiled, and treats standard input as a file at the
        # top of --root, so the .typ is compiled from standard input with the
        # document's folder as the root: any folder of images resolves, and
        # the .typ need not sit inside the document.
        # Typst names the file it compiles <stdin>, so where its message does,
        # the author is told which file that is. Its output is captured for
        # that and printed in full, warnings and all.
        TYPST_ROOT="$(cd "$(dirname "$INPUT")" && pwd)"
        PANDOC_LOG=$(mktemp "${TMPDIR:-/tmp}/engine-typst.XXXXXX")
        status=0
        typst compile --root "$TYPST_ROOT" - "$OUT" < "$TYP_INTERMEDIATE" > "$PANDOC_LOG" 2>&1 || status=$?
        cat "$PANDOC_LOG" >&2
        if [[ $status -ne 0 ]]; then
            if grep -qF '<stdin>' "$PANDOC_LOG"; then
                echo "[driver] ERROR: typst stopped; where it says <stdin>, it means $TYP_INTERMEDIATE" >&2
            else
                echo "[driver] ERROR: typst stopped compiling $TYP_INTERMEDIATE" >&2
            fi
            exit "$status"
        fi
        ;;

    *)
        echo "[driver] ERROR: --format must be docx or typst (got $FORMAT)" >&2
        exit 2
        ;;
esac

echo "[driver] done"
