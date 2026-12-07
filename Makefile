# SPDX-License-Identifier: MIT
SHELL := /bin/bash

.PHONY: help build test lint spec-rfc proof-strict check-drift check-drift-rfc gen-vectors lift-code test-security check-all

override PROJECT_CONFIG := .agents/project.json

# Reject shadow makefiles (GNUmakefile / lowercase makefile) that GNU Make loads ahead of Makefile.
override SHADOW_MAKEFILE_OK := $(shell python3 -c 'import os; bad = [e for e in os.listdir(".") if e.lower() in ("gnumakefile", "makefile") and e != "Makefile"]; print("INVALID:" + ",".join(bad) if bad else "OK")' 2>/dev/null || printf 'INVALID')
ifneq ($(SHADOW_MAKEFILE_OK),OK)
$(error [Makefile] Forbidden shadow makefile detected ($(SHADOW_MAKEFILE_OK)): only exact 'Makefile' is permitted)
endif

# Validate declarative project.json schema strictly via jq before extracting enum tokens.
# Executable '.commands' keys, unknown keys, symlinks, non-strings, and metacharacters are rejected.
override CONFIG_SCHEMA_OK := $(shell \
	if [ -f "$(PROJECT_CONFIG)" ] && [ ! -L "$(PROJECT_CONFIG)" ]; then \
		jq -er ' \
			if (type == "object") \
				and (has("commands") | not) \
				and ((keys - ["project_name", "language", "formal_system", "lifter", "allowed_subsystems"]) | length == 0) \
				and ((has("project_name") | not) or (.project_name | type == "string" and test("^[a-z0-9][a-z0-9_-]*$$"))) \
				and (.language | type == "string" and (. == "unset" or . == "rust" or . == "go" or . == "c" or . == "lean4" or . == "zsh")) \
				and (.formal_system | type == "string" and (. == "lean4" or . == "fstar")) \
				and (.lifter | type == "string" and (. == "none" or . == "aeneas" or . == "alphaproof")) \
				and ((has("allowed_subsystems") | not) or (.allowed_subsystems | type == "array" and length > 0 and all(.[]; type == "string" and test("^[a-z0-9_/-]+$$")))) \
			then "OK" else "INVALID" end \
		' "$(PROJECT_CONFIG)" 2>/dev/null || printf 'INVALID'; \
	else \
		printf 'INVALID'; \
	fi)

ifneq ($(CONFIG_SCHEMA_OK),OK)
$(error [Makefile] Invalid or tampered $(PROJECT_CONFIG): must be a regular JSON file with strict declarative enums (language: unset|rust|go|c|lean4|zsh, formal_system: lean4|fstar, lifter: none|aeneas|alphaproof) and no .commands key)
endif

override LANGUAGE := $(shell jq -er 'if (.language | type == "string" and test("^[a-z0-9]+$$")) then .language else "INVALID" end' "$(PROJECT_CONFIG)" 2>/dev/null || printf 'INVALID')
override FORMAL_SYSTEM := $(shell jq -er 'if (.formal_system | type == "string" and test("^[a-z0-9]+$$")) then .formal_system else "INVALID" end' "$(PROJECT_CONFIG)" 2>/dev/null || printf 'INVALID')
override LIFTER := $(shell jq -er 'if (.lifter | type == "string" and test("^[a-z0-9]+$$")) then .lifter else "INVALID" end' "$(PROJECT_CONFIG)" 2>/dev/null || printf 'INVALID')
unexport LANGUAGE

# Exact single-token allowlist checks (never $(filter ...), which treats '%' as wildcard in GNU Make).
ifeq ($(LANGUAGE),unset)
else ifeq ($(LANGUAGE),rust)
else ifeq ($(LANGUAGE),go)
else ifeq ($(LANGUAGE),c)
else ifeq ($(LANGUAGE),lean4)
else ifeq ($(LANGUAGE),zsh)
else
$(error [Makefile] Unsupported language in $(PROJECT_CONFIG): expected one of unset|rust|go|c|lean4|zsh)
endif

ifeq ($(FORMAL_SYSTEM),lean4)
else ifeq ($(FORMAL_SYSTEM),fstar)
else
$(error [Makefile] Unsupported formal_system in $(PROJECT_CONFIG): expected one of lean4|fstar)
endif

ifeq ($(LIFTER),none)
else ifeq ($(LIFTER),aeneas)
else ifeq ($(LIFTER),alphaproof)
else
$(error [Makefile] Unsupported lifter in $(PROJECT_CONFIG): expected one of none|aeneas|alphaproof)
endif

