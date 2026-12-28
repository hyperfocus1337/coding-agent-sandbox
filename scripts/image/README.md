# Image

Files that `Dockerfile.base` copies into the image. A change here needs an image rebuild, and CI rebuilds the images when this folder changes.

| File            | Installed as                   | Purpose                                                                                                                |
| --------------- | ------------------------------ | ---------------------------------------------------------------------------------------------------------------------- |
| `entrypoint.sh` | `/usr/local/bin/entrypoint.sh` | Writes the environment for login shells, then runs a command as `agent`. The kit of the sandbox runs it at each start. |
| `browser.sh`    | `/usr/local/bin/browser`       | `$BROWSER` shim: prints URLs for the host terminal to open.                                                            |
| `retry.sh`      | `/usr/local/bin/retry`         | Runs a command at most 5 times, 30 seconds apart. The Dockerfiles use it for `apt-get update`.                         |
