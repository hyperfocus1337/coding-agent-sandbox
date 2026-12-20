# Completions for the `cbx` function (functions/cbx.fish).
#
# Three positions get completed:
#   1. the first token: the agents (`claude`, `codex`, `pi`, `omp`, `freehand`) and the
#      commands of the sandbox
#   2. the argument to an agent, to `resume <agent>` and to `cd`: the projects
#   3. the arguments to `add`: the kinds group and project, then org dirs under
#      ~/Repositories that are not mounted as groups yet, or a dir after
#      `project`; and the first argument to `rename`: the projects

# The project keys, from the same script as `just sbx projects`. It runs the script
# directly: through just it would cost one more process per completion. It reads the
# mount list and walks the folders on the Mac, so it needs no sandbox.
function _cbx_projects --description "List the projects of the coding-agent-sandbox sandbox"
    bash $HOME/Repositories/agents/coding-agent-sandbox/scripts/sbx/setup/host/projects.sh 2>/dev/null
end

# Candidates for `cbx add`: org dirs under ~/Repositories, minus the groups already
# mounted. A group shows in the listing through its repos, so a mounted group with no
# repo yet is offered again, and add-project says it is there. --base-directory emits
# the bare org form add-project takes.
function _cbx_addable --description "List org dirs under ~/Repositories that are not mounted yet"
    set -l mounted (_cbx_projects | string replace -rf '^([^/]+)/.*' '$1')
    for org in (fd -t d -d 1 $fzf_fd_excludes --base-directory $HOME/Repositories | string trim -r -c /)
        contains -- $org $mounted || echo $org
    end
end

# -f: no file completion. A path still works as a project when it is typed.
complete -c cbx -f

# Agents, first position only
complete -c cbx -n __fish_use_subcommand -a claude -d "Run Claude in a project"
complete -c cbx -n __fish_use_subcommand -a codex -d "Run Codex in a project"
complete -c cbx -n __fish_use_subcommand -a pi -d "Run Pi in a project"
complete -c cbx -n __fish_use_subcommand -a omp -d "Run Oh My Pi in a project"
complete -c cbx -n __fish_use_subcommand -a freehand -d "Run Freehand in a project"
complete -c cbx -n __fish_use_subcommand -a resume -d "Continue an earlier session of an agent"

# Targets, first position only
complete -c cbx -n __fish_use_subcommand -a transcript -d "Copy a session transcript to the other side"
complete -c cbx -n __fish_use_subcommand -a projects -d "List the projects"
complete -c cbx -n __fish_use_subcommand -a top -d "Watch the agents and processes in the sandbox"
complete -c cbx -n __fish_use_subcommand -a add -d "Mount a group or a project, then offer a new sandbox"
complete -c cbx -n __fish_use_subcommand -a rename -d "Rename a repo or a mount on the Mac"
complete -c cbx -n __fish_use_subcommand -a 'cd shell enter' -d "Shell in the sandbox, in a project"

# Sandbox lifecycle, also first position only: each one is the whole command
complete -c cbx -n __fish_use_subcommand -l start -d "Create the sandbox if needed, and start it"
complete -c cbx -n __fish_use_subcommand -l up -d "Create the sandbox if needed, and start it"
complete -c cbx -n __fish_use_subcommand -l restart -d "Stop the sandbox and start it"
complete -c cbx -n __fish_use_subcommand -l recreate -d "Remove the sandbox, create a new one"
complete -c cbx -n __fish_use_subcommand -l stop -d "Stop the sandbox"
complete -c cbx -s h -l help -d "Show usage"

# `cbx <agent> <project>`
complete -c cbx -n "__fish_is_nth_token 2; and __fish_seen_subcommand_from claude codex pi omp freehand; and not __fish_seen_subcommand_from resume" -a '(_cbx_projects)' -d Project

# The view flags of `cbx projects` and `cbx top`. Each takes one, so none is offered
# once one is given.
complete -c cbx -n "__fish_seen_subcommand_from projects; and not __fish_seen_argument -l table -l group" -l table -d "The mounts, with state and host source"
complete -c cbx -n "__fish_seen_subcommand_from projects; and not __fish_seen_argument -l table -l group" -l group -d "Each mount with its projects below it"
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l sessions -d "One row per agent session, live"
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l htop -d "htop in the sandbox"
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l ps -d "Process tree, printed once"
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l stats -d "vmstat totals of the microVM, live"

# `cbx resume <agent> <project>`
complete -c cbx -n "__fish_seen_subcommand_from resume; and __fish_is_nth_token 2" -a 'claude codex pi omp freehand' -d Agent
complete -c cbx -n "__fish_seen_subcommand_from resume; and __fish_is_nth_token 3" -a '(_cbx_projects)' -d Project

# `cbx cd <path>`; only the projects are offered
complete -c cbx -n "__fish_seen_subcommand_from cd shell enter" -a '(_cbx_projects)' -d Project

# `cbx add [group | project] <path>`. Without project, add-project mounts the org of
# any path under ~/Repositories, so the unmounted orgs are the candidates. After
# project, any dir is one.
complete -c cbx -n "__fish_seen_subcommand_from add; and __fish_is_nth_token 2" -a group -d "Mount an org with all its repos"
complete -c cbx -n "__fish_seen_subcommand_from add; and __fish_is_nth_token 2" -a project -d "Mount one dir or repo on its own"
complete -c cbx -n "__fish_seen_subcommand_from add; and not __fish_seen_subcommand_from project" -a '(_cbx_addable)' -d Group
complete -c cbx -n "__fish_seen_subcommand_from add; and __fish_seen_subcommand_from project" -a '(__fish_complete_directories)'
complete -c cbx -n "__fish_seen_subcommand_from add" -l no-recreate -d "Mount only, leave the sandbox alone"

# `cbx rename <project> <new-name>`; the project is offered in the first position
# only, since the second is a new name
complete -c cbx -n "__fish_seen_subcommand_from rename; and __fish_is_nth_token 2" -a '(_cbx_projects)' -d Project
complete -c cbx -n "__fish_seen_subcommand_from rename" -l no-recreate -d "Rename a mount only, leave the sandbox alone"
