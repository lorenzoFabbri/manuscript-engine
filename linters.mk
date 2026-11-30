# The linters every Makefile here runs, pinned. Unpinned, `uvx ruff` resolves
# to whatever is newest, so the same tree passes on one machine and fails on
# another as default rule sets grow: the answer has to depend on the code alone.
#
# Included by the engine's own Makefile and by document.mk, so a document and
# any targets its Makefile adds lint with the versions the engine is tested
# against.
SHELLCHECK := shellcheck-py==0.11.0.1
RUFF := ruff@0.16.2
YAMLLINT := yamllint@1.38.0
PYRIGHT := pyright@1.1.414
