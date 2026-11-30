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
	@echo "make check             build the test papers and check them against their manuscripts"
	@echo "make check-regenerate  record the renderings again, then read the diff"
	@echo "make lint              shellcheck, ruff and yamllint"

# Builds every test paper with the driver a real build uses, diffs each against
# its recorded rendering, and checks each built document against its source.
check:
	@"$(ENGINE)/tests/run-tests.sh"

# Record the renderings again after a deliberate change, then read the diff.
check-regenerate:
	@"$(ENGINE)/tests/run-tests.sh" --regenerate

# Scripts are named rather than globbed: the set is fixed, and a glob would
# silently lint nothing if one were renamed.
#
# Every linter is pinned. Unpinned, `uvx ruff` resolves to whatever is newest,
# so the same tree passes on one machine and fails on another as default rule
# sets grow — the answer has to depend on the code alone.
SHELLCHECK := shellcheck-py==0.11.0.1
RUFF := ruff@0.16.2
YAMLLINT := yamllint@1.38.0

lint:
	@uvx --quiet --from "$(SHELLCHECK)" shellcheck --shell=bash \
		"$(ENGINE)/refresh-bib.sh" "$(ENGINE)/run-pipeline.sh" \
		"$(ENGINE)/tests/run-tests.sh" "$(ENGINE)/tests/check-study.sh" \
		"$(ENGINE)/tests/check-live.sh"
	@uvx --quiet "$(RUFF)" check "$(ENGINE)"
	@uvx --quiet "$(RUFF)" format --check "$(ENGINE)"
	@uvx --quiet "$(YAMLLINT)" -c "$(ENGINE)/.yamllint" \
		"$(ENGINE)/pipeline.yml" "$(ENGINE)/crossref.yml" \
		"$(ENGINE)/styles/submission-rules/" "$(ENGINE)/.github/workflows/"
	@echo "[engine] lint clean"
