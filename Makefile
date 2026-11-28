# artefact-bar: the front door. `make help` lists the targets.
# One gate: `make check` is what an agent runs before calling anything done, what the
# pre-push hook runs, and what CI runs unchanged. It is fast and offline.
# Slow tiers have their own targets and stay out of `check`.

.DEFAULT_GOAL := help
SWIFT_FILES := Package.swift Sources Tests

.PHONY: help setup dev app snapshot media install uninstall fmt lint type test test-some test-integration coverage coverage-update guard check

help: ## List the targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-z][a-z-]*:.*## / {printf "  make %-17s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

setup: ## Check the Swift toolchain, fetch pinned hook tools, install git hooks (once, after cloning)
	scripts/setup.sh

dev: ## Build the app bundle and run it in the menu bar (Ctrl-C to stop)
	scripts/build-app.sh
	build/ArtefactBar.app/Contents/MacOS/ArtefactBar

app: ## Build build/ArtefactBar.app (release, ad hoc signed)
	scripts/build-app.sh

snapshot: ## Render the panel from invented data to build/snapshot/light.png and dark.png
	swift run --quiet ArtefactBar --snapshot build/snapshot

media: ## Render the README gifs and still to docs/media/, mp4s to build/media/ (needs ffmpeg and gifski from Homebrew)
	scripts/make-media.sh

install: ## Install to ~/Applications, start at login, schedule the sync (see scripts/install.sh)
	scripts/install.sh

uninstall: ## Remove the app and the schedule; keeps your manifest and config
	scripts/uninstall.sh

fmt: ## Format all Swift sources in place
	swift format --in-place --recursive --parallel $(SWIFT_FILES)

lint: ## Lint and check formatting; every finding fails
	swift format lint --strict --recursive --parallel $(SWIFT_FILES)

type: ## Compile everything, tests included, with warnings as errors
	scripts/swift-test.sh build

test: ## Tiers (a) and (b): unit tests, fakes only, no network
	scripts/swift-test.sh --skip IntegrationTests

test-some: ## Run tests matching T, e.g. make test-some T=CommitMessage
	scripts/swift-test.sh --filter '$(T)'

test-integration: ## Tier (c): the real claude CLI (suggester eval, session isolation); needs a signed-in Claude Code, uses a few short sessions
	swift build --product artefact-bar-sync
	ARTEFACT_BAR_INTEGRATION=1 scripts/swift-test.sh --filter IntegrationTests

coverage: ## Fail if product line coverage is below coverage-floor.txt
	scripts/coverage.sh

coverage-update: ## Raise coverage-floor.txt to the current figure (never lowers it)
	scripts/coverage.sh update

guard: ## Links resolve, nothing reaches outside the repo, no home paths or deny-listed terms
	swift run --quiet repo-guard

check: lint type test coverage guard ## The fast gate: lint, types, tests, coverage, repo guard
	@echo "check: all gates passed"
