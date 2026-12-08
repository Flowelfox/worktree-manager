# shellcheck shell=bash
# wt shell wrapper - source this in your .bashrc
# Lets 'wt attach', 'wt detach', 'wt new --open' and 'wt rm' change your shell's directory:
# wt prints the target path on stdout (all messages go to stderr).

wt() {
    local path
    case "$1" in
        attach | detach)
            path="$(command wt "$@")" || return $?
            if [[ -n "$path" && -d "$path" ]]; then
                cd "$path" || return
            fi
            ;;
        new)
            if [[ " $* " =~ " --open " ]]; then
                path="$(command wt "$@")" || return $?
                if [[ -n "$path" && -d "$path" ]]; then
                    cd "$path" || return
                fi
            else
                command wt "$@"
            fi
            ;;
        rm | remove)
            # rm prints the repo root only if we were inside the removed worktree
            path="$(command wt "$@")" || return $?
            if [[ -n "$path" && -d "$path" ]]; then
                cd "$path" || return
            fi
            ;;
        *)
            command wt "$@"
            ;;
    esac
}
