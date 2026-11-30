# The Makefile of one document in a study repository. check-study.sh installs
# it as the Makefile of every folder under tests/study/ and builds each with
# `make -C <document> <target>` from the study root.
#
# Every path into the engine goes through ENGINE, relative to the document
# folder, and every path into the document is the folder's own. make -C runs
# the recipe with the document folder as the working directory, which is all
# the engine relies on.
ENGINE := ../engine

ROOT := $(CURDIR)
BUILD := $(ROOT)/build
PAPER_YML := $(ROOT)/paper.yml
MAIN_MD := $(ROOT)/main.md
REFERENCES_BIB := $(ROOT)/references.bib
REFERENCE_DOCX := $(ROOT)/reference-doc.docx

DRIVER := $(ENGINE)/run-pipeline.sh
PACKAGER := $(ENGINE)/rename_for_submission.py
PIPELINE_YML := $(ENGINE)/pipeline.yml

JOURNAL := $(shell yq -r '.build.journal // ""' "$(PAPER_YML)" 2>/dev/null)
CSL_NAME := $(shell yq -r '.build.csl // ""' "$(PAPER_YML)" 2>/dev/null)
TYPST_THEME := $(shell yq -r '.build.typst-theme // ""' "$(PAPER_YML)" 2>/dev/null)
ZOTERO_COLLECTION := $(shell yq -r '.build.zotero-collection // ""' "$(PAPER_YML)" 2>/dev/null)
CSL_FILE := $(ENGINE)/styles/$(CSL_NAME).csl

_CSL_OPTS = $(if $(CSL_NAME),--csl-name "$(CSL_NAME)" --csl "$(CSL_FILE)",)

.PHONY: docx docx-live pdf bib submit clean

docx:
	@mkdir -p "$(BUILD)"
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode static \
		$(_CSL_OPTS) --reference-doc "$(REFERENCE_DOCX)" \
		--bibliography "$(REFERENCES_BIB)" \
		--out-main "$(BUILD)/main.docx" --out-supplement "$(BUILD)/supplement.docx"

docx-live:
	@mkdir -p "$(BUILD)"
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format docx --bib-mode live \
		$(_CSL_OPTS) --reference-doc "$(REFERENCE_DOCX)" \
		--bibliography "$(REFERENCES_BIB)" \
		--out-main "$(BUILD)/main.docx" --out-supplement "$(BUILD)/supplement.docx"

pdf:
	@mkdir -p "$(BUILD)"
	@"$(DRIVER)" --input "$(MAIN_MD)" --metadata-file "$(PAPER_YML)" \
		--pipeline "$(PIPELINE_YML)" --format typst --bib-mode static \
		$(if $(TYPST_THEME),--theme "$(TYPST_THEME)",) $(_CSL_OPTS) \
		--bibliography "$(REFERENCES_BIB)" --out "$(BUILD)/main.pdf"

bib:
	@"$(ENGINE)/refresh-bib.sh" "$(ZOTERO_COLLECTION)" "$(REFERENCES_BIB)"

submit: docx
	@python3 "$(PACKAGER)" --paper-root "$(ROOT)" --journal "$(JOURNAL)" \
		--out "$(BUILD)/submission-$(JOURNAL).zip"

clean:
	@rm -rf "$(BUILD)"