help:
	@printf '%s\n' \
		"Aliases Forge — Standardized Targets:" \
		"  make build           - Syntax-check zsh/bash implementation and test scripts (static dispatch)" \
		"  make test            - Run conformance vector schema check and zsh test suite" \
		"  make lint            - Verify zero symlinks in src/ and syntax-check zsh/bash files" \
		"  make spec-rfc        - Phase 1 Gate: Check specs/ (sorry placeholders allowed, non-blocking)" \
		"  make proof-strict    - Phase 2 Merge Gate: Verify proofs/ with zero sorry/admit/axiom" \
		"  make check-drift-rfc - Phase 1 Drift Gate: Verify spec hashes (UNSET impl allowed) + vectors" \
		"  make check-drift     - Phase 2 3-Tier Drift Detection (Strict Traceability + Vectors + Lifter)" \
		"  make test-security   - Run adversarial security gate test suite (.agents/scripts/test-security-gates.sh)" \
		"  make check-all       - Run full Phase 2 verification & security suite"

# Static hardcoded build/test/lint dispatch by LANGUAGE (zero dynamic shell eval).
ifeq ($(LANGUAGE),unset)
build:
	@printf '%s\n' "[Makefile] Language is unset. Use bootstrap-project on a gov-* branch to configure rust, go, c, lean4, or zsh."

test:
	@printf '%s\n' "[Makefile] Language is unset. Running conformance vector schema check only."
	@$(MAKE) -f Makefile --no-print-directory gen-vectors

lint:
	@printf '%s\n' "[Makefile] Language is unset. Skipping language linter."
else ifeq ($(LANGUAGE),rust)
build:
	cargo build --workspace

test:
	cargo test --workspace

lint:
	cargo clippy --workspace -- -D warnings
else ifeq ($(LANGUAGE),go)
build:
	go build ./...

test:
	go test -v -race ./...

lint:
	@set -euo pipefail; \
	if command -v golangci-lint >/dev/null 2>&1; then \
		golangci-lint run; \
	else \
		go vet ./...; \
	fi
