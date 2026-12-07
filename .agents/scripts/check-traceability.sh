#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Tier 1 Code-to-Spec Drift & Traceability Validator — Stateless (zero `cd`)
# Security invariants enforced:
# - Hard-fails if `specs/traceability.json` is missing, malformed, or has 0 mappings
#   (eliminating the macOS BSD `seq 0 -1` empty-manifest bypass).
# - Rejects path traversal (`..`), absolute paths (`/`, `~`), NUL bytes, wrong
#   APFS path casing (`os.listdir` exact-case verification), and ALL symlinks
#   in tracked paths, `specs/`, and `src/`.
# - Requires valid 64-hex SHA-256 `spec_sha256` on all mappings (never `UNSET`),
#   and requires `impl_sha256` whenever `impl_file != "UNSET"`.
# - Verifies every `specs/**/*.lean` (and `.fst`/`.fsti`) file on disk is registered
#   in `specs/traceability.json` (blocking unregistered shadow specs).
# - Supports `--strict` (or `strict`): requires valid `rfc_doc` (`docs/specs/`),
#   `vector_file` (`tests/vectors/`), and `proof_file` (`proofs/`), and rejects
#   `UNSET` `impl_file` / `impl_sha256` whenever `src/` contains source files.
set -euo pipefail

STRICT_MODE=0
if [ "$#" -gt 1 ]; then
  echo "[check-traceability] ERROR: Too many arguments. Usage: $0 [--strict]" >&2
  exit 1
fi
if [ "$#" -eq 1 ]; then
  case "$1" in
    --strict|strict) STRICT_MODE=1 ;;
    --rfc|rfc)       STRICT_MODE=0 ;;
    *)
      echo "[check-traceability] ERROR: Unknown flag '$1'. Usage: $0 [--strict]" >&2
      exit 1
      ;;
  esac
fi

python3 - "${BASH_SOURCE[0]}" "$STRICT_MODE" <<'PY'
import hashlib
import json
import os
import re
import stat
import sys

script_path = sys.argv[1]
strict_mode = sys.argv[2] == "1"

project_root = os.path.realpath(
    os.path.join(os.path.dirname(os.path.realpath(script_path)), "..", "..")
)
manifest_path = os.path.join(project_root, "specs", "traceability.json")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


def fail(msg: str) -> None:
    sys.stderr.write(f"[check-traceability] ERROR: {msg}\n")
    sys.exit(1)


if os.path.islink(manifest_path) or not os.path.isfile(manifest_path):
    fail(f"Missing or symlinked manifest: {manifest_path}")

if not os.path.realpath(manifest_path).startswith(project_root + "/"):
    fail("specs/traceability.json resolves outside project root.")

try:
    with open(manifest_path, "rb") as f:
        raw = f.read()
    manifest = json.loads(raw.decode("utf-8", errors="strict"))
except Exception as exc:
    fail(f"Malformed JSON in {manifest_path}: {exc}")

if not isinstance(manifest, dict):
    fail("specs/traceability.json root must be a JSON object.")

mappings = manifest.get("mappings")
if not isinstance(mappings, list):
    fail("specs/traceability.json '.mappings' must be a JSON array.")

count = len(mappings)
if count == 0:
    fail("specs/traceability.json contains 0 mappings (empty traceability manifest is prohibited).")

print(f"[check-traceability] Auditing {count} code-to-spec traceability mappings (strict={strict_mode})...")


