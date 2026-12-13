# Docker in the sandbox

The sandbox has the Docker CLI with the Buildx and Compose plugins. The daemon runs in a separate `docker:dind` container, `coding-agent-sandbox-docker`, which `.devcontainer/docker-compose.yml` starts next to the sandbox. Only that container is privileged. The sandbox container, where the agents run, keeps its unprivileged setup. A sandbox of Docker Sandboxes has an engine of its own, see [docker-sandboxes.md](docker-sandboxes.md#docker).

## How it connects

- The sandbox sets `DOCKER_HOST=tcp://docker:2376`, so `docker` and `docker compose` talk to the sidecar without more configuration.
- The connection uses TLS. On its first start the sidecar writes a CA, a server and a client certificate to the `coding-agent-sandbox-docker-certs` volume. The sandbox mounts that volume read-only at `/etc/docker-certs`, and `DOCKER_CERT_PATH` points at the client certificate.
- The sidecar gets every mount of the sandbox at the same path (`volumes_from`). A bind mount such as `docker run -v "$PWD:/src"` under `/workspaces` therefore shows the same files in the inner container.
- Images, containers and volumes of the inner daemon live in the `coding-agent-sandbox-docker-data` volume, so they stay when the sidecar is recreated.

`just up` creates the two volumes when they are missing. Before `devcontainer up` or plain `docker compose up`, run `just init-volumes` first. `just stop` and `just rm` also stop or remove the sidecar, and keep its data volume.

The backup (`just backup`) skips both volumes: the sidecar makes new certificates, and its daemon state changes while it runs.

## Differences from Docker on the host

| Topic              | Behavior                                                                                                                                                                                                                                 |
| ------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Published ports    | A port that an inner container publishes opens on the sidecar. From the sandbox, use `docker:<port>`, not `localhost:<port>`. The port is not on `localhost` of the Mac, but on OrbStack the Mac can connect to the sidecar IP directly. |
| Container lifetime | Compose recreates the sidecar when it recreates the sandbox, for example after `just add-project` and `just up`. This stops all inner containers.                                                                                        |
| Images             | The inner daemon has its own image store. It does not see the images on the host.                                                                                                                                                        |
| Reset              | Remove the sidecar (`docker rm -f coding-agent-sandbox-docker`), delete the `coding-agent-sandbox-docker-data` volume, then run `just up`, which creates the volume again. This removes all inner images, containers and volumes.        |

## Security limits

The sidecar is privileged. An agent that runs `docker run --privileged` or mounts `/` of the sidecar gets root on the Docker VM, and through it the files that the VM shares from the Mac. Thus, Docker access is equal to root access, also to the sudo password file that the sandbox keeps in `/root`. Docker access does not give control of the containers on the host, because the agents do not get the host socket.
