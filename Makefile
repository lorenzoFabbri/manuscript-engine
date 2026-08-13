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

# Named rather than globbed: the set of scripts is fixed, and a glob would
# silently lint nothing if one were renamed.
lint:
	@uvx --quiet --from shellcheck-py shellcheck --shell=bash \
		"$(ENGINE)/refresh-bib.sh" "$(ENGINE)/run-pipeline.sh" \
		"$(ENGINE)/tests/run-tests.sh"
	@uvx --quiet ruff check "$(ENGINE)"
	@uvx --quiet ruff format --check "$(ENGINE)"
	@uvx --quiet yamllint -c "$(ENGINE)/.yamllint" \
		"$(ENGINE)/pipeline.yml" "$(ENGINE)/crossref.yml" \
		"$(ENGINE)/styles/submission-rules/" "$(ENGINE)/.github/workflows/"
	@echo "[engine] lint clean"