def validate_contained_file(
    rel_path: str,
    field_name: str,
    mapping_id: str,
    required_prefix: str | None = None,
) -> tuple[str, list[str]]:
    if not isinstance(rel_path, str) or not rel_path.strip():
        return "", [f"FAIL ({mapping_id}): '{field_name}' must be a non-empty relative path string."]
    if "\x00" in rel_path or "\n" in rel_path or "\r" in rel_path or "\\" in rel_path:
        return "", [f"FAIL ({mapping_id}): '{field_name}' ('{rel_path}') contains illegal characters."]
    if rel_path.startswith(("/", "~")) or os.path.isabs(rel_path):
        return "", [f"FAIL ({mapping_id}): '{field_name}' ('{rel_path}') must be relative (leading '/' or '~' rejected)."]

    parts = rel_path.split("/")
    if any(p in ("", ".", "..") for p in parts):
        return "", [f"FAIL ({mapping_id}): Path traversal or redundant segment rejected in '{field_name}': '{rel_path}'."]

    if required_prefix and not rel_path.startswith(required_prefix):
        return "", [
            f"FAIL ({mapping_id}): '{field_name}' ('{rel_path}') must reside under '{required_prefix}'."
        ]

    # Walk path components from project_root checking exact case (`os.listdir`), symlinks, and containment
    cur = project_root
    for part in parts:
        try:
            parent_entries = os.listdir(cur)
        except FileNotFoundError:
            return "", [f"FAIL ({mapping_id}): Tracked {field_name} '{rel_path}' does not exist."]
        except Exception as exc:
            return "", [f"FAIL ({mapping_id}): Cannot read directory '{cur}' for '{rel_path}': {exc}"]

        if part not in parent_entries:
            lower_matches = [e for e in parent_entries if e.lower() == part.lower()]
            if lower_matches:
                return "", [
                    f"FAIL ({mapping_id}): Case mismatch in '{field_name}' ('{rel_path}'): "
                    f"segment '{part}' does not match on-disk '{lower_matches[0]}'."
                ]
            return "", [f"FAIL ({mapping_id}): Tracked {field_name} '{rel_path}' does not exist."]

        cur = os.path.join(cur, part)
        if os.path.islink(cur):
            rp = os.path.realpath(cur)
            if not rp.startswith(project_root + "/"):
                return "", [
                    f"FAIL ({mapping_id}): Symlink escape detected in '{field_name}' ('{rel_path}' -> '{rp}')."
                ]
            return "", [
                f"FAIL ({mapping_id}): Symbolic links are prohibited in tracked traceability path '{field_name}' ('{rel_path}')."
            ]

    real_full = os.path.realpath(cur)
    if not real_full.startswith(project_root + "/"):
        return "", [f"FAIL ({mapping_id}): '{field_name}' ('{rel_path}') resolves outside project root."]

    try:
        st = os.lstat(real_full)
    except FileNotFoundError:
        return "", [f"FAIL ({mapping_id}): Tracked {field_name} '{rel_path}' does not exist."]
    except Exception as exc:
        return "", [f"FAIL ({mapping_id}): Cannot stat {field_name} '{rel_path}': {exc}"]

    if not stat.S_ISREG(st.st_mode):
        return "", [f"FAIL ({mapping_id}): '{field_name}' ('{rel_path}') is not a regular file."]

    return real_full, []


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


# Discover any source files under src/ and reject ALL symlinks inside src/
src_dir = os.path.join(project_root, "src")
src_source_files: list[str] = []
if os.path.lexists(src_dir):
    if os.path.islink(src_dir) or not os.path.realpath(src_dir).startswith(project_root + "/"):
        fail("'src/' directory must not be a symbolic link.")
    if os.path.isdir(src_dir):
        for dp, dnames, fnames in os.walk(src_dir, followlinks=False):
            for dn in dnames:
                dlp = os.path.join(dp, dn)
                if os.path.islink(dlp):
                    fail(f"Symbolic link directory is prohibited inside 'src/': {os.path.relpath(dlp, project_root)}")
            for fn in fnames:
                flp = os.path.join(dp, fn)
                if os.path.islink(flp):
                    fail(f"Symbolic link file is prohibited inside 'src/': {os.path.relpath(flp, project_root)}")
                if fn in (".DS_Store", ".gitkeep"):
                    continue
                src_source_files.append(os.path.relpath(flp, project_root))

errors: list[str] = []
seen_ids: set[str] = set()
registered_specs: set[str] = set()

