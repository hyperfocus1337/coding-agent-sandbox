# ──────────────────────────────────────────────────────────────────────────────
# Variables (shared across sections)
# ──────────────────────────────────────────────────────────────────────────────

# Six-layer image chain: base -> node -> tooling -> python -> extras -> agent.
# Each is published independently in CI. Used by both Registry (pull) and Image builds.
IMAGE_BASE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/base"
# Adds Node + all npm-global packages (JS dev tools + npm-based AI CLIs) on top of base.
IMAGE_NODE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/node"
# Adds general (non-node) developer tooling (gh, glab, tofu, cloud CLIs, git-delta, just, just-lsp, chezmoi) on top of node.
IMAGE_TOOLING := "ghcr.io/hyperfocus1337/coding-agent-sandbox/tooling"
# Adds Python + uv and the Playwright browser stack (Chromium + system deps) on top of tooling.
IMAGE_PYTHON := "ghcr.io/hyperfocus1337/coding-agent-sandbox/python"
# Adds the large tools that the cloud template skips (Emacs, ffmpeg, Azure/AWS/Oracle CLIs) on top of python.
IMAGE_EXTRAS := "ghcr.io/hyperfocus1337/coding-agent-sandbox/extras"
# The Cap CLI binary that the extras layer copies. Not a layer of the chain.
IMAGE_CAP_CLI := "ghcr.io/hyperfocus1337/coding-agent-sandbox/cap-cli"
# Adds script-based AI agent installers + agent config (Claude Code, Tessl, apm) on top of extras. The sbx template of Dockerfile.sbx builds on this image.
IMAGE_AGENT := "ghcr.io/hyperfocus1337/coding-agent-sandbox/agent"

# The sandbox of Docker Sandboxes that runs the agents. The recipes are in sbx/mod.just. See
# docs/sandboxes/README.md.

# Docker Sandboxes (sbx): `just sbx` lists the recipes.
mod sbx

# Pi has no notification of its own, but ships one as an example extension: it writes
# an OSC 777 sequence when a run settles, which the host terminal renders. Extensions are
# opt-in, so --extension loads it. Find Pi's package from its executable: pnpm writes a
# shell shim that names its target in a `# cmd-shim-target=` line, npm writes a symlink.
# scripts/sbx/run/run.sh reads this variable. See docs/guides/agent-notifications.md.
PI_NOTIFY_EXTENSION := "(begin; string replace -rf '^# cmd-shim-target=' '' < (command -s pi); or path resolve (command -s pi); end | string replace -r '/dist/.*$' '/examples/extensions/notify.ts')"

# ──────────────────────────────────────────────────────────────────────────────
# Default
# ──────────────────────────────────────────────────────────────────────────────

# --unsorted keeps recipes in source order. The recipes for daily use are in the sbx module.
# List all available recipes (default when running `just` with no arguments).
default:
    @just --list --unsorted

# ──────────────────────────────────────────────────────────────────────────────
# Updates
# ──────────────────────────────────────────────────────────────────────────────

# Each recipe does its work in the sandbox, where DEVCONTAINER is true. From the host it runs
# the sbx recipe of the same name, which starts it there.

# Update Pi, Oh My Pi, Claude Code, and Codex: in the sandbox, and from the host also on the host.
[group('setup')]
update-agents:
    @if [ "${DEVCONTAINER:-}" = true ]; then bash scripts/agents/update.sh; else just sbx update-agents; fi

# Bump the mise.toml pins and update the agents, in the sandbox (rebuild afterwards).
[group('setup')]
update:
    @if [ "${DEVCONTAINER:-}" = true ]; then just bump && just update-agents; else just sbx update; fi

# ──────────────────────────────────────────────────────────────────────────────
# Projects (the mount list of the sandbox)
# ──────────────────────────────────────────────────────────────────────────────

# The sandbox mounts the folders of sbx/mounts.yml. A group mount is an org dir under
# ~/Repositories, with every repo in it. A project mount is one dir from outside that tree. The
# recipes below change the list, and `just sbx projects` reads it. Their logic lives in
# scripts/projects/, whose lib.sh owns the path of the list and the mount line format. All three
# are prefixed with `@`: `cbx` calls them and shows what they print, so the echoed command
# line would be noise in its output.

