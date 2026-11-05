# ~/.profile: executed by Bourne-compatible login shells.

if [ "$BASH" ]; then
  if [ -f ~/.bashrc ]; then
    # ~/.bashrc comes from /etc/skel in the image, not from this repo, so shellcheck cannot read it.
    # shellcheck source=/dev/null
    . ~/.bashrc
  fi
fi

# PATH is restored by /etc/profile.d/00-image-path.sh, since /etc/profile resets it before this
# file runs.

# The prompt hooks load only in an interactive shell. Claude Code and Codex make their shell
# snapshots with a login bash that is not interactive, and starship cost 50 to 110 ms of it
# (3 calls through the mise shim, about 17 ms each) for a prompt that never shows. The direnv hook runs from
# PROMPT_COMMAND, which fires only at a prompt, so agent commands lose nothing. Each hook also
# checks for its tool, so a login shell that cannot see the tool stays quiet.
case $- in
  *i*)
    # direnv hook for automatic .envrc loading
    command -v direnv >/dev/null && eval "$(direnv hook bash)"

    # Add at the end of the file
    command -v starship >/dev/null && eval "$(starship init bash)"
    ;;
esac