#!/usr/bin/env bash
# List the Claude sessions running in the container, one line each: where it runs, what
# it is about, and the command that gets back into it.
#
# Usage: sessions.sh <container> <resume-command>
#
# <resume-command> is prefixed to the session id, so each line ends in a command the
# caller's own users can paste: `just resume-session` from a recipe, `cas resume claude`
# from cas.
#
# No session running prints nothing: a caller that asks before it kills the container
# has to tell "nothing is running" from "could not ask", and gets that from empty output
# against a non-zero exit. A caller that wants a message for the empty case adds it.
#
# `claude agents --json` is Claude's own session index (pid, cwd, sessionId, name,
# status), so this needs no process scanning and no guessing at how transcript paths are
# encoded. It has no Codex counterpart, so a running Codex session is not listed.
#
# With AGENT_RUNTIME=sbx, <container> is a sandbox of Docker Sandboxes. cbx starts each session
# in a folder, so there each command also ends in the folder of the session.
#
# Run from the repository root via: just sessions, just sbx sessions
set -euo pipefail

usage="usage: sessions.sh <container> <resume-command>"
container="${1?$usage}"
resume="${2?$usage}"

run=(docker exec -u agent "$container")
[[ "${AGENT_RUNTIME:-}" != sbx ]] || run=(sbx exec "$container")

sessions="$("${run[@]}" claude agents --json 2>/dev/null </dev/null)" || {
  echo "sessions: could not list the Claude sessions in $container" >&2
  exit 1
}

# --- One line per session ---

# The first prompt of a session, the fallback for a session without a title. It is cut
# to 50 characters so a five-session list stays one line each.
#
# ~/.claude/history.jsonl holds one record per submitted prompt, with the text as
# `display` and the session it belongs to. So the first record for an id is that
# session's first prompt, and nothing has to be filtered out of the transcript: caveats,
# slash-command markers and tool results never reach this file.
#
# Prints nothing for a session that has no prompt yet, or when the file cannot be read.
first_prompt() {
  "${run[@]}" sh -c "grep -m1 -F $1 ~/.claude/history.jsonl 2>/dev/null" </dev/null |
    jq -r '.display | split("\n")[0] // empty' | cut -c1-50
}

# The title of a session, as the `/resume` list and the session picker of Emacs show it:
# the last `/rename` title, else the last title Claude wrote, cut like the prompt.
# `claude agents --json` has neither, so they come from the transcript. Its directory is
# the encoded cwd, so a glob on the id finds it without the encoding.
#
# Prints nothing for a session without a title yet, or when the transcript cannot be read.
title() {
  "${run[@]}" sh -c \
    "grep -hE '\"type\":\"(custom-title|ai-title)\"' ~/.claude/projects/*/$1.jsonl 2>/dev/null" </dev/null |
    jq -rs '(map(.customTitle // empty) | last) // (map(.aiTitle // empty) | last) // empty' |
    cut -c1-50
}

while IFS=$'\t' read -r id project cwd name status; do
  # The name from Claude comes first: it is short, and it is the same string
  # `claude agents` shows. It is only a slug of the directory unless the session was
  # named, so "chezmoi-01" and "chezmoi-02" tell two sessions in one project apart
  # without saying what either is about. The title says that, else the first prompt,
  # so one of them is added when there is one.
  about="$name, $status"
  # Both pipelines fail when the grep finds nothing, which is a session without a
  # title or a prompt, not an error
  about_text="$(title "$id" || true)"
  if [[ -z "$about_text" ]]; then
    about_text="$(first_prompt "$id" || true)"
  fi
  # A `/rename` title can also be the name, so do not show it twice
  if [[ -n "$about_text" && "$about_text" != "$name" ]]; then
    about="$about, \"$about_text\""
  fi
  # Resuming by id ignores the cwd, so the printed command needs no project. It also
  # works for a session in a subdirectory, or in a cwd outside /workspaces.
  command="$resume $id"
  [[ "${AGENT_RUNTIME:-}" != sbx ]] || command+=" $(printf '%q' "$cwd")"
  echo "$project ($about): $command"
done < <(jq -r --arg repositories "$HOME/Repositories/" '.[] | [.sessionId, (.cwd | ltrimstr("/workspaces/groups/") | ltrimstr("/workspaces/projects/") | ltrimstr($repositories)), .cwd, .name, .status] | @tsv' <<<"$sessions")
