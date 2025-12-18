# wt shell wrapper - source this in your .bashrc
# This wrapper allows 'wt attach', 'wt new --open', and 'wt rm' to change directory

wt() {
    case "$1" in
        attach)
            local path
            path="$(command wt "$@")" || return $?
            [[ -n "$path" && -d "$path" ]] && cd "$path"
            ;;
        new)
            # Check if --open flag is present
            if [[ " $* " =~ " --open " ]]; then
                local path
                path="$(command wt "$@")" || return $?
                [[ -n "$path" && -d "$path" ]] && cd "$path"
            else
                command wt "$@"
            fi
            ;;
        rm|remove)
            # rm outputs repo root if we were inside the removed worktree
            local path
            path="$(command wt "$@")" || return $?
            [[ -n "$path" && -d "$path" ]] && cd "$path"
            ;;
        detach)
            local path
            path="$(command wt "$@")" || return $?
            [[ -n "$path" && -d "$path" ]] && cd "$path"
            ;;
        *)
            command wt "$@"
            ;;
    esac
}
