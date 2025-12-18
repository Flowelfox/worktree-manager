# Bash completion for wt (Git Worktree Manager)

_wt_completions() {
    local cur prev words cword
    _init_completion || return

    local commands="init new list attach merge rm uninstall help"
    local branch_types="feature/ fix/ docs/ hotfix/ tech-debt/"

    # Get list of worktrees for completion
    _wt_worktrees() {
        local repo_root
        repo_root="$(git rev-parse --show-toplevel 2>/dev/null)" || return
        local worktrees_dir="${repo_root}/.worktrees"
        if [[ -d "$worktrees_dir" ]]; then
            find "$worktrees_dir" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2>/dev/null
        fi
    }

    case "${cword}" in
        1)
            # Complete commands
            COMPREPLY=($(compgen -W "$commands" -- "$cur"))
            ;;
        2)
            case "${prev}" in
                new)
                    # Suggest branch type prefixes
                    COMPREPLY=($(compgen -W "$branch_types" -- "$cur"))
                    ;;
                attach|merge|rm|remove)
                    # Complete with existing worktree names
                    COMPREPLY=($(compgen -W "$(_wt_worktrees)" -- "$cur"))
                    ;;
                help)
                    # Complete with command names for help
                    COMPREPLY=($(compgen -W "$commands" -- "$cur"))
                    ;;
                *)
                    COMPREPLY=()
                    ;;
            esac
            ;;
        *)
            # Handle flags based on command
            local cmd="${words[1]}"
            case "$cmd" in
                new)
                    case "$prev" in
                        --base)
                            # Complete with branch names
                            COMPREPLY=($(compgen -W "$(git branch --format='%(refname:short)' 2>/dev/null)" -- "$cur"))
                            ;;
                        *)
                            COMPREPLY=($(compgen -W "--open --base" -- "$cur"))
                            ;;
                    esac
                    ;;
                merge)
                    case "$prev" in
                        --message|-m)
                            # Don't complete, user needs to type message
                            COMPREPLY=()
                            ;;
                        *)
                            COMPREPLY=($(compgen -W "--message -m --no-ff --keep" -- "$cur"))
                            ;;
                    esac
                    ;;
                rm|remove)
                    COMPREPLY=($(compgen -W "-y --yes" -- "$cur"))
                    ;;
                uninstall)
                    COMPREPLY=($(compgen -W "-y --yes" -- "$cur"))
                    ;;
                *)
                    COMPREPLY=()
                    ;;
            esac
            ;;
    esac
}

complete -F _wt_completions wt
