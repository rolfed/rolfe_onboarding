DOTFILES_DIR ?= $(HOME)/rolfed_dotfiles
export DOTFILES_DIR

.DEFAULT_GOAL := help
.PHONY: help check bootstrap preflight homebrew

help:
	@echo "Targets:"
	@echo "  check      lint this repo and the dotfiles at DOTFILES_DIR; changes nothing"
	@echo "  bootstrap  run every phase"
	@echo "  preflight  run one phase: ./bootstrap.sh --only preflight"
	@echo "  homebrew   run one phase: ./bootstrap.sh --only homebrew"
	@echo ""
	@echo "DOTFILES_DIR=$(DOTFILES_DIR)"

check:
	@tests/check.sh

bootstrap:
	@./bootstrap.sh

preflight homebrew:
	@./bootstrap.sh --only $@
