# Drive the sandbox of Docker Sandboxes: run a coding agent in a project, get a shell,
# start and stop the sandbox. cas does the same for the devcontainer, and cbx keeps its
# command forms. See docs/guides/cbx.md in coding-agent-sandbox.

# --- Entry point ---

function cbx --description "coding-agent-sandbox: run a coding agent in a project of the sandbox, manage the sandbox"

    # --- Just invocation ---

    # Repo holding the Justfile. The sbx recipes are its module sbx, and every command
    # below goes through one, so the name of the sandbox (SBX_NAME) has one owner there.
    set -l repo $HOME/Repositories/agents/coding-agent-sandbox
    set -l just just -f $repo/Justfile sbx

    # --- Preflight ---

    # Help touches neither just nor sbx. A command has no help of its own, so
    # `cbx claude --help` gets the same text and not a project called "--help".
    if contains -- -h $argv; or contains -- --help $argv
        _cbx_usage
        return
    end

    # The agent is named, not implied, as in cas, so a bare `cbx` has nothing to run
    if test (count $argv) -eq 0
        _cbx_usage >&2
        return 2
    end

    # The commands of cas that change the mounts. sbx takes the folders of a sandbox only
    # when it creates one, and create.sh reads them from the compose override that cas
    # writes. So cas makes the change, and a new sandbox gets it.
    if contains -- "$argv[1]" add rename
        echo "cbx: a sandbox gets its folders when it is created, from the mounts of cas" >&2
        echo "Run `cas $argv[1] --no-restart ...`, then `cbx --recreate`." >&2
        return 2
    end
    if test "$argv[1]" = transcript
        echo "cbx: transcript is not in cbx yet" >&2
        return 2
    end

    # Every command is recognised before a recipe runs, so a typo starts no sandbox
    if not contains -- "$argv[1]" claude codex pi omp resume projects top cd shell enter --start --up --restart --recreate --stop
        echo "cbx: unknown command: $argv[1]" >&2
        _cbx_usage >&2
        return 2
    end

    # resume names the agent next, as in cas
    if test "$argv[1]" = resume; and not contains -- "$argv[2]" claude codex pi omp
        echo "cbx: resume takes an agent first: claude, codex, pi or omp" >&2
        return 2
    end
    if contains -- "$argv[1]" claude codex pi omp; and test "$argv[2]" = resume
        echo "cbx: resume comes first: cbx resume $argv[1] $argv[3..]" >&2
        return 2
    end

    # top takes at most one view flag. projects has no views: its list is the mounts of
    # the compose override, which `cas projects --table` shows.
    set -l view $argv[2..]
    if test "$argv[1]" = top
        if test (count $view) -gt 1; or not contains -- "$view" '' --sessions --htop --ps
            echo "cbx: top takes at most one of --sessions --htop --ps, not: $view" >&2
            return 2
        end
    else if contains -- "$argv[1]" projects --start --up --restart --recreate --stop; and test (count $view) -gt 0
        echo "cbx: $argv[1] takes no argument, not: $view" >&2
        return 2
    end

    # --- Dispatch ---

    # No command asks before it starts a stopped sandbox, as cas does for the container:
    # `sbx exec` starts one by itself, and a probe of its state takes a second.
    switch "$argv[1]"
        case --start --up
            $just start
        case --stop --restart
            set -l state ($just status); or return 1
            # A stop ends the turns that run, so name the sessions and ask first. A
            # sandbox that does not run has nothing to lose.
            if test "$state" = running
                if _cbx_sessions $just
                    _cbx_confirm (string replace -r -- '^--(.)(.*)' '\U$1\E$2 anyway?' $argv[1]) || return 1
                end
                $just stop || return
            end
            test "$argv[1]" = --stop; or $just start
        case --recreate
            set -l state ($just status); or return 1
            if test "$state" != missing
                test "$state" = running; and _cbx_sessions $just
                # Asked also when no session runs: the disk of the sandbox goes
                echo "cbx: a new sandbox has a new disk. The project folders and the shared folders" >&2
                echo "of the agents stay. The packages and the Docker images that were installed in" >&2
                echo "the sandbox go." >&2
                _cbx_confirm "Remove the sandbox and create a new one?" || return 1
                $just rm || return
            end
            $just start
        case claude codex pi omp resume
            # One branch for all agents, as in cas. `cbx <agent>` starts a session,
            # `cbx resume <agent>` gets back into one.
            set -l agent $argv[1]
            set -l rest $argv[2..]
            set -l resuming false
            if test "$agent" = resume
                set agent $argv[2]
                set rest $argv[3..]
                set resuming true
            end
            # Each form below sets the project to resolve and the flags of the agent. A
            # resume by id also sets the id, for the command that gets back into the session.
            set -l target $rest[1]
            set -l flags
            set -l id

            if test "$resuming" = true
                # The three forms of cas:
                #   cbx resume <agent>                 fzf over the projects, then the
                #                                      newest session of the pick
                #   cbx resume <agent> <project>       the newest session of the project
                #   cbx resume <agent> <id> [<project>]  that exact session
                set -l is_id (string match -qr '^[0-9a-f]{8}-[0-9a-f]{4}-' -- "$target"; and echo 1)
                if test (count $rest) -gt 2; or begin
                        test (count $rest) -eq 2; and test -z "$is_id"
                    end
                    _cbx_usage >&2
                    return 2
                end
                if test -n "$is_id"
                    set id $target
                    # The flag of each agent for one session
                    set flags --resume $id
                    switch $agent
                        case codex
                            set flags resume $id
                        case pi
                            set flags --session $id
                    end
                    # A session belongs to the folder it ran in. Claude without a project
                    # gets the current folder, the others must name theirs, as in cas.
                    set target $rest[2]
                    if test -z "$target"
                        if test "$agent" != claude
                            echo "cbx: name the project of the session: cbx resume $agent $id <project>" >&2
                            return 2
                        end
                        set target .
                    end
                else
                    # The flag of each agent for the newest session of the folder it starts in
                    set flags --continue
                    test "$agent" = codex; and set flags resume --last
                end
            else if test (count $rest) -gt 1
                _cbx_usage >&2
                return 2
            end
            if test -z "$target"
                set target ($just projects | fzf) || return
            end
            # A project is a folder on the Mac, and the sandbox mounts it at the same path
            set -l project ($just resolve-project (_cbx_path $target)) || return 1

            # exec.sh keeps the command that gets back into the session in the label of the
            # Herdr tab, as it does for cas: AGENT_RESUME from the start, then
            # AGENT_RESUME_ID with the id for {} once the agent names a saved session. A
            # new session has nothing to resume before its first message.
            set -l words (string escape -- $project)
            if contains -- $agent claude codex pi
                set -fx AGENT_RESUME_ID (string join ' ' -- cbx resume $agent '{}' $words)
            else
                # shortcut: Oh My Pi publishes no session id that exec.sh can read, so a
                # new session comes back as the newest one of its project, as in cas.
                set resuming true
            end
            if test "$resuming" = true
                set -fx AGENT_RESUME (string join ' ' -- cbx resume $agent (string escape -- $id) $words)
            end
            $just run $agent $project $flags
        case projects
            $just projects
        case top
            $just top $view
        case cd shell enter
            # A shell in the sandbox, no agent, in a project or any folder below one. With
            # no argument it starts in the current folder.
            set -l target $argv[2]
            test -n "$target"; or set target .
            set -l project ($just resolve-project (_cbx_path $target)) || return 1
            $just run fish $project
    end
