#!/usr/bin/env bash
# Move the git settings of a sandbox from ~/.config/git/config to ~/.gitconfig. Runs in the
# sandbox.
#
# Usage: git-config.sh
#
# ~/.config/git is a shared folder of the kit, and chezmoi of coding-agent-config manages the
# config file in it. Two writers put lines of their own into that file:
#   - sbx sets safe.directory and core.checkStat with `git config --global` when it creates a
#     sandbox. A new sandbox has no ~/.gitconfig at that moment, so git writes to the other file.
#   - The seed of an older version wrote the include of the git identity there.
# chezmoi then finds a file that it did not write, and asks before each apply. So this moves the
# lines to ~/.gitconfig, which is on the disk of the sandbox and stays through a stop. That file
# also gets the include of ~/.config/git/gitconfig, the git identity that the seed copies.
#
# A second run changes nothing.
#
# Run via: just sbx create
set -euo pipefail

shared="$HOME/.config/git/config"
own="$HOME/.gitconfig"
identity="$HOME/.config/git/gitconfig"

if [[ -f "$shared" ]]; then
  for key in safe.directory core.checkStat; do
    while IFS= read -r value; do
      git config --file "$own" --fixed-value --replace-all "$key" "$value" "$value"
    done < <(git config --file "$shared" --get-all "$key" || true)
    # Status 5: the file does not have the key.
    git config --file "$shared" --unset-all "$key" || true
  done
  git config --file "$shared" --fixed-value --unset-all include.path gitconfig || true
fi
git config --file "$own" --fixed-value --replace-all include.path "$identity" "$identity"