# ARGS are `[--dry-run] [--group | --project] <path> [consistency]`. A path under
# ~/Repositories (`acme`, `acme/renovate`) mounts its org as the group <org>; any other
# absolute path mounts as the project <name>. --group and --project name the kind instead,
# so --project mounts one repo from ~/Repositories on its own. Exits 3 when a mount already
# holds the path. --dry-run prints what it would mount and changes nothing, so cbx can skip
# its question on that exit 3.
# positional-arguments: passes each argument as one word, so a path with a space stays
# whole. no-exit-message: that exit 3 is a normal outcome, not a failed recipe. Keep the
# description below it, just takes the last comment line as its `--list` text.
# Append a group or project mount to the mount list of the sandbox (a new sandbox gets it).
[group('projects')]
[no-exit-message]
[positional-arguments]
add-project +ARGS:
    @bash scripts/projects/add.sh "$@"

# PATH is the name that `just sbx mount-path` prints: a mount such as groups/acme, or a path
# inside one such as groups/acme/renovate. Prints the host
# directory it comes from, so a caller can show what a rename moves before it moves it.
# Exits 1 when no mount holds the path.
# no-exit-message: "not mounted" is an answer, not a failed recipe. Keep the
# description below it, just takes the last comment line as its `--list` text.
# Print the host directory a path in a mount comes from.
[group('projects')]
[no-exit-message]
project-source PATH:
    @bash scripts/projects/source.sh "{{ PATH }}"

# OLD is the name that `just sbx mount-path` prints. A mount (groups/acme, projects/chezmoi)
# is renamed in both places at once: the directory on the host, and the mount line. Renaming
# only one leaves the other pointing at a name that is gone. Applying it is the caller's job:
# a sandbox gets its folders only when it is created. A path inside a mount
# (groups/acme/renovate) is moved on the host only, and exits 4: the mount shows the new name
# at once, so no new sandbox is needed.
#
# NEW is one directory name, not a path: the directory keeps its parent. Exits 2 on a bad
# name, and 1 when OLD is not in a mount, the new mount name is taken, or the
# directories are not in the state a rename needs.
# no-exit-message: those refusals and the exit 4 are answers, not failed recipes. Keep
# the description below it, just takes the last comment line as its `--list` text.
# Rename a mount, or a repo in a group, on the host and in the mount list.
[group('projects')]
[no-exit-message]
rename-project OLD NEW:
    @bash scripts/projects/rename.sh "{{ OLD }}" "{{ NEW }}"

# ──────────────────────────────────────────────────────────────────────────────
# Image builds
# ──────────────────────────────────────────────────────────────────────────────

# Tool and language versions are pinned in mise.toml (single source of truth).
# To bump: edit the version in mise.toml, then rebuild. See docs/guides/version-management.md.

TZ := env("TZ", "Europe/Amsterdam")
VERSION := "local"

# Build all six images (base -> node -> tooling -> python -> extras -> agent).
[group('build')]
build: build-base build-node build-tooling build-python build-extras build-agent

# --- One layer at a time, in chain order ---

# Tags :latest for the node stage FROM. No personal state baked in: git identity, ssh config
# and keys come at runtime: `just sbx seed` writes them into the shared folders of the sandbox.
# Base devcontainer image (OS apt packages + shell/identity + mise, no Node, no developer tooling).
[group('build')]
build-base:
    docker build \
        --build-arg TZ="{{ TZ }}" \
        --build-arg IMAGE_VERSION="{{ VERSION }}-$(date +%Y%m%d%H%M%S)" \
        --tag "{{ IMAGE_BASE }}:{{ VERSION }}" \
        --tag "{{ IMAGE_BASE }}:latest" \
        --file Dockerfile.base \
        .

# Node layer on top of {{ IMAGE_BASE }}:latest (node/pnpm/yarn + all npm-global packages).
[group('build')]
build-node:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_BASE }}:latest" \
        --tag "{{ IMAGE_NODE }}:{{ VERSION }}" \
        --tag "{{ IMAGE_NODE }}:latest" \
        --file Dockerfile.node \
        .

# Tooling layer on top of {{ IMAGE_NODE }}:latest (general non-node dev tooling).
[group('build')]
build-tooling:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_NODE }}:latest" \
        --tag "{{ IMAGE_TOOLING }}:{{ VERSION }}" \
        --tag "{{ IMAGE_TOOLING }}:latest" \
        --file Dockerfile.tooling \
        .

