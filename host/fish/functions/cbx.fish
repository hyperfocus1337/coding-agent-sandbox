# Drive the sandbox of Docker Sandboxes: run a coding agent in a project, get a shell,
# change the mounts, start and stop the sandbox. See docs/guides/cbx.md in
# coding-agent-sandbox.

# --- Entry point ---

function cbx --description "coding-agent-sandbox: run a coding agent in a project of the sandbox, manage the sandbox"

    # --- Just invocation ---

    # Repo holding the Justfile. The sbx recipes are its module sbx, and every command
    # that reaches the sandbox goes through one, so the name of the sandbox (SBX_NAME) has
    # one owner there. add and rename also run the mount recipes of the Justfile itself,
    # which change the list of folders and call no Docker.
    set -l repo $HOME/Repositories/agents/coding-agent-sandbox
    set -l root just -f $repo/Justfile
    set -l just $root sbx

    # --- Preflight ---

    # Help touches neither just nor sbx
    if contains -- "$argv[1]" -h --help
        _cbx_usage
        return
    end

    # The agent is named, not implied, so a bare `cbx` has nothing to run
    if test (count $argv) -eq 0
        _cbx_usage >&2
        return 2
    end

    # Every command is recognised before a recipe runs, so a typo starts no sandbox
    if not contains -- "$argv[1]" claude codex pi omp freehand resume transcript projects top add rename cd shell enter --start --up --restart --recreate --stop
        echo "cbx: unknown command: $argv[1]" >&2
        _cbx_usage >&2
        return 2
    end

    # The help of one command, also before a recipe runs. Otherwise `cbx claude --help`
    # looks for a project called "--help".
    if contains -- -h $argv[2..]; or contains -- --help $argv[2..]
        _cbx_help $argv[1..2]
        return
    end

    # resume names the agent next
    if test "$argv[1]" = resume; and not contains -- "$argv[2]" claude codex pi omp freehand
        echo "cbx: resume takes an agent first: claude, codex, pi, omp or freehand" >&2
        _cbx_help resume >&2
        return 2
    end
    if contains -- "$argv[1]" claude codex pi omp freehand; and test "$argv[2]" = resume
        echo "cbx: resume comes first: cbx resume $argv[1] $argv[3..]" >&2
        return 2
    end

    # projects and top take at most one view flag, which the recipe gets
    set -l view
    if contains -- "$argv[1]" projects top
        set -l views --table --group
        if test "$argv[1]" = top
            set views --sessions --htop --ps --stats
        end
        set view $argv[2..]
        if test (count $view) -gt 1; or not contains -- "$view" '' $views
            echo "cbx: $argv[1] takes at most one of $views, not: $view" >&2
            _cbx_help $argv[1] >&2
            return 2
        end
    else if contains -- "$argv[1]" --start --up --restart --recreate --stop; and test (count $argv) -gt 1
        echo "cbx: $argv[1] takes no argument, not: $argv[2..]" >&2
        return 2
    end

    # --- Dispatch ---

    # No command asks before it starts a stopped sandbox:
    # `sbx exec` starts one by itself, and a probe of its state takes a second.
    switch "$argv[1]"
        case --start --up
            $just start
        case --stop --restart
            set -l state ($just status); or return 1
            # A stop ends the turns that run, so name the sessions and ask first. A
            # sandbox that does not run has nothing to lose.
            if test "$state" = running
                set -l live (_cbx_sessions $just)
                if test $status -eq 0
                    _cbx_confirm (string replace -r -- '^--(.)(.*)' '\U$1\E$2 anyway?' $argv[1]) || return 1
                    _cbx_copy $live
                end
                $just stop || return
            end
            test "$argv[1]" = --stop; or $just start
        case --recreate
            set -l state ($just status); or return 1
            if test "$state" != missing
                # A template of a registry comes first, so the sandbox is not missing for the
                # time of a pull. A pull that fails leaves the sandbox as it is.
                $just pull-template || return 1
                set -l live
                test "$state" = running; and set live (_cbx_sessions $just)
                # Asked also when no session runs: the disk of the sandbox goes
                echo "cbx: a new sandbox has a new disk. The project folders and the shared folders" >&2
                echo "of the agents stay. The packages and the Docker images that were installed in" >&2
                echo "the sandbox go." >&2
                # Only a running sandbox: a probe would start a stopped one
                if test "$state" = running
                    set -l scratch ($just scratch)
                    if test -n "$scratch"
                        echo "cbx: the scratch files of the agents go too. Copy what you want to keep first:" >&2
                        printf '%s\n' $scratch >&2
                    end
                else
                    echo "cbx: the scratch files in /tmp of the sandbox go too. To see them first:" >&2
                    echo "cbx --start, then cbx --recreate." >&2
                end
                _cbx_confirm "Remove the sandbox and create a new one?" || return 1
                _cbx_copy $live
                $just rm || return
            end
            $just start
        case claude codex pi omp freehand resume
            # One branch for all agents. `cbx <agent>` starts a session,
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
                # The three forms:
                #   cbx resume <agent>                 fzf over the projects, then the
                #                                      newest session of the pick
                #   cbx resume <agent> <project>       the newest session of the project
                #   cbx resume <agent> <id> [<project>]  that exact session
                # An id is a UUID. A Freehand id is a date, a time and 6 hex digits.
                set -l is_id (string match -qr '^[0-9a-f]{8}-[0-9a-f]{4}-|^\d{8}-\d{6}-[0-9a-f]{6}$' -- "$target"; and echo 1)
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
                    # gets the current folder, the others must name theirs.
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
            # Herdr tab: AGENT_RESUME from the start, then
            # AGENT_RESUME_ID with the id for {} once the agent names a saved session. A
            # new session has nothing to resume before its first message.
            set -l words (string escape -- $project)
            if contains -- $agent claude codex pi
                set -fx AGENT_RESUME_ID (string join ' ' -- cbx resume $agent '{}' $words)
            else
                # shortcut: Oh My Pi and Freehand publish no session id that exec.sh can
                # read, so a new session comes back as the newest one of its project.
                set resuming true
            end
            if test "$resuming" = true
                set -fx AGENT_RESUME (string join ' ' -- cbx resume $agent (string escape -- $id) $words)
            end
            $just run $agent $project $flags
        case transcript
            # The recipe searches the transcripts on the Mac and in the sandbox, and copies
            # the pick to /tmp on the side it is not on, so cbx only passes the pattern.
            if test (count $argv) -ne 2; or test -z "$argv[2]"
                _cbx_help transcript >&2
                return 2
            end
            $just transcript $argv[2]
        case projects
            # No view: the project keys. --table and --group: the mounts and their state.
            $just projects $view
        case top
            # Each view is live and Ctrl-C ends it, except --ps, which prints once
            $just top $view
        case cd shell enter
            # A shell in the sandbox, no agent, in a project or any folder below one. With
            # no argument it starts in the current folder.
            set -l target $argv[2]
            test -n "$target"; or set target .
            set -l project ($just resolve-project (_cbx_path $target)) || return 1
            $just run fish $project
        case add
            # sbx takes the folders of a sandbox only when it creates one. So add writes the
            # mount to the list of folders, and then a new sandbox must replace this one.
            # --no-recreate writes the mount and leaves the sandbox as it is.
            set -l rest $argv[2..]
            set -l recreate true
            if contains -- --no-recreate $rest
                set -e rest[(contains -i -- --no-recreate $rest)]
                set recreate false
            end
            # `group` or `project` names the kind of mount. With neither, the path
            # decides: add-project mounts the org of a path under ~/Repositories as a
            # group, and any other folder as a project.
            set -l kind
            if contains -- "$rest[1]" group project
                set kind --$rest[1]
                set -e rest[1]
            end
            if test (count $rest) -gt 1
                _cbx_help add >&2
                return 2
            end
            set -l folder $rest[1]
            if test -z "$folder"; and test "$kind" = --project
                set -l repos (_cbx_unmounted_repos $just)
                if test -z "$repos"
                    echo "cbx: every git repo under ~/Repositories is mounted already" >&2
                    return 1
                end
                set folder (printf '%s\n' $repos | fzf $fzf_dir_opts) || return
            else if test -z "$folder"
                # -d 1 pins the pick to the org layer, since add-project mounts the org
                # of any path below it anyway
                set folder (fd -t d -d 1 $fzf_fd_excludes . $HOME/Repositories | fzf $fzf_dir_opts) || return
            else
                set folder (_cbx_path $folder)
            end
            # A dry run first. It refuses a bad path, and it exits 3 when a mount holds
            # the path already, which leaves nothing to write. The recipes print the path
            # with the key of its mount, so cbx prints its own text.
            set -l plan ($root add-project --dry-run $kind $folder)
            set -l planned $status
            switch $planned
                case 0
                    $root add-project $kind $folder >/dev/null || return
                    echo "cbx: added the mount "(string replace -r '^would mount: (.*) as (groups|projects)/.*$' '$1' -- $plan) >&2
                case 3
                    echo "cbx: a mount holds it already: "(string replace -r '^already visible through \S+: ' '' -- $plan) >&2
                case '*'
                    return $planned
            end
            _cbx_apply $recreate $just
        case rename
            # The rename-project recipe moves the folder on the Mac, and for a mount it
            # also writes the new name to the list of folders. This branch is the
            # question and the apply around it.
            set -l rest $argv[2..]
            set -l recreate true
            if contains -- --no-recreate $rest
                set -e rest[(contains -i -- --no-recreate $rest)]
                set recreate false
            end
            # Both names are necessary, so this command has no fzf pick
            if test (count $rest) -ne 2
                _cbx_help rename >&2
                return 2
            end
            set -l new $rest[2]
            # The recipe checks the name too. Checked here so that a bad name is refused
            # before the question, not after.
            if test -z "$new"; or string match -q '*/*' -- $new; or contains -- "$new" . ..
                echo "cbx: the new name must be one folder name, not a path: '$new'" >&2
                return 2
            end
            # The recipe names a folder by the key of its mount, such as groups/acme
            set -l dir ($just resolve-project (_cbx_path $rest[1])) || return 1
            # sbx finds the shared folders of the agents by the path of the kit folder,
            # which is in this repository. After a move, each new sandbox gets empty
            # folders, without the logins and the history. This function and its links
            # read the repository at that path too.
            if string match -q -- "$dir/*" $repo/
                echo "cbx: refused. This rename moves $repo." >&2
                echo "sbx finds the logins and the history of the agents by the path of sbx/kits/agent-state" >&2
                echo "in it, so a new sandbox would start without them. cbx reads that path too." >&2
                echo "See \"Move the repository\" in docs/sandboxes/folders.md." >&2
                return 1
            end
            set -l old ($just mount-path $dir) || return 1
            echo "cbx: rename $dir to "(path dirname $dir)/$new >&2
            if string match -qr '^(groups|projects)/[^/]+$' -- $old
                echo "The folder is a mount, so only a new sandbox has it under the new name." >&2
            end
            # The move takes the working folder away from an agent that runs in it, so
            # name those before the question. A probe of a stopped sandbox would start it.
            set -l state ($just status)
            if test "$state" = running
                set -l pattern '^  '(string escape --style=regex -- $dir)'(?:/[^:]*)?: .*'
                set -l stranded ($just agents | string match -r -- $pattern)
                if test -n "$stranded"
                    echo "These agents run in it and lose their working folder:" >&2
                    printf '%s\n' $stranded >&2
                end
            end
            _cbx_confirm "Rename it?" || return 1
            # Its refusals are one message each already, so they pass through
            $root rename-project $old $new >/dev/null
            set -l renamed $status
            switch $renamed
                case 0
                    _cbx_apply $recreate $just
                case 4
                    # A repo in a group: the mount of the group shows the new name at once
                    return 0
                case '*'
                    return $renamed
            end
    end
