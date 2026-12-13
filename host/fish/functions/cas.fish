# Drive the coding-agent-sandbox devcontainer: run a coding agent in a project,
# mount new projects, get a shell, start/stop the container.

# --- Entry point ---

function cas --description "coding-agent-sandbox: run a coding agent in a project, manage the container"

    # --- Just invocation ---

    # Repo holding the Justfile with all the recipes used below
    set -l sandbox $HOME/Repositories/agents/coding-agent-sandbox
    # -d sets just's working dir, -f points at the Justfile, so no cd needed
    set -l just just -d $sandbox -f $sandbox/Justfile

    # --- Preflight ---

    # Help touches neither just nor docker
    if contains -- "$argv[1]" -h --help
        _cas_usage
        return
    end

    # The agent is named, not implied: `cas claude`, `cas codex`, `cas pi` and `cas omp`
    # run different agents, so a bare `cas` has nothing to run.
    if test (count $argv) -eq 0
        _cas_usage >&2
        return 2
    end

    # Every command and option is recognised without touching the container, so a
    # typo is caught here, before the probes. Otherwise `cas --recreat` would start
    # the container and then report an unmounted project, and `cas claud` would
    # start it to report an unmounted project called "claud".
    if not contains -- "$argv[1]" claude codex pi omp resume transcript projects top add rename cd shell enter --start --up --restart --recreate --stop
        echo "cas: unknown command: $argv[1]" >&2
        _cas_usage >&2
        return 2
    end

    # A command's own help, before the probes. Otherwise `cas claude --help` starts
    # the container to report an unmounted project called "--help".
    if contains -- -h $argv[2..]; or contains -- --help $argv[2..]
        _cas_help $argv[1..2]
        return
    end

    # resume names the agent next, so `cas resume claud` is refused before the probes
    # too. The agent came first until 2026-11, so that order gets the new one.
    if test "$argv[1]" = resume; and not contains -- "$argv[2]" claude codex pi omp
        echo "cas: resume takes an agent first: claude, codex, pi or omp" >&2
        _cas_help resume >&2
        return 2
    end
    if contains -- "$argv[1]" claude codex pi omp; and test "$argv[2]" = resume
        echo "cas: resume comes first: cas resume $argv[1] $argv[3..]" >&2
        return 2
    end

    # projects and top take at most one view flag, which picks the recipe. Checked
    # before the probes as well, so `cas top --sesions` is refused before it starts
    # the container.
    set -l view
    if contains -- "$argv[1]" projects top
        set -l views --table --group
        if test "$argv[1]" = top
            set views --sessions --htop --ps --stats
        end
        set view $argv[2..]
        if test (count $view) -gt 1; or not contains -- "$view" '' $views
            echo "cas: $argv[1] takes at most one of $views, not: $view" >&2
            _cas_help $argv[1] >&2
            return 2
        end
    end

    # Which container, and is it up? Every command that runs a docker exec needs
    # both, and --stop needs them to tell "already down" from "the session probe
    # failed".
    #
    # --start reaches the container only through just, so it skips both probes
    # (~35ms). So do add and rename, which probe for themselves once they have a
    # change to apply.
    #
    # `projects --table` and `--group` skip them too. They read the compose override
    # and run with the container down, where they show every mount as pending.
    # Starting the container first would hide that.
    #
    # --stop needs both values, but must not start the container it is about to
    # stop. --restart and --recreate start a stopped container themselves, so they
    # must not either.
    set -l container
    set -l running
    if not contains -- "$argv[1]" --start --up add rename; and not contains -- "$argv[1] $view" "projects --table" "projects --group"
        # Read the name from the Justfile so it cannot drift from CONTAINER there
        set container ($just --evaluate CONTAINER) || return
        set running (_cas_running $container) || return 1

        if test "$running" != true; and not contains -- "$argv[1]" --stop --restart --recreate
            # Starting the container is a ~10s wait, and the command that needs it
            # was not a request to start it. So say what is missing and ask, rather
            # than starting one on the way to an agent that was meant for a
            # container that is already up.
            echo "cas: container $container is not running" >&2
            # Ctrl-C ends read with status 1 and an empty answer, which the default
            # below would take as yes
            read -l -P "Start it? [Y/n] " answer; or return 1
            if contains -- "$answer" n N
                return 1
            end
            $just up || return
        end
    end

    # --- Dispatch ---

    switch "$argv[1]"
        case --start --up
            # The one command with no probe before it, so this is where a stopped
            # Docker daemon would otherwise surface as a wall of compose output
            if not $just up
                docker version -f '{{.Server.Version}}' >/dev/null 2>&1; or _cas_docker_hint
                return 1
            end
        case --stop
            # A stopped container has nothing left to lose, so only ask when it is up
            if test "$running" = true
                _cas_confirm_kill "Stop anyway?" $just || return 1
            end
            env SANDBOX_CONFIRMED=1 $just stop
        case --restart --recreate
            # The two recipes differ in how much they let compose decide: `restart`
            # bounces a container compose left alone, `recreate` deletes it first so
            # `up` has to build a new one. Both start a stopped container, which reads
            # the current config either way, so there is no separate case for that.
            set -l recipe restart
            set -l question "Restart anyway?"
            if test "$argv[1]" = --recreate
                set recipe recreate
                set question "Recreate anyway?"
            end
            # Both kill the in-flight turn exactly like --stop does, so ask first. A
            # stopped container has nothing to lose.
            if test "$running" = true
                _cas_confirm_kill "$question" $just || return 1
            end
            env SANDBOX_CONFIRMED=1 $just $recipe
        case claude codex pi omp resume
            # One branch for all agents: they differ only in which recipes run, so
            # the project checks, the fzf picks and the argument counting stay shared.
            # `cas <agent>` starts a session, `cas resume <agent>` gets back into one.
            set -l agent $argv[1]
            set -l rest $argv[2..]
            set -l resuming false
            if test "$agent" = resume
                set agent $argv[2]
                set rest $argv[3..]
                set resuming true
            end
            # Claude's recipes predate the agent split, so its continue recipe is
            # still `resume` rather than `claude-resume`
            set -l resume_recipe $agent-resume
            if test "$agent" = claude
                set resume_recipe resume
            end
            # Each form below sets the recipe to run and the project. A resume by id
            # also sets the id, for the command that gets back into the session.
            set -l run
            set -l project
            set -l id

            if test "$resuming" = true
                # Three forms, all handed to the Justfile's resume recipes so the
                # agent's own flags stay in one place:
                #   cas resume <agent>            fzf over the mounted projects,
                #                                 same picker as a bare
                #                                 `cas <agent>`, then continue
                #                                 the pick
                #   cas resume <agent> <project>  that project's newest session,
                #                                 or the agent reporting there is
                #                                 none
                #   cas resume <agent> <id> [<project>]
                #                                 that exact session, by the id
                #                                 that --stop prints for Claude,
                #                                 or that Emacs passes from its
                #                                 session overview
                set -l target $rest[1]
                set -l is_id (string match -qr '^[0-9a-f]{8}-[0-9a-f]{4}-' -- "$target"; and echo 1)
                if test (count $rest) -gt 2; or begin
                        test (count $rest) -eq 2; and test -z "$is_id"
                    end
                    _cas_usage >&2
                    return 2
                end
                if test -z "$target"
                    set target ($just projects | fzf) || return
                end
                if test -n "$is_id"
                    # The agent's own flag for one session, passed through the
                    # agent recipe's ARGS
                    set -l flags --resume $target
                    switch $agent
                        case codex
                            set flags resume $target
                        case pi
                            set flags --session $target
                    end
                    # Claude finds an id from any cwd, so it may land in /workspaces
                    # (`.`). Pi looks in the sessions of its cwd and offers to fork a
                    # session of another project, and the other agents run their tools
                    # in the cwd, so they need the project.
                    # /workspaces is the WORKDIR, where `cas resume claude <id>`
                    # runs, and no mount, so resolve-project refuses it
                    set project .
                    if test -n "$rest[2]"
                        if test "$rest[2]" != /workspaces
                            set project ($just resolve-project (_cas_path $rest[2]) cas) || return 1
                        end
                    else if test "$agent" != claude
                        echo "cas: name the project of the session: cas resume $agent $target <project>" >&2
                        return 2
                    end
                    set run $agent $project $flags
                    set id $target
                else
                    set project ($just resolve-project (_cas_path $target) cas) || return 1
                    set run $resume_recipe $project
                end
            else if test -z "$rest[1]"
                set project ($just projects | fzf) || return
                set run $agent $project
            else
                if test (count $rest) -ne 1
                    _cas_usage >&2
                    return 2
                end
                # The recipe resolves the name too, for callers that come straight
                # to just. Resolved here as well, so the refusal names cas commands,
                # and so a name that is not mounted costs no agent launch.
                set project ($just resolve-project (_cas_path $rest[1]) cas) || return 1
                set run $agent $project
            end

            # A closed Herdr tab ends the agent, and the reopen-tab mod reruns the resume
            # command of the tab when you reopen it. exec.sh in the sandbox keeps that
            # command in the tab label: AGENT_RESUME from the start, then AGENT_RESUME_ID
            # with the id for {} once the agent names a saved session. So the tab gets
            # back into the session it showed. Every command starts with `cas resume`,
            # which is the only label that reopen-tab runs. A new session has nothing to
            # resume before its first message, so it starts with no command.
            #
            # The project is the resolved path, which resolves the same from any dir.
            # /workspaces (`.`) is no project, and resume <id> needs none there.
            set -l words
            test "$project" = .; or set words (string escape -- $project)
            if contains -- $agent claude codex pi
                set -fx AGENT_RESUME_ID (string join ' ' -- cas resume $agent '{}' $words)
            else
                # shortcut: Oh My Pi publishes no session id that exec.sh can read, so
                # a new session comes back as the newest one of its project, which
                # is another one when two run there. Add it to exec.sh's probe when
                # Oh My Pi gets an extension API.
                set resuming true
            end
            if test "$resuming" = true
                set -fx AGENT_RESUME (string join ' ' -- cas resume $agent (string escape -- $id) $words)
            end
            # The `claude`, `codex`, `pi` and `omp` recipes do:
            # docker exec -it ... cd <project>; <agent>
            $just $run
        case transcript
            # The recipe searches the transcripts on both sides and copies the pick to
            # /tmp on the side it is not on, so cas only passes the pattern through.
            # It goes through the preflight like an agent does: without the container,
            # the search sees the host only and a copy to the container fails.
            if test (count $argv) -ne 2; or test -z "$argv[2]"
                _cas_usage >&2
                return 2
            end
            $just transcript $argv[2]
        case projects
            switch "$view"
                case ''
                    # The recipe lists the project keys in the container, one per
                    # line, sorted: the repos in the group mounts, and the project
                    # mounts
                    $just projects
                case --table
                    # The override compared with the container: kind, name, state,
                    # repo count and host source per mount
                    $just projects-table
                case --group
                    # Each mount as a heading, with its project keys below it
                    $just projects-grouped
            end
        case top
            # Each recipe is a live view in the container that Ctrl-C ends, except ps,
            # which prints the process tree once
            switch "$view"
                case ''
                    $just agent-usage
                case --sessions
                    $just agent-sessions
                case --htop
                    $just top
                case --ps
                    $just ps
                case --stats
                    $just stats
            end
        case cd shell enter
            # A shell in the container, no agent. With no argument this lands in
            # /workspaces, which is the container WORKDIR. An argument is a path
            # under it: a project, or anything below one.
            #
            # -w takes the dir, so this needs no `cd` inside the shell. The Justfile's
            # `cd` recipe is the same docker exec, but it resolves its own argument, and
            # that is done below already, with cas's wording. So this stays one line
            # instead of paying for a second listing.
            set -l target $argv[2]
            if test -n "$target"
                # The resolved path keeps whatever follows the project, so
                # `cas cd org/repo/src` still lands in src. A missing subdirectory
                # below the mount is docker exec's own error to report.
                set target ($just resolve-project (_cas_path $target) cas) || return 1
            end
            # "$target" stays quoted: an unset argv[2] is an empty list, and an
            # unquoted /workspaces/$target would then expand to no argument at all,
            # leaving -w to swallow the container name.
            docker exec -it -u agent -w "/workspaces/$target" $container fish
        case add
            # --no-restart mounts the project but leaves the container as it is, so
            # the add costs no running session. The mount applies on the next
            # --restart, --recreate, or --start.
            set -l rest $argv[2..]
            set -l restart true
            if contains -- --no-restart $rest
                set -e rest[(contains -i -- --no-restart $rest)]
                set restart false
            end
            # `group` or `project` names the kind of mount. With neither, the path
            # decides: add-project mounts the org of a path under ~/Repositories as a
            # group, and any other dir as a project.
            set -l kind
            if contains -- "$rest[1]" group project
                set kind --$rest[1]
                set -e rest[1]
            end
            set -l project $rest[1]
            if test -z "$project"; and test "$kind" = --project
                set -l repos (_cas_unmounted_repos $just)
                if test -z "$repos"
                    echo "cas: every git repo under ~/Repositories is mounted already" >&2
                    return 1
                end
                set project (printf '%s\n' $repos | fzf $fzf_dir_opts) || return
            else if test -z "$project"
                # -d 1 pins the pick to the org layer, since add-project mounts the
                # org of any path below it anyway
                set project (fd -t d -d 1 $fzf_fd_excludes . $HOME/Repositories | fzf $fzf_dir_opts) || return
            else
                # add-project takes the absolute path as given, so a dir named relative
                # to this shell is resolved here
                set project (_cas_path $project)
            end
            # Probed here, not in the preflight: add is the one command that reaches
            # the container only to apply its own change
            set container ($just --evaluate CONTAINER) || return
            set running (_cas_running $container) || return 1
            # A dry run first, so a repo in a group that is already mounted, the
            # common case, costs no question. It also names the mount the path
            # becomes, and refuses a bad path before the question.
            set -l plan ($just add-project --dry-run $kind $project)
            set -l planned $status
            if test $planned -ne 0; and test $planned -ne 3
                return $planned
            end
            if test $planned -eq 3; and test "$running" = true
                # Already in the override, and the running container was built from
                # it. Nothing left to apply.
                printf '%s\n' $plan
                return 0
            end
            # Asked before the recipe runs, not after. The mount and the restart that
            # applies it are one action, so declining must leave the compose override
            # alone too. Answering no after the edit used to leave a mount behind that
            # only a later `cas --start` would apply. The dry run is shown with the
            # question only: without one, the recipe below says the same.
            if test "$running" = true; and test "$restart" = true
                printf '%s\n' $plan >&2
                _cas_confirm_kill "Mount it and restart the container to apply?" $just || return 1
            end
            # The recipe only edits the compose override. Applying the new mount is
            # this function's job. The recipe exits 3 when the mount was already
            # there, which leaves nothing to edit, but not always nothing to apply: a
            # container that has been down since the mount was added has never read
            # it. So only a real failure stops here.
            $just add-project $kind $project
            set -l added $status
            if test $added -ne 0; and test $added -ne 3
                return $added
            end
            _cas_apply mounted $restart $running $just
        case rename
            # A mount is renamed in both places: the directory on the host, and the
            # mount line. Renaming only one leaves the other pointing at a name that is
            # gone, and docker recreates a mount whose source is missing as an empty
            # dir on the next start. A repo inside a group is a move on the host only.
            #
            # The rename-project recipe does both, so the mount line format has one
            # owner, next to the add-project that writes it. This branch is the
            # confirmation and the apply around it.
            set -l rest $argv[2..]
            set -l restart true
            if contains -- --no-restart $rest
                set -e rest[(contains -i -- --no-restart $rest)]
                set restart false
            end
            # Both names are required. With one name there is no telling whether it is
            # the project or the new name, so this is the one target command with no fzf
            # pick.
            if test (count $rest) -ne 2
                _cas_usage >&2
                return 2
            end
            set -l new $rest[2]
            # The recipe checks the name too, for callers that come straight to just.
            # Checked again here so a bad name is refused before the preview below,
            # rather than after the question.
            if test -z "$new"; or string match -q '*/*' -- $new; or contains -- "$new" . ..
                echo "cas: the new name must be one directory name, not a path: '$new'" >&2
                return 2
            end
            # The recipe takes the path below /workspaces. A mount is named by that
            # path (groups/acme, projects/chezmoi), since a bare group name such as
            # acme is no project key. Any other name is a project, resolved like
            # everywhere else here, which needs the container.
            set -l old (string replace -r '^/workspaces/' '' -- $rest[1] | string trim -r -c /)
            if not string match -qr '^(groups|projects)/' -- $old
                set old ($just resolve-project (_cas_path $rest[1]) cas)
                or begin
                    if $just project-source groups/$rest[1] >/dev/null 2>&1
                        echo "To rename the group, run: cas rename groups/$rest[1] $new" >&2
                    end
                    return 1
                end
            end
            # A mount is renamed in the override too, which needs a restart. A repo
            # inside a group is moved on the host only, and the group mount shows the
            # new name at once.
            set -l whole_mount false
            string match -qr '^(groups|projects)/[^/]+$' -- $old; and set whole_mount true

            # Both paths printed before the question. The source is a dir on the host,
            # so a typo moves a repo, and it is not always named after the mount:
            # chezmoi is mounted from ~/.local/share/chezmoi. The recipe is asked
            # where it comes from, so this does not parse the override.
            set -l dir ($just project-source $old)
            or begin
                echo 'Run `cas projects --table` to see the mounts.' >&2
                return 1
            end
            echo "cas: rename '$old' to '$new'" >&2
            echo "  dir    $dir -> "(path dirname $dir)/$new >&2
            echo "  path   /workspaces/$old -> /workspaces/"(path dirname $old)/$new >&2
            if test "$whole_mount" = false
                # No restart, but the move takes the working dir away from an agent
                # that runs in the repo, so name those before the question. The list
                # has the path each one was started in, below /workspaces.
                set -l pattern '^  '(string escape --style=regex -- $old)'(?:/[^:]*)?: .*'
                set -l stranded ($just confirm-kill --list | string match -r -- $pattern)
                if test -n "$stranded"
                    echo "These agents run in it and lose their working dir:" >&2
                    printf '%s\n' $stranded >&2
                end
            end
            read -l -P "Rename it? [y/N] " answer
            contains -- "$answer" y Y || return 1
            if test "$whole_mount" = false
                # Exits 4 for a move on the host only: done, with nothing to apply
                $just rename-project $old $new
                test $status -eq 4
                return
            end

            # Probed here rather than in the preflight, for the same reason as add:
            # rename reaches the container only to apply its own change. Below the
            # question, so a declined rename spawns neither, and an unreachable Docker
            # daemon is not reported to someone who was about to abort anyway.
            set container ($just --evaluate CONTAINER) || return
            set running (_cas_running $container) || return 1
            # Asked separately, and only once the rename itself is agreed: this question
            # is about the in-flight turn the restart ends, and it stays silent when
            # there is no session to lose.
            if test "$running" = true; and test "$restart" = true
                _cas_confirm_kill "Restart the container to apply?" $just || return 1
            end
            # Moves the directory and rewrites the mount. Its refusals are one message
            # each already, so they pass straight through.
            $just rename-project $old $new || return
            _cas_apply renamed $restart $running $just
    end
