# SPDX-License-Identifier: MIT
SHELL := /bin/bash

.PHONY: help build test lint spec-rfc proof-strict check-drift check-drift-rfc gen-vectors lift-code test-security check-all install uninstall verify-install verify-bisect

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
		"zsh-alias-bij Forge — Standardized Targets:" \
		"  make build           - Syntax-check zsh/bash implementation and test scripts (static dispatch)" \
		"  make test            - Run conformance vector schema check and zsh test suite" \
		"  make lint            - Verify zero symlinks in src/ and syntax-check zsh/bash files" \
		"  make install         - Idempotently link zsh-alias-bij into Oh My Zsh and update .zshrc" \
		"  make uninstall       - Safely unlink verified zsh-alias-bij symlink and clean .zshrc" \
		"  make verify-install  - Read-only live verification of OMZ symlink, .zshrc, 0-byte load, 7+19 aliases, and pipelines" \
		"  make verify-bisect   - Read-only per-commit git archive bisect replay running make lint + test across history" \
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
	if [ -L tests/test_zsh_alias_bij.zsh ]; then \
		printf '%s\n' "[test] ERROR: Symlinked test runner tests/test_zsh_alias_bij.zsh is forbidden" >&2; \
		exit 1; \
	elif [ -f tests/test_zsh_alias_bij.zsh ]; then \
		"$$zsh_bin" tests/test_zsh_alias_bij.zsh; \
	elif [ -L tests/test_zsh_alphabij.zsh ]; then \
		printf '%s\n' "[test] ERROR: Symlinked test runner tests/test_zsh_alphabij.zsh is forbidden" >&2; \
		exit 1; \
	elif [ -f tests/test_zsh_alphabij.zsh ]; then \
		"$$zsh_bin" tests/test_zsh_alphabij.zsh; \
	else \
		printf '%s\n' "[test] Conformance vector schema verified (tests/test_zsh_alias_bij.zsh not yet present)."; \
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

install:
	@set -euo pipefail; \
	if [ -L scripts/install.sh ] || [ ! -f scripts/install.sh ]; then \
		printf '%s\n' "[install] ERROR: scripts/install.sh must exist and be a regular non-symlink file" >&2; \
		exit 1; \
	fi; \
	bash scripts/install.sh

uninstall:
	@set -euo pipefail; \
	if [ -L scripts/uninstall.sh ] || [ ! -f scripts/uninstall.sh ]; then \
		printf '%s\n' "[uninstall] ERROR: scripts/uninstall.sh must exist and be a regular non-symlink file" >&2; \
		exit 1; \
	fi; \
	bash scripts/uninstall.sh