end

# --- Applying a change of the mounts ---

# After add or rename: create the sandbox again when a mount waits for one, or say what
# is left to do. `recreate` is false after --no-recreate. The just invocation comes last
# because it is a list.
function _cbx_apply --argument-names recreate
    set -l just $argv[2..]
    # The table compares the mounts with the sandbox. No pending mount, nothing to apply.
    set -l table ($just projects --table)
    printf '%s\n' $table | string match -q '* pending *'; or return 0
    set -l state ($just status); or return 1
    if test "$state" = missing
        echo "cbx: no sandbox exists. `cbx --start` creates one with the mount." >&2
    else if test "$recreate" = true
        echo "cbx: the sandbox does not have the mount. A sandbox gets its folders when it is created." >&2
        cbx --recreate; or echo "cbx: not applied. Run `cbx --recreate` to apply it." >&2
    else
        echo "cbx: not applied. Run `cbx --recreate` to apply it." >&2
    end
end

# --- Confirmation ---

# Name the agent sessions that run in the sandbox, before a command that ends them. The
# just invocation is the argument.
#
# Claude sessions come with the command that resumes each, from `claude agents`. The
# other agents have no such list, so they come from the marks of run.sh.
#
# The lists go to stderr. The Claude lines also go to stdout, for _cbx_copy.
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
    printf '%s\n' $live