end

# --- Applying an override change ---

# Apply an edit to the compose override, or say what is left to do. Shared by `add` and
# `rename`, which both edit the override and then face the same three cases.
#
# `verb` is what happened, for the message. The just invocation comes last because it is
# a list.
function _cas_apply --argument-names verb restart running
    if test "$restart" = true
        # A stopped container reads the change when it starts, and a running one needs
        # compose to converge it. `just up` is both.
        env SANDBOX_CONFIRMED=1 $argv[4..] up
    else if test "$running" = true
        echo "cas: $verb, not applied yet. Run `cas --restart` to apply it." >&2
    else
        echo "cas: $verb, not applied yet. Run `cas --start` to apply it." >&2
    end
end

# --- Confirmation ---

# Confirm an action that kills the container. Used by `--stop`, `--restart`,
# `--recreate`, and by the restart that `add` needs to apply a new mount.
#
# Transcripts live in the claude-config volume, so sessions stay resumable across a
# kill. An in-flight turn does not survive one. So print what is running, and how to
# get back into it, before the kill.
#
# Claude sessions come with a resume command: `claude agents --json` has no Codex, Pi or
# Oh My Pi counterpart. The others are named by `confirm-kill --list`, which finds every
# agent from the marks exec.sh sets.
#
# No agent session running means nothing to list: return 0 without asking. A failed
# probe is not the same as nothing running, so it still asks.
#
# Returns non-zero when the user declines. Only call it on a running container. The just
# invocation comes last because it is a list. The recipe a caller runs after it gets
# SANDBOX_CONFIRMED=1, so the guard of the lifecycle recipes does not ask a second time.
function _cas_confirm_kill --argument-names prompt
    # The recipe takes the resume command to print, so every line it prints is one to
    # paste into this shell. It says itself when it could not ask.
    set -l live ($argv[2..] sessions "cas resume claude")
    set -l probed $status
    set -l others
    if test $probed -eq 0
        # Claude is in the list above with its resume command, so only the others are
        # kept. The lines come back indented.
        set others ($argv[2..] confirm-kill --list | string match -v '*: claude')
        test $pipestatus[1] -eq 0; or set others "  (could not list them)"
        if test -z "$live"; and test -z "$others"
            # No agent session, so nothing to list and nothing to ask about. The
            # recipe says so only in a terminal, so this line is the one shown.
            echo "cas: no agent sessions running in the container" >&2
            return 0
        end
        if test -n "$live"
            echo "cas: Claude is running in the container:" >&2
            echo >&2
            # The lines come back unindented, so both callers can print them their own way
            printf '  %s\n' $live >&2
        end
        if test -n "$others"
            if test -n "$live"
                echo >&2
                echo "cas: other agents are running in the container:" >&2
            else
                echo "cas: agents are running in the container:" >&2
            end
            echo >&2
            printf '%s\n' $others >&2
        end
    end
    # A failed probe is not the same as nothing running, so it still asks.
    #
    # One resume hint per agent listed, read from the `  <project>: <agent>` lines.
    # A failed probe lists none, so the hint names a placeholder agent.
    set -l agents
    test -n "$live"; and set agents claude
    set -a agents (string replace -rf '^\s*\S.*: (\S+)$' '$1' -- $others | path sort -u)
    test -n "$agents"; or set agents "<agent>"

    # Blank lines around the session list separate it from the message above and the
    # question below. That is what makes a five-session list readable.
    echo >&2
    echo "Sessions stay resumable afterwards, the newest of a project or an exact one:" >&2
    echo >&2
    for agent in $agents
        echo "  cas resume $agent <project>" >&2
        # Only Claude finds a session id from any project, see `resume` above
        if test "$agent" = claude
            echo "  cas resume $agent <session-id>" >&2
        else
            echo "  cas resume $agent <session-id> <project>" >&2
        end
    end
    echo >&2
    read -l -P "$prompt [y/N] " answer
    contains -- "$answer" y Y || return 1
    # The kill ends the in-flight turn, so leave the resume commands on the clipboard.
    # The command comes first, so a paste runs as it is, and the project and session
    # name follow as a shell comment, so a two-session paste says which is which.
    # Nothing to copy when the probe failed, and an empty copy would wipe whatever is
    # on the clipboard now.
    if test -n "$live"
        printf '%s\n' $live | string replace -r '^\s*(.*): (cas resume claude .*)$' '$2 # $1' | pbcopy
        echo "cas: resume command copied to the clipboard" >&2
    end
