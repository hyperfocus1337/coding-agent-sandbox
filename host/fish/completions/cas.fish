# Completions for the `cas` function (functions/cas.fish).
#
# Three positions get completed:
#   1. the first token: the agents (`claude`, `codex`, `pi`, `omp`) and the
#      container subcommands
#   2. the argument to an agent: the projects in the container (`cas claude
#      <project>` runs Claude there), and after `cas resume`: the agent, then
#      the projects
#   3. the arguments to `add`: the kinds group and project, then org dirs under
#      ~/Repositories that are not mounted as groups yet, or a dir after
#      `project`; and the first argument to `rename`: the projects
#
# The container name is hardcoded here on purpose. cas.fish reads it from the
# Justfile via `just --evaluate CONTAINER` to avoid drift, but that spawns just
# per completion, which is too slow for something running on every keystroke. If
# CONTAINER ever changes in coding-agent-sandbox/Justfile, change it here too.
#
# The project keys, from the same script as `just projects`, so the walk over the
# group mounts is in one place. It runs list.sh directly: through just it would
# cost one more process per completion. Extra arguments go to list.sh, so
# --paths gives the paths below /workspaces. Errors are swallowed: with the
# container stopped this yields nothing rather than dumping docker noise into the
# completion pager.
function _cas_projects --description "List the projects in the coding-agent-sandbox container"
    bash $HOME/Repositories/agents/coding-agent-sandbox/scripts/projects/list.sh coding-agent-sandbox-devcontainer $argv 2>/dev/null
end

# Candidates for `cas add`: org dirs under ~/Repositories, minus the groups
# already mounted. A group shows in the listing through its repos, so a mounted
# group with no repo yet is offered again, and add-project says it is there.
# --base-directory emits the bare org form add-project takes.
function _cas_addable --description "List org dirs under ~/Repositories that are not mounted yet"
    set -l mounted (_cas_projects --paths | string replace -rf '^groups/([^/]+).*' '$1')
    for org in (fd -t d -d 1 $fzf_fd_excludes --base-directory $HOME/Repositories | string trim -r -c /)
        contains -- $org $mounted || echo $org
    end
end

# -f: no file completion, cas never takes a path from the cwd
complete -c cas -f

# Agents, first position only. A project is no longer offered here: it belongs
# after the agent that runs in it.
complete -c cas -n __fish_use_subcommand -a claude -d "Run Claude in a project"
complete -c cas -n __fish_use_subcommand -a codex -d "Run Codex in a project"
complete -c cas -n __fish_use_subcommand -a pi -d "Run Pi in a project"
complete -c cas -n __fish_use_subcommand -a omp -d "Run Oh My Pi in a project"
complete -c cas -n __fish_use_subcommand -a resume -d "Continue an earlier session of an agent"
complete -c cas -n __fish_use_subcommand -a transcript -d "Copy a session transcript to the other side"

# Targets, first position only. -a splits on whitespace, so each alias pair
# shares one line and both spellings get the same description.
complete -c cas -n __fish_use_subcommand -a projects -d "List the projects in the container"
complete -c cas -n __fish_use_subcommand -a top -d "Watch the agents and processes in the container"
complete -c cas -n __fish_use_subcommand -a add -d "Mount a group or a project, then offer to restart"
complete -c cas -n __fish_use_subcommand -a rename -d "Rename a repo or a mount on the host and in /workspaces"
complete -c cas -n __fish_use_subcommand -a 'cd shell enter' -d "Shell in the container, at /workspaces or a project"

# Container lifecycle, also first position only: each one is the whole command
complete -c cas -n __fish_use_subcommand -l start -d "Start the container"
complete -c cas -n __fish_use_subcommand -l up -d "Start the container"
complete -c cas -n __fish_use_subcommand -l restart -d "Apply compose changes, then bounce the container"
complete -c cas -n __fish_use_subcommand -l recreate -d "Delete the container, start a fresh one"
complete -c cas -n __fish_use_subcommand -l stop -d "Stop the container"
complete -c cas -s h -l help -d "Show usage"

# `cas <agent> <project>`
complete -c cas -n "__fish_is_nth_token 2; and __fish_seen_subcommand_from claude codex pi omp; and not __fish_seen_subcommand_from resume" -a '(_cas_projects)' -d Project

# The view flags of `cas projects` and `cas top`, one each, so none is offered once
# one is given
complete -c cas -n "__fish_seen_subcommand_from projects; and not __fish_seen_argument -l table -l group" -l table -d "The mounts, with state and host source"
complete -c cas -n "__fish_seen_subcommand_from projects; and not __fish_seen_argument -l table -l group" -l group -d "Each mount with its projects below it"
complete -c cas -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l sessions -d "One row per agent session, live"
complete -c cas -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l htop -d "htop in the container"
complete -c cas -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l ps -d "Process tree, printed once"
complete -c cas -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps -l stats" -l stats -d "docker stats totals, live"

# `cas add [group | project] <path>`. Without project, add-project mounts the org of
# any path under ~/Repositories, so only the org is offered. A project is any dir.
complete -c cas -n "__fish_seen_subcommand_from add; and __fish_is_nth_token 2" -a group -d "Mount an org with all its repos"
complete -c cas -n "__fish_seen_subcommand_from add; and __fish_is_nth_token 2" -a project -d "Mount one dir or repo on its own"
complete -c cas -n "__fish_seen_subcommand_from add; and not __fish_seen_subcommand_from project" -a '(_cas_addable)' -d Group
complete -c cas -n "__fish_seen_subcommand_from add; and __fish_seen_subcommand_from project" -a '(__fish_complete_directories)'
complete -c cas -n "__fish_seen_subcommand_from add" -l no-restart -d "Mount only, leave the container alone"

# `cas rename <project> <new-name>`; the project is offered in the first position
# only, since the second is a new name. A mount, such as groups/acme, is typed.
complete -c cas -n "__fish_seen_subcommand_from rename; and __fish_is_nth_token 2" -a '(_cas_projects)' -d Project
complete -c cas -n "__fish_seen_subcommand_from rename" -l no-restart -d "Edit the mount only, leave the container alone"

# `cas resume <agent> <project>`. Every mounted project is offered rather than
# only the ones with history, since checking that needs a second container
# round-trip
complete -c cas -n "__fish_seen_subcommand_from resume; and __fish_is_nth_token 2" -a 'claude codex pi omp' -d Agent
complete -c cas -n "__fish_seen_subcommand_from resume; and __fish_is_nth_token 3" -a '(_cas_projects)' -d Project

# `cas cd <path>`; only the projects are offered, a subdirectory under one would
# need a container round-trip per keystroke to list
complete -c cas -n "__fish_seen_subcommand_from cd" -a '(_cas_projects)' -d Project
