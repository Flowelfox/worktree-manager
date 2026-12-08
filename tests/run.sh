#!/usr/bin/env bash
# Test suite for wt. Usage: tests/run.sh [name-filter]
#
# Every test runs in a fresh temporary HOME with a bare "origin" repo and a
# clone of it, so nothing touches the real git config, ~/.config/wt or network.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WT="${ROOT}/wt"
FILTER="${1:-}"

PASSED=0
FAILED=0
FAILED_NAMES=()

# Isolate from the caller's environment.
unset TMUX WT_CONFIG XDG_CONFIG_HOME GIT_DIR GIT_WORK_TREE
for var in WT_AUTO_INSTALL WT_INSTALL_COMMAND WT_INSTALL_NICE WT_DEFAULT_BASE WT_FETCH WT_BRANCH_TYPES; do
    unset "$var"
done
export NO_COLOR=1
export GIT_CONFIG_NOSYSTEM=1

#######################################
# Assertions
#######################################

fail() {
    printf '    FAIL: %s\n' "$1" >&2
    return 1
}

assert_eq() {
    [[ "$1" == "$2" ]] || fail "${3:-values differ}: expected [$2], got [$1]"
}

assert_contains() {
    [[ "$1" == *"$2"* ]] || fail "${3:-missing text}: [$2] not in [$1]"
}

assert_not_contains() {
    [[ "$1" != *"$2"* ]] || fail "${3:-unexpected text}: [$2] found in [$1]"
}

assert_file() {
    [[ -f "$1" ]] || fail "expected file $1"
}

assert_dir() {
    [[ -d "$1" ]] || fail "expected directory $1"
}

assert_missing() {
    [[ ! -e "$1" ]] || fail "expected $1 to not exist"
}

assert_branch_exists() {
    git -C "$REPO" show-ref --verify --quiet "refs/heads/$1" || fail "expected branch $1"
}

assert_branch_missing() {
    ! git -C "$REPO" show-ref --verify --quiet "refs/heads/$1" || fail "expected branch $1 to be deleted"
}

#######################################
# Fixtures
#######################################

# Run wt from the repo (or $WT_CWD) with no terminal on stdin; capture both streams.
run_wt() {
    local out_file err_file
    out_file="$(mktemp)"
    err_file="$(mktemp)"
    (cd "${WT_CWD:-$REPO}" && "$WT" "$@" </dev/null >"$out_file" 2>"$err_file")
    STATUS=$?
    OUT="$(cat "$out_file")"
    ERR="$(cat "$err_file")"
    rm -f "$out_file" "$err_file"
    return 0
}

# Like run_wt but the test fails if wt exits non-zero.
wt_ok() {
    run_wt "$@"
    [[ $STATUS -eq 0 ]] || fail "wt $* exited ${STATUS}: ${ERR}"
}

# Like run_wt but the test fails if wt exits zero.
wt_fails() {
    run_wt "$@"
    [[ $STATUS -ne 0 ]] || fail "wt $* should have failed; stdout: ${OUT} stderr: ${ERR}"
}

commit_file() {
    local dir="$1" file="$2" content="${3:-$2}"
    mkdir -p "$(dirname "${dir}/${file}")"
    printf '%s\n' "$content" >"${dir}/${file}"
    git -C "$dir" add -A
    git -C "$dir" commit -q -m "add ${file}"
}

setup() {
    TEST_TMP="$(mktemp -d)"
    export HOME="${TEST_TMP}/home"
    mkdir -p "$HOME"
    export GIT_CONFIG_GLOBAL="${HOME}/.gitconfig"
    git config --global user.name "wt test"
    git config --global user.email "wt-test@example.invalid"
    git config --global init.defaultBranch main
    git config --global advice.detachedHead false

    # Fake tools: record calls instead of installing anything.
    FAKE_BIN="${TEST_TMP}/bin"
    mkdir -p "$FAKE_BIN"
    cat >"${FAKE_BIN}/npm" <<'EOF'
#!/usr/bin/env bash
printf 'npm %s\n' "$*" >>"${PWD}/install.log"
EOF
    cat >"${FAKE_BIN}/uv" <<'EOF'
#!/usr/bin/env bash
printf 'uv %s\n' "$*" >>"${PWD}/install.log"
if [[ "$1" == venv ]]; then mkdir -p .venv/bin; fi
EOF
    chmod +x "${FAKE_BIN}/npm" "${FAKE_BIN}/uv"
    export PATH="${FAKE_BIN}:${ORIG_PATH}"

    ORIGIN="${TEST_TMP}/origin.git"
    REPO="${TEST_TMP}/repo"
    git init -q --bare "$ORIGIN"
    git clone -q "$ORIGIN" "$REPO" 2>/dev/null
    commit_file "$REPO" README.md "# test"
    git -C "$REPO" push -q -u origin main
    unset WT_CWD
}

