# cmux scripts

Connect Pi inside the devcontainer to the host cmux terminal through `just pi`.

| File                | Runs                              | Purpose                                                                                                                                                               |
| ------------------- | --------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `pi-cmux.py`        | Host, with `uv run`               | Start Pi through `../agents/exec.sh`, report lifecycle state and generated titles, maintain the host session-to-surface mapping, and hold `caffeinate` while Pi runs. |
| `pi-cmux-naming.ts` | Pi extension inside the container | Publish the Pi session UUID and generate optional AI titles.                                                                                                          |

See [cmux integration](../../docs/cmux/README.md) for setup and troubleshooting. Tests are in [`../test/`](../test/).
