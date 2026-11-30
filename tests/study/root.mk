# The Makefile at the root of a study repository, exactly as a study carries
# it. check-study.sh installs it as the study's Makefile and builds every
# document from the root with `make docs`.
ENGINE := engine
ifeq ($(wildcard $(ENGINE)/study.mk),)
$(error $(ENGINE)/ is empty: the engine is a git submodule. Run: git submodule update --init)
endif
include $(ENGINE)/study.mk