end

# Leave the commands that resume the Claude sessions on the clipboard, after the stop was
# confirmed: the stop ends the turns that run. The arguments are the lines of
# _cbx_sessions. The command comes first, so a paste runs as it is. The project and the
# session name follow as a shell comment, so a paste of two sessions says which is which.
# With no line, the clipboard stays as it is.
function _cbx_copy
    test -n "$argv"; or return 0
    printf '%s\n' $argv | string replace -r '^\s*(.*): (cbx resume claude .*)$' '$2 # $1' | pbcopy
    echo "cbx: resume command copied to the clipboard" >&2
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

# --- Mount candidates ---

# The git repos under ~/Repositories that no mount shows, for the fzf pick of `cbx add
# project`. A repo is left out when its org is a group mount, or when a project
# mount has its name: add-project refuses both. When the table fails, nothing is left out,
# and add-project still refuses. The just invocation is the argument.
function _cbx_unmounted_repos
    set -l mounts ($argv projects --table 2>/dev/null | string replace -rf '^(group|project)\s+(\S+)\s.*' '$1/$2')
    # -d 6: an org dir, the 4 levels projects.sh walks below it, and .git
    for repo in (fd -u --prune -g .git -d 6 -E node_modules -E .venv --base-directory $HOME/Repositories | string replace -r '/\.git/?$' '')
        contains -- group/(string split -f1 / -- $repo) $mounts; or contains -- project/(path basename -- $repo) $mounts; or echo $HOME/Repositories/$repo
    end
