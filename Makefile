# Build targets for a paper. Run `make help` for the list.
#
# Every setting comes from paper.yml. There are no variables to pass on the
# command line and none to edit here.

# CURDIR rather than $(abspath $(MAKEFILE_LIST)): make's path functions split
# their argument on whitespace, so a paper kept under "My Papers/" would
# otherwise resolve to nothing.
ROOT := $(CURDIR)
ENGINE := $(ROOT)/engine
BUILD := $(ROOT)/build

PAPER_YML := $(ROOT)/paper.yml
MAIN_MD := $(ROOT)/main.md
REFERENCES_BIB := $(ROOT)/references.bib

DRIVER := $(ENGINE)/run-pipeline.sh
PACKAGER := $(ENGINE)/rename_for_submission.py
PIPELINE_YML := $(ENGINE)/pipeline.yml

# Read once, with := rather than =, so yq runs a fixed number of times instead
# of once per expansion.
JOURNAL := $(shell yq -r '.build.journal // ""' "$(PAPER_YML)" 2>/dev/null)
CSL_NAME := $(shell yq -r '.build.csl // ""' "$(PAPER_YML)" 2>/dev/null)
TYPST_THEME := $(shell yq -r '.build.typst-theme // ""' "$(PAPER_YML)" 2>/dev/null)
ZOTERO_COLLECTION := $(shell yq -r '.build.zotero-collection // ""' "$(PAPER_YML)" 2>/dev/null)

CSL_FILE := $(ENGINE)/styles/$(CSL_NAME).csl

# A reference-doc.docx beside paper.yml overrides the engine's; without either,
# pandoc's built-in DOCX styles are used. Which of the three applies is decided
# by the driver, which can test a path containing spaces and make cannot.
REFERENCE_DOCX := $(ROOT)/reference-doc.docx

DOCX_MAIN := $(BUILD)/main.docx
DOCX_SUPP := $(BUILD)/supplement.docx
PDF := $(BUILD)/main.pdf

.PHONY: help init docx docx-live pdf bib submit check check-regenerate lint clean precheck

help:
	@echo "make docx       build main.docx + supplement.docx"
	@echo "make docx-live  same, with live Zotero citations you can refresh in Word"
	@echo "make pdf        build main.pdf via Typst (main text and supplement in one file)"
	@echo "make bib        refresh references.bib from your Zotero collection"
	@echo "make submit     package a journal-ready bundle for build.journal"
	@echo "make check      build the test papers and check them against their manuscripts"
	@echo "make lint       shellcheck, ruff and yamllint over the engine"
	@echo "make clean      remove build/"

precheck:
	@test -f "$(PAPER_YML)" || { echo "[paper] ERROR: paper.yml missing" >&2; exit 1; }
	@test -f "$(MAIN_MD)" || { echo "[paper] ERROR: main.md missing" >&2; exit 1; }
	@command -v yq >/dev/null || { echo "[paper] ERROR: yq not on PATH" >&2; exit 1; }
	@yq -e '.build' "$(PAPER_YML)" >/dev/null 2>&1 || { echo "[paper] ERROR: paper.yml has no build: block, or is not valid YAML" >&2; exit 1; }
	@mkdir -p "$(BUILD)"

# An empty setting in paper.yml must not reach the driver as a bare flag.
# Paths are passed whether or not they exist; the driver resolves them.
_DOCX_OPTS = $(if $(CSL_NAME),--csl-name "$(CSL_NAME)" --csl "$(CSL_FILE)",)
_DOCX_OPTS += --reference-doc "$(REFERENCE_DOCX)"

docx: precheck
	@test -f "$(REFERENCES_BIB)" || { echo "[paper] ERROR: references.bib missing; run 'make bib'" >&2; exit 1; }
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode static \
		$(_DOCX_OPTS) --bibliography "$(REFERENCES_BIB)" \
		--out-main "$(DOCX_MAIN)" --out-supplement "$(DOCX_SUPP)"
	@echo "[paper] $(DOCX_MAIN)"
	@echo "[paper] $(DOCX_SUPP)"

# Citations become Zotero fields rather than formatted text, so co-authors can
# add and refresh references in Word during revision.
docx-live: precheck
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode live \
		$(_DOCX_OPTS) --bibliography "$(REFERENCES_BIB)" \
		--out-main "$(DOCX_MAIN)" --out-supplement "$(DOCX_SUPP)"
	@echo "[paper] $(DOCX_MAIN) — open Zotero's document preferences once, then Refresh"

pdf: precheck
	@test -f "$(REFERENCES_BIB)" || { echo "[paper] ERROR: references.bib missing; run 'make bib'" >&2; exit 1; }
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format typst --bib-mode static \
		$(if $(TYPST_THEME),--theme "$(TYPST_THEME)",) \
		$(if $(CSL_NAME),--csl-name "$(CSL_NAME)" --csl "$(CSL_FILE)",) \
		--bibliography "$(REFERENCES_BIB)" --out "$(PDF)"
	@echo "[paper] $(PDF)"

bib:
	@test -n "$(ZOTERO_COLLECTION)" || { echo "[paper] ERROR: set build.zotero-collection in paper.yml" >&2; exit 1; }
	@"$(ENGINE)/refresh-bib.sh" "$(ZOTERO_COLLECTION)" "$(REFERENCES_BIB)"

# The journal is checked before the build, so a missing key fails in a second
# rather than after two pandoc runs.
submit:
	@test -n "$(JOURNAL)" || { echo "[paper] ERROR: set build.journal in paper.yml" >&2; exit 1; }
	@test -f "$(ENGINE)/styles/submission-rules/$(JOURNAL).yml" || { echo "[paper] ERROR: no profile for journal '$(JOURNAL)'" >&2; exit 1; }
	@$(MAKE) --no-print-directory docx
	@python3 "$(PACKAGER)" --paper-root "$(ROOT)" --journal "$(JOURNAL)" \
		--out "$(BUILD)/submission-$(JOURNAL).zip"

# Builds every test paper with this same driver, diffs each against its recorded
# rendering, and checks each built document against the manuscript it came from.
check:
	@"$(ENGINE)/tests/run-tests.sh"

# Record the renderings again after a deliberate change, then read the diff.
check-regenerate:
	@"$(ENGINE)/tests/run-tests.sh" --regenerate

# Linters run through uvx so the repo needs no linting toolchain installed.
lint:
	@uvx --quiet --from shellcheck-py shellcheck --shell=bash \
		$(wildcard $(ENGINE)/*.sh) $(wildcard $(ENGINE)/tests/*.sh)
	@uvx --quiet ruff check "$(ENGINE)"
	@uvx --quiet ruff format --check "$(ENGINE)"
	@uvx --quiet yamllint -c "$(ROOT)/.yamllint" \
		"$(PAPER_YML)" "$(ENGINE)/pipeline.yml" "$(ENGINE)/crossref.yml" \
		"$(ENGINE)/styles/submission-rules/"
	@echo "[paper] lint clean"

clean:
	@rm -rf "$(BUILD)"
	@echo "[paper] removed $(BUILD)"

# >>> template-init
# Turns the template into your paper: writes paper.yml, replaces the README,
# and removes the template's own development scaffolding along with this target.
init:
	@"$(ENGINE)/init-paper.sh" "$(ROOT)"
# <<< template-init
