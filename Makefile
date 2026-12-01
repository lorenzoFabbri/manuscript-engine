# Check and lint the engine. Run `make help` for the list.
#
# A paper never uses this file. It has its own Makefile and reaches the engine
# through the submodule; this one exists so the engine can be tested on its own.

# CURDIR rather than $(abspath $(MAKEFILE_LIST)): make's path functions split
# their argument on whitespace, so a clone kept under "My Repos/" would
# otherwise resolve to nothing.
ENGINE := $(CURDIR)

.PHONY: help check check-regenerate lint

help:
	@echo "make check             run the engine's test suite, described in tests/README.md"
	@echo "make check-regenerate  record the renderings again, then read the diff"
	@echo "make lint              shellcheck, ruff, pyright and yamllint"

# Runs the suite tests/README.md describes.
check:
	@"$(ENGINE)/tests/run-tests.sh"

# Record the renderings again after a deliberate change, then read the diff.
check-regenerate:
	@"$(ENGINE)/tests/run-tests.sh" --regenerate

# Relative, since make splits an include on whitespace and the working
# directory is the engine's whenever this file is read.
include linters.mk

# Scripts are named rather than globbed: the set is fixed, and a glob would
# silently lint nothing if one were renamed.
lint:
	@uvx --quiet --from "$(SHELLCHECK)" shellcheck --shell=bash \
		"$(ENGINE)/refresh-bib.sh" "$(ENGINE)/run-pipeline.sh" \
		"$(ENGINE)/tests/run-tests.sh" "$(ENGINE)/tests/check-study.sh" \
		"$(ENGINE)/tests/check-live.sh" "$(ENGINE)/tests/check-driver.sh" \
		"$(ENGINE)/tests/check-pandoc-version.sh" "$(ENGINE)/tests/check-make.sh" \
		"$(ENGINE)/tests/check-authors.sh"
	@uvx --quiet "$(RUFF)" check "$(ENGINE)"
	@uvx --quiet "$(RUFF)" format --check "$(ENGINE)"
	@uvx --quiet "$(PYRIGHT)" "$(ENGINE)/rename_for_submission.py" \
		"$(ENGINE)/reference_layout.py" "$(ENGINE)/tests/"
	@uvx --quiet "$(YAMLLINT)" -c "$(ENGINE)/.yamllint" \
		"$(ENGINE)/pipeline.yml" "$(ENGINE)/crossref.yml" \
		"$(ENGINE)/styles/submission-rules/" "$(ENGINE)/.github/workflows/"
	@echo "[engine] lint clean"