teardown() {
    rm -rf "$TEST_TMP"
}

#######################################
# Tests
#######################################

test_init_creates_structure_and_excludes() {
    wt_ok init || return 1
    assert_dir "${REPO}/.worktrees/.wt-hooks.d" &&
        assert_file "${REPO}/.worktrees/.wt-copy" &&
        assert_file "${REPO}/.worktrees/.wt-config" &&
        assert_file "${REPO}/.worktrees/.wt-hooks.d/new.sh" &&
        assert_contains "$(cat "${REPO}/.git/info/exclude")" ".worktrees/" &&
        assert_contains "$(cat "${REPO}/.git/info/exclude")" ".wt-meta.json" &&
        assert_eq "$(git -C "$REPO" status --porcelain)" "" "repo stays clean"
}

test_init_is_idempotent_and_fills_missing_files() {
    wt_ok init || return 1
    rm "${REPO}/.worktrees/.wt-config"
    wt_ok init || return 1
    assert_file "${REPO}/.worktrees/.wt-config" &&
        assert_eq "$(grep -cxF ".worktrees/" "${REPO}/.git/info/exclude")" "1" "exclude entry not duplicated"
}

test_new_creates_branch_from_current_branch() {
    wt_ok new my/feature || return 1
    local wt_path="${REPO}/.worktrees/my-feature"
    assert_dir "$wt_path" &&
        assert_eq "$(git -C "$wt_path" symbolic-ref --short HEAD)" "my/feature" &&
        assert_contains "$(cat "${wt_path}/.wt-meta.json")" '"base": "main"' &&
        assert_eq "$OUT" "" "nothing on stdout without --open"
}

test_new_auto_initializes() {
    wt_ok new fix-1 || return 1
    assert_file "${REPO}/.worktrees/.wt-config"
}

test_new_from_remote_base_does_not_track_it() {
    wt_ok new fix/abc --base origin/main || return 1
    local wt_path="${REPO}/.worktrees/fix-abc"
    if git -C "$wt_path" rev-parse --abbrev-ref '@{upstream}' >/dev/null 2>&1; then
        fail "new branch should have no upstream"
        return 1
    fi
    assert_contains "$(cat "${wt_path}/.wt-meta.json")" '"base": "origin/main"'
}

test_new_checks_out_existing_local_branch() {
    git -C "$REPO" branch existing
    git -C "$REPO" checkout -q existing
    commit_file "$REPO" only-on-existing.txt
    git -C "$REPO" checkout -q main

    wt_ok new existing || return 1
    assert_file "${REPO}/.worktrees/existing/only-on-existing.txt" &&
        assert_contains "$ERR" "existing branch"
}

test_new_checks_out_remote_branch_with_tracking() {
    local other="${TEST_TMP}/other"
    git clone -q "$ORIGIN" "$other"
    git -C "$other" checkout -q -b fix/remote-only
    commit_file "$other" remote.txt
    git -C "$other" push -q origin fix/remote-only
    git -C "$REPO" fetch -q

    wt_ok new fix/remote-only || return 1
    local wt_path="${REPO}/.worktrees/fix-remote-only"
    assert_file "${wt_path}/remote.txt" &&
        assert_eq "$(git -C "$wt_path" rev-parse --abbrev-ref '@{upstream}')" "origin/fix/remote-only"
}

test_new_fetch_sees_branch_pushed_after_clone() {
    local other="${TEST_TMP}/other"
    git clone -q "$ORIGIN" "$other"
    git -C "$other" checkout -q -b late
    commit_file "$other" late.txt
    git -C "$other" push -q origin late

    wt_ok new late --fetch || return 1
    assert_file "${REPO}/.worktrees/late/late.txt"
}

test_new_fails_for_unknown_base() {
    wt_fails new x --base nope || return 1
    assert_contains "$ERR" "Base not found: nope" &&
        assert_missing "${REPO}/.worktrees/x"
}

