# The build targets of one document: a paper at the root of its repository, or
# one folder of a study repository. Run `make help` in the document for the list.
#
# A document's Makefile names the engine and includes this file, and holds
# nothing else of the build:
#
#     ENGINE := engine
#     ifeq ($(wildcard $(ENGINE)/document.mk),)
#     $(error $(ENGINE)/ is empty: the engine is a git submodule. Run: git submodule update --init)
#     endif
#     include $(ENGINE)/document.mk
#
# ENGINE is the engine's folder relative to the document's: `engine` for a
# paper, `../engine` for a document in a study. It must hold no space, because
# make splits `include` and `wildcard` on whitespace; the folders above the
# document may hold spaces. The guard sits in the document's Makefile because
# an engine that was never checked out cannot report its own absence.
#
# Every setting comes from paper.yml, read with yq. There are no variables to
# pass on the command line. Moving the engine's pin moves these targets with
# it, so a fix here reaches every document that moves its pin.
#
# A document's Makefile may add targets after the include. `help` is a
# double-colon rule, so a `help::` rule there appends its own lines, and ROOT,
# ENGINE_DIR, SHELLCHECK and YAMLLINT are there for its recipes to use.

ifeq ($(strip $(ENGINE)),)
$(error set ENGINE to the engine's folder before including document.mk)
endif

# CURDIR rather than $(abspath $(MAKEFILE_LIST)): make's path functions split
# their argument on whitespace, so a paper kept under "My Papers/" would
# otherwise resolve to nothing. It is also why `make -C <folder>` works from
# anywhere.
ROOT := $(CURDIR)
ENGINE_DIR := $(if $(filter /%,$(ENGINE)),$(ENGINE),$(ROOT)/$(ENGINE))
BUILD := $(ROOT)/build

include $(ENGINE)/linters.mk

PAPER_YML := $(ROOT)/paper.yml
MAIN_MD := $(ROOT)/main.md
REFERENCES_BIB := $(ROOT)/references.bib

DRIVER := $(ENGINE_DIR)/run-pipeline.sh
PACKAGER := $(ENGINE_DIR)/rename_for_submission.py
PIPELINE_YML := $(ENGINE_DIR)/pipeline.yml

# Read once, with := rather than =, so yq runs a fixed number of times instead
# of once per expansion.
JOURNAL := $(shell yq -r '.build.journal // ""' "$(PAPER_YML)" 2>/dev/null)
CSL_NAME := $(shell yq -r '.build.csl // ""' "$(PAPER_YML)" 2>/dev/null)
TYPST_THEME := $(shell yq -r '.build.typst-theme // ""' "$(PAPER_YML)" 2>/dev/null)
ZOTERO_COLLECTION := $(shell yq -r '.build.zotero-collection // ""' "$(PAPER_YML)" 2>/dev/null)
ZOTERO_CLIENT := $(shell yq -r '.zotero.client // ""' "$(PAPER_YML)" 2>/dev/null)

# build.csl is a style the engine ships, by name, or a path ending in .csl
# from the document's folder; without it, APA. The driver resolves it and
# stops on a style that is not there, since make cannot test a path holding
# a space. CSL_FILE is the file it names, for a document's own targets, and
# CSL_SHOWN that file as the author finds it.
CSL_FILE := $(if $(filter %.csl,$(CSL_NAME)),$(if $(filter /%,$(CSL_NAME)),$(CSL_NAME),$(ROOT)/$(CSL_NAME)),$(ENGINE_DIR)/styles/$(or $(CSL_NAME),apa).csl)
CSL_SHOWN := $(if $(filter %.csl,$(CSL_NAME)),$(CSL_NAME),$(ENGINE)/styles/$(or $(CSL_NAME),apa).csl)

# A reference-doc.docx beside paper.yml overrides the engine's; without either,
# pandoc's built-in DOCX styles are used. Which of the three applies is decided
# by the driver, which can test a path containing spaces and make cannot.
REFERENCE_DOCX := $(ROOT)/reference-doc.docx

DOCX_MAIN := $(BUILD)/main.docx
DOCX_SUPP := $(BUILD)/supplement.docx
# The manuscript in the form the journal asks for, which make submit packages,
# kept apart from the copy co-authors read.
SUBMISSION := $(BUILD)/submission
# Each figure, table and equation label with the number it printed, for
# comparing two builds when writing to reviewers.
NUMBERING := $(BUILD)/numbering.tsv
PDF := $(BUILD)/main.pdf

.PHONY: help docx docx-live pdf bib submit check lint clean precheck paper-yml have-yq have-typst have-crossref

help::
	@echo "make docx       build main.docx, and supplement.docx when there is a supplement"
	@echo "make docx-live  same, with live Zotero citations you can refresh in Word"
	@echo "make pdf        build main.pdf via Typst (main text and supplement in one file)"
	@echo "make bib        refresh references.bib from your Zotero collection"
	@echo "make submit     package a journal-ready bundle for build.journal"
	@echo "make check      run the engine's test suite"
	@echo "make lint       yamllint over paper.yml"
	@echo "make clean      remove build/"

# yq reads build.journal and build.csl, so a missing yq surfaces as an empty
# setting and an error blaming paper.yml. Every target that reads it says so.
have-yq:
	@command -v yq >/dev/null || { \
		echo "[paper] ERROR: yq not on PATH; paper.yml cannot be read." >&2; \
		echo "[paper]        Install mikefarah/yq v4: https://github.com/mikefarah/yq" >&2; exit 1; }

# Checked before anything is built, so a missing typst is named with how to
# install it rather than found by the driver after pandoc has run.
have-typst:
	@command -v typst >/dev/null || { \
		echo "[paper] ERROR: typst not on PATH; make pdf compiles the PDF with it." >&2; \
		echo "[paper]        Install Typst: https://github.com/typst/typst#installation" >&2; exit 1; }

# Checked before anything is built, as typst is for the PDF: without it the
# driver reaches pandoc, which stops with no more than "Could not find
# executable pandoc-crossref".
have-crossref:
	@command -v pandoc-crossref >/dev/null || { \
		echo "[paper] ERROR: pandoc-crossref not on PATH; the build numbers figures, tables and equations with it." >&2; \
		echo "[paper]        Install the release built for your pandoc: https://github.com/lierdakil/pandoc-crossref/releases" >&2; exit 1; }

# The settings above are read when make parses this file, with yq's errors
# discarded, so a paper.yml that is not YAML reads as empty settings. Every
# target that uses them checks it first and prints yq's own error, which
# names the line and the column.
paper-yml: have-yq
	@test -f "$(PAPER_YML)" || { echo "[paper] ERROR: paper.yml missing" >&2; exit 1; }
	@err=$$(yq '.' "$(PAPER_YML)" 2>&1 >/dev/null) || { \
		echo "[paper] ERROR: paper.yml is not valid YAML:" >&2; \
		echo "[paper]        $$err" >&2; exit 1; }

precheck: paper-yml
	@test -f "$(MAIN_MD)" || { echo "[paper] ERROR: main.md missing" >&2; exit 1; }
	@yq -e '.build' "$(PAPER_YML)" >/dev/null 2>&1 || { echo "[paper] ERROR: paper.yml has no build: block" >&2; exit 1; }
	@mkdir -p "$(BUILD)"

# An empty setting in paper.yml must not reach the driver as a bare flag.
# Paths are passed whether or not they exist; the driver resolves them.
_CSL_OPTS = $(if $(CSL_NAME),--csl-name "$(CSL_NAME)",)

docx: precheck have-crossref
	@test -f "$(REFERENCES_BIB)" || { echo "[paper] ERROR: references.bib missing; run 'make bib'" >&2; exit 1; }
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode static \
		$(_CSL_OPTS) --reference-doc "$(REFERENCE_DOCX)" \
		--bibliography "$(REFERENCES_BIB)" \
		--out-main "$(DOCX_MAIN)" --out-supplement "$(DOCX_SUPP)" \
		--out-numbering "$(NUMBERING)"
	@echo "[paper] $(DOCX_MAIN)"
	@test ! -f "$(DOCX_SUPP)" || echo "[paper] $(DOCX_SUPP)"

# Citations become Zotero fields rather than formatted text, so co-authors can
# add and refresh references in Word during revision.
docx-live: precheck have-crossref
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode live \
		$(_CSL_OPTS) --reference-doc "$(REFERENCE_DOCX)" \
		--bibliography "$(REFERENCES_BIB)" \
		--out-main "$(DOCX_MAIN)" --out-supplement "$(DOCX_SUPP)" \
		--out-numbering "$(NUMBERING)"
	@echo "[paper] $(DOCX_MAIN)"
	@echo "[paper] Before the first Refresh, install $(CSL_SHOWN) in Zotero once"
	@echo "[paper] (Settings, Cite, Add from File…), or Zotero downloads a style of its id from zotero.org."

pdf: have-typst precheck have-crossref
	@test -f "$(REFERENCES_BIB)" || { echo "[paper] ERROR: references.bib missing; run 'make bib'" >&2; exit 1; }
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format typst --bib-mode static \
		$(if $(TYPST_THEME),--theme "$(TYPST_THEME)",) $(_CSL_OPTS) \
		--bibliography "$(REFERENCES_BIB)" --out "$(PDF)"
	@echo "[paper] $(PDF)"

bib: paper-yml
	@test -n "$(ZOTERO_COLLECTION)" || { echo "[paper] ERROR: set build.zotero-collection in paper.yml" >&2; exit 1; }
	@"$(ENGINE_DIR)/refresh-bib.sh" "$(ZOTERO_COLLECTION)" "$(REFERENCES_BIB)" "$(or $(ZOTERO_CLIENT),zotero)"

# The journal is checked before the build, so a missing key fails in a second
# rather than after two pandoc runs. An empty key is a document no journal
# receives, a protocol or an analysis plan, and only this target needs one.
# The packager finds the journal's profile, the document's own
# submission-rules/<journal>.yml before the engine's, and lists both folders'
# keys when neither has one.
#
# The packager first checks everything it can before the build, reporting
# every problem at once, and says which form the journal wants tables and
# figures in, from build.placement in paper.yml or the journal's profile; the
# manuscript is built in that form into build/submission/, leaving
# build/main.docx as co-authors read it, and then packaged.
submit: precheck have-crossref
	@test -n "$(JOURNAL)" || { \
		echo "[paper] ERROR: paper.yml names no journal (build.journal is empty), so there is nothing to package." >&2; \
		echo "[paper]        Every other target builds without one. To package for a journal, set" >&2; \
		echo "[paper]        build.journal to a file name in $(ENGINE)/styles/submission-rules/, or in" >&2; \
		echo "[paper]        submission-rules/ beside paper.yml for a profile of the paper's own." >&2; exit 1; }
	@test -f "$(REFERENCES_BIB)" || { echo "[paper] ERROR: references.bib missing; run 'make bib'" >&2; exit 1; }
	@forms=$$(python3 "$(PACKAGER)" --paper-root "$(ROOT)" --journal "$(JOURNAL)" --check) || exit $$?; \
	mkdir -p "$(SUBMISSION)" && \
	"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode static \
		$(_CSL_OPTS) --reference-doc "$(REFERENCE_DOCX)" \
		--bibliography "$(REFERENCES_BIB)" \
		--out-main "$(SUBMISSION)/main.docx" --out-supplement "$(SUBMISSION)/supplement.docx" \
		--placement-tables "$${forms%% *}" --placement-figures "$${forms##* }" && \
	python3 "$(PACKAGER)" --paper-root "$(ROOT)" --journal "$(JOURNAL)" --checked \
		--built "$(SUBMISSION)" --out "$(BUILD)/submission-$(JOURNAL).zip"

# The engine's own suite: it builds its test papers through this file, compares
# each with its recorded rendering and checks it against its manuscript. Run it
# after a pandoc upgrade, or after moving to a newer engine, to see whether the
# output would change. Recording the renderings again is
# `make check-regenerate` in the engine's own repository, since it rewrites
# files no document owns.
check:
	@"$(ENGINE_DIR)/tests/run-tests.sh"

lint:
	@uvx --quiet "$(YAMLLINT)" -c "$(ENGINE_DIR)/.yamllint" "$(PAPER_YML)"
	@echo "[paper] lint clean"

clean:
	@rm -rf "$(BUILD)"
	@echo "[paper] removed $(BUILD)"

# make init turns a fresh clone of paper-template into a paper, and the
# template's own Makefile defines it for as long as .template/init-paper.sh
# is there; init deletes both. Run again in the paper, it would otherwise end
# in make's "No rule to make target". Defined only without the template's
# script, since a second recipe would make make warn on every run there. The
# path is relative because make runs in the document's folder and cannot test
# a path holding a space.
ifeq ($(wildcard .template/init-paper.sh),)
.PHONY: init
init: paper-yml
	@echo "[paper] $(ROOT) is already a document, so make init has nothing to do; it runs once, on a fresh clone of paper-template."
endif
