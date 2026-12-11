DOTFILES_DIR ?= $(HOME)/rolfed_dotfiles
export DOTFILES_DIR

.DEFAULT_GOAL := help
.PHONY: help check

help:
	@echo "Targets:"
	@echo "  check    lint this repo and the dotfiles at DOTFILES_DIR; changes nothing"
	@echo ""
	@echo "DOTFILES_DIR=$(DOTFILES_DIR)"

check:
	@tests/check.sh