end

# --- Path arguments ---

# Resolve a project argument that names a directory in this shell, not a mount.
#
# `.`, `..` and the paths below them are relative to the shell, so they mean nothing in
# the container: resolve-project reads a bare `.` as /workspaces itself, and add-project
# would mount a project called ".". The absolute path is a path ending in the project,
# which is a form both take already. So `cas claude .` in ~/Repositories/org/repo runs
# in the project org/repo, and a dir that is not mounted is refused by its path.
#
# Every other form is passed through: a project name, a bare org/repo, an absolute path.
function _cas_path --argument-names arg
    if string match -qr '^\.\.?(/|$)' -- $arg
        path resolve $arg
    else
        echo $arg
    end
end

# --- Mount candidates ---

# The git repos under ~/Repositories that no mount shows, for the fzf pick of `cas add
# project`. A repo is left out when its org is a group mount, or when a project mount has
# its name: add-project refuses both. The mounts come from the override, through the
# table, so a mount that is not applied yet counts too. When the table fails, nothing is
# left out, and add-project still refuses. The just invocation is the argument.
function _cas_unmounted_repos
    set -l mounts ($argv projects-table 2>/dev/null | string replace -rf '^(group|project)\s+(\S+)\s.*' '$1/$2')
    # -d 6: an org dir, the 4 levels list.sh walks below it, and .git
    for repo in (fd -u --prune -g .git -d 6 -E node_modules -E .venv --base-directory $HOME/Repositories | string replace -r '/\.git/?$' '')
        contains -- group/(string split -f1 / -- $repo) $mounts; or contains -- project/(path basename -- $repo) $mounts; or echo $HOME/Repositories/$repo
    end
