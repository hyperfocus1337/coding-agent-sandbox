# apt packages

OS packages split across two layers: `Dockerfile.base` keeps a lean shell/OS baseline, and `Dockerfile.tooling` adds the AI-agent CLI toolkit and other developer utilities. The final `devcontainer-agent` image contains both.

## Baseline (`Dockerfile.base`)

Only what the base's own build steps and the shell need:

| Package            | Provides    | Purpose                                           |
| ------------------ | ----------- | ------------------------------------------------- |
| `less`             |             | pager                                             |
| `procps`           | `ps`, `top` | process inspection                                |
| `sudo`             |             | privilege escalation (see sudo password section)  |
| `fzf`              |             | fuzzy finder                                      |
| `fish`             |             | default interactive shell                         |
| `unzip`            |             | archive extraction                                |
| `ca-certificates`  |             | TLS root certs                                    |
| `curl`             |             | HTTP download (mise/extrepo, vendor installers)   |
| `gnupg` / `gnupg2` | `gpg`       | signature/key handling for apt keyrings           |
| `neovim`           | `nvim`      | default editor (`EDITOR`/`VISUAL`)                |
| `direnv`           |             | per-directory env loading                         |
| `openssh-client`   | `ssh`       | `ssh-keyscan` for the SSH bootstrap; git over SSH |

`yq` and `starship` are also installed in the base image, via mise (not apt).

`git` is deliberately **not** an apt package: Debian trixie caps at 2.47.3. `Dockerfile.tooling` builds it from the official upstream tarball instead, in one self-contained block (build deps, sha256-pinned download, build, man pages, dep purge). The base and node images therefore have no `git`.

That block installs `gettext`, `libcurl4-openssl-dev`, `libexpat1-dev`, `zlib1g-dev`, `libssl-dev` and `libpcre2-dev`, then purges them again in the same layer, so they do not reach the final image. `apt-mark manual` keeps the five runtime libraries git links against, which `--auto-remove` would otherwise take with the headers. Man pages come from the upstream `git-manpages` tarball, so `man git` works.

## Developer + AI-agent tooling (`Dockerfile.tooling`)

Utilities coding agents shell out to plus general dev/network/data tools, moved off the baseline so the base layer stays minimal:

| Package             | Provides                        | Purpose                                           |
| ------------------- | ------------------------------- | ------------------------------------------------- |
| `ripgrep`           | `rg`                            | fast recursive grep; Claude Code's search backend |
| `fd-find`           | `fd` (symlinked from `fdfind`)  | fast file finder                                  |
| `bat`               | `bat` (symlinked from `batcat`) | `cat` with syntax highlight + line numbers        |
| `shellcheck`        |                                 | shell script linter                               |
| `yamllint`          |                                 | YAML linter                                       |
| `universal-ctags`   | `ctags`                         | symbol/tag indexing for code nav                  |
| `patch`             |                                 | apply unified diffs                               |
| `patchutils`        | `filterdiff`, `interdiff`, …    | manipulate patches                                |
| `miller`            | `mlr`                           | CSV/TSV/JSON stream processor                     |
| `csvkit`            | `csvlook`, `csvcut`, …          | CSV toolkit                                       |
| `httpie`            | `http`, `https`                 | friendly HTTP client                              |
| `netcat-openbsd`    | `nc`                            | TCP/UDP socket tool                               |
| `socat`             |                                 | bidirectional socket relay                        |
| `lsof`              |                                 | list open files / ports                           |
| `file`              |                                 | detect file type by content                       |
| `moreutils`         | `sponge`, `ts`, `chronic`, …    | extra Unix utilities                              |
| `ncdu`              |                                 | interactive disk usage browser                    |
| `strace`            |                                 | trace syscalls / signals                          |
| `htop`              |                                 | interactive process viewer (`just top`)           |
| `rsync`             |                                 | fast incremental file sync                        |
| `wget`              |                                 | HTTP download (gh keyring fetch)                  |
| `dnsutils`          | `dig`, `nslookup`               | DNS debugging                                     |
| `jq`                |                                 | JSON processor                                    |
| `tree`              |                                 | directory tree view                               |
| `man-db`            | `man`                           | manual pages                                      |
| `perl-doc`          | `perldoc`                       | `--help` for Perl scripts (git-autofixup)         |
| `postgresql-client` | `psql`                          | Postgres CLI                                      |
| `emacs-nox`         | `emacs`                         | test Emacs Lisp in batch mode (ERT)               |

### Emacs 31

`emacs-nox` installs Emacs 30.1 from trixie. Replace it with Emacs 31 when one of the solutions below is available. Emacs 31.1 was released on 2026-08-24, but on 2026-11-08 Debian had no 31.x package: trixie has 30.1, and forky and sid have 30.2.

A source build is the only way to get 31 now, and it is too slow in CI. These are the times measured on 2026-11-08 with `make -j4`:

| Build                                 | Native arm64 (OrbStack) | CI amd64              | CI arm64 (QEMU)     |
| ------------------------------------- | ----------------------- | --------------------- | ------------------- |
| git 2.55.0, the existing source build | 21 s                    | 278 s (measured)      | 2819.5 s (measured) |
| Emacs 31.1, no native compilation     | 35 s                    | 5 to 8 min (scaled)   | 1 to 1.5 h (scaled) |
| Emacs 31.1, native compilation        | 84 s                    | 10 to 18 min (scaled) | 2.5 to 3 h (scaled) |

The CI times for git come from the `build-tooling` job of run 40768100899. The Emacs CI times are the local times multiplied by the git ratio, so they are estimates. The build cache does not help: the node base image gets a new digest on each run, so every step in `Dockerfile.tooling` runs again.

Change to Emacs 31 when one of these is true:

1. Debian ships 31.x in `trixie-backports`. Add the backports apt source, which `debian:trixie-slim` does not enable, and install `emacs-nox/trixie-backports` in the same block. Nothing compiles.
2. CI builds arm64 on native arm64 runners (`ubuntu-24.04-arm`). Then a source build takes about as long as on amd64. The repository is private, so the GitHub plan must include these runners.
3. A separate workflow builds Emacs into its own GHCR image only when the Emacs version changes, and `Dockerfile.tooling` copies `/usr/local` from it. Use a builder stage `FROM debian:trixie-slim` and pin the tarball sha256, as the git block does.