end

# --- Confirmation ---

# Name the agent sessions that run in the sandbox, before a command that ends them. The
# just invocation is the argument.
#
# Claude sessions come with the command that resumes each, from `claude agents`. The
# other agents have no such list, so they come from the marks of run.sh.
#
# Returns 1 when no session runs, so the caller has nothing to ask about. A failed probe
# is not the same as nothing running, so it returns 0.
function _cbx_sessions
    set -l live ($argv sessions "cbx resume claude"); or return 0
    set -l others ($argv agents | string match -v '*: claude')
    if test -z "$live"; and test -z "$others"
        echo "cbx: no agent sessions run in the sandbox" >&2
        return 1
    end
    if test -n "$live"
        echo "cbx: Claude runs in the sandbox:" >&2
        echo >&2
        printf '  %s\n' $live >&2
        echo >&2
    end
    if test -n "$others"
        echo "cbx: these agents run in the sandbox:" >&2
        echo >&2
        printf '%s\n' $others >&2
        echo >&2
    end
    echo "Sessions stay resumable afterwards: cbx resume <agent> <project>" >&2
    echo >&2
end

# Ask a question that only y or Y confirms. Ctrl-C ends read with status 1.
function _cbx_confirm --argument-names prompt
    read -l -P "$prompt [y/N] " answer; or return 1
    contains -- "$answer" y Y
end

# --- Path arguments ---

# Resolve a project argument that names a folder in this shell: `.`, `..` and the paths
# below them become absolute paths. Every other form is passed through: a project name, a
# bare org/repo, an absolute path.
function _cbx_path --argument-names arg
    if string match -qr '^\.\.?(/|$)' -- $arg
        path resolve $arg
    else
        echo $arg
    end
end

# --- Help ---

# Help text, shared by `cbx -h` and the argument errors. It prints to stdout, so
# `cbx -h | less` works. An argument error sends it to stderr.
function _cbx_usage
    echo "cbx — run a coding agent in the sandbox of Docker Sandboxes

usage: cbx <command> [<args>]

agents:  <agent> is claude, codex, pi or omp
  cbx <agent> [<proj>]          run the agent in a project, fzf if none
  cbx resume <agent> [<proj>]   continue the project's newest session
  cbx resume <agent> <uuid> [<proj>]
                                resume one session by id; only Claude can
                                leave out the project, for the current dir

projects:
  cbx projects                  list the projects
  cbx cd [<path>]               fish in the sandbox, in the current dir if
                                none (also: shell, enter)

monitor:
  cbx top                       agent CPU and memory, live
      --sessions                one row per agent session, live
      --htop                    htop in the sandbox
      --ps                      process tree, printed once

sandbox:
  cbx --start                   create it if needed, and start it (also: --up)
  cbx --restart                 stop it and start it
  cbx --recreate                remove it and create a new one, with the
                                current mounts, template and kit
  cbx --stop                    stop it

A project is a repo in a group mount, or a dir mounted on its own, as in
cas: name it by the repo, org/repo, a path, or . inside it. The sandbox
mounts each project at its path on the Mac. The mounts are those of cas:
run cas add or cas rename with --no-restart, then cbx --recreate. A
command that needs the sandbox starts it. --stop, --restart and
--recreate list the agent sessions and ask first, and sessions stay
resumable. Agents run without approval prompts."
end