for idx, entry in enumerate(mappings):
    if not isinstance(entry, dict):
        errors.append(f"FAIL (index {idx}): Mapping entry must be a JSON object.")
        continue

    mid = entry.get("id")
    if not isinstance(mid, str) or not mid.strip():
        errors.append(f"FAIL (index {idx}): Missing or invalid mapping 'id'.")
        continue
    if mid in seen_ids:
        errors.append(f"FAIL ({mid}): Duplicate mapping id '{mid}'.")
    seen_ids.add(mid)

    spec_rel = entry.get("spec_file")
    spec_hash = entry.get("spec_sha256")
    impl_rel = entry.get("impl_file")
    impl_hash = entry.get("impl_sha256")

    if spec_rel == "UNSET":
        errors.append(f"FAIL ({mid}): 'spec_file' must never be 'UNSET'.")
    else:
        spec_full, p_errs = validate_contained_file(spec_rel, "spec_file", mid, required_prefix="specs/")
        if p_errs:
            errors.extend(p_errs)
        else:
            registered_specs.add(spec_rel)
            if not isinstance(spec_hash, str) or spec_hash == "UNSET" or not SHA256_RE.fullmatch(spec_hash.lower()):
                errors.append(
                    f"FAIL ({mid}): 'spec_sha256' must be a valid 64-char lowercase hex SHA-256 digest (got '{spec_hash}')."
                )
            else:
                actual_spec_hash = sha256_file(spec_full)
                if actual_spec_hash != spec_hash.lower():
                    errors.append(
                        f"DRIFT DETECTED ({mid}): '{spec_rel}' changed (expected {spec_hash}, got {actual_spec_hash}). "
                        "Re-verify proofs/vectors and update specs/traceability.json."
                    )

    for aux_field, req_pref in (
        ("proof_file", "proofs/"),
        ("vector_file", "tests/vectors/"),
        ("rfc_doc", "docs/specs/"),
    ):
        if aux_field not in entry or entry[aux_field] == "UNSET":
            if strict_mode:
                errors.append(
                    f"FAIL ({mid}): '{aux_field}' must be set to a valid file under '{req_pref}' in --strict mode."
                )
        else:
            _, aux_errs = validate_contained_file(entry[aux_field], aux_field, mid, required_prefix=req_pref)
            errors.extend(aux_errs)

    if not isinstance(impl_rel, str) or not impl_rel.strip():
        errors.append(f"FAIL ({mid}): 'impl_file' must be 'UNSET' or a valid relative path under 'src/'.")
        continue
    if not isinstance(impl_hash, str) or not impl_hash.strip():
        errors.append(f"FAIL ({mid}): 'impl_sha256' must be 'UNSET' or a valid 64-char SHA-256 digest.")
        continue

    if impl_rel == "UNSET":
        if impl_hash != "UNSET":
            errors.append(f"FAIL ({mid}): 'impl_file' is UNSET but 'impl_sha256' is '{impl_hash}'.")
        if strict_mode and src_source_files:
            errors.append(
                f"FAIL ({mid}): Strict traceability check rejected 'UNSET' impl_file/impl_sha256 because 'src/' "
                f"contains source files ({', '.join(sorted(src_source_files)[:3])})."
            )
    else:
        impl_full, i_errs = validate_contained_file(impl_rel, "impl_file", mid, required_prefix="src/")
        if i_errs:
            errors.extend(i_errs)
        elif impl_hash == "UNSET" or not SHA256_RE.fullmatch(impl_hash.lower()):
            errors.append(
                f"FAIL ({mid}): 'impl_sha256' cannot be '{impl_hash}' when 'impl_file' ('{impl_rel}') is set."
            )
        else:
            actual_impl_hash = sha256_file(impl_full)
            if actual_impl_hash != impl_hash.lower():
                errors.append(
                    f"DRIFT DETECTED ({mid}): '{impl_rel}' changed (expected {impl_hash}, got {actual_impl_hash}) "
                    f"without re-verifying linked spec '{spec_rel}'."
                )

specs_dir = os.path.join(project_root, "specs")
if not os.path.isdir(specs_dir) or os.path.islink(specs_dir):
    errors.append("FAIL: 'specs/' directory is missing or is a symbolic link.")
else:
    disk_specs: list[str] = []
    for dp, dnames, fnames in os.walk(specs_dir, followlinks=False):
        dnames.sort()
        fnames.sort()
        for dn in dnames:
            dlp = os.path.join(dp, dn)
            if os.path.islink(dlp):
                errors.append(
                    f"FAIL: Symbolic link directory '{os.path.relpath(dlp, project_root)}' is prohibited inside 'specs/'."
                )
        for fn in fnames:
            flp = os.path.join(dp, fn)
            rel_s = os.path.relpath(flp, project_root).replace(os.sep, "/")
            if os.path.islink(flp):
                errors.append(f"FAIL: Symbolic link '{rel_s}' is prohibited inside 'specs/'.")
                continue
            if fn.endswith((".lean", ".fst", ".fsti")):
                disk_specs.append(rel_s)
                if rel_s not in registered_specs:
                    errors.append(
                        f"SHADOW SPEC DETECTED: '{rel_s}' exists in 'specs/' but is not registered in specs/traceability.json."
                    )
    if not disk_specs:
        errors.append("FAIL: Zero formal specification files (.lean/.fst) found in 'specs/'.")

if errors:
    for e in errors:
        sys.stderr.write(f"[check-traceability] {e}\n")
    sys.exit(1)

print("[check-traceability] OK: All tracked specs, hashes, and implementation mappings are synchronized.")
PY