test_new_rejects_invalid_branch_name() {
    wt_fails new "bad..name" || return 1
    assert_contains "$ERR" "Invalid branch name"
}

test_new_refuses_inside_worktree() {
    wt_ok new a || return 1
    WT_CWD="${REPO}/.worktrees/a" wt_fails new b || return 1
    assert_contains "$ERR" "inside another worktree"
}

test_new_refuses_existing_directory() {
    wt_ok new dup || return 1
    git -C "$REPO" branch other-dup
    wt_fails new dup || return 1
    assert_contains "$ERR" "already exists"
}

test_branch_types_strip_prefix_and_validate() {
    wt_ok init || return 1
    echo 'WT_BRANCH_TYPES="feature fix"' >>"${REPO}/.worktrees/.wt-config"

    wt_ok new feature/login || return 1
    assert_dir "${REPO}/.worktrees/login" || return 1

    wt_fails new chore/x || return 1
    assert_contains "$ERR" "Invalid branch type" || return 1

    wt_ok new chore/x --no-validate || return 1
    assert_dir "${REPO}/.worktrees/chore-x"
}

test_no_branch_types_keeps_full_name() {
    wt_ok new fix/174 || return 1
    wt_ok new feature/174 || return 1
    assert_dir "${REPO}/.worktrees/fix-174" && assert_dir "${REPO}/.worktrees/feature-174"
}

test_default_base_from_repo_config() {
    git -C "$REPO" checkout -q -b develop
    commit_file "$REPO" develop.txt
    git -C "$REPO" push -q -u origin develop
    git -C "$REPO" checkout -q main
    wt_ok init || return 1
    echo "WT_DEFAULT_BASE=origin/develop  # comment" >>"${REPO}/.worktrees/.wt-config"

    wt_ok new from-default || return 1
    assert_file "${REPO}/.worktrees/from-default/develop.txt" &&
        assert_contains "$(cat "${REPO}/.worktrees/from-default/.wt-meta.json")" '"base": "origin/develop"'
}

test_config_precedence_user_repo_env() {
    printf '{"name":"x"}\n' >"${REPO}/package.json"
    git -C "$REPO" add -A && git -C "$REPO" commit -q -m pkg
    mkdir -p "${HOME}/.config/wt"
    echo "WT_AUTO_INSTALL=false" >"${HOME}/.config/wt/config"

    wt_ok new user-off || return 1
    assert_missing "${REPO}/.worktrees/user-off/install.log" || return 1

    echo "WT_AUTO_INSTALL=true" >>"${REPO}/.worktrees/.wt-config"
    wt_ok new repo-on || return 1
    assert_file "${REPO}/.worktrees/repo-on/install.log" || return 1

    WT_AUTO_INSTALL=0 wt_ok new env-off || return 1
    assert_missing "${REPO}/.worktrees/env-off/install.log"
}

test_xdg_and_wt_config_locations() {
    printf '{"name":"x"}\n' >"${REPO}/package.json"
    git -C "$REPO" add -A && git -C "$REPO" commit -q -m pkg
    mkdir -p "${TEST_TMP}/xdg/wt"
    echo "WT_AUTO_INSTALL=no" >"${TEST_TMP}/xdg/wt/config"
    XDG_CONFIG_HOME="${TEST_TMP}/xdg" wt_ok new xdg || return 1
    assert_missing "${REPO}/.worktrees/xdg/install.log" || return 1

    echo "WT_AUTO_INSTALL=off" >"${TEST_TMP}/custom"
    WT_CONFIG="${TEST_TMP}/custom" wt_ok new custom || return 1
    assert_missing "${REPO}/.worktrees/custom/install.log"
}

test_invalid_config_values_fail() {
    mkdir -p "${HOME}/.config/wt"
    echo "WT_AUTO_INSTALL=maybe" >"${HOME}/.config/wt/config"
    wt_fails new x || return 1
    assert_contains "$ERR" "WT_AUTO_INSTALL must be true or false" || return 1

    echo "WT_INSTALL_NICE=99" >"${HOME}/.config/wt/config"
    wt_fails new y || return 1
    assert_contains "$ERR" "WT_INSTALL_NICE"
}

