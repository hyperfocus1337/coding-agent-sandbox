# Image

Files that `Dockerfile.base` copies into the image. A change here needs an image rebuild, and CI rebuilds the images when this folder changes.

| File            | Installed as                   | Purpose                                                                                                                                        |
| --------------- | ------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| `entrypoint.sh` | `/usr/local/bin/entrypoint.sh` | Sets the sudo password from a mounted file, then drops to `agent`. The compose file of the coding-agent-container repository mounts that file. |
| `browser.sh`    | `/usr/local/bin/browser`       | `$BROWSER` shim: prints URLs for the host terminal to open.                                                                                    |
