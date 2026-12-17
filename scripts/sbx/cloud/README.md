# Cloud

Scripts of the `just sbx cloud` recipes, for the cloud of Docker Sandboxes. The guide is [docs/sandboxes/cloud.md](../../../docs/sandboxes/cloud.md).

| File             | Recipe                                                    | Runs |
| ---------------- | --------------------------------------------------------- | ---- |
| `cloud-image.sh` | `cloud image`                                             | Host |
| `cloud.sh`       | `cloud create`, `cloud move`, `cloud push`, `cloud fetch` | Host |

The header of `cloud-image.sh` tells what goes into the template and how the script checks its size. The header of `cloud.sh` tells what travels to a cloud sandbox and what stays on the Mac.
