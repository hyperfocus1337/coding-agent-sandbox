# Scripts

The scripts behind the `Justfile` recipes and the image build. Run them through `just` from the repository root. Each script explains itself in its header comment.

| Folder                   | Contents                                                                            | Runs                                      |
| ------------------------ | ----------------------------------------------------------------------------------- | ----------------------------------------- |
| [`agents/`](agents/)     | Start agents in the sandbox, list and copy sessions, update agents.                 | Host, and `update.sh` also in the sandbox |
| [`image/`](image/)       | Files that `Dockerfile.base` copies into the image.                                 | In the image                              |
| [`projects/`](projects/) | Add and rename the mounts of the sandbox, in its mount list.                        | Host                                      |
| [`sbx/`](sbx/)           | Create, start, fill, watch and back up the sandbox.                                 | Host, or sent into the sandbox            |
| [`test/`](test/)         | Tests for the Python scripts, `agents/exec.sh`, the recipes and the `cbx` function. | Host                                      |

## Where a script runs

- **Host:** the recipe runs `bash scripts/...` or `python3 scripts/...` on your machine. The script calls `sbx exec` itself when it needs the sandbox.
- **Sent into the sandbox:** the recipe runs `sbx exec ... "$(cat scripts/...)"`, so the file content runs in the sandbox.
- **In the image:** `Dockerfile.base` copies the file into the image. CI rebuilds the images only when `scripts/image/` changes, so put nothing else there.

Scripts that resolve the repository root use `../..` from their own directory. Keep every script one folder below `scripts/`.