end

# --- Help ---

# Help text, shared by `cbx -h` and the argument errors. It prints to stdout, so
# `cbx -h | less` works. An argument error sends it to stderr.
#
# One line per command: the details are in `cbx <command> --help`.
function _cbx_usage
    echo "cbx — run a coding agent in the sandbox of Docker Sandboxes

usage: cbx <command> [<args>]   (cbx <command> --help for the details)

agents:  <agent> is claude, codex, pi, omp or freehand
  cbx <agent> [<proj>]          run the agent in a project, fzf if none
  cbx resume <agent> [<proj>]   continue the project's newest session
  cbx resume <agent> <uuid> [<proj>]
                                resume one session by id; only Claude can
                                leave out the project, for the current dir

projects:
  cbx projects                  list the projects
      --table                   the mounts, with state and host source
      --group                   each mount with its projects below it
  cbx add [<path>]              mount a path: its org under ~/Repositories,
                                else the dir itself; fzf over orgs if none
  cbx add group [<org>]         mount an org with all its repos, fzf if none
  cbx add project [<path>]      mount one dir or repo on its own, fzf over
                                the repos no mount shows if none
  cbx rename <proj> <name>      rename a repo, or a mount
  cbx cd [<path>]               fish in the sandbox, in the current dir if
                                none (also: shell, enter)

