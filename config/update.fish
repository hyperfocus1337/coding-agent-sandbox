# The update function of the chezmoi source (dot_config/fish/functions/update.fish), cut down to
# what the sandbox has: no Homebrew, gem, gup, GUI apps or host mise config.
function update --description "Update the CLI tools and agent resources of the sandbox"
    argparse --max-args=1 h/help n/dry-run -- $argv
    or return 2

    if set -q _flag_help; or not set -q argv[1]
        _update_help
        return 0
    end

    # The sandbox has each repository at its path on the Mac
    set -l repos /Users/*/Repositories/agents
    set -l sandbox $repos[1]/coding-agent-sandbox
    set -l config $repos[1]/coding-agent-config
    set -l cli pnpm uv mise
    set -l agents extensions pi-packages agent-binaries
    set -l targets
    switch $argv[1]
        case cli
            set targets $cli
        case agents
            set targets $agents
        case all
            set targets $cli $agents
        case '*'
            if not contains -- $argv[1] $cli $agents
                printf 'update: unknown target "%s"; see update --help\n' $argv[1] >&2
                return 2
            end
            set targets $argv[1]
    end

    set -l results
    set -l succeeded 0
    set -l failed 0
    set -l missing 0
    for target in $targets
        set -l cmd
        set -l run
        switch $target
            case pnpm
                set cmd pnpm update -g
            case uv
                set cmd uv tool upgrade --all
            case mise
                set cmd just --justfile $sandbox/Justfile bump
                set run _update_mise $sandbox
            case extensions
                set cmd just --justfile $config/Justfile extensions
            case pi-packages
                set cmd just --justfile $config/Justfile pi-update
            case agent-binaries
                set cmd just --justfile $sandbox/Justfile update-agents
        end

        printf '\n==> %s: %s\n' $target (string join ' ' -- (string escape -- $cmd))
        if set -q _flag_dry_run
            continue
        end
        if not command -q $cmd[1]
            set -a results "MISSING $target: $cmd[1] is not installed"
            set missing (math $missing + 1)
            continue
        end

        # Use external commands, not aliases or functions with the same name.
        if set -q run[1]
            $run $cmd
        else
            command $cmd
        end
        set -l code $status
        if test $code -eq 0
            set -a results "OK      $target"
            set succeeded (math $succeeded + 1)
        else
            set -a results "FAILED  $target: exit $code"
            set failed (math $failed + 1)
        end
    end

    if set -q _flag_dry_run
        return 0
    end
    printf '\nUpdate results:\n'
    printf '  %s\n' $results
    printf '\n%s succeeded, %s failed, %s missing.\n' $succeeded $failed $missing
    test $failed -eq 0; and test $missing -eq 0
end

# Runs the bump of the mise.toml pins, then commits the file. The first argument is this repository,
# and the others are the bump command. The original on the host commits there, because git in the
# sandbox rewrites the index of the mounted repository. The index holds stat data, which differs
# between the host and the sandbox, so the next git command on the host only checks the files again
# and writes the index once. The commit itself does not change.
function _update_mise
    set -l repo $argv[1]
    set -l commit 0
    # A local edit would end up in the bump commit, so do not commit.
    if command git -C $repo diff --quiet HEAD -- mise.toml
        set commit 1
    else
        echo "update: $repo/mise.toml has uncommitted changes, the bump is not committed" >&2
    end

    # mise writes the bumps that worked also when it fails, so commit them.
    command $argv[2..]
    set -l code $status
    if test $commit = 1; and not command git -C $repo diff --quiet HEAD -- mise.toml
        command git -C $repo commit -q -m 'chore(mise): update tool versions' -- mise.toml
        or return 1
    end
    return $code
end

function _update_help
    printf '%s\n' \
        'Usage: update <target> [options]' \
        '' \
        'Categories:' \
        '  cli                 Run pnpm, uv, and mise' \
        '  agents              Run extensions, pi-packages, and agent-binaries' \
        '  all                 Run cli, then agents' \
        '' \
        'CLI tools:' \
        '  pnpm                pnpm update -g' \
        '  uv                  uv tool upgrade --all' \
        '  mise                just bump in coding-agent-sandbox: bump the mise.toml' \
        '                      pins, then commit the file; rebuild the images' \
        '                      afterwards' \
        '' \
        'Agent resources:' \
        '  extensions          just extensions in coding-agent-config' \
        '  pi-packages         just pi-update in coding-agent-config:' \
        '                      pi packages, then model catalogs' \
        '  agent-binaries      just update-agents in coding-agent-sandbox:' \
        '                      Pi, Oh My Pi, Codex, and Claude Code' \
        '' \
        'Options:' \
        '  -h, --help          Show this help' \
        '  -n, --dry-run       Print commands without running them' \
        '' \
        'Behavior:' \
        '  With no target, show help without running updates.' \
        '  Run sequentially; continue after failures and missing tools.' \
        '  Show a summary; return nonzero if any update failed or a tool was missing.'
end