end

# --- Container queries ---

# Is the container up? Prints `true` or `false`.
#
# `docker inspect` fails the same way for a container that does not exist and for a
# daemon that is not reachable. Told apart here, so no command below acts on a "not
# running" that really means the socket is gone, starts a container that cannot be
# started, and ends in a wall of compose output about a missing socket.
#
# Returns non-zero when the daemon is not reachable.
function _cas_running --argument-names container
    set -l state (docker inspect -f '{{.State.Running}}' $container 2>/dev/null)
    if test -n "$state"
        echo $state
        return 0
    end
    # Only reached once the probe above already failed, so the second call stays off
    # the path where everything works
    if docker version -f '{{.Server.Version}}' >/dev/null 2>&1
        echo false
        return 0
    end
    _cas_docker_hint
    return 1
end

# One message for a Docker daemon that is not reachable, since every cas command
# fails on that in its own unhelpful way
function _cas_docker_hint
    echo "cas: cannot reach the Docker daemon. Start OrbStack, then run this again." >&2
end

# --- Help ---

# Help text, shared by `cas -h` and the argument errors. It prints to stdout, so
# `cas -h | less` works. An argument error sends it to stderr.
#
# One line per command: the details are in `cas <command> --help`.
function _cas_usage
    echo "cas — run a coding agent in the coding-agent-sandbox devcontainer

