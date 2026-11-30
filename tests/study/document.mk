# The Makefile of one document in a study repository, exactly as a document
# carries it. check-study.sh installs it as the Makefile of every folder under
# tests/study/ and builds each with `make -C <document> <target>`.
ENGINE := ../engine
ifeq ($(wildcard $(ENGINE)/document.mk),)
$(error $(ENGINE)/ is empty: the engine is a git submodule. Run: git submodule update --init)
endif
include $(ENGINE)/document.mk
