# Recipes for the cloud of Docker Sandboxes (`sbx --cloud`): `just sbx cloud <recipe>`.
# A cloud sandbox has no folder of the Mac, so no repository and no agent login, and it costs money
# while it runs. See docs/sandboxes/cloud.md. The recipes run in sbx/, except the [no-cd] ones.

# The name of the template image in a registry that the cloud can pull, such as
# docker.io/acme/coding-agent-sandbox:latest. `image` pushes it, and `create` starts a sandbox
# from it.
CLOUD_IMAGE := env("SBX_CLOUD_IMAGE", "")

# The image chain of the cloud template: the agent layer on python, without the extras layer.
CLOUD_BASE := "ghcr.io/hyperfocus1337/coding-agent-sandbox/devcontainer-python:latest"
CLOUD_AGENT := "coding-agent-sandbox/devcontainer-agent:cloud"

# The chezmoi source of the agent config that `create` applies in the new sandbox. It must be
# public. An empty SBX_CLOUD_CONFIG skips the step.
CLOUD_CONFIG := env("SBX_CLOUD_CONFIG", "https://github.com/hyperfocus1337/coding-agent-config.git")

# The local sandbox that `move` takes to the cloud, as in mod.just.
NAME := env("SBX_NAME", "coding-agent-sandbox")

# List the cloud recipes (default when running `just sbx cloud` with no recipe).
default:
    @just --justfile "{{ justfile() }}" --list sbx::cloud --unsorted

# The header of cloud-image.sh tells what goes into the template and how it checks the size.

# Build the cloud template and push it to the registry of SBX_CLOUD_IMAGE, for `create`.
[group('template')]
image:
    @bash ../scripts/sbx/cloud/cloud-image.sh "{{ CLOUD_IMAGE }}" "{{ CLOUD_BASE }}" "{{ CLOUD_AGENT }}"

# FOLDER is in a git repository on the Mac. See the header of cloud.sh for what travels.

# Create a cloud sandbox from the image, take the repository of FOLDER to it, and apply the config.
[group('sandbox')]
[no-cd]
[no-exit-message]
[positional-arguments]
create NAME FOLDER="":
    @SBX_CLOUD_CONFIG="{{ CLOUD_CONFIG }}" bash "{{ source_directory() }}/../scripts/sbx/cloud/cloud.sh" create "$1" "{{ CLOUD_IMAGE }}" "${2:-}"

# The cloud sandbox gets the name of the local one. `sbx move` asks first, because the folders
# of the Mac do not travel. The local sandbox stays: start it again with `just sbx start`.

# Move the disk of the sandbox to the cloud, and take the repository of FOLDER to it.
[group('sandbox')]
[no-cd]
[no-exit-message]
[positional-arguments]
move FOLDER="":
    @bash "{{ source_directory() }}/../scripts/sbx/cloud/cloud.sh" move "{{ NAME }}" "${1:-}"

# The new sandbox has no kit and no folders of the mount list, and the cloud sandbox stops.

# Move the disk of a cloud sandbox to a new local sandbox, moved-<name>.
[group('sandbox')]
return CLOUD_NAME:
    sbx move "{{ CLOUD_NAME }}" --to local

# List the cloud sandboxes.
[group('sandbox')]
ls:
    @sbx --cloud ls

# Open a terminal in a cloud sandbox. A stopped one starts first.
[group('sandbox')]
attach CLOUD_NAME:
    sbx --cloud attach "{{ CLOUD_NAME }}"

# EXTEND is a time with a plus sign, such as +2h. The end is at most 24 hours after the create.

# Show the time that a cloud sandbox has left, or extend it.
[group('sandbox')]
ttl CLOUD_NAME EXTEND="":
    sbx --cloud ttl {{ EXTEND }} "{{ CLOUD_NAME }}"

# sbx asks first: the disk of a cloud sandbox is gone after this. Run `fetch` before it.

# Remove a cloud sandbox.
[group('sandbox')]
rm CLOUD_NAME:
    sbx --cloud rm "{{ CLOUD_NAME }}"

# Take the repository of FOLDER to a cloud sandbox, at /home/agent/workspace.
[group('repository')]
[no-cd]
[no-exit-message]
[positional-arguments]
push CLOUD_NAME FOLDER:
    @bash "{{ source_directory() }}/../scripts/sbx/cloud/cloud.sh" push "$1" "$2"

# Fetch the branches of a cloud sandbox into the repository of FOLDER, as cloud-<name>/<branch>.
[group('repository')]
[no-cd]
[no-exit-message]
[positional-arguments]
fetch CLOUD_NAME FOLDER:
    @bash "{{ source_directory() }}/../scripts/sbx/cloud/cloud.sh" fetch "$1" "$2"
