# Completions for the `cbx` function (functions/cbx.fish).
#
# Two positions get completed:
#   1. the first token: the agents (`claude`, `codex`, `pi`, `omp`) and the commands
#      of the sandbox
#   2. the argument to an agent, to `resume <agent>` and to `cd`: the projects

# The project keys, from the same script as `just sbx projects`. It runs the script
# directly: through just it would cost one more process per completion. It reads the
# compose override and walks the folders on the Mac, so it needs no sandbox.
function _cbx_projects --description "List the projects of the coding-agent-sandbox sandbox"
    bash $HOME/Repositories/agents/coding-agent-sandbox/scripts/sbx/projects.sh 2>/dev/null
end

# -f: no file completion. A path still works as a project when it is typed.
complete -c cbx -f

# Agents, first position only
complete -c cbx -n __fish_use_subcommand -a claude -d "Run Claude in a project"
complete -c cbx -n __fish_use_subcommand -a codex -d "Run Codex in a project"
complete -c cbx -n __fish_use_subcommand -a pi -d "Run Pi in a project"
complete -c cbx -n __fish_use_subcommand -a omp -d "Run Oh My Pi in a project"
complete -c cbx -n __fish_use_subcommand -a resume -d "Continue an earlier session of an agent"

# Targets, first position only
complete -c cbx -n __fish_use_subcommand -a projects -d "List the projects"
complete -c cbx -n __fish_use_subcommand -a top -d "Watch the agents and processes in the sandbox"
complete -c cbx -n __fish_use_subcommand -a 'cd shell enter' -d "Shell in the sandbox, in a project"

# Sandbox lifecycle, also first position only: each one is the whole command
complete -c cbx -n __fish_use_subcommand -l start -d "Create the sandbox if needed, and start it"
complete -c cbx -n __fish_use_subcommand -l up -d "Create the sandbox if needed, and start it"
complete -c cbx -n __fish_use_subcommand -l restart -d "Stop the sandbox and start it"
complete -c cbx -n __fish_use_subcommand -l recreate -d "Remove the sandbox, create a new one"
complete -c cbx -n __fish_use_subcommand -l stop -d "Stop the sandbox"
complete -c cbx -s h -l help -d "Show usage"

# `cbx <agent> <project>`
complete -c cbx -n "__fish_is_nth_token 2; and __fish_seen_subcommand_from claude codex pi omp; and not __fish_seen_subcommand_from resume" -a '(_cbx_projects)' -d Project

# The view flags of `cbx top`, one, so none is offered once one is given
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps" -l sessions -d "One row per agent session, live"
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps" -l htop -d "htop in the sandbox"
complete -c cbx -n "__fish_seen_subcommand_from top; and not __fish_seen_argument -l sessions -l htop -l ps" -l ps -d "Process tree, printed once"

# `cbx resume <agent> <project>`
complete -c cbx -n "__fish_seen_subcommand_from resume; and __fish_is_nth_token 2" -a 'claude codex pi omp' -d Agent
complete -c cbx -n "__fish_seen_subcommand_from resume; and __fish_is_nth_token 3" -a '(_cbx_projects)' -d Project

# `cbx cd <path>`; only the projects are offered
complete -c cbx -n "__fish_seen_subcommand_from cd shell enter" -a '(_cbx_projects)' -d Project