test_config_files_are_not_executed() {
    mkdir -p "${HOME}/.config/wt"
    # shellcheck disable=SC2016 # the $(...) must reach wt unexpanded
    printf 'touch %s/pwned\nWT_FETCH=$(touch %s/pwned2)\nWT_UNKNOWN=1\n' "$TEST_TMP" "$TEST_TMP" >"${HOME}/.config/wt/config"
    run_wt new safe
    assert_missing "${TEST_TMP}/pwned" && assert_missing "${TEST_TMP}/pwned2" &&
        assert_contains "$ERR" "Ignoring unknown setting WT_UNKNOWN"
}

test_install_autodetects_npm_ci_with_lockfile() {
    printf '{"name":"x"}\n' >"${REPO}/package.json"
    printf '{}\n' >"${REPO}/package-lock.json"
    git -C "$REPO" add -A && git -C "$REPO" commit -q -m pkg

    wt_ok new inst || return 1
    assert_eq "$(cat "${REPO}/.worktrees/inst/install.log")" "npm ci" &&
        assert_contains "$ERR" "Dependencies installed"
}

test_install_flags_override_config() {
    printf '{"name":"x"}\n' >"${REPO}/package.json"
    git -C "$REPO" add -A && git -C "$REPO" commit -q -m pkg

    wt_ok new skipped --no-install || return 1
    assert_missing "${REPO}/.worktrees/skipped/install.log" || return 1

    WT_AUTO_INSTALL=false wt_ok new forced --install || return 1
    assert_eq "$(cat "${REPO}/.worktrees/forced/install.log")" "npm install"
}

test_install_custom_command_and_nice() {
    WT_INSTALL_COMMAND='echo custom > custom.txt' WT_INSTALL_NICE=10 wt_ok new custom || return 1
    assert_eq "$(cat "${REPO}/.worktrees/custom/custom.txt")" "custom" &&
        assert_contains "$ERR" "Running: nice -n 10 echo custom"
}

test_install_failure_keeps_worktree() {
    WT_INSTALL_COMMAND='echo boom >&2; exit 3' wt_ok new failing || return 1
    assert_dir "${REPO}/.worktrees/failing" &&
        assert_contains "$ERR" "Dependency install failed (exit 3)" &&
        assert_contains "$ERR" "boom" &&
        assert_eq "$OUT" "" "install output stays off stdout"
}

test_detect_install_commands() {
    # shellcheck source=/dev/null
    source "$WT"
    local d="${TEST_TMP}/detect"

    mkdir -p "$d" && printf '[project]\nname = "x"\n# we used poetry once\n' >"${d}/pyproject.toml"
    assert_eq "$(wt_detect_install_command "$d")" "uv venv --quiet .venv && uv pip install --python .venv/bin/python -e ." "poetry mention is not poetry" || return 1

    printf '[tool.poetry]\nname = "x"\n' >"${d}/pyproject.toml"
    assert_eq "$(wt_detect_install_command "$d")" "poetry install" || return 1

    rm "${d}/pyproject.toml" && touch "${d}/requirements.txt" "${d}/package.json" "${d}/yarn.lock" "${d}/go.mod"
    assert_eq "$(wt_detect_install_command "$d")" \
        "yarn install && uv venv --quiet .venv && uv pip install --python .venv/bin/python -r requirements.txt && go mod download" "all ecosystems" || return 1

    PATH="/usr/bin:/bin" assert_eq "$(PATH=/usr/bin:/bin wt_detect_install_command "$d")" \
        "yarn install && python3 -m venv .venv && .venv/bin/python -m pip install -r requirements.txt && go mod download" "pip fallback without uv" || return 1

    local empty="${TEST_TMP}/empty" && mkdir -p "$empty"
    assert_eq "$(wt_detect_install_command "$empty")" ""
}

test_copy_files_keeps_directories() {
    wt_ok init || return 1
    printf '.env*\nconfig/local.json\n**/secrets.txt\n' >"${REPO}/.worktrees/.wt-copy"
    echo "SECRET=1" >"${REPO}/.env"
    echo "LOCAL=1" >"${REPO}/.env.local"
    mkdir -p "${REPO}/config" "${REPO}/deep/er"
    echo '{}' >"${REPO}/config/local.json"
    echo "s" >"${REPO}/deep/er/secrets.txt"
    printf '.env*\nconfig/local.json\nsecrets.txt\n' >"${REPO}/.gitignore"
    git -C "$REPO" add .gitignore && git -C "$REPO" commit -q -m ignore

    wt_ok new copy || return 1
    local wt_path="${REPO}/.worktrees/copy"
    assert_file "${wt_path}/.env" &&
        assert_file "${wt_path}/.env.local" &&
        assert_file "${wt_path}/config/local.json" &&
        assert_missing "${wt_path}/local.json" &&
        assert_file "${wt_path}/deep/er/secrets.txt"
}

