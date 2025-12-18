# wt - Git Worktree Manager

A bash CLI for managing git worktrees with tmux and Claude Code integration.

## Features

- Create isolated worktrees for parallel development
- Automatic dependency installation (npm, poetry, cargo, go, etc.)
- Tmux integration with Claude Code
- Per-repo hooks for custom setup
- File copying (`.env`, configs) to new worktrees
- Squash merge with automatic cleanup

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

### Requirements

- Bash 4+
- Git
- tmux (optional, for `--open` and `attach`)
- npm (optional, for wtp installation)

## Quick Start

```bash
# Initialize in your repo
cd ~/projects/myapp
wt init

# Create a new worktree
wt new feature/CD-123/user-auth --open

# Work in Claude Code...

# List worktrees
wt list

# Merge and cleanup
wt merge CD-123-user-auth --message "Add user authentication"
```

## Commands

### `wt init`

Initialize `.worktrees/` structure in a repo.

```bash
wt init
```

Creates:
- `.worktrees/.wt-copy` - File patterns to copy
- `.worktrees/.wt-hooks.d/` - Hook scripts

### `wt new <branch>`

Create a new worktree with branch.

```bash
wt new feature/CD-123/api-integration [--open] [--base main]
```

**Options:**
- `--open` - Open tmux window with Claude
- `--base <branch>` - Base branch (default: current)

**Branch types:** `feature`, `fix`, `docs`, `hotfix`, `tech-debt`

### `wt list`

List all worktrees.

```bash
wt list
```

Output:
```
NAME                    BRANCH                          BASE    PATH
CD-123-api-integration  feature/CD-123/api-integration  main    .worktrees/CD-123-api-integration
```

### `wt attach <name>`

Open worktree in tmux with Claude.

```bash
wt attach CD-123-api-integration
```

### `wt merge <name>`

Merge worktree branch and cleanup.

```bash
wt merge CD-123-api-integration [--message "msg"] [--no-ff] [--keep]
```

**Options:**
- `--message, -m` - Commit message (prompts if not provided)
- `--no-ff` - Use merge commit instead of squash
- `--keep` - Don't delete worktree/branch after merge

### `wt rm <name>`

Remove worktree without merging.

```bash
wt rm CD-456-abandoned-feature [-y]
```

**Options:**
- `-y, --yes` - Skip confirmation

### `wt uninstall`

Remove wt from system.

```bash
wt uninstall [-y]
```

## Configuration

### `.worktrees/.wt-copy`

File patterns to copy to new worktrees:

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
| `new.sh` | After creating worktree |
| `attach.sh` | Before attaching to worktree |
| `merge.sh` | Before merging worktree |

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

`wt new` automatically detects and runs:

| File | Command |
|------|---------|
| `package.json` + `pnpm-lock.yaml` | `pnpm install` |
| `package.json` + `yarn.lock` | `yarn install` |
| `package.json` + `bun.lockb` | `bun install` |
| `package.json` | `npm install` |
| `pyproject.toml` (poetry) | `poetry install` |
| `pyproject.toml` + `uv.lock` | `uv sync` |
| `pyproject.toml` | `pip install -e .` |
| `Cargo.toml` | `cargo build` |
| `go.mod` | `go mod download` |
| `Gemfile` | `bundle install` |

## Tmux Integration

When using `--open` or `attach`:

- Creates/switches to tmux window named `repo:branch`
- Runs `claude` in the worktree directory
- If not in tmux, starts a new session

## Uninstallation

```bash
wt uninstall
```

Or manually:
```bash
rm ~/.local/bin/wt
rm ~/.local/share/bash-completion/completions/wt
```

## License

MIT
