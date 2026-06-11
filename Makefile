# manuscript-engine Makefile
# Invoked through skills (/manuscript-build, /typst-compile, /bib-refresh) rather than directly.
# Direct invocation is supported for debugging; submission-gate builds go through the skill.
#
# Targets:
#   all             — build DOCX using live Better BibTeX (desktop authoring)
#   ci              — build DOCX using committed static references.bib (reproducibility)
#   typst           — build Typst PDF (secondary output)
#   zotero-refresh  — regenerate references.bib from named Zotero collection via mcp-zotero
#   check           — run golden-file filter tests
#   clean           — remove build artefacts
#
# Paper-repo variables (set in the paper's CLAUDE.md or on the command line):
#   MANUSCRIPT_ROOT  — path to the paper's manuscript/ directory (required)
#   BUILD_DIR        — output directory (default: MANUSCRIPT_ROOT/build)
#   BIB_MODE         — "live" (all) or "static" (ci); set by target, not by user
#   CSL              — citation style (.csl file path; empty = pandoc default)
#   TYPST_THEME      — typst theme name (default: minimal)

ENGINE_ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
MANUSCRIPT_ROOT ?= $(CURDIR)/manuscript
BUILD_DIR ?= $(MANUSCRIPT_ROOT)/build
CSL ?=
TYPST_THEME ?= minimal

PIPELINE_YML := $(ENGINE_ROOT)/pipeline.yml
DRIVER := $(ENGINE_ROOT)/scripts/run-pipeline.sh
PACKAGER := $(ENGINE_ROOT)/scripts/rename_for_submission.py
TESTS := $(ENGINE_ROOT)/tests/run-tests.sh

MAIN_MD := $(MANUSCRIPT_ROOT)/main.md
METADATA_YML := $(MANUSCRIPT_ROOT)/metadata.yml
REFERENCES_BIB := $(MANUSCRIPT_ROOT)/references.bib
# Reference-doc is optional. Paper repos that want to override pandoc's default
# DOCX style map drop a reference-doc.docx in their manuscript/ directory; the
# engine-level templates/reference-doc.docx is a soft fallback (see templates/README.md).
PAPER_REFERENCE_DOCX := $(MANUSCRIPT_ROOT)/reference-doc.docx
ENGINE_REFERENCE_DOCX := $(ENGINE_ROOT)/templates/reference-doc.docx
REFERENCE_DOCX := $(firstword $(wildcard $(PAPER_REFERENCE_DOCX)) $(wildcard $(ENGINE_REFERENCE_DOCX)))

DOCX_MAIN := $(BUILD_DIR)/main.docx
DOCX_SUPP := $(BUILD_DIR)/supplement.docx
PDF_TYPST := $(BUILD_DIR)/main.pdf

.PHONY: all ci typst zotero-refresh check clean precheck

# Default target: live Better BibTeX. Requires local Zotero running.
all: BIB_MODE := live
all: precheck $(DOCX_MAIN) $(DOCX_SUPP)
	@echo "[engine] built (live bib) → $(DOCX_MAIN), $(DOCX_SUPP)"

# CI target: committed static references.bib. Reproducible without local Zotero.
ci: BIB_MODE := static
ci: precheck $(DOCX_MAIN) $(DOCX_SUPP)
	@echo "[engine] built (static bib) → $(DOCX_MAIN), $(DOCX_SUPP)"

# Typst PDF (secondary output).
typst: precheck $(PDF_TYPST)
	@echo "[engine] built (typst) → $(PDF_TYPST)"