verify-install:
	@set -euo pipefail; \
	if [ -n "$${ZSH_BIN:-}" ] && [ -f "$${ZSH_BIN}" ] && [ -x "$${ZSH_BIN}" ]; then \
		zsh_bin="$${ZSH_BIN}"; \
	elif command -v zsh >/dev/null 2>&1; then \
		zsh_bin="$$(command -v zsh)"; \
	else \
		printf '%s\n' "[verify-install] ERROR: zsh executable not found on PATH (or ZSH_BIN)" >&2; \
		exit 1; \
	fi; \
	omz_dir="$${ZSH:-$${HOME}/.oh-my-zsh}"; \
	custom_dir="$${ZSH_CUSTOM:-$${omz_dir}/custom}"; \
	zshrc_file="$${ZDOTDIR:-$${HOME}}/.zshrc"; \
	omz_clip="$${omz_dir}/lib/clipboard.zsh"; \
	target_link="$${custom_dir}/plugins/zsh-alias-bij"; \
	expected_src="$(CURDIR)/src/plugins/zsh-alias-bij"; \
	installed_entry="$${target_link}/zsh-alias-bij.plugin.zsh"; \
	if [ ! -L "$$target_link" ]; then \
		printf '[verify-install] ERROR: %s is missing or not a symbolic link\n' "$$target_link" >&2; \
		exit 1; \
	fi; \
	if ! python3 -c 'import os, sys; sys.exit(0 if os.path.realpath(sys.argv[1]) == os.path.realpath(sys.argv[2]) else 1)' "$$target_link" "$$expected_src"; then \
		printf '[verify-install] ERROR: Symlink %s canonical target does not match %s\n' "$$target_link" "$$expected_src" >&2; \
		exit 1; \
	fi; \
	if [ ! -f "$$installed_entry" ] || [ -L "$$installed_entry" ]; then \
		printf '[verify-install] ERROR: Installed plugin entry %s is missing or a symbolic link\n' "$$installed_entry" >&2; \
		exit 1; \
	fi; \
	printf '  [PASS] Verified canonical plugin symlink: %s -> %s\n' "$$target_link" "$$expected_src"; \
	if [ ! -f "$$zshrc_file" ]; then \
		printf '[verify-install] ERROR: Missing .zshrc file: %s\n' "$$zshrc_file" >&2; \
		exit 1; \
	fi; \
	rc_check=0; \
	python3 -c 'import re, sys; c = chr(35); clean = "\n".join(l.split(c, 1)[0] for l in open(sys.argv[1], encoding="utf-8").read().splitlines()); blocks = re.findall(r"^[ \t]*plugins\+?=\(([^)]*)\)", clean, flags=re.MULTILINE); hits = [t for b in blocks for t in re.findall(r"[^\s()]+", b)].count("zsh-alias-bij"); sys.exit(0 if hits == 1 else (2 if hits > 1 else 1))' "$$zshrc_file" || rc_check=$$?; \
	if [ "$$rc_check" -ne 0 ]; then \
		printf '[verify-install] ERROR: Expected zsh-alias-bij once in active plugins=(...) of %s (status=%d)\n' "$$zshrc_file" "$$rc_check" >&2; \
		exit 1; \
	fi; \
	printf '  [PASS] Verified zsh-alias-bij registered once in active plugins=(...) of %s\n' "$$zshrc_file"; \
	vtmp="$$(mktemp -d "$${TMPDIR:-/tmp}/zsh-alias-bij-verify-install.XXXXXX")"; \
	trap 'rm -rf -- "$$vtmp"' EXIT; \
	"$$zsh_bin" -fc 'if [[ -f "$$1" ]]; then source "$$1"; fi; source "$$2"' zsh_p10k "$$omz_clip" "$$installed_entry" >"$$vtmp/load.out" 2>"$$vtmp/load.err"; \
	if [ -s "$$vtmp/load.out" ] || [ -s "$$vtmp/load.err" ]; then \
		printf '%s\n' "[verify-install] ERROR: Sourcing OMZ lib/clipboard.zsh + installed plugin emitted non-zero stdout/stderr bytes" >&2; \
		exit 1; \
	fi; \
	printf '%s\n' "  [PASS] Clean zsh load (OMZ lib/clipboard.zsh + installed plugin) emitted 0 stdout/stderr bytes"; \
	printf '%s\n' \
		'emulate -L zsh' \
		'setopt err_exit nounset pipe_fail aliases' \
		'zmodload zsh/parameter 2>/dev/null || true' \
		'typeset omz_clip="$$1"' \
		'typeset plugin_entry="$$2"' \
		'typeset work_tmp="$$3"' \
		'typeset -a exp_cmd=(B D F O Q R Z)' \
		'typeset -a exp_glob=(A C E G H I J K L M N P S T U V W X Y)' \
		'typeset -a all_az=(A B C D E F G H I J K L M N O P Q R S T U V W X Y Z)' \
		'if [[ -f "$${omz_clip}" ]]; then source "$${omz_clip}"; fi' \
		'source "$${plugin_entry}"' \
		'typeset -i cmd_az=0 glob_az=0 overlap=0' \
		'typeset k' \
		'for k in "$${all_az[@]}"; do' \
		'  if [[ -n "$${aliases[$$k]+x}" ]]; then cmd_az=$$(( cmd_az + 1 )); fi' \
		'  if [[ -n "$${galiases[$$k]+x}" ]]; then glob_az=$$(( glob_az + 1 )); fi' \
		'  if [[ -n "$${aliases[$$k]+x}" && -n "$${galiases[$$k]+x}" ]]; then overlap=$$(( overlap + 1 )); fi' \
		'done' \
		'for k in "$${(@k)aliases}"; do' \
		'  if [[ -n "$${galiases[$$k]+x}" ]]; then overlap=$$(( overlap + 1 )); fi' \
		'done' \
		'if [[ $${cmd_az} -ne 7 || $${glob_az} -ne 19 || $${overlap} -ne 0 ]]; then' \
		'  print -u2 -- "[verify-install] ERROR: Expected 7 aliases + 19 galiases (0 overlap); got cmd=$${cmd_az} glob=$${glob_az} overlap=$${overlap}"' \
		'  exit 1' \
		'fi' \
		'for k in "$${exp_cmd[@]}"; do' \
		'  if [[ -z "$${aliases[$$k]+x}" || -n "$${galiases[$$k]+x}" ]]; then print -u2 -- "[verify-install] ERROR: Command alias $${k} invalid"; exit 1; fi' \
		'done' \
		'for k in "$${exp_glob[@]}"; do' \
		'  if [[ -z "$${galiases[$$k]+x}" || -n "$${aliases[$$k]+x}" ]]; then print -u2 -- "[verify-install] ERROR: Global alias $${k} invalid"; exit 1; fi' \
		'done' \
		'typeset out_suw out_h out_j out_p out_q out_i out_y out_m' \
		'out_suw="$$(LC_ALL=C printf '\''b\na\nb\nc\na\n'\'' S U W)"' \
		'if [[ "$${out_suw//[[:space:]]/}" != "3" ]]; then print -u2 -- "[verify-install] ERROR: S/U/W smoke check failed: $${out_suw}"; exit 1; fi' \
		'out_h="$$(LC_ALL=C printf '\''line1\nline2\nline3\n'\'' H -n 2)"' \
		'if [[ "$${out_h}" != $$'\''line1\nline2'\'' ]]; then print -u2 -- "[verify-install] ERROR: H smoke check failed: $${out_h}"; exit 1; fi' \
		'out_j="$$(LC_ALL=C printf '\''{"k":"v","n":26}\n'\'' J -r '\''.k + ":" + (.n|tostring)'\'')"' \
		'if [[ "$${out_j}" != "v:26" ]]; then print -u2 -- "[verify-install] ERROR: J smoke check failed: $${out_j}"; exit 1; fi' \
		'export PARALLEL_HOME="$${work_tmp}/parallel-home"' \
		'mkdir -p -- "$${PARALLEL_HOME}"' \
		'out_p="$$(LC_ALL=C printf '\''x\ny\n'\'' P --will-cite -k echo p:{})"' \
		'if [[ "$${out_p}" != $$'\''p:x\np:y'\'' ]]; then print -u2 -- "[verify-install] ERROR: P smoke check failed: $${out_p}"; exit 1; fi' \
		'out_q="$$(Q true)"' \
		'if [[ -n "$${out_q}" ]]; then print -u2 -- "[verify-install] ERROR: Q smoke check failed: $${out_q}"; exit 1; fi' \
		'out_i="$$(LC_ALL=C printf '\''hello\n'\'' I tr a-z A-Z)"' \
		'if [[ "$${out_i}" != "HELLO" ]]; then print -u2 -- "[verify-install] ERROR: I smoke check failed: $${out_i}"; exit 1; fi' \
		'out_y="$$(LC_ALL=C printf '\''tool: yq\ncount: 26\n'\'' Y -r '\''.tool + ":" + (.count|tostring)'\'')"' \
		'if [[ "$${out_y}" != "yq:26" ]]; then print -u2 -- "[verify-install] ERROR: Y smoke check failed: $${out_y}"; exit 1; fi' \
		'out_m="$$(LC_ALL=C printf '\''k,v\na,1\nb,2\n'\'' M --icsv --ojson cat J -r '\''.[] | .k + "=" + (.v|tostring)'\'')"' \
		'if [[ "$${out_m}" != $$'\''a=1\nb=2'\'' ]]; then print -u2 -- "[verify-install] ERROR: M smoke check failed: $${out_m}"; exit 1; fi' \
		> "$$vtmp/verify.zsh"; \
	"$$zsh_bin" -n "$$vtmp/verify.zsh"; \
	"$$zsh_bin" -f "$$vtmp/verify.zsh" "$$omz_clip" "$$installed_entry" "$$vtmp"; \
	printf '%s\n' "  [PASS] Verified exact 7 aliases + 19 galiases = 26 disjoint A-Z aliases" \
		"  [PASS] Verified live pipeline smoke checks (S, U, W, H, J, P, Q, I, Y, M)" \
		"[verify-install] Live Oh My Zsh installation verification PASSED."