test_open_prints_only_path_on_stdout() {
    wt_ok new opened --open || return 1
    assert_eq "$OUT" "${REPO}/.worktrees/opened"
}

test_new_hook_runs_with_output_on_stderr() {
    wt_ok init || return 1
    # shellcheck disable=SC2016 # hook script text
    printf '#!/usr/bin/env bash\necho "hook $2" ; touch "$1/hooked"\n' >"${REPO}/.worktrees/.wt-hooks.d/new.sh"
    wt_ok new hooked --open || return 1
    assert_file "${REPO}/.worktrees/hooked/hooked" &&
        assert_contains "$ERR" "hook hooked" &&
        assert_eq "$OUT" "${REPO}/.worktrees/hooked"
}

test_list_table_and_json() {
    wt_ok new one || return 1
    wt_ok new two/b --base origin/main || return 1

    wt_ok list || return 1
    assert_contains "$OUT" "one" && assert_contains "$OUT" "two/b" && assert_contains "$OUT" "origin/main" || return 1

    wt_ok list --json || return 1
    local parsed
    parsed="$(printf '%s' "$OUT" | python3 -c '
import json, sys
items = json.load(sys.stdin)
print(";".join(sorted("|".join(i[k] for k in ("name", "branch", "base", "path")) for i in items)))
print(all(i["created"] for i in items))
')" || {
        fail "list --json is not valid JSON: $OUT"
        return 1
    }
    assert_eq "$parsed" "one|one|main|${REPO}/.worktrees/one;two-b|two/b|origin/main|${REPO}/.worktrees/two-b
True"
}

test_list_json_empty() {
    wt_ok list --json || return 1
    assert_eq "$OUT" "[]"
}

test_path_command() {
    wt_ok new p || return 1
    wt_ok path || return 1
    assert_eq "$OUT" "$REPO" || return 1
    wt_ok path p || return 1
    assert_eq "$OUT" "${REPO}/.worktrees/p" || return 1
    WT_CWD="${REPO}/.worktrees/p" wt_ok path || return 1
    assert_eq "$OUT" "$REPO" "repo root from inside a worktree" || return 1
    wt_fails path nope || return 1
    wt_fails path .wt-hooks.d
}

test_attach_and_detach() {
    wt_ok new att || return 1
    wt_ok attach att || return 1
    assert_eq "$OUT" "${REPO}/.worktrees/att" || return 1
    WT_CWD="${REPO}/.worktrees/att" wt_ok detach || return 1
    assert_eq "$OUT" "$REPO"
}

test_rm_needs_yes_without_terminal() {
    wt_ok new keep || return 1
    wt_fails rm keep || return 1
    assert_contains "$ERR" "re-run with -y" && assert_dir "${REPO}/.worktrees/keep"
}

test_rm_removes_clean_branch() {
    wt_ok new clean || return 1
    wt_ok rm clean -y || return 1
    assert_missing "${REPO}/.worktrees/clean" && assert_branch_missing clean
}

test_rm_removes_pushed_branch() {
    wt_ok new pushed || return 1
    commit_file "${REPO}/.worktrees/pushed" work.txt
    git -C "${REPO}/.worktrees/pushed" push -q -u origin pushed
    wt_ok rm pushed -y || return 1
    assert_branch_missing pushed
}

test_rm_refuses_unpushed_commits_unless_forced() {
    wt_ok new work || return 1
    commit_file "${REPO}/.worktrees/work" work.txt
    wt_fails rm work -y || return 1
    assert_contains "$ERR" "1 commit(s)" && assert_branch_exists work || return 1
    wt_ok rm work -y --force || return 1
    assert_branch_missing work
}

test_rm_refuses_dirty_worktree_unless_forced() {
    wt_ok new dirty || return 1
    echo change >"${REPO}/.worktrees/dirty/new.txt"
    wt_fails rm dirty -y || return 1
    assert_contains "$ERR" "uncommitted or untracked" && assert_dir "${REPO}/.worktrees/dirty" || return 1
    wt_ok rm dirty -y --force || return 1
    assert_missing "${REPO}/.worktrees/dirty"
}