add and rename:
      --no-recreate             change the mount only; the next new
                                sandbox gets it

transcripts:
  cbx transcript <pattern>      copy the session that holds pattern (a
                                session id, a commit hash) to /tmp on the
                                other side, Mac or sandbox

monitor:
  cbx top                       agent CPU and memory, live
      --sessions                one row per agent session, live
      --htop                    htop in the sandbox
      --ps                      process tree, printed once
      --stats                   vmstat totals of the microVM, live

sandbox:
  cbx --start                   create it if needed, and start it (also: --up)
  cbx --restart                 stop it and start it
  cbx --recreate                remove it and create a new one, with the
                                current mounts, template and kit
  cbx --stop                    stop it

A project is a repo in a group mount, or a dir mounted on its own: name
it by the repo, org/repo, a path, or . inside it. The sandbox mounts each
project at its path on the Mac. It takes its mounts only when it is
created, so add and rename offer to create it again. A command that
needs the sandbox starts it. --stop, --restart and --recreate list the
agent sessions and ask first, and sessions stay resumable. Agents run
without approval prompts. In Herdr, a reopened tab (⌘⇧T) that ran an
agent gets back into its session."
end

# Short help for one command: `cbx <command> --help`. `sub` is the word after the
# command, which only matters for `cbx resume <agent> --help`.
function _cbx_help --argument-names cmd sub
    switch $cmd
        case claude codex pi omp freehand
            set -l names Claude Codex Pi "Oh My Pi" Freehand
            set -l name $names[(contains -i -- $cmd claude codex pi omp freehand)]
            echo "usage: cbx $cmd [<project>]

Run $name in a project of the sandbox. With no project, pick one with
fzf. A project is a repo name, org/repo, a path, or . for the current
dir. A name that two repos share is refused, with both.

In Herdr, the tab keeps the command that gets back into the session,
and the reopen-tab mod runs it when you reopen the tab with ⌘⇧T.
Claude, Codex and Pi come back in the session they showed; Oh My Pi and
Freehand in the newest session of the project. See
docs/guides/agent-resume.md in coding-agent-sandbox.

  cbx resume $cmd --help   continue an earlier session"
        case resume
            switch "$sub"
                case claude
                    echo "usage: cbx resume claude [<project> | <session-id> [<project>]]

Continue the newest Claude session in a project. With no argument, pick
the project with fzf. A session id resumes that exact session, in the
project if you name one, else in the current dir: --stop, --restart and
--recreate print the ids of live sessions before the stop."
                case codex pi omp freehand
                    set -l names Codex Pi "Oh My Pi" Freehand
                    set -l name $names[(contains -i -- $sub codex pi omp freehand)]
                    echo "usage: cbx resume $sub [<project> | <session-id> <project>]

Continue the newest $name session in a project. With no argument, pick
the project with fzf. A session id and its project resume that exact
session."
                case '*'
                    echo "usage: cbx resume <agent> [<project> | <session-id> [<project>]]

Continue an earlier session of claude, codex, pi, omp or freehand: the
newest one of a project, or one by its id. Only Claude can leave out
the project of an id.

  cbx resume <agent> --help   the details for one agent"
            end
        case transcript
            echo "usage: cbx transcript <pattern>