usage: cas <command> [<args>]   (cas <command> --help for the details)

agents:  <agent> is claude, codex, pi or omp
  cas <agent> [<proj>]          run the agent in a project, fzf if none
  cas resume <agent> [<proj>]   continue the project's newest session
  cas resume <agent> <uuid> [<proj>]
                                resume one session by id; only Claude can
                                leave out the project

projects:
  cas projects                  list the projects in the container
      --table                   the mounts, with state and host source
      --group                   each mount with its projects below it
  cas add [<path>]              mount a path: its org under ~/Repositories,
                                else the dir itself; fzf over orgs if none
  cas add group [<org>]         mount an org with all its repos, fzf if none
  cas add project [<path>]      mount one dir or repo on its own, fzf over
                                the repos no mount shows if none
  cas rename <proj> <name>      rename a repo, or a mount and apply it
  cas cd [<path>]               fish in the container (also: shell, enter)

add and rename:
      --no-restart              edit the mount only; it applies on the
                                next --start, --restart or --recreate

transcripts:
  cas transcript <pattern>      copy the session that holds pattern (a
                                session id, a commit hash) to /tmp on the
                                other side, host or container

monitor:
  cas top                       agent CPU and memory, live
      --sessions                one row per agent session, live
      --htop                    htop in the container
      --ps                      process tree, printed once
      --stats                   docker stats totals, live

