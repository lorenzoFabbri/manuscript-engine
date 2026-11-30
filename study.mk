# The targets of a study repository's root, which builds every document of the
# study. Run `make help` at the root for the list.
#
# A study keeps one folder per document beside one engine at its root, and
# each document's own Makefile includes document.mk with ENGINE := ../engine.
# The root's Makefile names the engine and includes this file:
#
#     ENGINE := engine
#     ifeq ($(wildcard $(ENGINE)/study.mk),)
#     $(error $(ENGINE)/ is empty: the engine is a git submodule. Run: git submodule update --init)
#     endif
#     include $(ENGINE)/study.mk
#
# A document is any folder directly under the root that holds a paper.yml, so
# adding a document is adding its folder and nothing is listed here. Folder
# names must hold no space, because make splits a list of them on whitespace.
# A study's Makefile may add targets after the include, such as running its
# analysis; `help` is a double-colon rule, so a `help::` rule there appends its
# own lines.

ifeq ($(strip $(ENGINE)),)
$(error set ENGINE to the engine's folder before including study.mk)
endif

ROOT := $(CURDIR)
ENGINE_DIR := $(if $(filter /%,$(ENGINE)),$(ENGINE),$(ROOT)/$(ENGINE))

# Sorted, because make 3.81, which macOS ships, and make 4.3 and later sort a
# wildcard's matches while the versions between do not.
DOCS := $(sort $(patsubst %/paper.yml,%,$(wildcard */paper.yml)))

.PHONY: help docs check lint clean $(DOCS)

help::
	@echo "make docs    build the DOCX and the PDF of every document: $(DOCS)"
	@echo "make <doc>   build the DOCX and the PDF of one of them"
	@echo "make check   run the engine's test suite once"
	@echo "make lint    lint every document's paper.yml"
	@echo "make clean   remove every document's build/"
	@echo "Each document also builds on its own: make -C <doc> help lists its targets."

docs: $(DOCS)

$(DOCS):
	@$(MAKE) --no-print-directory -C $@ docx pdf

# The engine's suite is the same for every document, so it runs once.
check:
	@"$(ENGINE_DIR)/tests/run-tests.sh"

lint:
	@for d in $(DOCS); do $(MAKE) --no-print-directory -C $$d lint || exit 1; done

clean:
	@for d in $(DOCS); do $(MAKE) --no-print-directory -C $$d clean; done
