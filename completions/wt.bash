# shellcheck shell=bash
# Bash completion for wt (Git Worktree Manager)

# Names of the worktrees under .worktrees/ of the current repository.
_wt_worktrees() {
    local common root
    common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return
    root="$(dirname "$common")"
    if [[ -d "${root}/.worktrees" ]]; then
        find "${root}/.worktrees" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -printf '%f\n' 2>/dev/null
    fi
}

# Local branches plus remote branches without their remote prefix
# (wt new checks out an existing branch of that name).
_wt_branches() {
    {
        git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null
        git for-each-ref --format='%(refname:lstrip=3)' refs/remotes 2>/dev/null | grep -vx HEAD
    } | sort -u
}

# Refs usable as --base.
_wt_refs() {
    git for-each-ref --format='%(refname:short)' refs/heads refs/remotes 2>/dev/null
}

_wt_completions() {
    local cur prev words cword
    _init_completion || return

    local commands="init new list path attach detach merge rm prune uninstall help"

    if [[ $cword -eq 1 ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$commands" -- "$cur")
        return
    fi

    local cmd="${words[1]}"

    case "$prev" in
        --base)
            mapfile -t COMPREPLY < <(compgen -W "$(_wt_refs)" -- "$cur")
            return
            ;;
        --into)
            mapfile -t COMPREPLY < <(compgen -W "$(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null)" -- "$cur")
            return
            ;;
        --message | -m)
            COMPREPLY=()
            return
            ;;
    esac

    local flags=""
    case "$cmd" in
        new)
            flags="--base --fetch --no-fetch --install --no-install --no-validate --open"
            if [[ "$cur" != -* ]]; then
                mapfile -t COMPREPLY < <(compgen -W "$(_wt_branches)" -- "$cur")
                return
            fi
            ;;
        list | ls) flags="--json" ;;
        path | attach)
            if [[ $cword -eq 2 ]]; then
                mapfile -t COMPREPLY < <(compgen -W "$(_wt_worktrees)" -- "$cur")
                return
            fi
            ;;
        merge)
            flags="--into --message -m --no-ff --keep -y --yes"
            ;;
        rm | remove)
            flags="-y --yes -f --force"
            ;;
        prune) flags="--fetch --no-fetch -n --dry-run -y --yes -f --force" ;;
        uninstall) flags="-y --yes" ;;
        help)
            mapfile -t COMPREPLY < <(compgen -W "$commands" -- "$cur")
            return
            ;;
    esac

    if [[ "$cur" == -* || -z "$flags" ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$flags" -- "$cur")
    elif [[ "$cmd" == merge || "$cmd" == rm || "$cmd" == remove ]]; then
        mapfile -t COMPREPLY < <(compgen -W "$(_wt_worktrees)" -- "$cur")
    else
        mapfile -t COMPREPLY < <(compgen -W "$flags" -- "$cur")
    fi
}

complete -F _wt_completions wt