test_rm_inside_worktree_prints_repo_root() {
    wt_ok new inside || return 1
    WT_CWD="${REPO}/.worktrees/inside" wt_ok rm inside -y || return 1
    assert_eq "$OUT" "$REPO"
}

test_merge_squash_without_terminal_uses_default_message() {
    wt_ok new m || return 1
    commit_file "${REPO}/.worktrees/m" merged.txt
    wt_ok merge m || return 1
    assert_file "${REPO}/merged.txt" &&
        assert_eq "$(git -C "$REPO" log -1 --format=%s)" "Merge m" &&
        assert_missing "${REPO}/.worktrees/m" && assert_branch_missing m
}

test_merge_with_uncommitted_changes_needs_yes() {
    wt_ok new mc || return 1
    commit_file "${REPO}/.worktrees/mc" tracked.txt
    echo edit >>"${REPO}/.worktrees/mc/tracked.txt"

    wt_fails merge mc -m "msg" || return 1
    assert_contains "$ERR" "re-run with -y" &&
        assert_eq "$(git -C "$REPO" status --porcelain)" "" "main checkout untouched" &&
        assert_dir "${REPO}/.worktrees/mc" || return 1

    wt_ok merge mc -m "msg" -y || return 1
    assert_eq "$(cat "${REPO}/tracked.txt")" "tracked.txt
edit" && assert_eq "$(git -C "$REPO" log -1 --format=%s)" "msg"
}

test_merge_no_ff_and_into() {
    wt_ok new nf || return 1
    commit_file "${REPO}/.worktrees/nf" nf.txt
    wt_ok merge nf --no-ff --into release --keep || return 1
    assert_eq "$(git -C "$REPO" symbolic-ref --short HEAD)" "release" &&
        assert_eq "$(git -C "$REPO" rev-list --count --merges HEAD)" "1" &&
        assert_dir "${REPO}/.worktrees/nf"
}

test_prune_removes_worktrees_with_gone_upstream() {
    wt_ok new gone || return 1
    commit_file "${REPO}/.worktrees/gone" g.txt
    git -C "${REPO}/.worktrees/gone" push -q -u origin gone
    wt_ok new alive || return 1
    commit_file "${REPO}/.worktrees/alive" a.txt
    git -C "${REPO}/.worktrees/alive" push -q -u origin alive
    wt_ok new local-only || return 1
    git -C "$ORIGIN" branch -D gone >/dev/null

    wt_ok prune --fetch --dry-run || return 1
    assert_contains "$ERR" "gone (gone)" && assert_dir "${REPO}/.worktrees/gone" || return 1

    wt_fails prune || return 1
    assert_contains "$ERR" "re-run with -y" || return 1

    wt_ok prune -y || return 1
    assert_missing "${REPO}/.worktrees/gone" && assert_branch_missing gone &&
        assert_dir "${REPO}/.worktrees/alive" && assert_dir "${REPO}/.worktrees/local-only"
}

test_prune_skips_dirty_unless_forced() {
    wt_ok new dg || return 1
    git -C "${REPO}/.worktrees/dg" push -q -u origin dg
    git -C "$ORIGIN" branch -D dg >/dev/null
    echo wip >"${REPO}/.worktrees/dg/wip.txt"

    wt_ok prune --fetch -y || return 1
    assert_contains "$ERR" "Skipping dg" && assert_dir "${REPO}/.worktrees/dg" || return 1
    wt_ok prune -y --force || return 1
    assert_missing "${REPO}/.worktrees/dg"
}

test_prune_nothing() {
    wt_ok prune || return 1
    assert_contains "$ERR" "Nothing to prune"
}

test_meta_is_valid_json() {
    wt_ok new meta --base origin/main || return 1
    python3 -m json.tool "${REPO}/.worktrees/meta/.wt-meta.json" >/dev/null || fail "meta is not JSON"
}

test_help_for_every_command() {
    local cmd
    for cmd in init new list path attach detach merge rm prune uninstall; do
        wt_ok help "$cmd" || return 1
        assert_contains "$OUT" "wt ${cmd}" || return 1
    done
    wt_ok new --help || return 1
    assert_contains "$OUT" "--no-install" || return 1
    wt_ok --version || return 1
    assert_contains "$OUT" "wt version"
}