container:
  cas --start                   start it (also: --up)
  cas --restart                 apply compose changes, then restart it
  cas --recreate                delete it and start a new one
  cas --stop                    stop it

A group mount shows every repo of an org dir in ~/Repositories, also one
cloned later. A project is a repo in a group, or a dir mounted on its
own: name it by the repo, org/repo, a path that ends in it, or . inside
it. A command that needs the container asks before it starts it. --stop,
--restart and --recreate list the live Claude sessions and ask first, and
sessions stay resumable. Agents run without approval prompts. In Herdr, a
reopened tab (⌘⇧T) that ran an agent gets back into its session."
end

# Short help for one command: `cas <command> --help`. `sub` is the word after the
# command, which only matters for `cas resume <agent> --help`.
function _cas_help --argument-names cmd sub
    switch $cmd
        case claude codex pi omp
            set -l names Claude Codex Pi "Oh My Pi"
            set -l name $names[(contains -i -- $cmd claude codex pi omp)]
            echo "usage: cas $cmd [<project>]

Run $name in a project. With no project, pick one with fzf. A project
is a repo name, org/repo, a path that ends in one, or . for the project
of the current dir. A name that two repos share is refused, with both.

In Herdr, the tab keeps the command that gets back into the session,
and the reopen-tab mod runs it when you reopen the tab with ⌘⇧T.
Claude, Codex and Pi come back in the session they showed; Oh My Pi in
the newest session of the project. See docs/guides/agent-resume.md in
coding-agent-sandbox.

  cas resume $cmd --help   continue an earlier session"
        case resume
            switch "$sub"
                case claude
                    echo "usage: cas resume claude [<project> | <session-id> [<project>]]

