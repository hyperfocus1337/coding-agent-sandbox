# Host

Files for the shell of the host, not for the sandbox. No image copies them, so a change here needs no build and no new sandbox. The configuration of the image is in [`../config/`](../config/).

| Folder           | Contents                                                                               |
| ---------------- | -------------------------------------------------------------------------------------- |
| [`fish/`](fish/) | The `cbx` function and its completions for fish. See [fish/README.md](fish/README.md). |

The commands of `cbx` are in [cbx.md](../docs/guides/cbx.md), and its test is [`scripts/test/cbx-resume.sh`](../scripts/test/cbx-resume.sh).
