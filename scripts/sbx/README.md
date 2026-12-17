# Sbx

The scripts behind the larger `just sbx` recipes of [`sbx/mod.just`](../../sbx/mod.just) and [`sbx/cloud.just`](../../sbx/cloud.just), for Docker Sandboxes. The guide is [docs/sandboxes](../../docs/sandboxes/README.md), and the tests are in [`../test/sbx.py`](../test/sbx.py).

| Folder                                  | Scripts that                                                               |
| --------------------------------------- | -------------------------------------------------------------------------- |
| [`setup/`](setup/README.md)             | Create the sandbox, fill its agent state, and list its folders             |
| [`run/`](run/README.md)                 | Start agents in the sandbox, and show what runs there                      |
| [`cloud/`](cloud/README.md)             | Build the cloud template, and take sandboxes and repositories to the cloud |
| [`maintenance/`](maintenance/README.md) | Back up the shared folders, and report the access of the CLIs              |

The small recipes stay in the recipe files. `sessions` runs [`../agents/sessions.sh`](../agents/sessions.sh), `transcript` runs [`../agents/transcript.py`](../agents/transcript.py), and `update-agents` runs [`../agents/update.sh`](../agents/update.sh) on the Mac and in the sandbox.