Continue the newest Claude session in a project. With no argument, pick
the project with fzf. A session id resumes that exact session, in the
project if you name one: --stop, --restart and --recreate print the ids
of live sessions before the kill."
                case codex pi omp
                    set -l names Codex Pi "Oh My Pi"
                    set -l name $names[(contains -i -- $sub codex pi omp)]
                    echo "usage: cas resume $sub [<project> | <session-id> <project>]

Continue the newest $name session in a project. With no argument, pick
the project with fzf. A session id and its project resume that exact
session, as the Emacs session overview does."
                case '*'
                    echo "usage: cas resume <agent> [<project> | <session-id> [<project>]]

Continue an earlier session of claude, codex, pi or omp: the newest one
of a project, or one by its id. Only Claude can leave out the project
of an id.

  cas resume <agent> --help   the details for one agent"
            end
        case transcript
            echo "usage: cas transcript <pattern>

Find the Claude, Codex, Pi and Oh My Pi sessions on the host and in the
container whose transcript holds pattern, a fixed string such as a
session id or a commit hash. Pick one with fzf when more than one
matches. It is copied to /tmp on the other side, with its subagent
folder, and the path to give the agent there is printed."
        case projects
            echo "usage: cas projects [--table | --group]

Print the projects, one key per line: each git repo in a group mount,
such as acme/renovate, and each project mount, such as chezmoi.

  --table   a table of the mounts: kind, name, state, repo count and
            host source. It reads the compose override, so it also shows
            mounts not applied yet and host dirs that are gone. Runs
            with the container stopped, and then shows every mount as
            pending.
  --group   each mount as a heading, with its projects below it"
        case top
            echo "usage: cas top [--sessions | --htop | --ps | --stats]

