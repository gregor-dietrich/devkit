# devkit: uv (Python) targets. Include after common.mk (docs/contract.md).
#
# Profile, set by the project Makefile before the includes, with `:=` and never reading the
# variable's earlier value (`?=`, `+=` and `X := $(X) y` take the environment's). The command
# line and `make -e` count too, except under `make gate` and pre-push, where only the Makefile
# does (docs/contract.md):
#   MODULES         uv workspace member directories as uv.lock records them, space-separated;
#                   empty = a single package at the root
#   COVERAGE_FLOOR  percent (0-100) of combined statement and branch coverage (--cov-branch)
#                   each package's tests must reach; required
# The CPython version comes from .python-version, the uv version (0.13.10 or later) from the uv
# package in uv.lock.
#
# Copy-paste gate: lint and test run jscpd over devkit.toml's [python.duplication] paths, failing
# on a duplicated file pair not accepted there, on an accepted pair no longer duplicated and on
# one whose clones grew past its max-tokens; it needs node and npm.
#
# Anchored-match gate: lint and test fail on every re.match, and re.search anchored at both ends,
# whose pattern holds a $ (it also matches before a trailing newline), in a function devkit.toml's
# [python.anchored-match] does not accept, and on an accepted function with no such call left.
#
# Module selection: ONLY=<member>[,<member>...] limits the ruff passes of lint and test, format
# and the test sessions to those MODULES. install, check, audit and clean always act on the whole
# project, and vulture, the anchored-match gate and jscpd always scan it whole. lint's repository
# gates (lint-repo) and format's format-md, from common.mk, always cover the whole repository.
# Example: make test ONLY=<member-dir>
#
# Environment: JUNIT_DIR, when set, makes `test` write one JUnit XML report per package
# there. `audit` needs the network.

# An inherited COVERAGE_FLOOR never counts (see common.mk's PROJECT_ROOT); a
# command-line value, and `make -e`, still do.
ifeq ($(origin COVERAGE_FLOOR),environment)
COVERAGE_FLOOR :=
endif
# A trailing "# comment" on a profile line leaves trailing blanks in the value.
COVERAGE_FLOOR := $(strip $(COVERAGE_FLOOR))

.PHONY: check check-python install lint lint-code format test audit clean

check: check-python

check-python: ## Verify python3, COVERAGE_FLOOR, .python-version, MODULES, [python.duplication], [python.anchored-match], [tool.vulture] paths, the pinned uv and that .venv matches uv.lock
	@"$(DEVKIT)/scripts/python/check.sh"

install: ## Sync .venv from uv.lock (uv sync --locked), installing the pinned uv first when missing
	@"$(DEVKIT)/scripts/python/install.sh"

lint: lint-code ## Run lint-repo and lint-code (needs node and npm)

lint-code: ## Run ruff check, ruff format --check, vulture, the anchored-match gate and the jscpd copy-paste gate (needs node and npm)
	@"$(DEVKIT)/scripts/python/lint.sh"

format: ## Run format-md, then apply ruff's fixes and format with ruff
	@"$(DEVKIT)/scripts/python/format.sh"

test: ## Check that .venv matches uv.lock, then run each package's pytest suite and hold its statement and branch coverage to COVERAGE_FLOOR, then run lint's checks but lint-repo (needs node and npm)
	@"$(DEVKIT)/scripts/python/test.sh"

audit: ## Check that .venv matches uv.lock and uv.lock's certifi meets devkit's minimum, then run pip-audit on the runtime dependencies uv.lock pins (needs the network)
	@"$(DEVKIT)/scripts/python/audit.sh"

clean: ## Remove Python caches, coverage data, and build output that git ignores
	@"$(DEVKIT)/scripts/python/clean.sh"
