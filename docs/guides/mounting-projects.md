# Mounting host projects into the devcontainer

The devcontainer mounts your host repositories into `/workspaces` through bind mounts declared in [`.devcontainer/docker-compose.override.yml`](../../.devcontainer/docker-compose.override.yml). There are two kinds of mount, one line each under `services.sandbox.volumes`:

```yaml
# A group: an org dir under ~/Repositories, with every repo in it
- ${HOME}/Repositories/acme:/workspaces/groups/acme:delegated
# A project: one dir from outside ~/Repositories
- ${HOME}/.local/share/chezmoi:/workspaces/projects/chezmoi:delegated
```

A new mount needs `just up`, which recreates the container and kills whatever runs inside it. A repo that you clone or create in a mounted group shows up in the container at once, with no restart. So mount the group, not each repo.

The `:delegated` consistency flag lets the container's writes flush asynchronously instead of blocking on every fsync. This makes node_modules-heavy or git-heavy repos faster on macOS and Windows. On Linux it has no effect. See [Consistency flag](#consistency-flag) for the other modes.

## Projects and keys

A project is a git repo in a group mount, at any depth, or a project mount (a git repo or not). Each project has a key: its path below `groups/` or `projects/`.

| Container path                                                             | Key                                                     |
| -------------------------------------------------------------------------- | ------------------------------------------------------- |
| `/workspaces/groups/acme/renovate`                                         | `acme/renovate`                                         |
| `/workspaces/groups/example/appsec-training/juice-shop/juice-shop-secured` | `example/appsec-training/juice-shop/juice-shop-secured` |
| `/workspaces/projects/chezmoi`                                             | `chezmoi`                                               |

`just projects` and `cas projects` list the keys. They read the container, which is what the agents see, so a mount that `just up` has not applied yet is not in the list. The search stops at a dir that has `.git`, so a submodule or a repo inside another repo is not a separate project. It skips `node_modules`, `.venv` and hidden dirs, and goes at most 4 levels below the group dir.

## Naming a project

`just claude`, `just codex`, `just cd` and the other agent recipes take a project name. `resolve-project` turns the name into the path below `/workspaces`. The name matches a key when, after some leading segments are dropped, the name starts with the end of the key. Anything after the key is kept as a subdir:

| Name                           | Path                       |
| ------------------------------ | -------------------------- |
| `renovate`                     | `groups/acme/renovate`     |
| `acme/renovate/src`            | `groups/acme/renovate/src` |
| `~/Repositories/acme/renovate` | `groups/acme/renovate`     |
| `~/.local/share/chezmoi`       | `projects/chezmoi`         |
| `~/Repositories/acme`          | `groups/acme`              |

The match that drops the fewest segments wins, then the match with the longest key end. So `gitlab/components/python` resolves to that repo, not to the repo `gitlab/gitlab` with `components/python` as subdir. When two repos still match equally, for example `dup` with the keys `a/dup` and `b/dup`, the recipe stops and lists both keys. Type more of the path, such as `a/dup`.

When no key matches, a name that is the start of a group key, such as `acme` or `~/Repositories/acme`, resolves to that dir, so an agent can work across its repos. A repo with the same name wins. After that, a dir that exists in a group mount but is no git repo yet, such as a new empty `~/Repositories/acme/new`, resolves to its path, `groups/acme/new`. A name that matches none of these stops the recipe with one message. Without this check, the agent would start in `/workspaces`, on the whole tree.

## Adding a mount

Use the `add-project` recipe instead of editing the file by hand:

```bash
just add-project acme
```

A relative path is under `~/Repositories`. A path under `~/Repositories` mounts its org dir as a group, so `acme`, `acme/renovate` and `~/Repositories/acme/renovate` all add the same line. Any other absolute path mounts as a project, from where it lives, so `just add-project ~/.local/share/chezmoi` adds `/workspaces/projects/chezmoi`. Paths inside your home directory are written as `${HOME}/...`, which compose expands at `up` time, so the override works on other machines too.