# Python + Playwright layer on top of {{ IMAGE_TOOLING }}:latest (run after build-tooling or publish of :latest).
[group('build')]
build-python:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_TOOLING }}:latest" \
        --tag "{{ IMAGE_PYTHON }}:{{ VERSION }}" \
        --tag "{{ IMAGE_PYTHON }}:latest" \
        --file Dockerfile.python \
        .

# Not part of `build`: build-extras takes {{ IMAGE_CAP_CLI }}:latest, from this recipe or from GHCR.
# Cap CLI binary image for the extras layer (a Rust build of about 7 minutes, needs 8 GiB of memory).
[group('build')]
build-cap-cli:
    docker build \
        --tag "{{ IMAGE_CAP_CLI }}:{{ VERSION }}" \
        --tag "{{ IMAGE_CAP_CLI }}:latest" \
        --file Dockerfile.cap-cli \
        .

# Extras layer on top of {{ IMAGE_PYTHON }}:latest (large tools that the cloud template skips).
[group('build')]
build-extras:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_PYTHON }}:latest" \
        --build-arg CAP_CLI_IMAGE="{{ IMAGE_CAP_CLI }}:latest" \
        --tag "{{ IMAGE_EXTRAS }}:{{ VERSION }}" \
        --tag "{{ IMAGE_EXTRAS }}:latest" \
        --file Dockerfile.extras \
        .

# Agent layer on top of {{ IMAGE_EXTRAS }}:latest (top of chain; the sbx template builds on it).
[group('build')]
build-agent:
    docker build \
        --build-arg BASE_IMAGE="{{ IMAGE_EXTRAS }}:latest" \
        --tag "{{ IMAGE_AGENT }}:{{ VERSION }}" \
        --tag "{{ IMAGE_AGENT }}:latest" \
        --file Dockerfile.agent \
        .

# ──────────────────────────────────────────────────────────────────────────────
# Mise (tool versions in mise.toml)
# ──────────────────────────────────────────────────────────────────────────────

# --bump compares against the newest release, not only the range in the pin, so
# `node = "26"` also reports 27. --local skips the tools in your global mise config.
# Pins of `latest` never show. This only lists; edit mise.toml yourself, then rebuild.
# List the mise.toml pins that have a newer release.
[group('mise')]
outdated:
    mise outdated --bump --local

# `mise upgrade --bump` installs each new version before it rewrites the pin, and
# keeps the pin's precision (`26` becomes `27`). From the host it re-runs itself in the
# sandbox (DEVCONTAINER, set in Dockerfile.base, tells the two apart), so those installs
# never land on the host, and k3s, which ships Linux binaries only, always has a platform.
# ARGS go to mise, e.g. `just bump --dry-run` or `just bump pnpm yarn`.
# Bump the mise.toml pins to their newest release, in the sandbox (rebuild afterwards).
[group('mise')]
[no-exit-message]
bump *ARGS:
    @if [ "${DEVCONTAINER:-}" = true ]; then set -x; mise upgrade --bump --local {{ ARGS }}; else just sbx bump {{ ARGS }}; fi

# ──────────────────────────────────────────────────────────────────────────────
# Registry
# ──────────────────────────────────────────────────────────────────────────────

# Pull all images from GitHub Container Registry with latest tag.
[group('registry')]
pull:
    docker pull {{ IMAGE_BASE }}:latest
    docker pull {{ IMAGE_NODE }}:latest
    docker pull {{ IMAGE_TOOLING }}:latest
    docker pull {{ IMAGE_PYTHON }}:latest
    docker pull {{ IMAGE_AGENT }}:latest

# ──────────────────────────────────────────────────────────────────────────────
# Docker maintenance
# ──────────────────────────────────────────────────────────────────────────────

# Show what Docker is using disk on (images, containers, volumes, build cache).
[group('maintenance')]
disk-usage:
    docker system df

# Safe: keeps named volumes and in-use images. Add `-a` yourself for a deeper clean.
# Remove stopped containers, unused networks, dangling images and build cache.
[group('maintenance')]
prune:
    docker system prune -f

# Remove dangling images (untagged <none> layers left behind by rebuilds).
[group('maintenance')]
prune-images:
    docker image prune -f

# Reclaim build cache only (leaves images/containers alone).
[group('maintenance')]
prune-build-cache:
    docker builder prune -f