test_unknown_command_and_option_fail() {
    wt_fails frobnicate || return 1
    wt_fails new x --bogus
}

test_not_a_repo() {
    WT_CWD="$TEST_TMP" wt_fails list || return 1
    assert_contains "$ERR" "Not in a git repository"
}

test_installer_has_no_wtp_and_correct_urls() {
    local file
    for file in "$WT" "${ROOT}/install.sh" "${ROOT}/README.md"; do
        if grep -qw "wtp" "$file"; then
            fail "${file} still mentions wtp"
            return 1
        fi
        assert_not_contains "$(cat "$file")" "gitlab" "$file" || return 1
    done
}

test_shell_wrapper_changes_directory() {
    (
        # shellcheck disable=SC2030 # PATH change is meant to stay in this subshell
        export PATH="${ROOT}:${PATH}"
        # shellcheck source=/dev/null
        source "${ROOT}/wt.sh"
        cd "$REPO" || exit 1
        wt new wrapped --open </dev/null 2>/dev/null || exit 1
        [[ "$PWD" == "${REPO}/.worktrees/wrapped" ]] || { fail "new --open: PWD is $PWD"; exit 1; }
        wt detach </dev/null 2>/dev/null || exit 1
        [[ "$PWD" == "$REPO" ]] || { fail "detach: PWD is $PWD"; exit 1; }
        wt attach wrapped </dev/null 2>/dev/null || exit 1
        wt rm wrapped -y </dev/null 2>/dev/null || exit 1
        [[ "$PWD" == "$REPO" ]] || { fail "rm from inside: PWD is $PWD"; exit 1; }
    )
}

test_installer_is_non_interactive_and_idempotent() {
    local out
    out="$(bash "${ROOT}/install.sh" </dev/null 2>&1)" || {
        fail "install.sh failed: $out"
        return 1
    }
    bash "${ROOT}/install.sh" </dev/null >/dev/null 2>&1 || return 1
    assert_file "${HOME}/.local/bin/wt" &&
        assert_file "${HOME}/.local/share/bash-completion/completions/wt" &&
        assert_file "${HOME}/.local/share/wt/wt.sh" &&
        assert_eq "$(grep -c 'wt.sh' "${HOME}/.bashrc")" "1" "wrapper sourced once" &&
        assert_eq "$("${HOME}/.local/bin/wt" --version)" "wt version 1.1.0"
}

test_completion() {
    local bash_completion=/usr/share/bash-completion/bash_completion
    if [[ ! -f "$bash_completion" ]]; then
        printf '    (skipped: bash-completion not installed)\n' >&2
        return 0
    fi
    wt_ok new comp-one || return 1
    git -C "$REPO" branch other-branch
    (
        cd "$REPO" || exit 1
        # shellcheck source=/dev/null
        source "$bash_completion" 2>/dev/null
        # shellcheck source=/dev/null
        source "${ROOT}/completions/wt.bash"
        complete_words() {
            COMP_WORDS=("$@")
            COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
            COMP_LINE="${COMP_WORDS[*]}"
            COMP_POINT=${#COMP_LINE}
            COMPREPLY=()
            _wt_completions
            printf '%s ' "${COMPREPLY[@]}"
        }
        assert_contains "$(complete_words wt pr)" "prune" &&
            assert_contains "$(complete_words wt rm "")" "comp-one" &&
            assert_contains "$(complete_words wt new oth)" "other-branch" &&
            assert_contains "$(complete_words wt new x --no-)" "--no-install" &&
            assert_contains "$(complete_words wt list --)" "--json"
    )
}

#######################################
# Runner
#######################################

# shellcheck disable=SC2031 # the subshell PATH change above is intentional
ORIG_PATH="$PATH"

mapfile -t TESTS < <(declare -F | awk '{print $3}' | grep '^test_' | grep -- "${FILTER}")

for test_name in "${TESTS[@]}"; do
    setup
    if (set +e; "$test_name"); then
        PASSED=$((PASSED + 1))
        printf 'ok   %s\n' "$test_name"
    else
        FAILED=$((FAILED + 1))
        FAILED_NAMES+=("$test_name")
        printf 'FAIL %s\n' "$test_name"
    fi
    teardown
done

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
if [[ $FAILED -gt 0 ]]; then
    printf 'Failed: %s\n' "${FAILED_NAMES[*]}"
    exit 1
fi
