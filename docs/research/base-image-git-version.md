# Investigation: is there a base image with a newer git than debian:trixie-slim?

The devcontainer needs git 2.48 or newer for `worktree.useRelativePaths`. Without it, a worktree created on a macOS host is unusable in the container: its `.git` file points at `/Users/...` instead of a path under `/workspaces`. Debian trixie ships git 2.47.3, so [Dockerfile.tooling](../../Dockerfile.tooling) installs git from another source.

This note records whether another base image could supply a new enough git from its package manager. The older sections below compare with a source build in `Dockerfile.tooling` that is gone since 2026-12-29.

## Update of 2026-12-29

`conda:git` through mise replaced the source build. The two reasons against it do not hold:

- **CA certificates:** `http.sslCAInfo` in the system config points git to the certificates of the system, which include the CA of a proxy. HTTPS works with that.
- **Size:** the package takes 256 MB unpacked and 84 MB compressed, and the source build took 145 MB and 70 MB. In return, the install takes 2 to 5 seconds, and the source build took 849 seconds for arm64 in CI.

conda-forge had 2.56.1, with the six security fixes, while `trixie-backports` still had 2.53.0 without them. For the setup, see [install-notes.md](../tooling/install-notes.md#git).

## Update of 2026-12-24

The verdict stays the same, but the reason changed. `trixie-backports` now has git 2.53.0, which is new enough for `worktree.useRelativePaths`. In an apt simulation on trixie arm64, it replaces only `git` and `git-man` and removes nothing. The extracted package passed a test of relative worktrees, `git grep -P` and HTTPS.

The source build stays because of security fixes. Git 2.56.1 and 2.53.1 (2026-11-10) fix six CVEs, and CVE-2026-111760 lets a malicious repository run code during a recursive clone. The [Debian security tracker](https://security-tracker.debian.org/tracker/source-package/git) lists trixie, forky and sid as vulnerable, and the 2.53.0 backport is older than the fix.

**When to remove the source build:** when the git of `trixie-backports` has these six fixes. The version number alone does not show that: 2.53.1, 2.54.1, 2.55.1 and 2.56.1 have the fixes, and 2.54.0, 2.55.0 and 2.56.0 do not. A Debian revision of an older version can also have them, so check the CVEs in the Debian security tracker. Then install `git` with `-t trixie-backports`. A newer base image does not help: forky has git 2.53.0 without the fixes, its hard freeze is planned for 2027-05-15, and Docker has no apt repository for it.

The sections below are the state of 2026-08-19, except where they give a later date.

## Verdict

Keep `debian:trixie-slim` and keep the source build.

Every base image with distribution support caps at git 2.53.0, which is older than the 2.55.0 the source block compiles now. So the block would come back the next time a newer git feature is wanted. The images that do ship 2.55.0 are all rolling releases with no security team, or need every apt block in the five Dockerfiles rewritten for a different package manager.

If the source block must go and a rolling base is acceptable, `debian:sid-slim` is the only swap with no other work: same package names, git 2.55.0, and the `libcurl4-gnutls` conflict that blocked pinning the sid git package into trixie disappears because the whole archive is then consistent. Price: no security support and occasional broken base images.

## git version per candidate image

Checked 2026-08-19 against the [Repology API](https://repology.org/api/v1/project/git), the [Debian sources API](https://sources.debian.org/api/src/git/) and the [Launchpad API](https://api.launchpad.net/1.0/ubuntu/+archive/primary).

| Image                                   | git version | Distribution support | Cost to switch                                   |
| --------------------------------------- | ----------- | -------------------- | ------------------------------------------------ |
| `debian:trixie-slim` (current)          | 2.47.3      | stable, to 2030      | none, but needs the source build for 2.48+       |
| `debian:forky-slim` (testing)           | 2.53.0      | none (testing)       | almost none, same package names                  |
| `debian:sid-slim` (unstable)            | 2.55.0      | none (unstable)      | almost none, same package names                  |
| `ubuntu:26.04` LTS                      | 2.53.0      | LTS, to 2031         | chromium breaks, see below                       |
| `ubuntu:26.10`                          | 2.53.0      | 9 months             | same chromium problem                            |
| `fedora:43` / `fedora:44`               | 2.55.0      | 13 months            | rewrite every apt block for dnf                  |
| `archlinux:base`, `opensuse/tumbleweed` | 2.55.0      | rolling              | full rewrite, different package names and layout |
| `alpine:edge`                           | 2.55.0      | rolling              | full rewrite, plus musl breaks the mise binaries |

Notes on the rejected entries:

- **alpine**: stable Alpine also lags (3.23 has 2.52.0, 3.24 has 2.54.0), but musl is the real blocker. mise installs prebuilt release binaries (node, terraform, kubectl, the aqua and ubi tools) that are linked against glibc, so most would not run.
- **fedora / arch / opensuse**: the git version is current, but every `apt-get install` line, the `extrepo` step that enables the mise repository, and the apt cache mounts would have to be replaced. That is a large change for a tool that is already handled in one `RUN` block.
- **ubuntu:26.04**: the rest of the image fits. `fish 4.2.1`, `neovim 0.11.6` and `extrepo 0.15` are all in `universe`, which the official Ubuntu images enable by default.

## Why the apt options do not work

**No git in trixie-backports on 2026-08-19.** This is no longer true, see the update above. The Debian sources API lists git in trixie (2.47.3), forky (2.53.0), sid (2.55.0) and experimental only. There was no backport to enable.

**Pinning the sid package into trixie fails.** Tested, not assumed:

```
E: Unable to satisfy dependencies. Reached two conflicting decisions:
   1. git:arm64=1:2.55.0-1 Depends libcurl4-gnutls (>= 8.20.0-3~)
   2. libcurl4-gnutls:arm64 Depends libnghttp3-9 (>= 1.11.0~) but none of the choices are installable
```

This is the Debian time64 transition. trixie has `libcurl3t64-gnutls` 8.14, sid has `libcurl4-gnutls` 8.21, and the newer package declares `Breaks`/`Replaces` on the older one. Installing it would remove `libproxy1v5` (and with it `glib-networking`) and `gstreamer1.0-plugins-bad` (and with it plugins-good and plugins-base).

**Ubuntu has no usable chromium package.** On Ubuntu 26.04 the only source package is `chromium-browser 2:1snap1-0ubuntu4` in `universe`, a transitional package that installs the chromium snap. There is no snapd in the container, so it fails. [Dockerfile.tooling](../../Dockerfile.tooling) installs the Debian `chromium` deb for two reasons: it is arch-correct (puppeteer's own download once fetched an amd64 binary on arm64 and crashed with `Dynamic loader not found: /lib64/ld-linux-x86-64.so.2`), and it ships a SUID `chrome-sandbox`, so headless runs need no `--no-sandbox`. Replacing it with a browser downloaded by puppeteer or playwright loses the sandbox.

## Why mise did not supply git before 2026-12-29

The `conda` backend can install git: `conda:git` had 2.56.1 on 2026-12-24. It was rejected then because it takes 280 MB, and its system gitconfig points to its own CA bundle. With that bundle, HTTPS to GitHub failed in the container with `self-signed certificate in certificate chain`. The other backends have nothing to install:

Recorded here because it is the same question from the other side. git publishes no release binaries: `git/git` has zero GitHub release assets, so `ubi:` and `github:` return HTTP 404 on the releases API, and there is no aqua registry entry for it. git is not a mise core tool either (those are bun, deno, dotnet, elixir, erlang, go, java, node, python, ruby, rust, swift, zig). A third-party asdf plugin could also work, but every such plugin compiles from source anyway, with an unpinned and unverified download. See the git note in [version-management.md](../guides/version-management.md).

## Sources

- git versions per distribution: `https://repology.org/api/v1/project/git`
- git versions per Debian suite: `https://sources.debian.org/api/src/git/`
- Ubuntu package availability and components: `https://api.launchpad.net/1.0/ubuntu/+archive/primary?ws.op=getPublishedSources&source_name=<name>&exact_match=true&distro_series=.../resolute&status=Published`
- Signed tarball hashes for the source build: <https://mirrors.edge.kernel.org/pub/software/scm/git/sha256sums.asc>
