# wt - Git Worktree Manager

A bash CLI for managing git worktrees with tmux integration. Work on several
branches of a repository at once, each in its own directory under `.worktrees/`.

## Features

- Create isolated worktrees in `.worktrees/`, for new or existing (local or remote) branches
- Optional dependency installation with auto-detection (npm, pnpm, yarn, bun, poetry, uv, pip, pipenv, cargo, go, bundle), a custom command and low CPU priority
- Per-user and per-repo settings, file copying and hooks
- Safe removal: refuses to drop uncommitted work or commits that exist nowhere else
- `wt prune` cleans up worktrees whose branch was merged and deleted on the remote
- Script-friendly: messages on stderr, data on stdout, `wt path`, `wt list --json`, never waits for input without a terminal
- Squash merge (default) or regular merge with automatic cleanup
- Tmux pane renaming for easy navigation

## Installation

```bash
git clone https://github.com/Flowelfox/worktree-manager.git
cd worktree-manager
./install.sh
```

The installer will:
- Copy `wt` to `~/.local/bin/`
- Install bash completion to `~/.local/share/bash-completion/completions/`
- Install shell wrapper to `~/.local/share/wt/wt.sh`
- Add the wrapper source to `~/.bashrc`

### Requirements

- Bash 4+
- Git 2.31+

## Quick Start

```bash
# Initialize in your repo (wt new also does this on first use)
cd ~/projects/myapp
wt init

# Create a worktree for a new branch, starting from the latest origin/main
wt new fix/login-bug --base origin/main --fetch --open

# Work, commit, push
git push -u origin fix/login-bug

# Reopen an existing branch (local or remote) in its own worktree
wt new feature/api

# List worktrees
wt list

# Remove a worktree once its branch is pushed or merged
wt rm fix-login-bug -y

# Or remove every worktree whose remote branch was deleted after merging
wt prune --fetch -y
```

## Commands

### `wt init`

Initialize `.worktrees/` in a repository.