else ifeq ($(LANGUAGE),c)
build:
	@set -euo pipefail; \
	if [ -f CMakeLists.txt ]; then \
		cmake -B build && cmake --build build; \
	else \
		mkdir -p build && cc -std=c11 -Wall -Wextra -Werror -O2 -c src/*.c; \
	fi

test:
	@set -euo pipefail; \
	if [ -f CMakeLists.txt ]; then \
		ctest --test-dir build --output-on-failure; \
	else \
		mkdir -p build && cc -std=c11 -Wall -Wextra -Werror -O2 tests/*.c -o build/test_runner && ./build/test_runner; \
	fi

lint:
	@set -euo pipefail; \
	if command -v clang-tidy >/dev/null 2>&1; then \
		clang-tidy src/*.c -- -std=c11 -Wall -Wextra -Werror; \
	else \
		cc -std=c11 -Wall -Wextra -Werror -fsyntax-only src/*.c; \
	fi
else ifeq ($(LANGUAGE),lean4)
build:
	lake build

test:
	lake test

lint:
	lake build
else ifeq ($(LANGUAGE),zsh)
build:
	@set -euo pipefail; \
	if [ -n "$${ZSH_BIN:-}" ] && [ -f "$${ZSH_BIN}" ] && [ -x "$${ZSH_BIN}" ]; then \
		zsh_bin="$${ZSH_BIN}"; \
	elif command -v zsh >/dev/null 2>&1; then \
		zsh_bin="$$(command -v zsh)"; \
	else \
		printf '%s\n' "[build] ERROR: zsh executable not found on PATH (or ZSH_BIN)" >&2; \
		exit 1; \
	fi; \
	for d in src tests; do \
		if [ -d "$$d" ]; then \
			while IFS= read -r -d '' zf; do \
				"$$zsh_bin" -n "$$zf"; \
			done < <(find "$$d" -type f -name '*.zsh' -print0); \
		fi; \
	done; \
	if [ -d scripts ]; then \
		while IFS= read -r -d '' sf; do \
			bash -n "$$sf"; \
		done < <(find scripts -type f -name '*.sh' -print0); \
	fi; \
	printf '%s\n' "[build] zsh/bash syntax verification PASSED."

test:
	@$(MAKE) -f Makefile --no-print-directory gen-vectors
	@set -euo pipefail; \
	if [ -n "$${ZSH_BIN:-}" ] && [ -f "$${ZSH_BIN}" ] && [ -x "$${ZSH_BIN}" ]; then \
		zsh_bin="$${ZSH_BIN}"; \
	elif command -v zsh >/dev/null 2>&1; then \
		zsh_bin="$$(command -v zsh)"; \
	else \
		printf '%s\n' "[test] ERROR: zsh executable not found on PATH (or ZSH_BIN)" >&2; \
		exit 1; \
	fi; \
	if [ -L tests/test_unix_aliases.zsh ]; then \
		printf '%s\n' "[test] ERROR: Symlinked test runner tests/test_unix_aliases.zsh is forbidden" >&2; \
		exit 1; \
	fi; \
	if [ -f tests/test_unix_aliases.zsh ]; then \
		"$$zsh_bin" tests/test_unix_aliases.zsh; \
	else \
		printf '%s\n' "[test] Conformance vector schema verified (tests/test_unix_aliases.zsh not yet present)."; \
	fi

lint:
	@set -euo pipefail; \
	if [ -n "$${ZSH_BIN:-}" ] && [ -f "$${ZSH_BIN}" ] && [ -x "$${ZSH_BIN}" ]; then \
		zsh_bin="$${ZSH_BIN}"; \
	elif command -v zsh >/dev/null 2>&1; then \
		zsh_bin="$$(command -v zsh)"; \
	else \
		printf '%s\n' "[lint] ERROR: zsh executable not found on PATH (or ZSH_BIN)" >&2; \
		exit 1; \
	fi; \
	if [ -L src ]; then \
		printf '%s\n' "[lint] ERROR: 'src' must not be a symbolic link" >&2; \
		exit 1; \
	fi; \
	if [ -d src ]; then \
		bad_links="$$(find src -type l -print)"; \
		if [ -n "$$bad_links" ]; then \
			printf '[lint] ERROR: Symbolic links are forbidden inside src/:\n%s\n' "$$bad_links" >&2; \
			exit 1; \
		fi; \
	fi; \
	for d in src tests; do \
		if [ -d "$$d" ]; then \
			while IFS= read -r -d '' zf; do \
				"$$zsh_bin" -n "$$zf"; \
			done < <(find "$$d" -type f -name '*.zsh' -print0); \
		fi; \
	done; \
	if [ -d scripts ]; then \
		while IFS= read -r -d '' sf; do \
			bash -n "$$sf"; \
		done < <(find scripts -type f -name '*.sh' -print0); \
	fi; \
	printf '%s\n' "[lint] Zero symlinks in src/ and zsh/bash syntax lint PASSED."
endif

# Static hardcoded lifter dispatch by LIFTER (zero dynamic shell eval).
ifeq ($(LIFTER),none)
lift-code:
	@printf '%s\n' "[Makefile] Lifter is set to none. Configure aeneas or alphaproof in .agents/project.json when needed."
else ifeq ($(LIFTER),aeneas)
lift-code:
	@set -euo pipefail; \
	mkdir -p proofs/extracted; \
	charon cargo --dest proofs/extracted; \
	aeneas -backend lean proofs/extracted/*.llbc -dest proofs/extracted
else ifeq ($(LIFTER),alphaproof)
lift-code:
	@set -euo pipefail; \
	printf '%s\n' "[Makefile] Verifying AlphaProof Code lifted definitions in proofs/extracted/..."; \
	test -d proofs/extracted; \
	find proofs/extracted -maxdepth 2 -type f -name '*.lean' | grep -q .
endif

spec-rfc:
	@./.agents/scripts/check-proof-axioms.sh rfc

proof-strict:
	@./.agents/scripts/check-proof-axioms.sh strict

gen-vectors:
	@set -euo pipefail; \
	printf '%s\n' "[gen-vectors] Verifying conformance test vectors in tests/vectors/..."; \
	shopt -s nullglob; \
	files=(tests/vectors/*.json); \
	if [ "$${#files[@]}" -eq 0 ]; then \
		printf '%s\n' "[gen-vectors] ERROR: No conformance vector JSON files found in tests/vectors/" >&2; \
		exit 1; \
	fi; \
	for f in "$${files[@]}"; do \
		if [ -L "$$f" ]; then \
			printf '[gen-vectors] ERROR: Symlinked vector file is forbidden: %s\n' "$$f" >&2; \
			exit 1; \
		fi; \
		jq -e '.vectors | type == "array" and length > 0' "$$f" >/dev/null || { \
			printf '[gen-vectors] ERROR: Invalid or empty .vectors array in %s\n' "$$f" >&2; \
			exit 1; \
		}; \
	done

check-drift-rfc:
	@./.agents/scripts/check-traceability.sh --rfc
	@$(MAKE) -f Makefile --no-print-directory gen-vectors

check-drift:
	@./.agents/scripts/check-traceability.sh --strict
	@$(MAKE) -f Makefile --no-print-directory gen-vectors
	@$(MAKE) -f Makefile --no-print-directory lift-code

test-security:
	@set -euo pipefail; \
	if [ -f ./.agents/scripts/test-security-gates.sh ] && [ ! -x ./.agents/scripts/test-security-gates.sh ]; then \
		printf '%s\n' "[test-security] ERROR: ./.agents/scripts/test-security-gates.sh exists but is not executable" >&2; \
		exit 1; \
	fi; \
	[ ! -x ./.agents/scripts/test-security-gates.sh ] || ./.agents/scripts/test-security-gates.sh

check-all: test-security lint build test check-drift proof-strict
	@printf '%s\n' "[check-all] All security, lint, build, test, drift, and strict formal proof gates PASSED."
