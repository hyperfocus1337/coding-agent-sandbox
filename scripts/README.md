# Scripts

The scripts behind the `Justfile` recipes and the image build. Run them through `just` from the repository root. Each script explains itself in its header comment.

| Folder                       | Contents                                                                          | Runs                                    |
| ---------------------------- | --------------------------------------------------------------------------------- | --------------------------------------- |
| [`agents/`](agents/)         | Start agents in the container, list and copy sessions, update agents.             | Host, and `update.sh` also in container |
| [`container/`](container/)   | Restart, volume ownership, access overview, resource view.                        | Host, or sent into the container        |
| [`image/`](image/)           | Files that `Dockerfile.base` copies into the image.                               | In the image                            |
| [`projects/`](projects/)     | Mount, list, rename, and resolve projects under `/workspaces`.                    | Host                                    |
| [`sbx/`](sbx/)               | Create, start, and fill the Docker Sandboxes sandbox.                             | Host                                    |
| [`watchtower/`](watchtower/) | Watchtower GHCR credentials.                                                      | Host                                    |
| [`test/`](test/)             | Tests for the Python scripts, `agents/exec.sh` and the `cas` and `cbx` functions. | Host                                    |

## Where a script runs

- **Host:** the recipe runs `bash scripts/...` or `uv run --script scripts/...` on your machine. The script calls `docker exec` itself when it needs the container.
- **Sent into the container:** the recipe runs `docker exec ... "$(cat scripts/...)"`, so the file content runs in the container and the file is not mounted there.
- **In the image:** `Dockerfile.base` copies the file into the image. CI rebuilds the images only when `scripts/image/` changes, so put nothing else there.

Scripts that resolve the repository root use `../..` from their own directory. Keep every script one folder below `scripts/`.