# Refresh committed references.bib from a named Zotero collection.
# Canonical invocation: the /bib-refresh skill (Phase 5) which drives the
# mcp-zotero MCP server with the paper's zotero_collection and writes the
# result to $(REFERENCES_BIB). This Makefile target is the hand-invocation
# debug path; it shells out to a CLI named `mcp-zotero` which the user must
# have installed (pip install mcp-zotero-cli or equivalent). Without the
# CLI, invoke /bib-refresh through Claude instead.
zotero-refresh:
	@if [ ! -f "$(MANUSCRIPT_ROOT)/metadata.yml" ]; then \
		echo "[engine] ERROR: $(MANUSCRIPT_ROOT)/metadata.yml missing; cannot resolve zotero_collection" >&2; \
		exit 1; \
	fi
	@collection=$$(yq '.zotero_collection // ""' "$(MANUSCRIPT_ROOT)/metadata.yml"); \
	if [ -z "$$collection" ] || [ "$$collection" = "null" ]; then \
		echo "[engine] ERROR: metadata.yml missing zotero_collection key" >&2; \
		exit 1; \
	fi; \
	echo "[engine] refreshing $(REFERENCES_BIB) from Zotero collection: $$collection"; \
	mcp-zotero export-collection --name "$$collection" --format bibtex --out "$(REFERENCES_BIB)"

# Run golden-file filter tests. Invoked by /manuscript-build --check.
check:
	@$(TESTS)

# Clean build outputs. Does not touch source.
clean:
	@rm -rf $(BUILD_DIR)
	@echo "[engine] cleaned $(BUILD_DIR)"

# Preflight — verify required inputs are present before attempting a build.
precheck:
	@if [ ! -f "$(MAIN_MD)" ]; then \
		echo "[engine] ERROR: $(MAIN_MD) missing" >&2; exit 1; \
	fi
	@if [ ! -f "$(REFERENCES_BIB)" ] && [ "$(BIB_MODE)" = "static" ]; then \
		echo "[engine] ERROR: $(REFERENCES_BIB) missing (static bib mode requires committed file)" >&2; exit 1; \
	fi
	@if [ ! -f "$(PIPELINE_YML)" ]; then \
		echo "[engine] ERROR: $(PIPELINE_YML) missing" >&2; exit 1; \
	fi
	@mkdir -p $(BUILD_DIR)

# DOCX main + supplement. The driver runs pandoc TWICE on the full document:
# Build 1 → main.docx (supplement sections stripped by the split filter)
# Build 2 → supplement.docx (main sections stripped by the split filter)
# Optional flags (--reference-doc, --csl) are only passed when non-empty to avoid the next
# flag being consumed as the value by the driver's arg parser.
_DOCX_OPTIONAL =
ifneq ($(strip $(REFERENCE_DOCX)),)
_DOCX_OPTIONAL += --reference-doc $(REFERENCE_DOCX)
endif
ifneq ($(strip $(CSL)),)
_DOCX_OPTIONAL += --csl $(CSL)
endif
ifneq ($(strip $(METADATA_YML)),)
ifneq ($(wildcard $(METADATA_YML)),)
_DOCX_OPTIONAL += --metadata-file $(METADATA_YML)
endif
endif

$(DOCX_MAIN) $(DOCX_SUPP) &: $(MAIN_MD) $(REFERENCES_BIB) $(PIPELINE_YML)
	@$(DRIVER) \
		--input $(MAIN_MD) \
		--pipeline $(PIPELINE_YML) \
		--format docx \
		--bib-mode $(BIB_MODE) \
		$(_DOCX_OPTIONAL) \
		--bibliography $(REFERENCES_BIB) \
		--out-main $(DOCX_MAIN) \
		--out-supplement $(DOCX_SUPP)

# Typst PDF. Same driver, different --format.
_TYPST_OPTIONAL =
ifneq ($(strip $(CSL)),)
_TYPST_OPTIONAL += --csl $(CSL)
endif
ifneq ($(strip $(METADATA_YML)),)
ifneq ($(wildcard $(METADATA_YML)),)
_TYPST_OPTIONAL += --metadata-file $(METADATA_YML)
endif
endif

$(PDF_TYPST): $(MAIN_MD) $(REFERENCES_BIB) $(PIPELINE_YML)
	@$(DRIVER) \
		--input $(MAIN_MD) \
		--pipeline $(PIPELINE_YML) \
		--format typst \
		--bib-mode static \
		--theme $(TYPST_THEME) \
		$(_TYPST_OPTIONAL) \
		--bibliography $(REFERENCES_BIB) \
		--out $(PDF_TYPST)