Creates:
- `.worktrees/.wt-config` - repo settings (see [Configuration](#configuration))
- `.worktrees/.wt-copy` - file patterns to copy to new worktrees
- `.worktrees/.wt-hooks.d/` - hook scripts (`new.sh`, `attach.sh`, `merge.sh`)

Also adds `.worktrees/` and `.wt-meta.json` to `.git/info/exclude`. Running it
again adds any missing default files.

### `wt new <branch>`

Create a worktree.

```bash
wt new <branch> [--base <ref>] [--fetch] [--install|--no-install] [--no-validate] [--open]
```

**Options:**
- `--base <ref>` - base for a new branch (default: `WT_DEFAULT_BASE`, else the current branch)
- `--fetch` / `--no-fetch` - run `git fetch --all --prune` first (default: `WT_FETCH`)
- `--install` / `--no-install` - run the install command or not (default: `WT_AUTO_INSTALL`)
- `--no-validate` - skip the `WT_BRANCH_TYPES` check
- `--open` - print the path on stdout (the shell wrapper changes into it) and rename the tmux pane

**Which branch:**
1. If `<branch>` exists locally, it is checked out.
2. Else, if it exists on a remote (`origin` first), a local branch tracking it is created.
3. Else a new branch is created from the base **without upstream tracking**, so
   `git push` can never go to the base branch by accident. Push it with
   `git push -u origin <branch>`.

**Then it:**
1. Writes `.wt-meta.json` with the base and creation time
2. Copies files matching `.wt-copy`, keeping their directories
3. Runs the install command (unless disabled); a failure is reported but keeps the worktree
4. Runs the `new.sh` hook

The directory name is the branch name with `/` replaced by `-`
(`fix/login-bug` → `.worktrees/fix-login-bug`). With `WT_BRANCH_TYPES` set, the
type prefix is dropped (`fix/login-bug` → `.worktrees/login-bug`).

### `wt list`

```bash
wt list [--json]
```

Shows name, branch, base and path for each worktree. `--json` prints an array of
`{name, branch, base, created, path}` with absolute paths.

### `wt path [name]`

Prints the absolute path of a worktree, or of the main repository without a
name. Works from inside any worktree and fails if the worktree doesn't exist.

```bash
cd "$(wt path fix-login-bug)"
```

### `wt attach <name>`

Runs the `attach.sh` hook, renames the tmux pane to `repo:branch` and, with the
shell wrapper, changes to the worktree directory.

### `wt detach`

Returns to the main repository from inside a worktree (with the shell wrapper)
and updates the tmux pane name.

### `wt merge <name>`

Merge a worktree branch locally and clean up.

```bash
wt merge <name> [--into <branch>] [--message "msg"] [--no-ff] [--keep] [-y]
```

**Options:**
- `--into <branch>` - merge into this branch instead of the base (created from the base if missing)
- `--message, -m` - commit message for the squash merge (asked for; `Merge <branch>` without a terminal)
- `--no-ff` - use a merge commit instead of squash
- `--keep` - don't delete the worktree and branch after the merge
- `-y, --yes` - commit uncommitted/untracked changes without asking

**What it does:**
1. Offers to commit uncommitted changes and untracked files
2. Runs the `merge.sh` hook
3. Switches the main worktree to the target branch
4. Squash merges (or merges with `--no-ff`)
5. Removes the worktree and deletes the branch (unless `--keep`)

For pull-request workflows, push the branch instead and use `wt rm` or
`wt prune` once the pull request is merged.

### `wt rm <name>`

Remove a worktree and its branch without merging.

```bash
wt rm <name> [-y] [--force]
```

**Options:**
- `-y, --yes` - skip the confirmation prompt (required without a terminal)
- `-f, --force` - remove even with uncommitted changes, or commits that are on no
  remote and not merged into the base (they are lost)

If you're inside the worktree being removed, the shell wrapper returns you to the main repo.

### `wt prune`

Remove worktrees whose upstream branch is gone.

```bash
wt prune [--fetch] [--dry-run] [-y] [--force]
```

A branch pushed with `-u` whose remote branch was deleted (for example when its
pull request was merged) shows as gone after a fetch. `wt prune` removes its
worktree and local branch. Worktrees with uncommitted changes are skipped
unless `--force` is given.

### `wt uninstall`

```bash
wt uninstall [-y]
```

Removes the script, completions and shell wrapper.

### `wt help [command]`

Show help for all commands or one command (`wt <command> --help` works too).

## Configuration

Settings are `KEY=value` lines. They are read, never executed as shell code.
Later sources win:

1. Defaults
2. User config: `~/.config/wt/config` (`$XDG_CONFIG_HOME/wt/config`, or the path in `$WT_CONFIG`)
3. Repo config: `.worktrees/.wt-config`
4. Environment variables with the same name
5. Command-line flags

| Setting | Default | Meaning |
|---------|---------|---------|
| `WT_AUTO_INSTALL` | `true` | Run the install command in new worktrees |
| `WT_INSTALL_COMMAND` | (empty) | Run this instead of the auto-detected command, e.g. `npm ci` |
| `WT_INSTALL_NICE` | (empty) | Run installs with this niceness (0-19) |
| `WT_DEFAULT_BASE` | (empty) | Base for new branches, e.g. `origin/main` (default: current branch) |
| `WT_FETCH` | `false` | `git fetch --all --prune` before `wt new` and `wt prune` |
| `WT_BRANCH_TYPES` | (empty) | e.g. `"feature fix docs"`: require `<type>/` branch names and drop the prefix from directory names |

Example `~/.config/wt/config` for a shared server where installs must stay light:

```
WT_AUTO_INSTALL=false
WT_INSTALL_NICE=15
WT_FETCH=true
```

Example `.worktrees/.wt-config` for one repository:

```
WT_DEFAULT_BASE=origin/develop
WT_AUTO_INSTALL=true
WT_INSTALL_COMMAND="npm ci"
```

### `.worktrees/.wt-copy`

File patterns to copy to new worktrees, relative to the repo root. Globs and `**` are supported,
and files keep their directories (`config/local.json` is copied to `<worktree>/config/local.json`):

```
# Copy environment files
.env*

# Copy local config
config/local.json
**/secrets.txt
```

### `.worktrees/.wt-hooks.d/`

Executable hook scripts that run at specific points. Their output goes to stderr.

| Hook | When |
|------|------|
| `new.sh` | After creating the worktree and installing dependencies |
| `attach.sh` | Before changing to the worktree directory |
| `merge.sh` | Before merging the worktree branch |

**Hook signature:**
```bash
#!/usr/bin/env bash
worktree_path="$1"
branch="$2"

# Your custom logic here
```

**Example `new.sh`:**
```bash
#!/usr/bin/env bash
worktree_path="$1"

# Reuse the main checkout's node_modules instead of installing
ln -s "$(wt path)/node_modules" "$worktree_path/node_modules"
```

## Auto-Detection

Unless `WT_INSTALL_COMMAND` is set, `wt new` detects every ecosystem at the
worktree root and runs their commands one after another:

| Detection | Command |
|-----------|---------|
| `package.json` + `pnpm-lock.yaml` | `pnpm install` |
| `package.json` + `yarn.lock` | `yarn install` |
| `package.json` + `bun.lockb` / `bun.lock` | `bun install` |
| `package.json` + `package-lock.json` | `npm ci` |
| `package.json` | `npm install` |
| `pyproject.toml` + `poetry.lock` or `[tool.poetry]` | `poetry install` |
| `pyproject.toml` + `uv.lock` | `uv sync` |
| `pyproject.toml` | `.venv` + `pip install -e .` |
| `requirements.txt` | `.venv` + `pip install -r requirements.txt` |
| `Pipfile` | `pipenv install` |
| `Cargo.toml` | `cargo build` |
| `go.mod` | `go mod download` |
| `Gemfile` | `bundle install` |

Python installs go into a `.venv` inside the worktree (created with `uv` if
available, else `python3 -m venv`), because a bare `pip install` is refused
outside a virtualenv on Debian/Ubuntu.

## Scripts and agents

- Messages go to stderr; stdout carries only data (`wt path`, `wt list`, and the path printed by `--open`, `attach`, `detach`).
- Without a terminal, `wt` never waits for input: prompts that need an answer fail with a hint to pass `-y`, and commit messages fall back to their defaults.
- Use absolute paths from `wt path <name>` or `wt list --json`; a `cd` in one command does not carry over to the next.

## Tmux Integration

When using `--open` or `attach`:
- Renames the current tmux pane to `repo:branch`
- Changes to the worktree directory (with the shell wrapper)

When using `detach`:
- Returns to the main repo
- Updates the pane name to `repo:main-branch`

`wt merge` and `wt rm` close a tmux window named `repo:branch` if one exists.

## Development

```bash
tests/run.sh            # run the test suite (needs git and python3)
tests/run.sh prune      # run tests whose name contains "prune"
shellcheck wt install.sh wt.sh completions/wt.bash tests/run.sh
```

## Uninstallation

```bash
wt uninstall
```

Or manually:
```bash
rm ~/.local/bin/wt
rm ~/.local/share/bash-completion/completions/wt
rm ~/.local/share/wt/wt.sh
# Remove the source line from ~/.bashrc
```

## License

MIT