Find the Claude, Codex, Pi and Oh My Pi sessions on the Mac and in the
sandbox whose transcript holds pattern, a fixed string such as a
session id or a commit hash. Pick one with fzf when more than one
matches. It is copied to /tmp/copied-sessions on the other side, with
its subagent folder, and the path to give the agent there is printed."
        case projects
            echo "usage: cbx projects [--table | --group]

Print the projects, one key per line: each git repo in a group mount,
such as acme/renovate, and each project mount, such as chezmoi.

  --table   a table of the mounts: kind, name, state, repo count and
            host source. A mount is pending until a new sandbox has it,
            and missing when its dir on the Mac is gone. Needs no
            running sandbox.
  --group   each mount as a heading, with its projects below it"
        case top
            echo "usage: cbx top [--sessions | --htop | --ps | --stats]

Watch what runs in the sandbox. With no flag, show the CPU and memory
of the agents, the sandbox and its microVM, live. Ctrl-C ends a live
view.

  --sessions   one row per running agent session: name, status, uptime,
               CPU, memory, project and title
  --htop       htop in the sandbox
  --ps         the process tree of the sandbox, printed once
  --stats      vmstat: run queue, memory in MiB, swap, disk I/O and CPU
               of the microVM, one line each 2 seconds"
        case add
            echo "usage: cbx add [group | project] [<path>] [--no-recreate]

Add a dir to the mounts of the sandbox. A path is an org, org/repo,
absolute, or relative to the current dir.

  cbx add group [<org>]      the org dir under ~/Repositories, with
                             every repo in it, also one cloned later. A
                             path below the org mounts the org. fzf over
                             the orgs if none.
  cbx add project [<path>]   the dir itself: a dir anywhere, or one repo
                             under ~/Repositories without its org. fzf
                             over the repos that no mount shows if none.
  cbx add [<path>]           the path decides: a group under
                             ~/Repositories, else a project. fzf over
                             the orgs if none.

A sandbox takes its mounts only when it is created. So add then runs
cbx --recreate, which lists the agent sessions and asks first. A path
that the sandbox mounts already needs nothing, and asks nothing.

  --no-recreate   add the mount only; cbx --recreate applies it"
        case rename
            echo "usage: cbx rename <project> <new-name> [--no-recreate]

Rename the dir of a repo, or of a mount, on the Mac. Shows the change,
lists the agents that run in the dir, and asks first.

A repo inside a group needs nothing more: the sandbox shows the new
name at once. A mount, such as the group acme or the project chezmoi,
also gets its new name in the list of mounts. Then cbx --recreate runs,
which lists the agent sessions and asks first.

  --no-recreate   rename a mount only; cbx --recreate applies it"
        case cd shell enter
            echo "usage: cbx cd [<path>]   (aliases: shell, enter)

Open fish in the sandbox, without an agent. With no path, start in the
current dir. A path is a project, or a dir in a mount: cbx cd ./src."
        case --start --up
            echo "usage: cbx --start   (alias: --up)

Create the sandbox when it does not exist, with the current mounts,
template and kit, and start it. It runs, and holds its memory, until
cbx --stop."
        case --stop
            echo "usage: cbx --stop

Stop the sandbox. Lists the agent sessions and asks first."
        case --restart
            echo "usage: cbx --restart

Stop the sandbox and start it, or start it when it is stopped. Lists
the agent sessions and asks first. The sandbox keeps its mounts: use
--recreate to apply a new one."
        case --recreate
            echo "usage: cbx --recreate

Remove the sandbox and create a new one, with the current mounts,
template and kit. The project dirs and the shared dirs of the agents
stay. The packages and the Docker images that were installed in the
sandbox go, and the scratch files of the agents in /tmp. Lists the agent
sessions and the scratch files, and always asks first. A template of a
registry is pulled before the question, while the sandbox stays."
    end
end