Watch what runs in the container. With no flag, show the CPU and memory
of the agents, the container and the Docker VM, live. Ctrl-C ends a
live view.

  --sessions   one row per running agent session: name, status, uptime,
               CPU, memory, project and title
  --htop       htop in the container; its header bars show the whole VM
  --ps         the process tree of the container, printed once
  --stats      docker stats: CPU, memory, PID and I/O totals"
        case add
            echo "usage: cas add [group | project] [<path>] [--no-restart]

Mount a dir in the container, then restart the container to apply it.
A path is an org, org/repo, absolute, or relative to the current dir.

  cas add group [<org>]      the org dir under ~/Repositories, as
                             /workspaces/groups/<org>, with every repo
                             in it, also one cloned later. A path below
                             the org mounts the org. fzf over the orgs
                             if none.
  cas add project [<path>]   the dir itself, as /workspaces/projects/
                             <name>: a dir anywhere, or one repo under
                             ~/Repositories without its org. fzf over
                             the repos that no mount shows if none.
  cas add [<path>]           the path decides: a group under
                             ~/Repositories, else a project. fzf over
                             the orgs if none.

A path that a mount already shows needs nothing, and asks nothing, so a
repo in a mounted group is not mounted a second time. Asks first when
the restart kills a live agent session.

  --no-restart   edit the mount only, apply it on the next --start,
                 --restart or --recreate"
        case rename
            echo "usage: cas rename <project> <new-name> [--no-restart]

Rename a repo, or a mount, on the host and in /workspaces. Shows both
changes and asks first.

A repo inside a group moves on the host only, and the group shows the
new name at once, with no restart. The agents that run in it are
listed first, since they lose their working dir.

A mount (groups/<org> or projects/<name>) is renamed on the host and
in the compose override, then the container restarts to apply it.

  --no-restart   rename a mount only, apply it on the next --start,
                 --restart or --recreate"
        case cd shell enter
            echo "usage: cas cd [<path>]   (aliases: shell, enter)

Open fish in the container, without an agent. With no path, start in
/workspaces. A path is a project or a dir below one: cas cd repo/src. A dir
that holds projects is a path too: cas cd . in ~/Repositories/org."
        case --start --up
            echo "usage: cas --start   (alias: --up)

Start the container. A running container stays as it is when the
compose config did not change. Use --restart to apply a change."
        case --stop
            echo "usage: cas --stop

Stop the container. Lists live Claude sessions and asks first."
        case --restart
            echo "usage: cas --restart

Apply changes to the compose files and restart the container, or start
it when it is stopped. Lists live Claude sessions and asks first."
        case --recreate
            echo "usage: cas --recreate

Delete the container and start a new one, also when the compose config
did not change. Lists live Claude sessions and asks first."
    end
end