To name the kind instead of letting the path decide, pass `--group` or `--project`. `--group` refuses a path outside `~/Repositories`. `--project` mounts the dir itself, so `just add-project --project acme/renovate` adds `/workspaces/projects/renovate` without the rest of `acme`. It refuses an org dir, which is a group, and a repo in a group that is already mounted, which is visible already.

The recipe prints how to apply the mount: `just up`. `cas add` does the same, but asks first and lists the agent sessions that the restart kills.

The recipe settles `.`, `..` and a trailing slash before it writes anything, and refuses a directory that does not exist. Both matter, because docker does not report them at `up` time: it creates a missing bind source as an empty directory on the host. The recipe also refuses `~/Repositories` itself.

The recipe resolves a relative path against `~/Repositories`, not against your shell, so `just add-project .` names the tree and is refused. `cas add .` mounts the directory you are in: it resolves the path in your shell first.

### Already visible

When a mount in the override already holds the path, the recipe prints `already visible through /workspaces/<mount>`, writes nothing and exits 3. This is the usual result for a repo in a group that is already mounted. `cas add` reads exit 3 as "nothing to apply".

`--dry-run` prints the mount that the recipe would add and writes nothing. It exits 3 in the same cases, so `cas add` can skip its restart question when there is nothing to add:

```bash
just add-project --dry-run acme/renovate
```

Two project dirs with the same name from different places would share one `/workspaces/projects/<name>`. The recipe refuses the second one.

## Renaming

Renaming a dir on the host without its mount leaves the mount pointing at a path that is gone, and docker recreates it as an empty directory. `rename-project` takes the path below `/workspaces`, as `just resolve-project` prints it, and handles two cases:

- **A mount** (`groups/acme`, `projects/chezmoi`): it moves the host dir and rewrites the mount line, with its indent and consistency flag. Apply it with `just up`.
- **A repo inside a group** (`groups/acme/renovate`): it moves the host dir only, and exits 4. The group mount shows the new name at once, so no restart is needed. An agent session that runs in the old dir loses its working dir.

```bash
just rename-project groups/acme/renovate renovate-v2
```

`NEW` is one directory name, not a path: the directory keeps its parent. The recipe refuses to act when no mount holds `OLD`, when the new mount name is already mounted, when the source is not a directory, or when the new name is taken on disk. Nothing is moved or rewritten in those cases. `cas rename` resolves the name, shows both paths and asks first.

`project-source` answers the read-only half of the same question:

```bash
just project-source groups/acme/renovate
```

It prints the host directory, with `${HOME}` expanded. The source is not always named after the mount: `projects/chezmoi` comes from `~/.local/share/chezmoi`.

## Consistency flag

`:delegated` is the default. Give a second argument when a mount needs stricter host and container consistency:

```bash
just add-project acme cached
```

Modes: `consistent` (default docker behavior, slow), `cached` (host authoritative), `delegated` (container authoritative).

## Where the logic lives

The recipes are one line each in the [`Justfile`](../../Justfile). They run the scripts in [`scripts/projects/`](../../scripts/projects), which you can also run on their own. `lib.sh` there holds the override path and the mount line format, so a change to the line is one edit that the mount editors follow. [`scripts/test/projects.py`](../../scripts/test/projects.py) tests all of them without Docker.

Three scripts read the mounts instead of changing them, and both `just` and `cas` call them:

- `list.sh`, behind `just projects` and `cas projects`, lists the project keys in the container. `--paths` prints the paths below `/workspaces` instead.
- `table.sh`, behind `just projects-table`, shows each mount in the override as a row: its kind (group or project), name, state, repo count and host directory. The state compares the override with the container: `mounted`, `pending` (`just up` applies it), `missing` (the host directory is gone), or `unlisted` (in the container, but no override line mounts it). Behind `just projects-grouped`, it prints each mount as a heading, with its project keys below it.
- `resolve.sh`, behind `just resolve-project`, applies the rules in [Naming a project](#naming-a-project). `cas` passes `cas` as the second argument, so the refusal names `cas projects` instead of `just projects`.
