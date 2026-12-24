# devkit gates itself with the targets it ships: GATES=tree (the default) runs
# the working tree's scripts, GATES=release those of the release devkit.toml
# pins (docs/gating-devkit.md). The tree branch is devkit's own: a
# consumer's Makefile has the shape docs/contract.md shows. `make check` or
# `make check-devkit` on its own defaults to GATES=release, the only mode they
# apply to; a bare `make` counts as its default goal, help, so stays in tree.
PROJECT := devkit
GATES   ?= $(if $(filter-out check check-devkit,$(or $(MAKECMDGOALS),help)),tree,release)
ifeq ($(GATES),release)
DEVKIT := $(shell ./devkitw path)
ifeq ($(DEVKIT),)
$(error devkitw failed; see its message above)
endif
include .devkit/make/common.mk
else ifeq ($(GATES),tree)
# check-devkit needs .devkit to resolve to DEVKIT, which here is the working
# tree, never the pin the hooks' notice asks to fetch and link.
ifneq ($(filter check check-devkit,$(MAKECMDGOALS)),)
$(error make check applies to GATES=release only: run 'make GATES=release check')
endif
DEVKIT := $(CURDIR)
include make/common.mk
else
$(error GATES must be tree or release, not '$(GATES)')
endif

.PHONY: audit check-versions lint-python maven-checksums pin-release release test test-all
# The working tree's script over its own pins, whichever GATES: the report is advisory, so it gates
# nothing a release's copy should, and the pins are this change's.
check: check-versions
# The working tree's hooks.sh, whichever GATES: `make hooks` installs from it,
# so the pinned copy would call those hooks stale, and the check is advisory.
check-hooks: DEVKIT := $(CURDIR)
check-versions: ## report newer releases of the version pins of every parent POM and of check_frontend_deps.py (advisory, needs the network)
	@scripts/check_versions.sh

# The working tree's closures, whichever GATES: their lockfiles are this change's.
audit: ## audit the Node closures devkit pins with npm audit (needs the network)
	@scripts/closure_audit.sh markdown jscpd tests/pnpm-yaml tests/pyright

# The working tree's scripts, whichever GATES.
release: ## sign, check and push the tag of the release on origin's main (docs/releasing.md)
	@scripts/release.sh

pin-release: ## point devkit.toml at the newest release on origin (needs the network)
	@scripts/pin_release.sh

# The working tree's script over the working tree, whichever GATES: the Python is this change's.
lint-repo: lint-python
lint-python: ## check devkit's own Python with a pinned ruff and pyright (needs node and npm; the network once)
	@scripts/lint_python.sh

maven-checksums: ## regenerate java/checksums/checksums.sha256 from a fresh build of the java fixtures (needs the network)
	@scripts/maven_checksums.sh

# Cleared, an outer make's flags, and its VAR=value as an override, cannot reach a fixture's make.
run_tests := env -u MAKEFLAGS -u MFLAGS -u GNUMAKEFLAGS -u MAKELEVEL -u MAKEFILES tests/run.sh

# The java part takes longer than the others together, so the push gate leaves it to CI, whose
# checks main requires. A release's tree, whose version devkit.toml does not pin yet, adds it: the gate
# a tag's push runs (docs/releasing.md) then tests all that ships. So does a version that cannot be read.
test: ## run devkit's tests (tests/run.sh), the push gate's second stage: the java part only for a release
	@version=$$(. scripts/lib/tree.sh && parent_version .); java=; \
	grep -qxF "version = \"v$$version\"" devkit.toml || { java=java; \
	echo "devkit.toml does not pin this tree's version ('$$version'), as for a release: the java part runs too."; }; \
	$(run_tests) shell $$java python floor

test-all: ## run all of devkit's tests, the java part included
	@$(run_tests)
