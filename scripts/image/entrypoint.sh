#!/bin/sh
# Container entrypoint: seed the sudo password of agent from a runtime-mounted
# file (never baked into the image), then run the container command as agent.
#
# The password file is bind-mounted read-only at /root/.sudo-password via
# .devcontainer/docker-compose.override.yml. /root is mode 0700, so the account agent
# — and any coding agent that runs as it — cannot read the plaintext; only this entrypoint,
# which runs as root, can. If no file is mounted (published images, other users who
# skip it) sudo stays locked, exactly as if no password were ever set.
#
# CR/LF is stripped so a CRLF-saved file does not bake a stray \r into the password.
#
# PATH starts with folders that agent can write, such as ~/.local/bin, and this script runs as
# root. So it names each program by its full path.
set -eu

seed=/root/.sudo-password
if [ -s "$seed" ]; then
  printf 'agent:%s\n' "$(/usr/bin/tr -d '\r\n' <"$seed")" | /usr/sbin/chpasswd
fi

# Give login shells the container environment (image ENV and compose `environment:`). A login
# shell that starts with an empty environment gets only HOME and PATH, and herdr-core (hc) takes
# the environment of its terminals from such a shell. Without this file, an agent that hc starts
# has no CLAUDE_CONFIG_DIR and shows its first-run setup. See the Herdr guide of the
# coding-agent-container repository.
#
# Each line sets a variable only when it is unset, so a value from `docker exec -e` stays. HOME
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

# Drop root and run the container command (compose `command:`, e.g. sleep infinity) as agent.
exec /usr/sbin/runuser -u agent -- "$@"
