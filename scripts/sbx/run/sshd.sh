#!/usr/bin/env bash
# Serve SSH on the Mac for the Herdr app of a phone, and send each connection into a sandbox.
#
# Usage: sshd.sh <name>             run the SSH server in the foreground, for launchd
#        sshd.sh <name> --forced    run the command of one connection, for sshd
#
# The phone app reads a machine only over SSH, not through the `hc` machine of the Mac
# (herdrdev/herdr-app#1702). This server makes the sandbox a machine of its own for the phone,
# with no SSH server and no published port in the sandbox.
#
# It listens only on the Tailscale address of the Mac, and accepts the keys of
# ~/.ssh/authorized_keys. herdr.sh runs each command in the sandbox, never on the Mac, and does
# not start a stopped sandbox.
#
# Workaround for https://github.com/herdrdev/herdr-app/issues/1702: remove it when the phone app
# shows `--via` machines. See docs/sandboxes/workaround.md.
set -euo pipefail

name="${1?usage: sshd.sh <name> [--forced]}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# sshd and launchd give a short PATH: sbx, jq and tailscale are in Homebrew, and tailscale finds
# the Tailscale app with lsof, in /usr/sbin.
export PATH="$PATH:/opt/homebrew/bin:/usr/sbin"

if [[ "${2:-}" == --forced ]]; then
  if [[ -z "${SSH_ORIGINAL_COMMAND:-}" ]]; then
    echo "sshd: this port runs commands only, it has no login shell" >&2
    exit 1
  fi
  exec "$here/herdr.sh" "$name" sh -c "$SSH_ORIGINAL_COMMAND"
fi

state="$HOME/.local/state/coding-agent-sandbox-sshd"
key="$state/host_ed25519"
mkdir -p "$state"
[[ -f "$key" ]] || ssh-keygen -q -t ed25519 -N '' -f "$key"

# Without Tailscale this fails, and launchd tries again.
address="$(tailscale ip -4)"

exec /usr/sbin/sshd -D -e -f /dev/null \
  -o "ListenAddress=$address" \
  -o "Port=${SBX_SSHD_PORT:-2222}" \
  -o "HostKey=$key" \
  -o "PidFile=none" \
  -o "AllowUsers=$(id -un)" \
  -o "AuthorizedKeysFile=.ssh/authorized_keys" \
  -o "AuthenticationMethods=publickey" \
  -o "PasswordAuthentication=no" \
  -o "KbdInteractiveAuthentication=no" \
  -o "DisableForwarding=yes" \
  -o "PermitTTY=no" \
  -o "PermitUserRC=no" \
  -o "ForceCommand='$here/sshd.sh' '$name' --forced"
