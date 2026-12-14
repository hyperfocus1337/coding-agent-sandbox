# Fish

The `cbx` command for the fish shell of the host, which drives the sandbox of Docker Sandboxes. The folder has the layout of a fish configuration directory, so its files link into `~/.config/fish` one to one.

| File                                           | Contents                                                        |
| ---------------------------------------------- | --------------------------------------------------------------- |
| [`functions/cbx.fish`](functions/cbx.fish)     | The `cbx` function and its `_cbx_*` helpers.                    |
| [`completions/cbx.fish`](completions/cbx.fish) | The completions: commands, agents, projects, and orgs to mount. |

## Install

The files read this repository at `~/Repositories/agents/coding-agent-sandbox`, so clone it there. Then link the two files:

```sh
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/functions/cbx.fish ~/.config/fish/functions/cbx.fish
ln -s ~/Repositories/agents/coding-agent-sandbox/host/fish/completions/cbx.fish ~/.config/fish/completions/cbx.fish
```

As an alternative, add the two folders to `fish_function_path` and `fish_complete_path`. [cbx.md](../../docs/guides/cbx.md) lists the tools that `cbx` needs, describes each command, and has the [rules for a change](../../docs/guides/cbx.md#change-the-function) of the function.