verify-bisect:
	@set -euo pipefail; \
	if [ -n "$${ZSH_BIN:-}" ] && [ -f "$${ZSH_BIN}" ] && [ -x "$${ZSH_BIN}" ]; then \
		zsh_bin="$${ZSH_BIN}"; \
	elif command -v zsh >/dev/null 2>&1; then \
		zsh_bin="$$(command -v zsh)"; \
	else \
		printf '%s\n' "[verify-bisect] ERROR: zsh executable not found on PATH (or ZSH_BIN)" >&2; \
		exit 1; \
	fi; \
	git rev-parse --is-inside-work-tree >/dev/null 2>&1 || { \
		printf '%s\n' "[verify-bisect] ERROR: Must be run inside a git repository" >&2; \
		exit 1; \
	}; \
	bisect_root="$$(mktemp -d "$${TMPDIR:-/tmp}/zsh-alias-bij-bisect.XXXXXX")"; \
	trap 'rm -rf -- "$$bisect_root"' EXIT; \
	total=0; \
	passed=0; \
	failed=0; \
	printf '%s\n' "[verify-bisect] Replaying full linear commit history via git archive..."; \
	while IFS= read -r sha; do \
		[ -z "$$sha" ] && continue; \
		total=$$((total + 1)); \
		cdir="$$bisect_root/c-$$total"; \
		mkdir -p -- "$$cdir"; \
		subj="$$(git show -s --format='%h %s' "$$sha")"; \
		if ! git archive "$$sha" | tar -x -C "$$cdir"; then \
			printf '  [FAIL] %s (git archive extraction failed)\n' "$$subj" >&2; \
			failed=$$((failed + 1)); \
			rm -rf -- "$$cdir"; \
			continue; \
		fi; \
		if [ -f "$$cdir/Makefile" ] && [ ! -L "$$cdir/Makefile" ]; then \
			if $(MAKE) -C "$$cdir" -f Makefile --no-print-directory lint >/dev/null 2>&1 \
				&& $(MAKE) -C "$$cdir" -f Makefile --no-print-directory test >/dev/null 2>&1; then \
				printf '  [PASS] %s (make lint + test)\n' "$$subj"; \
				passed=$$((passed + 1)); \
			else \
				printf '  [FAIL] %s (make lint + test)\n' "$$subj" >&2; \
				failed=$$((failed + 1)); \
			fi; \
		else \
			ok=1; \
			while IFS= read -r -d '' zf; do \
				if ! "$$zsh_bin" -n "$$zf" >/dev/null 2>&1; then ok=0; fi; \
			done < <(find "$$cdir" -type f -name '*.zsh' -print0); \
			while IFS= read -r -d '' sf; do \
				if ! bash -n "$$sf" >/dev/null 2>&1; then ok=0; fi; \
			done < <(find "$$cdir" -type f -name '*.sh' -print0); \
			if [ "$$ok" -eq 1 ]; then \
				printf '  [PASS] %s (pre-Makefile syntax check)\n' "$$subj"; \
				passed=$$((passed + 1)); \
			else \
				printf '  [FAIL] %s (pre-Makefile syntax check)\n' "$$subj" >&2; \
				failed=$$((failed + 1)); \
			fi; \
		fi; \
		rm -rf -- "$$cdir"; \
	done < <(git rev-list --reverse HEAD --); \
	if [ "$$total" -eq 0 ]; then \
		printf '%s\n' "[verify-bisect] ERROR: No commits found on HEAD" >&2; \
		exit 1; \
	fi; \
	printf '[verify-bisect] %d/%d passed, %d failed\n' "$$passed" "$$total" "$$failed"; \
	if [ "$$failed" -ne 0 ] || [ "$$passed" -ne "$$total" ]; then \
		exit 1; \
	fi
