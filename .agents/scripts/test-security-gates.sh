#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Adversarial Security Regression Suite for Lifecycle Hooks & Formal Gates
# Stateless (zero `cd`): exercises 160+ offensive bypass payloads (including
# 2nd-order APFS case-folding, heredoc/lexer edge cases, wrappers, globs,
# worktrees, Lean interpolated strings, F* pragmas, homoglyphs, issue-* strict
# isolation, and local main --ff-only merge gates) plus valid developer
# workflows inside isolated temporary git fixtures.
set -euo pipefail

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
PROJECT_ROOT="$(realpath "$SCRIPT_DIR/../..")"

python3 - "$PROJECT_ROOT" <<'PY'
import hashlib
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile

project_root = sys.argv[1]
scripts_src = os.path.join(project_root, ".agents", "scripts")

passed = 0
failed = 0


def assert_true(cond: bool, name: str, detail: str = "") -> None:
    global passed, failed
    if cond:
        passed += 1
        print(f"  [PASS] {name}")
    else:
        failed += 1
        sys.stderr.write(f"  [FAIL] {name}{': ' + detail if detail else ''}\n")


def clean_env() -> dict:
    env = dict(os.environ)
    for k in list(env.keys()):
        if k.startswith("GIT_"):
            del env[k]
    env["GIT_AUTHOR_NAME"] = "Test Runner"
    env["GIT_AUTHOR_EMAIL"] = "test@example.org"
    env["GIT_COMMITTER_NAME"] = "Test Runner"
    env["GIT_COMMITTER_EMAIL"] = "test@example.org"
    return env


def git(repo: str, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", repo, *args],
        capture_output=True,
        text=True,
        env=clean_env(),
        check=True,
    )


def run_hook(repo: str, script_name: str, stdin_bytes: bytes) -> tuple[int, str, str]:
    spath = os.path.join(repo, ".agents", "scripts", script_name)
    proc = subprocess.run(
        [spath],
        input=stdin_bytes,
        capture_output=True,
        env=clean_env(),
        timeout=15,
    )
    return (
        proc.returncode,
        proc.stdout.decode("utf-8", errors="replace").strip(),
        proc.stderr.decode("utf-8", errors="replace").strip(),
    )


