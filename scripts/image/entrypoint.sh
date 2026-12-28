#!/bin/sh
# Give login shells the environment of this process, then run a command as agent. The kit runs it
# as root at each start of the sandbox (sbx/kits/agent-state/spec.yaml), with `true` as the command.
#
# PATH starts with folders that agent can write, such as ~/.local/bin, and this script runs as
# root. So it names each program by its full path.
set -eu

# The environment has the ENV of the image and the variables of the sandbox. A login shell that
# starts with an empty environment gets only HOME and PATH, and herdr-core (hc) takes the
# environment of its terminals from such a shell. Without this file, an agent that hc starts has no CLAUDE_CONFIG_DIR and shows its first-run setup. See docs/sandboxes/connections.md#herdr.
#
# Each line sets a variable only when it is unset, so a value from `sbx exec -e` stays. HOME
# is the one of root here, and 00-image-path.sh sets PATH. Bash reads the environment with
# builtins only, so a value with a newline stays whole. The user can read the file, as it can
# read the same values in the environment of its own processes.
/bin/bash -s >/etc/profile.d/10-container-env.sh <<'EOF'
quote="'\\''"
while IFS= read -r -d '' pair; do
  name=${pair%%=*} value=${pair#*=}
  case $name in HOME | PATH | PWD | OLDPWD | SHLVL | USER | LOGNAME | _) continue ;; esac
  [[ $name =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
  printf '[ "${%s+x}" ] || export %s='\''%s'\''\n' "$name" "$name" "${value//\'/$quote}"
done </proc/self/environ
EOF

# Drop root and run the command as agent.
exec /usr/sbin/runuser -u agent -- "$@"
