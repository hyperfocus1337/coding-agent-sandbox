# Host

Files for the shell of the host, not for the container. No image copies them and compose mounts none of them, so a change here needs no build and no restart. The configuration of the container is in [`../config/`](../config/).

| Folder           | Contents                                                                                            |
| ---------------- | --------------------------------------------------------------------------------------------------- |
| [`fish/`](fish/) | The `cas` and `cbx` functions and their completions for fish. See [fish/README.md](fish/README.md). |

The commands of `cas` are in [cas.md](../docs/guides/cas.md), and its test is [`scripts/test/cas-resume.sh`](../scripts/test/cas-resume.sh). The commands of `cbx` are in [cbx.md](../docs/guides/cbx.md), and its test is [`scripts/test/cbx-resume.sh`](../scripts/test/cbx-resume.sh).
