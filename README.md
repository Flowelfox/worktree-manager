# wt - Git Worktree Manager

A bash CLI for managing git worktrees with tmux integration.

## Features

- Create isolated worktrees in `.worktrees/` directory
- Automatic dependency installation detection (npm, pnpm, yarn, bun, poetry, uv, pip, cargo, go, bundle)
- Tmux pane renaming for easy navigation
- Per-repo configuration for file copying and hooks
- Squash merge (default) or regular merge with automatic cleanup
- Tracks base branch metadata for each worktree

## Installation

```bash
git clone https://gitlab.com/flowelfox/worktree-manager.git
cd worktree-manager
./install.sh
```

Or download and run:

```bash
curl -O https://gitlab.com/flowelfox/worktree-manager/-/raw/main/install.sh
bash install.sh
```

The installer will:
- Copy `wt` to `~/.local/bin/`
- Install bash completion to `~/.local/share/bash-completion/completions/`
- Install shell wrapper to `~/.local/share/wt/wt.sh`
- Add the wrapper source to `~/.bashrc`

### Requirements

- Bash 4+
- Git

## Quick Start

```bash
# Initialize in your repo
cd ~/projects/myapp
wt init

# Create a new worktree
wt new my-feature --open

# Work on your feature...

# List worktrees
wt list

# Merge and cleanup
wt merge my-feature --message "Add new feature"
```

## Commands

### `wt init`

Initialize `.worktrees/` structure in a repository.

```bash
wt init
```

Creates:
- `.worktrees/.wt-copy` - file patterns to copy to new worktrees
- `.worktrees/.wt-hooks.d/` - hook scripts (new.sh, attach.sh, merge.sh)

Also adds `.worktrees/` and `.wt-meta.json` to `.git/info/exclude`.

### `wt new <branch>`

Create a new worktree with a new branch.

```bash
wt new <branch> [--open] [--base <branch>]
```

**Options:**
- `--open` - Change to worktree directory and rename tmux pane
- `--base <branch>` - Base branch to create from (default: current branch)

**What it does:**
1. Creates worktree in `.worktrees/<name>/`
2. Creates new branch from base
3. Writes `.wt-meta.json` with base branch and creation time
4. Copies files matching patterns in `.wt-copy`
5. Auto-detects and runs package manager install
6. Runs `new.sh` hook if present

**Examples:**
```bash
wt new my-feature
wt new bugfix-login --open
wt new api-refactor --base main
```

### `wt list`

List all worktrees managed by wt.

```bash
wt list
```

Output shows name, branch, base branch, and path for each worktree.

### `wt attach <name>`

Switch to a worktree directory.

```bash
wt attach <name>
```

Changes to the worktree directory and renames the tmux pane to `repo:branch`.

### `wt detach`

Return to the main repository from inside a worktree.

```bash
wt detach
```

Changes back to the main repo directory and updates tmux pane name.

### `wt merge <name>`

Merge a worktree branch and clean up.

```bash
wt merge <name> [--into <branch>] [--message "msg"] [--no-ff] [--keep]
```

**Options:**
- `--into <branch>` - Merge into this branch instead of base (creates if doesn't exist)
- `--message, -m` - Commit message for squash merge (prompts if not provided)
- `--no-ff` - Use merge commit instead of squash
- `--keep` - Don't delete worktree and branch after merge

**What it does:**
1. Checks for uncommitted changes (offers to commit them)
2. Checks for untracked files (offers to add and commit)
3. Runs `merge.sh` hook
4. Switches main worktree to target branch
5. Squash merges (or regular merge with `--no-ff`)
6. Removes worktree and deletes branch (unless `--keep`)

**Examples:**
```bash
wt merge my-feature --message "Add user authentication"
wt merge bugfix --no-ff
wt merge experiment --keep
wt merge hotfix --into release-v2
```

### `wt rm <name>`

Remove a worktree without merging.

```bash
wt rm <name> [-y]
```

**Options:**
- `-y, --yes` - Skip confirmation prompt

Removes the worktree directory and deletes the branch. If you're inside the worktree being removed, automatically returns to main repo.

### `wt uninstall`

Remove wt from the system.

```bash
wt uninstall [-y]
```

Removes the script, completions, and shell wrapper.

### `wt help [command]`

Show help for all commands or a specific command.

```bash
wt help
wt help merge
```

## Configuration

### `.worktrees/.wt-copy`

File patterns to copy to new worktrees (glob patterns supported):

```
# Copy environment files
.env*

# Copy docker overrides
docker-compose.override.yml
```

### `.worktrees/.wt-hooks.d/`

Hook scripts that run at specific points:

| Hook | When |
|------|------|
| `new.sh` | After creating worktree and installing dependencies |
| `attach.sh` | Before changing to worktree directory |
| `merge.sh` | Before merging worktree branch |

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

# Start docker services
cd "$worktree_path"
docker-compose up -d
```

## Auto-Detection

`wt new` automatically detects and runs the appropriate install command:

| Detection | Command |
|-----------|---------|
| `package.json` + `pnpm-lock.yaml` | `pnpm install` |
| `package.json` + `yarn.lock` | `yarn install` |
| `package.json` + `bun.lockb` | `bun install` |
| `package.json` | `npm install` |
| `pyproject.toml` (with poetry) | `poetry install` |
| `pyproject.toml` + `uv.lock` | `uv sync` |
| `pyproject.toml` | `pip install -e .` |
| `Cargo.toml` | `cargo build` |
| `go.mod` | `go mod download` |
| `Gemfile` | `bundle install` |

## Tmux Integration

When using `--open` or `attach`:
- Renames the current tmux pane to `repo:branch`
- Changes to the worktree directory

When using `detach`:
- Returns to main repo
- Updates pane name to `repo:main-branch`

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
