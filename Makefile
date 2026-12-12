DOTFILES_DIR ?= $(HOME)/rolfed_dotfiles
export DOTFILES_DIR

.DEFAULT_GOAL := help
.PHONY: help check test test-vm bootstrap preflight homebrew repo

help:
	@echo "Targets:"
	@echo "  check      lint this repo and the dotfiles at DOTFILES_DIR; changes nothing"
	@echo "  test       run the unit tests under tests/unit with bats; changes nothing"
	@echo "  test-vm    run the bootstrap twice in a fresh Tart VM and assert run 2 changed nothing"
	@echo "  bootstrap  run every phase"
	@echo "  preflight  run one phase: ./bootstrap.sh --only preflight"
	@echo "  homebrew   run one phase: ./bootstrap.sh --only homebrew"
	@echo "  repo       run one phase: ./bootstrap.sh --only repo"
	@echo ""
	@echo "DOTFILES_DIR=$(DOTFILES_DIR)"

check:
	@tests/check.sh

test:
	@command -v bats >/dev/null 2>&1 || { echo "FAILED: bats not found (brew bundle install --file=Brewfile)"; exit 1; }
	@bats tests/unit

test-vm:
	@tests/test-vm.sh

bootstrap:
	@./bootstrap.sh

preflight homebrew repo:
	@./bootstrap.sh --only $@