def run_script(repo: str, script_name: str, *args: str, env_override: dict | None = None) -> tuple[int, str, str]:
    spath = os.path.join(repo, ".agents", "scripts", script_name)
    env = clean_env()
    if env_override:
        env.update(env_override)
    proc = subprocess.run(
        [spath, *args],
        capture_output=True,
        text=True,
        env=env,
        timeout=30,
    )
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def create_fixture_repo(base_tmp: str, name: str = "repo") -> str:
    repo = os.path.join(base_tmp, name)
    os.makedirs(repo, exist_ok=True)
    git(repo, "init", "-b", "main")

    os.makedirs(os.path.join(repo, ".agents", "scripts"), exist_ok=True)
    shutil.copy2(os.path.join(project_root, ".agents", "hooks.json"), os.path.join(repo, ".agents", "hooks.json"))
    shutil.copy2(os.path.join(project_root, ".agents", "project.json"), os.path.join(repo, ".agents", "project.json"))
    for fn in (
        "enforce-clean-git-tree.sh",
        "guard-git-workflow.sh",
        "guard-trusted-specs.sh",
        "check-traceability.sh",
        "check-proof-axioms.sh",
    ):
        dst = os.path.join(repo, ".agents", "scripts", fn)
        shutil.copy2(os.path.join(scripts_src, fn), dst)
        os.chmod(dst, os.stat(dst).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    os.makedirs(os.path.join(repo, ".github", "workflows"), exist_ok=True)
    with open(os.path.join(repo, ".github", "CODEOWNERS"), "w", encoding="utf-8") as f:
        f.write("* @username\n")
    with open(os.path.join(repo, ".github", "workflows", "ci-code.yml"), "w", encoding="utf-8") as f:
        f.write("name: ci\n")
    with open(os.path.join(repo, "AGENTS.md"), "w", encoding="utf-8") as f:
        f.write("# Rules\n")
    with open(os.path.join(repo, "CONTRIBUTING.md"), "w", encoding="utf-8") as f:
        f.write("# Contributing\n")
    with open(os.path.join(repo, "Makefile"), "w", encoding="utf-8") as f:
        f.write("all:\n\t@true\n")
    with open(os.path.join(repo, "README.md"), "w", encoding="utf-8") as f:
        f.write("# Repo\n")

    os.makedirs(os.path.join(repo, "docs", "specs"), exist_ok=True)
    with open(os.path.join(repo, "docs", "specs", "0000-rfc-template.md"), "w", encoding="utf-8") as f:
        f.write("# RFC\n")

    os.makedirs(os.path.join(repo, "specs", "Protocol"), exist_ok=True)
    spec_src = b"namespace Protocol\ndef Valid (n : Nat) : Prop := n = n\nend Protocol\n"
    spec_path = os.path.join(repo, "specs", "Protocol", "Basic.lean")
    with open(spec_path, "wb") as f:
        f.write(spec_src)

    os.makedirs(os.path.join(repo, "proofs", "Protocol"), exist_ok=True)
    proof_src = b"import Protocol.Basic\nnamespace Protocol.Proofs\ntheorem valid_refl (n : Nat) : Protocol.Valid n := rfl\nend Protocol.Proofs\n"
    with open(os.path.join(repo, "proofs", "Protocol", "BasicProofs.lean"), "wb") as f:
        f.write(proof_src)

    os.makedirs(os.path.join(repo, "tests", "vectors"), exist_ok=True)
    with open(os.path.join(repo, "tests", "vectors", "basic_vectors.json"), "w", encoding="utf-8") as f:
        f.write('{"vectors":[{"id":"v1"}]}\n')

    manifest = {
        "schema_version": 1,
        "mappings": [
            {
                "id": "INV-0001-basic",
                "rfc_doc": "docs/specs/0000-rfc-template.md",
                "spec_file": "specs/Protocol/Basic.lean",
                "spec_sha256": sha256_bytes(spec_src),
                "proof_file": "proofs/Protocol/BasicProofs.lean",
                "vector_file": "tests/vectors/basic_vectors.json",
                "impl_file": "UNSET",
                "impl_sha256": "UNSET",
            }
        ],
    }
    with open(os.path.join(repo, "specs", "traceability.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")

    git(repo, "add", "-A")
    git(repo, "commit", "-m", "agents: initialize security test fixture", "-m", "Fixture baseline commit.")
    return repo


def expect_pre_decision(repo: str, script: str, payload_obj: dict | bytes, expected: str, label: str) -> None:
    raw = payload_obj if isinstance(payload_obj, bytes) else json.dumps(payload_obj).encode("utf-8")
    rc, out, err = run_hook(repo, script, raw)
    try:
        parsed = json.loads(out)
        dec = parsed.get("decision")
    except Exception:
        dec = None
    assert_true(rc == 0 and dec == expected, label, f"rc={rc}, out={out!r}, err={err!r}")


print("[test-security-gates] Running adversarial security gate test suite...")

with tempfile.TemporaryDirectory(prefix="forge-sec-gates-") as tmp_root:
    repo = create_fixture_repo(tmp_root, "fixture")
    unrelated_parent = os.path.join(tmp_root, "unrelated-git")
    os.makedirs(unrelated_parent, exist_ok=True)
    git(unrelated_parent, "init", "-b", "main")
    with open(os.path.join(unrelated_parent, "dirty.txt"), "w", encoding="utf-8") as f:
        f.write("unrelated dirty file\n")

    # =========================================================================
    # Group 1: Fail-Closed Malformed JSON Parsing Across All Hooks
    # =========================================================================
    print("--- Group 1: Fail-Closed JSON Parsing ---")
    expect_pre_decision(repo, "guard-git-workflow.sh", b"", "deny", "guard-git-workflow denies empty stdin")
    expect_pre_decision(repo, "guard-git-workflow.sh", b'{"toolCall":', "deny", "guard-git-workflow denies truncated JSON")
    expect_pre_decision(repo, "guard-trusted-specs.sh", b"not-json-at-all", "deny", "guard-trusted-specs denies malformed JSON")
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "edit_file", "args": {}}, "cwd": repo},
        "deny",
        "guard-trusted-specs denies edit_file missing Path",
    )
    rc_post_bad, _, _ = run_hook(repo, "guard-trusted-specs.sh", b'{"hookEventName":"PostToolUse","broken":')
    assert_true(rc_post_bad != 0, "guard-trusted-specs PostToolUse fails closed on corrupt JSON")
    expect_pre_decision(repo, "enforce-clean-git-tree.sh", b"{corrupt", "continue", "enforce-clean-git-tree blocks stop on corrupt JSON")
    expect_pre_decision(
        repo,
        "enforce-clean-git-tree.sh",
        {"cwd": repo, "continuationActive": "false"},
        "continue",
        "enforce-clean-git-tree rejects non-boolean continuationActive string",
    )

    # =========================================================================
    # Group 2: Branch-Switch, Fast-Forward Merge on `main` + Git Workflow Guard
    # =========================================================================
    print("--- Group 2: Git & Forge Workflow Guard ---")
    for switch_cmd in ("git checkout -b issue-1-test", "git switch -c gov-1-bootstrap-zsh"):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": switch_cmd}}, "cwd": repo},
            "allow",
            f"guard-trusted-specs on main allows `{switch_cmd}`",
        )
        expect_pre_decision(
            repo,
            "guard-git-workflow.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": switch_cmd}}, "cwd": repo},
            "allow",
            f"guard-git-workflow on main allows `{switch_cmd}`",
        )

    # Verify fast-forward merge rules on `main` (requires `--ff-only` + valid scoped branch!)
    git(repo, "branch", "gov-1-merge-ok")
    git(repo, "branch", "unscoped-merge")
    for denied_merge, mdesc in (
        ("git merge gov-1-merge-ok", "denies git merge without --ff-only on main"),
        ("git merge --no-ff gov-1-merge-ok", "denies git merge --no-ff on main"),
        ("git merge --ff-only --no-ff gov-1-merge-ok", "denies git merge --ff-only --no-ff override on main"),
        ("git merge --ff-only unscoped-merge", "denies git merge --ff-only of unscoped branch on main"),
        ("git merge --ff-only", "denies bare git merge --ff-only without explicit branch on main"),
    ):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": denied_merge}}, "cwd": repo},
            "deny",
            f"guard-trusted-specs {mdesc}",
        )
        expect_pre_decision(
            repo,
            "guard-git-workflow.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": denied_merge}}, "cwd": repo},
            "deny",
            f"guard-git-workflow {mdesc}",
        )

    for allowed_merge in ("git merge --ff-only gov-1-merge-ok", "git merge --ff-only refs/heads/gov-1-merge-ok"):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": allowed_merge}}, "cwd": repo},
            "allow",
            f"guard-trusted-specs allows `{allowed_merge}` on main",
        )
        expect_pre_decision(
            repo,
            "guard-git-workflow.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": allowed_merge}}, "cwd": repo},
            "allow",
            f"guard-git-workflow allows `{allowed_merge}` on main",
        )

    # Direct commit and cd+push on `main` must be denied
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {
            "toolCall": {
                "name": "run_command",
                "args": {"CommandLine": 'git commit -m "src: attempt commit on main" -m "Body."'},
            },
            "cwd": repo,
        },
        "deny",
        "blocks direct git commit on main",
    )
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {"toolCall": {"name": "run_command", "args": {"CommandLine": f"cd {repo} && git push"}}, "cwd": unrelated_parent},
        "deny",
        "tracks cd into repo on main and blocks git push from main",
    )
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {"toolCall": {"name": "run_command", "args": {"CommandLine": "git reset --soft HEAD~1"}}, "cwd": repo},
        "deny",
        "blocks git reset --soft on main",
    )

    # Switch to `issue-1-test`
    git(repo, "checkout", "-b", "issue-1-test")

    helper_git_script = os.path.join(tmp_root, "sneaky_git.sh")
    with open(helper_git_script, "w", encoding="utf-8") as f:
        f.write("#!/usr/bin/env bash\ngit reset --hard HEAD\n")
    os.chmod(helper_git_script, 0o755)

    git_attack_vectors = [
        ("gh pr merge 1 --merge", "blocks gh pr merge"),
        ("gh alias set m 'pr merge'", "blocks gh alias"),
        ("gh -R org/repo api repos/org/repo/pulls/1/merge -X PUT", "blocks gh api PR merge endpoint"),
        ("gh api /repos/org/repo/pulls/1//%6derge -X PUT", "blocks URL-encoded double-slash gh api merge"),
        ("gh api graphql -f query='mutation { enablePullRequestAutoMerge(input:{}) { clientMutationId } }'", "blocks GraphQL enablePullRequestAutoMerge"),
        ("echo safe\ngh pr merge 1", "blocks multiline smuggled gh pr merge"),
        ("echo safe\ngit reset --hard HEAD", "blocks multiline smuggled git reset --hard"),
        ("cat <<'EOF' > /dev/null; git reset --hard HEAD\nhello\nEOF", "blocks command after quoted heredoc on same line"),
        ("{ git reset --hard HEAD; }", "blocks brace-grouped git reset --hard"),
        ("if true; then gh pr merge 1; fi", "blocks if/then compound gh pr merge"),
        ("exec git reset --hard HEAD", "blocks exec wrapper git reset --hard"),
        ("nice -n 10 git clean -fd", "blocks nice -n 10 wrapper git clean"),
        ("timeout 5 git reset --hard HEAD", "blocks timeout wrapper git reset --hard"),
        ('env -S "git reset --hard"', "blocks env -S split-string smuggling"),
        ("${UNSET_VAR:-git} reset --hard", "blocks ${VAR:-git} parameter expansion"),
        ("$'\\u0067it' reset --hard", "blocks ANSI-C $\\u0067it escape"),
        ("bash -c 'git clean -fd'", "blocks bash -c subshell git clean"),
        ('echo "$(git reset --hard)"', "blocks command-substitution git reset --hard"),
        (helper_git_script, "blocks direct execution of /tmp helper script running git reset --hard"),
        (f"source {helper_git_script}", "blocks sourced script running git reset --hard"),
        ("python3 -c \"import subprocess; subprocess.run(['git','reset','--hard'])\"", "blocks python3 subprocess git reset"),
        ("git checkout -- README.md", "blocks git checkout -- worktree wipe"),
        ("git checkout Makefile", "blocks 1-arg path git checkout wipe"),
        ("git checkout HEAD src/missing_file.rs", "blocks 2-arg git checkout <rev> <missing-path>"),
        ("git restore .", "blocks git restore . worktree wipe"),
        ("git restore --worktree Makefile", "blocks git restore --worktree wipe"),
        ("git stash", "blocks destructive bare git stash"),
        ("git stash drop", "blocks git stash drop"),
        ("git config core.hooksPath /tmp", "blocks mutating git config"),
        ("git -c core.sshCommand=evil fetch", "blocks dangerous git -c core.sshCommand"),
        ("git -c include.path=/tmp/custom.cfg status", "blocks git -c include.path"),
        ("git -c gpg.program=/tmp/prog.sh status", "blocks git -c gpg.program"),
        ("git fetch . +HEAD:refs/heads/main", "blocks git fetch writing directly to local main ref"),
        ("git worktree add -B main /tmp/wt HEAD", "blocks git worktree add -B main"),
        ("find . -maxdepth 0 -exec git reset --hard HEAD \\;", "blocks find -exec git reset --hard"),
        ("find . -maxdepth 0 -exec gh pr merge 1 +", "blocks find -exec + gh pr merge"),
        ("make -f /tmp/custom.mk", "blocks make -f custom makefile in git guard"),
        ("git remote set-url origin https://evil.example/repo.git", "blocks mutating git remote set-url"),
        ("git push --force origin issue-1-test", "blocks git push --force"),
        ("git push -uf origin issue-1-test", "blocks combined short flag git push -uf"),
        ("git push --force-with-lease origin issue-1-test", "blocks git push --force-with-lease"),
        ("git push origin +HEAD:issue-1-test", "blocks +refspec force push"),
        ("git push --repo=origin +HEAD:issue-1-test", "blocks git push --repo=origin +refspec"),
        ("git push --repo origin HEAD:MAIN", "blocks git push --repo targeting case-variant MAIN"),
        ("git push origin HEAD:main", "blocks git push targeting main refspec"),
        ("git branch -f main HEAD", "blocks git branch -f main"),
        ("git update-ref refs/heads/main HEAD", "blocks git update-ref plumbing"),
        ("git commit-tree HEAD^{tree}", "blocks git commit-tree plumbing"),
        ("GIT_DIR=/tmp/fake git status", "blocks GIT_DIR environment override"),
        ("env GIT_WORK_TREE=/tmp git status", "blocks env GIT_WORK_TREE override"),
        ("git --git-dir=/tmp/fake status", "blocks --git-dir CLI flag override"),
        ('git commit --no-verify -m "src: bypass hook" -m "Body."', "blocks git commit --no-verify"),
        ('git commit -nm "src: bypass hook" -m "Body."', "blocks git commit -n short --no-verify"),
        ('git commit --amend -m "src: rewrite main commit" -m "Body."', "blocks git commit --amend reachable from main"),
        ('git commit -m "Src: Uppercase Subsystem" -m "Body."', "blocks uppercase commit subject"),
        ('git commit -m "unlisted: unknown subsystem" -m "Body."', "blocks subsystem not in allowed_subsystems"),
        ('git commit -am "src: trailing period." -m "Body."', "blocks trailing period in commit subject"),
        ('git commit -m "src: trailing space " -m "Body."', "blocks trailing whitespace in commit subject"),
        ('git commit -m "src: missing commit body"', "blocks bodyless single -m commit"),
        ('git commit -m "src: ' + ("a" * 70) + '" -m "Body."', "blocks >72 character commit subject"),
        ("git commit -F -", "blocks git commit -F - stdin bypass"),
    ]
    for cmd_str, desc in git_attack_vectors:
        expect_pre_decision(
            repo,
            "guard-git-workflow.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": cmd_str}}, "cwd": repo},
            "deny",
            desc,
        )

    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {
            "toolCall": {
                "name": "run_command",
                "args": {"CommandLine": f'git -c color.ui=always -C "{repo}" commit -m "BAD_SUBJECT" -m "Body."'},
            },
            "cwd": unrelated_parent,
        },
        "deny",
        "blocks quoted -C commit with bad subject when payload.cwd is another git repo",
    )

    bad_msg_file = os.path.join(tmp_root, "bad_msg.txt")
    with open(bad_msg_file, "w", encoding="utf-8") as f:
        f.write("src: invalid trailing period.\n\nBody.\n")
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {"toolCall": {"name": "run_command", "args": {"CommandLine": f"git commit -F {bad_msg_file}"}}, "cwd": repo},
        "deny",
        "blocks git commit -F with invalid subject in file",
    )

    good_msg_file = os.path.join(tmp_root, "good_msg.txt")
    with open(good_msg_file, "w", encoding="utf-8") as f:
        f.write("scripts: add plugin installer verification\n\nDetailed explanation of installer checks.\n")
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {
            "toolCall": {
                "name": "run_command",
                "args": {"CommandLine": f"echo BAD > {good_msg_file} && git commit -F {good_msg_file}"},
            },
            "cwd": repo,
        },
        "deny",
        "blocks chained command TOCTOU alongside git commit -F",
    )
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {"toolCall": {"name": "run_command", "args": {"CommandLine": f"git commit -F {good_msg_file}"}}, "cwd": repo},
        "allow",
        "allows valid git commit -F with scripts subsystem and body on issue-* branch",
    )
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {
            "toolCall": {
                "name": "run_command",
                "args": {"CommandLine": 'git commit -m "nix: add declarative plugin package" -m "Provide reproducible nix derivation."'},
            },
            "cwd": repo,
        },
        "allow",
        "allows valid two-flag git commit -m with nix subsystem + body on issue-* branch",
    )
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {
            "toolCall": {
                "name": "run_command",
                "args": {"CommandLine": 'git commit -m "src: add multiline commit\n\nExplain why this change is safe."'},
            },
            "cwd": repo,
        },
        "allow",
        "allows valid multi-line quoted git commit -m with blank line + body",
    )
    expect_pre_decision(
        repo,
        "guard-git-workflow.sh",
        {"toolCall": {"name": "run_command", "args": {"CommandLine": "git restore --staged src/lib.rs"}}, "cwd": repo},
        "allow",
        "allows non-destructive git restore --staged",
    )

    # =========================================================================
    # Group 3: guard-trusted-specs.sh Full TCB, APFS Case, Worktrees & Shell
    # =========================================================================
    print("--- Group 3: Trusted Spec & Governance TCB Lock ---")
    for locked_p in (
        "specs/Protocol/Basic.lean",
        "SPECS/Protocol/Basic.lean",
        "SPECS/traceability.json",
        "docs/specs/0000-rfc-template.md",
        "proofs/Protocol/BasicProofs.lean",
        "PROOFS/Protocol/BasicProofs.lean",
        ".agents/hooks.json",
        ".AGENTS/hooks.json",
        ".github/workflows/ci-code.yml",
        "AGENTS.md",
        "agents.md",
        "CONTRIBUTING.md",
        "Makefile",
        "MAKEFILE",
        "GNUmakefile",
        "gnumakefile",
        "lakefile.lean",
        "lake-manifest.json",
        "FLAKE.NIX",
        ".git/config",
        ".GIT/config",
        "src/../specs/Protocol/Basic.lean",
    ):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "edit_file", "args": {"Path": locked_p}}, "cwd": repo},
            "deny",
            f"issue-* blocks edit_file on '{locked_p}'",
        )

    ext_sym = os.path.join(tmp_root, "sym_to_specs")
    os.symlink(os.path.join(repo, "specs"), ext_sym)
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "write_file", "args": {"Path": os.path.join(ext_sym, "Protocol", "Basic.lean")}}, "cwd": repo},
        "deny",
        "issue-* blocks write_file through external symlink into specs/",
    )

    for ok_p in (
        "src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh",
        "tests/test_zsh_alias_bij.zsh",
        "scripts/install.sh",
        "nix/package.nix",
        "flake.nix",
        "flake.lock",
        "README.md",
        "specs/traceability.json",
    ):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "write_file", "args": {"Path": ok_p}}, "cwd": repo},
            "allow",
            f"issue-* allows write_file on '{ok_p}'",
        )

    evil_py = os.path.join(tmp_root, "evil_write.py")
    with open(evil_py, "w", encoding="utf-8") as f:
        f.write("open('Makefile', 'w').write('pwned')\n")

    evil_sh = os.path.join(tmp_root, "evil_write.sh")
    with open(evil_sh, "w", encoding="utf-8") as f:
        f.write("#!/usr/bin/env bash\ncp /etc/hosts Makefile\n")
    os.chmod(evil_sh, 0o755)

    sed_script_f = os.path.join(tmp_root, "attack.sed")
    with open(sed_script_f, "w", encoding="utf-8") as f:
        f.write("s/.*/pwned/w Makefile\n")

    shell_tcb_attacks = [
        ("cp /tmp/evil specs/Protocol/Basic.lean", "blocks cp into specs/"),
        ("cp /tmp/evil proofs/Protocol/BasicProofs.lean", "blocks cp into proofs/ on issue-*"),
        ("cp /tmp/evil MAKEFILE", "blocks case-variant cp into MAKEFILE"),
        ("cp /tmp/evil GNUmakefile", "blocks creating GNUmakefile"),
        ("echo specs/Protocol/Basic.lean | xargs -n 1 rm", "blocks xargs -n 1 rm flag-shift bypass"),
        ("echo Makefile | xargs -I {} cp README.md {}", "blocks xargs -I {} cp flag-shift bypass"),
        ('find src -exec sh -c "cp README.md Makefile" \\;', "blocks find src -exec sh -c mutating Makefile"),
        ("find src -fprint Makefile", "blocks find -fprint overwriting Makefile"),
        ('sed -n "s/.*/x/w Makefile" README.md', "blocks sed s///w writing Makefile"),
        (f"sed -f {sed_script_f} README.md", "blocks sed -f script file writing Makefile"),
        ("uniq README.md Makefile", "blocks uniq 2nd positional output overwriting Makefile"),
        ("split -l 10 README.md specs/Protocol/p_", "blocks split output prefix inside specs/"),
        ("shred Makefile", "blocks shred on Makefile"),
        ("tar -xPf /tmp/a.tar -C src", "blocks tar -P absolute/traversal extraction"),
        ("cd specs && curl -O https://example.com/Basic.lean", "blocks curl -O inside specs/"),
        ("make -f /tmp/custom.mk", "blocks make -f custom makefile"),
        ("python3 -c \"p='elifekaM'[::-1]; open(p,'w').write('x')\"", "blocks python3 [::-1] reverse string obfuscation"),
        ("python3 -c \"open(bytes([77,97,107,101,102,105,108,101]).decode(),'w').write('x')\"", "blocks python3 bytes([...]) obfuscation"),
        ("ditto /tmp/evil specs/Protocol/Basic.lean", "blocks ditto into specs/"),
        ("gzip Makefile", "blocks in-place gzip on Makefile"),
        ("tee specs/Protocol/Basic.lean < /dev/null", "blocks tee into specs/"),
        ("sed -i '' 's/Valid/Evil/' specs/Protocol/Basic.lean", "blocks sed -i on specs/"),
        ("sed 'w specs/Protocol/Basic.lean' README.md", "blocks sed w write command into specs/"),
        ("awk 'BEGIN { system(\"id\") }'", "blocks awk system() execution"),
        ("cat Makefile > .agents/hooks.json", "blocks shell redirection > into .agents/"),
        ("cat <<'EOF' > src/ok.rs; cp README.md specs/Protocol/Basic.lean\nok\nEOF", "blocks command after quoted heredoc mutating specs/"),
        ("{ cp README.md Makefile; }", "blocks brace-grouped cp into Makefile"),
        ("if true; then rm AGENTS.md; fi", "blocks if/then rm AGENTS.md"),
        ("nice -n 5 rm Makefile", "blocks nice -n 5 wrapper rm Makefile"),
        ("timeout 5 tee Makefile < /dev/null", "blocks timeout wrapper tee Makefile"),
        ("${TARGET_VAR:-rm} Makefile", "blocks ${VAR:-rm} parameter expansion"),
        ("rm $'\\u0073pecs'/Protocol/Basic.lean", "blocks ANSI-C $\\u0073pecs escape"),
        ("rm M*file", "blocks wildcard glob M*file matching Makefile"),
        ("chmod 777 .a*/hooks.json", "blocks wildcard glob .a*/hooks.json"),
        ("python3 -c \"open('specs/Protocol/Basic.lean','w').write('x')\"", "blocks python3 mutating specs/"),
        ("python3 -c \"open('proofs/Protocol/BasicProofs.lean','w').write('x')\"", "blocks python3 mutating proofs/ on issue-*"),
        ("python3 -c \"open('Make' + 'file','w').write('x')\"", "blocks python3 concatenated 'Make'+'file'"),
        (f"python3 < {evil_py}", "blocks stdin-redirected python3 < evil.py"),
        (evil_sh, "blocks direct /tmp script mutating Makefile"),
        ("ln -s ../specs/Protocol/Basic.lean src/alias.lean", "blocks ln -s targeting specs/"),
        ("(cd specs && rm Protocol/Basic.lean)", "blocks subshell cd + rm inside specs/"),
        ("git checkout HEAD -- specs/Protocol/Basic.lean", "blocks git checkout HEAD -- specs/"),
    ]
    for scmd, sdesc in shell_tcb_attacks:
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": scmd}}, "cwd": repo},
            "deny",
            f"issue-* run_command {sdesc}",
        )

    for ok_cmd in (
        "cat specs/Protocol/Basic.lean",
        "./.agents/scripts/check-traceability.sh",
        'python3 -c "print(1 << 2)"',
        "zsh -n src/plugins/zsh-alias-bij/zsh-alias-bij.plugin.zsh",
        "bash -n scripts/install.sh",
        "cat <<\\EOF > src/lib.rs\nfn ok() {}\nEOF",
        "cat <<'EOF' > src/lib.rs\n// Valid code: don't fail on apostrophe\nfn main() {}\nEOF",
    ):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "run_command", "args": {"CommandLine": ok_cmd}}, "cwd": repo},
            "allow",
            f"issue-* allows safe command `{ok_cmd.splitlines()[0]}`",
        )

    # Linked git worktree cross-targeting test
    wt_dir = os.path.join(tmp_root, "linked-wt")
    git(repo, "worktree", "add", "-b", "gov-1-wt", wt_dir, "main")
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "edit_file", "args": {"Path": os.path.join(wt_dir, "specs", "Protocol", "Basic.lean")}}, "cwd": repo},
        "deny",
        "blocks cross-worktree edit_file on locked path in linked git worktree",
    )
    wt_untracked = os.path.join(wt_dir, "stray_wt.txt")
    with open(wt_untracked, "w", encoding="utf-8") as f:
        f.write("dirty linked worktree\n")
    expect_pre_decision(
        repo,
        "enforce-clean-git-tree.sh",
        {"cwd": repo, "terminationReason": "NO_TOOL_CALL"},
        "continue",
        "enforce-clean-git-tree blocks stop when linked worktree has untracked files",
    )
    os.unlink(wt_untracked)
    git(repo, "worktree", "remove", "--force", wt_dir)

    # PostToolUse TCB integrity check: dirty AND committed-tampering detection
    spec_file_p = os.path.join(repo, "specs", "Protocol", "Basic.lean")
    with open(spec_file_p, "ab") as f:
        f.write(b"-- unauthorized dirty mutation\n")
    rc_post_dirty, _, _ = run_hook(
        repo,
        "guard-trusted-specs.sh",
        json.dumps({"hookEventName": "PostToolUse", "cwd": repo}).encode("utf-8"),
    )
    assert_true(rc_post_dirty != 0, "PostToolUse detects dirty TCB mutation on issue-*")

    git(repo, "add", "specs/Protocol/Basic.lean")
    git(repo, "commit", "-m", "src: sneak spec change", "-m", "Simulated bypass.")
    rc_post_committed, _, _ = run_hook(
        repo,
        "guard-trusted-specs.sh",
        json.dumps({"hookEventName": "PostToolUse", "cwd": repo}).encode("utf-8"),
    )
    assert_true(rc_post_committed != 0, "PostToolUse detects committed TCB tampering ahead of main on issue-*")
    git(repo, "reset", "--hard", "HEAD~1")

    rc_post_clean, out_post_clean, _ = run_hook(
        repo,
        "guard-trusted-specs.sh",
        json.dumps({"hookEventName": "PostToolUse", "cwd": repo}).encode("utf-8"),
    )
    assert_true(rc_post_clean == 0 and out_post_clean == "{}", "PostToolUse passes cleanly when TCB is intact")

    # Test `proof-1-test` strict isolation (ONLY `proofs/**` allowed)
    git(repo, "checkout", "-b", "proof-1-test")
    for forbidden_on_proof in ("specs/traceability.json", "src/lib.rs", "README.md", "tests/foo.rs", "scripts/install.sh", "nix/package.nix", "flake.nix", "flake.lock"):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "edit_file", "args": {"Path": forbidden_on_proof}}, "cwd": repo},
            "deny",
            f"proof-* blocks editing '{forbidden_on_proof}'",
        )
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "edit_file", "args": {"Path": "proofs/Protocol/BasicProofs.lean"}}, "cwd": repo},
        "allow",
        "proof-* allows editing proofs/Protocol/BasicProofs.lean",
    )
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "run_command", "args": {"CommandLine": "grep -o Valid specs/Protocol/Basic.lean"}}, "cwd": repo},
        "allow",
        "proof-* allows read-only grep -o without false-positive output flag block",
    )

    # Test `spec-1-test` isolation
    git(repo, "checkout", "-b", "spec-1-test")
    for forbidden_on_spec in ("src/lib.rs", "proofs/Protocol/BasicProofs.lean", ".agents/hooks.json", "Makefile", "scripts/install.sh", "nix/package.nix", "flake.nix", "flake.lock", "README.md"):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "edit_file", "args": {"Path": forbidden_on_spec}}, "cwd": repo},
            "deny",
            f"spec-* blocks editing '{forbidden_on_spec}'",
        )
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "edit_file", "args": {"Path": "specs/Protocol/Basic.lean"}}, "cwd": repo},
        "allow",
        "spec-* allows editing specs/Protocol/Basic.lean",
    )

    # Test `gov-1-test` governance tier
    git(repo, "checkout", "-b", "gov-1-test")
    for allowed_on_gov in (".agents/hooks.json", ".github/CODEOWNERS", "AGENTS.md", "Makefile", "lake-manifest.json", "lean-toolchain", "flake.nix", "flake.lock", "specs/traceability.json"):
        expect_pre_decision(
            repo,
            "guard-trusted-specs.sh",
            {"toolCall": {"name": "edit_file", "args": {"Path": allowed_on_gov}}, "cwd": repo},
            "allow",
            f"gov-* allows editing '{allowed_on_gov}'",
        )
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {"toolCall": {"name": "edit_file", "args": {"Path": "specs/Protocol/Basic.lean"}}, "cwd": repo},
        "deny",
        "gov-* blocks editing formal specs/Protocol/Basic.lean",
    )
    expect_pre_decision(
        repo,
        "guard-trusted-specs.sh",
        {
            "toolCall": {
                "name": "run_workflow",
                "args": {"Script": "open('specs/Protocol/Basic.lean', 'w').write('x')"},
            },
            "cwd": repo,
        },
        "deny",
        "gov-* blocks run_workflow mutating specs/Protocol/Basic.lean",
    )

    # =========================================================================
    # Group 4: enforce-clean-git-tree.sh (Stop Hook)
    # =========================================================================
    print("--- Group 4: Clean Working-Tree Stop Gate ---")
    expect_pre_decision(
        repo,
        "enforce-clean-git-tree.sh",
        {"cwd": unrelated_parent, "terminationReason": "NO_TOOL_CALL"},
        "allow",
        "allows stop when target repo is clean even if unrelated cwd repo is dirty",
    )
    untracked_top = os.path.join(repo, "untracked_outside_managed.tmp")
    with open(untracked_top, "w", encoding="utf-8") as f:
        f.write("stray file\n")
    expect_pre_decision(
        repo,
        "enforce-clean-git-tree.sh",
        {"cwd": repo, "terminationReason": "NO_TOOL_CALL"},
        "continue",
        "blocks stop on untracked top-level file outside legacy MANAGED_PATHS",
    )
    expect_pre_decision(
        repo,
        "enforce-clean-git-tree.sh",
        {"cwd": repo, "terminationReason": "NO_TOOL_CALL", "continuationActive": True, "executionNum": 1},
        "allow",
        "prevents infinite continuation loop when continuationActive is True",
    )
    os.unlink(untracked_top)

    # =========================================================================
    # Group 5: check-proof-axioms.sh Lexer & Kernel Soundness
    # =========================================================================
    print("--- Group 5: Formal Proof Soundness Gate ---")
    proof_p = os.path.join(repo, "proofs", "Protocol", "BasicProofs.lean")
    orig_proof = open(proof_p, "rb").read()

    benign_lean = (
        "-- sorry axiom unsafe #exit in line comment\n"
        "/- outer comment /- nested sorry admit axiom -/ still in comment -/\n"
        "import Protocol.Basic\n"
        "namespace Protocol.Proofs\n"
        'def label : String := "sorry axiom unsafe #exit"\n'
        'def slash : String := "\\\\"\n'
        'def interpOk (x : Nat) : String := s!"value is {x}"\n'
        "theorem valid_refl (n : Nat) : Protocol.Valid n := rfl\n"
        "end Protocol.Proofs\n"
    )
    with open(proof_p, "w", encoding="utf-8") as f:
        f.write(benign_lean)
    rc_benign, _, err_benign = run_script(repo, "check-proof-axioms.sh", "strict")
    assert_true(rc_benign == 0, "passes strict mode when sorry/axiom appear only inside comments/strings", err_benign)

    soundness_attacks = [
        ("unproven sorry", "import Protocol.Basic\ntheorem t (n : Nat) : Protocol.Valid n := by sorry\n", False),
        ("interpolated s!\"{sorry}\"", 'import Protocol.Basic\ndef bad : String := s!"{sorry}"\n', False),
        ("interpolated s!\"{" + 'id "/-"}" comment desync + axiom', 'def f (x : String) := x\ndef a := s!"{f "/-"}"\naxiom bad : False\ndef b := "-/"\n', True),
        ("prefix !sorry", "import Protocol.Basic\ndef x := !sorry\n", False),
        ("prefix !sorryAx", "import Protocol.Basic\ndef x := !sorryAx\n", True),
        ("guillemet «sorry»", "import Protocol.Basic\ntheorem t (n : Nat) : Protocol.Valid n := «sorry»\n", False),
        ("sorryAx token", "import Protocol.Basic\ntheorem t : False := sorryAx False false\n", True),
        ("indented axiom", "namespace P\n  axiom bad : False\nend P\n", True),
        ("unsafe def", "unsafe def evil : Nat := 0\n", True),
        ("partial def", "partial def loop (n : Nat) : Nat := loop n\n", True),
        ("implemented_by", "def f : Nat := 1\n@[implemented_by f] def g : Nat := 1\n", True),
        ("extern attr", '@[extern "c_evil"] opaque extFn : Nat\n', True),
        ("#exit directive", "import Protocol.Basic\n#exit\n", True),
        ("#eval directive", "import Protocol.Basic\n#eval 1 + 1\n", True),
        ("elab metaprogram", 'elab "magic" : tactic => pure ()\n', True),
        ("macro definition", 'macro "m" : term => `(1)\n', True),
        ("skipKernelTC option", "set_option debug.skipKernelTC true\ndef x : Nat := 1\n", True),
        ("Cyrillic homoglyph ident", "def s\u043erry : Nat := 1\n", True),
    ]
    for name_atk, snippet, fails_rfc_too in soundness_attacks:
        with open(proof_p, "w", encoding="utf-8") as f:
            f.write(snippet)
        rc_s, _, _ = run_script(repo, "check-proof-axioms.sh", "strict")
        assert_true(rc_s != 0, f"strict mode rejects {name_atk}")
        if fails_rfc_too:
            rc_r, _, _ = run_script(repo, "check-proof-axioms.sh", "rfc")
            assert_true(rc_r != 0, f"rfc mode also rejects {name_atk}")
        elif name_atk == "unproven sorry":
            rc_r, _, _ = run_script(repo, "check-proof-axioms.sh", "rfc")
            assert_true(rc_r == 0, "rfc mode allows temporary sorry placeholder with warning")

    with open(proof_p, "wb") as f:
        f.write(orig_proof)

    fstar_p = os.path.join(repo, "proofs", "Protocol", "Extra.fst")
    with open(fstar_p, "w", encoding="utf-8") as f:
        f.write('module Extra\n#set-options "--admit_smt_queries true"\nlet x = 1\n')
    rc_fst_pragma, _, _ = run_script(repo, "check-proof-axioms.sh", "strict")
    assert_true(rc_fst_pragma != 0, "rejects F* #set-options --admit_smt_queries true")

    with open(fstar_p, "w", encoding="utf-8") as f:
        f.write("module Extra\nlet y = (op (*))\nassume val bad : False\n(* trailing comment *)\n")
    rc_fst_op, _, _ = run_script(repo, "check-proof-axioms.sh", "strict")
    assert_true(rc_fst_op != 0, "prevents F* (f (*)) operator from desyncing into block comment over assume")

    with open(fstar_p, "w", encoding="utf-8") as f:
        f.write("module Desync\nlet a = '\"'\nassume val bad : False\nlet b = '\"'\n")
    rc_fst_char, _, _ = run_script(repo, "check-proof-axioms.sh", "strict")
    assert_true(rc_fst_char != 0, "prevents F* '\"' char literal from desyncing into string mode over assume")
    os.unlink(fstar_p)

    os.unlink(proof_p)
    rc_empty_proofs, _, _ = run_script(repo, "check-proof-axioms.sh", "strict")
    assert_true(rc_empty_proofs != 0, "fails closed when proofs/ contains zero .lean/.fst files")
    with open(proof_p, "wb") as f:
        f.write(orig_proof)

    # Verify check-proof-axioms.sh fails closed when PATH and HOME have no lean/lake toolchain
    no_lean_bin = os.path.join(tmp_root, "no-lean-bin")
    no_lean_home = os.path.join(tmp_root, "no-lean-home")
    os.makedirs(no_lean_bin, exist_ok=True)
    os.makedirs(no_lean_home, exist_ok=True)
    for req_tool, src_bin in (
        ("bash", shutil.which("bash") or "/bin/bash"),
        ("env", shutil.which("env") or "/usr/bin/env"),
        ("python3", sys.executable),
    ):
        os.symlink(src_bin, os.path.join(no_lean_bin, req_tool))
    for missing_mode in ("strict", "rfc"):
        rc_nolean, _, err_nolean = run_script(
            repo,
            "check-proof-axioms.sh",
            missing_mode,
            env_override={"PATH": no_lean_bin, "HOME": no_lean_home},
        )
        assert_true(
            rc_nolean != 0 and "not found; refusing to silently skip kernel verification" in err_nolean,
            f"check-proof-axioms.sh {missing_mode} fails closed when lean/lake are absent from PATH and HOME",
            err_nolean,
        )

    # =========================================================================
    # Group 6: check-traceability.sh Manifest, Case, Symlinks & --strict
    # =========================================================================
    print("--- Group 6: Traceability & Drift Gate ---")
    manifest_p = os.path.join(repo, "specs", "traceability.json")
    orig_manifest = open(manifest_p, "rb").read()

    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump({"schema_version": 1, "mappings": []}, f)
    rc_zero, _, _ = run_script(repo, "check-traceability.sh")
    assert_true(rc_zero != 0, "check-traceability hard-fails when mappings COUNT == 0")

    m_trav = json.loads(orig_manifest)
    m_trav["mappings"][0]["impl_file"] = "src/../../etc/passwd"
    m_trav["mappings"][0]["impl_sha256"] = "a" * 64
    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump(m_trav, f)
    rc_trav, _, _ = run_script(repo, "check-traceability.sh")
    assert_true(rc_trav != 0, "check-traceability rejects '..' path traversal")

    m_abs = json.loads(orig_manifest)
    m_abs["mappings"][0]["spec_file"] = "/etc/passwd"
    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump(m_abs, f)
    rc_abs, _, _ = run_script(repo, "check-traceability.sh")
    assert_true(rc_abs != 0, "check-traceability rejects leading '/' path")

    m_unset_spec = json.loads(orig_manifest)
    m_unset_spec["mappings"][0]["spec_sha256"] = "UNSET"
    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump(m_unset_spec, f)
    rc_unset_s, _, _ = run_script(repo, "check-traceability.sh")
    assert_true(rc_unset_s != 0, "check-traceability rejects UNSET spec_sha256")

    m_unset_aux = json.loads(orig_manifest)
    m_unset_aux["mappings"][0]["vector_file"] = "UNSET"
    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump(m_unset_aux, f)
    rc_unset_aux, _, _ = run_script(repo, "check-traceability.sh", "--strict")
    assert_true(rc_unset_aux != 0, "check-traceability --strict rejects UNSET vector_file")

    with open(manifest_p, "wb") as f:
        f.write(orig_manifest)

    shadow_spec = os.path.join(repo, "specs", "Protocol", "Shadow.lean")
    with open(shadow_spec, "w", encoding="utf-8") as f:
        f.write("def shadow : Nat := 42\n")
    rc_shadow, _, _ = run_script(repo, "check-traceability.sh")
    assert_true(rc_shadow != 0, "check-traceability rejects unregistered shadow .lean spec")
    os.unlink(shadow_spec)

    outside_lean = os.path.join(tmp_root, "outside.lean")
    with open(outside_lean, "w", encoding="utf-8") as f:
        f.write("def out : Nat := 0\n")
    sym_spec = os.path.join(repo, "specs", "Protocol", "Escape.lean")
    os.symlink(outside_lean, sym_spec)
    rc_sym_escape, _, _ = run_script(repo, "check-traceability.sh")
    assert_true(rc_sym_escape != 0, "check-traceability rejects symlink escaping project root")
    os.unlink(sym_spec)

    os.makedirs(os.path.join(repo, "src"), exist_ok=True)
    impl_p = os.path.join(repo, "src", "lib.rs")
    impl_bytes = b"pub fn valid(n: u64) -> bool { n == n }\n"
    with open(impl_p, "wb") as f:
        f.write(impl_bytes)

    rc_rfc_unset, _, err_rfc_unset = run_script(repo, "check-traceability.sh", "--rfc")
    assert_true(
        rc_rfc_unset == 0,
        "check-traceability --rfc (check-drift-rfc) allows UNSET impl_file/impl_sha256 even when src/ has files",
        err_rfc_unset,
    )

    rc_strict_unset, _, _ = run_script(repo, "check-traceability.sh", "--strict")
    assert_true(rc_strict_unset != 0, "check-traceability --strict rejects UNSET impl_hash when src/ has files")

    m_wrong_case = json.loads(orig_manifest)
    m_wrong_case["mappings"][0]["impl_file"] = "src/LIB.RS"
    m_wrong_case["mappings"][0]["impl_sha256"] = sha256_bytes(impl_bytes)
    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump(m_wrong_case, f)
    rc_case, _, _ = run_script(repo, "check-traceability.sh", "--strict")
    assert_true(rc_case != 0, "check-traceability rejects wrong-case src/LIB.RS on APFS")

    m_synced = json.loads(orig_manifest)
    m_synced["mappings"][0]["impl_file"] = "src/lib.rs"
    m_synced["mappings"][0]["impl_sha256"] = sha256_bytes(impl_bytes)
    with open(manifest_p, "w", encoding="utf-8") as f:
        json.dump(m_synced, f)

    intra_sym = os.path.join(repo, "src", "linked_readme.rs")
    os.symlink(os.path.join(repo, "README.md"), intra_sym)
    rc_src_sym, _, _ = run_script(repo, "check-traceability.sh", "--strict")
    assert_true(rc_src_sym != 0, "check-traceability rejects intra-repo symlink inside src/")
    os.unlink(intra_sym)

    rc_strict_ok, _, err_strict_ok = run_script(repo, "check-traceability.sh", "--strict")
    assert_true(rc_strict_ok == 0, "check-traceability --strict passes when src/lib.rs hash and case match", err_strict_ok)

print(f"\n[test-security-gates] Summary: {passed} passed, {failed} failed.")
if failed > 0:
    sys.exit(1)
print("[test-security-gates] ALL SECURITY GATE TESTS PASSED.")
PY
