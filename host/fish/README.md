# Fish

The `cas` and `cbx` commands for the fish shell of the host: `cas` drives the devcontainer, and `cbx` drives the sandbox of Docker Sandboxes. The folder has the layout of a fish configuration directory, so its files link into `~/.config/fish` one to one.

| File                                           | Contents                                                                                    |
| ---------------------------------------------- | ------------------------------------------------------------------------------------------- |
| [`functions/cas.fish`](functions/cas.fish)     | The `cas` function and its `_cas_*` helpers. fish loads the file on the first use of `cas`. |
| [`completions/cas.fish`](completions/cas.fish) | The completions: commands, agents, projects in the container, and orgs to mount.            |
| [`functions/cbx.fish`](functions/cbx.fish)     | The `cbx` function and its `_cbx_*` helpers.                                                |
| [`completions/cbx.fish`](completions/cbx.fish) | The completions: commands, agents, and projects.                                            |

## Install

The files read this repository at `~/Repositories/agents/coding-agent-sandbox`, so clone it there. Then link the files of `cas`, and in the same way the two files of `cbx`:

```sh
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/functions/cas.fish ~/.config/fish/functions/cas.fish
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/completions/cas.fish ~/.config/fish/completions/cas.fish
```

As an alternative, add the two folders to `fish_function_path` and `fish_complete_path`. [cas.md](../../docs/guides/cas.md) lists the tools that `cas` needs and describes each command, and [cbx.md](../../docs/guides/cbx.md) does the same for `cbx`.

## Change the function

These rules are for `cas`. `cbx` has the same rules with its own names, in [cbx.md](../../docs/guides/cbx.md#change-the-function).

- Keep each helper in `functions/cas.fish` with the prefix `_cas_`. fish finds a function by the name of its file, so a helper loads only together with `cas`, from this file.
- The completions do not load the function file. Their helpers, `_cas_projects` and `_cas_addable`, are in `completions/cas.fish`.
- A new command needs four places: the list of known commands in the preflight, the `switch` that runs it, `_cas_usage` and `_cas_help`. Add it to the completions and to [cas.md](../../docs/guides/cas.md) too.
- After a change, run [`scripts/test/cas-resume.sh`](../../scripts/test/cas-resume.sh) from the repository root. It needs no container.
