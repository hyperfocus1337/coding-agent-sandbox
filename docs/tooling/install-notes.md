# Install notes

This page gives the reasons behind the install steps of the Dockerfiles: why a step is built the way it is, and what breaks when it changes. For the contents of each layer, see [Image layers](images.md). For the tools of mise, the comments in [`mise.toml`](../../mise.toml) have the reasons.

## Base (`Dockerfile.base`)

### Man pages and locale

`debian:*-slim` ships `/etc/dpkg/dpkg.cfg.d/docker`, which excludes `/usr/share/man` from every apt install. The build removes that line, so the packages of the later steps have man pages. Packages of the Debian image itself stay without them: for `man ls`, install the package again with `--reinstall`. The man pages of git come from the upstream tarball, see [git](#git).

The slim image has only the locales C, C.utf8 and POSIX. Editors and terminals set `LC_CTYPE`, so a tool that asks for `en_US.UTF-8` fails to set it, and perl prints `Setting locale failed` on every run. `locale-gen` compiles that one locale into `/usr/lib/locale`. To add a locale, uncomment it in `/etc/locale.gen` in the same step. The dpkg file still excludes `/usr/share/locale`, so tools have no translated messages.

`ENV LANG` is the only locale setting in this repository. It is `LANG` and not `LC_ALL`, so compose can override it as it does `TZ`, and an `LC_CTYPE` from the terminal still applies.

### Paths outside HOME

The devcontainer mounts volumes in `$HOME`, and they hide the files that the image has there. So the data and config of mise are in `/usr/local/share/mise`, and the global installs of npm and pnpm are in `/usr/local/share/npm-global`. The mise shims are on `PATH`, so the tools work in each shell without activation.

For a login shell, `/etc/profile` resets `PATH` and then reads `/etc/profile.d`. Without a fix, `bash -l` and the commands that an agent starts from it lose the mise shims, the npm-global folder and `~/.local/bin`. The build writes the `PATH` of the image to `/etc/profile.d/00-image-path.sh`. That step must come after the last `ENV PATH` line, and it runs as root because `agent` cannot write to `/etc`.

### sudo password

The image contains no password, and `sudo` stays locked until one is set. [`entrypoint.sh`](../../scripts/image/entrypoint.sh) sets it at the start of the container from a mounted file that only root can read. This limits a rogue agent: it runs as `agent`, so it cannot read the password and cannot use `sudo` without it. The `sbx` template uses passwordless sudo in its place, see [The template](../sandboxes/template.md#what-the-adapter-changes).

### fish and nvim config

`~/.config` is a named volume. Docker fills it from the image one time, and after that it hides each update of the image. So the config goes to system paths: fish reads `/etc/fish/conf.d/`, and nvim reads `/etc/xdg/nvim/sysinit.vim`. Both read these before the config of the user, so a file in the volume still overrides them.

nvim 0.10 reads `sysinit.vim` but not `sysinit.lua`, so a file of one line loads `init.lua`.

The build renders the shell hooks of direnv, mise and starship into `/etc/fish/hooks.fish`. This replaces four processes at each start of an interactive shell with one `source`. The output cannot drift, because the image fixes the versions of the three tools. `starship init fish` alone prints a stub that starts starship again, so the step uses `--print-full-init`.

## Node (`Dockerfile.node`)

### pnpm store

Each project is its own virtiofs mount under `/workspaces`, and pnpm cannot make hard links across file systems. Without a fixed store, pnpm creates a `.pnpm-store` folder in the root of every project. With the store on `/`, pnpm copies the files into `node_modules`. The setting is an `ENV`, so the bash of the agents gets it too.

`pnpm add -g` links each package from the global virtual store, which is `<store>/links` by default. The store is a cache mount during the build and is not in the image, so every global CLI would point to a missing folder. `pnpm_config_global_virtual_store_dir` puts these links under `PNPM_HOME`, in the image.

### Mermaid CLI

`mmdc` renders diagrams in a headless browser through puppeteer. `PUPPETEER_SKIP_DOWNLOAD` stops the Chromium download of puppeteer, and `PUPPETEER_EXECUTABLE_PATH` points to the apt package, see [Chromium](#chromium). Both also apply to `pnpm dlx @mermaid-js/mermaid-cli`.

### npm-based AI CLIs

`just update-agents` updates Codex and Pi to the latest release in a running container, also past the `ARG` pin. For the reason and the bump steps of the pins, see [version-management.md](../guides/version-management.md#what-is-deliberately-not-on-mise).

### Smoke test

The bump to pnpm 12.28.0 shipped an image in which no global CLI started. So the last step runs each CLI one time, and a failure stops the build before CI publishes the image. Some CLIs write config on their first run, and those files would go into the config volumes, so `HOME` is a tmpfs. `Dockerfile.extras` does the same for the ACP adapters.

## Tooling (`Dockerfile.tooling`)

### git

For the reasons against apt, Debian sid and mise, see [version-management.md](../guides/version-management.md#what-is-deliberately-not-on-mise). For the base images with a newer git, see [base-image-git-version.md](../research/base-image-git-version.md). For the build packages and their removal, see [apt packages](apt-packages.md#baseline-dockerfilebase).

To bump git, change `GIT_VERSION` and both hashes together:

1. Take the hashes from `https://cdn.kernel.org/pub/software/scm/git/sha256sums.asc`. The checksum autosigner of kernel.org signs this file with the key `632D3A06589DA6B1`.
2. To check a tarball itself, use `git-<version>.tar.sign`. The maintainer, Junio C Hamano, signs it with the key `20D04E5A713660A7`. Both keys are in the `pgpkeys.git` repository of kernel.org.

The build settings have these reasons:

- `--with-libpcre2` is necessary for `git grep -P`.
- `--without-tcltk` leaves out gitk and git-gui, so the image needs no Tcl/Tk.
- When a header is missing, `./configure` exits 0 and sets `NO_CURL`, `NO_EXPAT` or `NO_OPENSSL`, or drops `USE_LIBPCRE2`. The result can be a git without https. The `grep` checks on `config.mak.autogen` fail the build in that case.
- `NO_RUST=1` keeps cargo out of the build. Both `make` calls need it, or `make install` builds the Rust library. In git 2.56 the Rust code is only varint and wrappers for hash, loose and csum_file, and the C version of varint takes its place.
- Git 3.0 makes Rust mandatory. For that version, add `cargo` to the build packages and remove both `NO_RUST=1`.

### Chromium

The apt package always has the correct architecture. The download of puppeteer once fetched an amd64 binary on arm64, which stopped with `Dynamic loader not found: /lib64/ld-linux-x86-64.so.2`.

`chromium-sandbox` has the SUID `chrome-sandbox`, so Chromium runs as `agent` without `--no-sandbox`. `chromium` only recommends that package, so `--no-install-recommends` skips it unless the step names it. Without it, Chromium stops with `No usable sandbox!`, because the container cannot create user namespaces. `fonts-liberation` has the common fonts, so rendered text does not show empty boxes.

### git-lfs

The devcontainer can mount a `~/.gitconfig`, which replaces a filter that `git lfs install` writes for the user. So the step writes the 4 values of `git lfs install --system` to `/usr/local/etc/gitconfig`. mise installs the `git-lfs` binary in a later step.

### worktrunk

`wt config shell install` writes the fish function to the dotfiles of the user, which a mounted home replaces. So the image adds the function and the completions to `/etc/fish/hooks.fish`, see [fish and nvim config](#fish-and-nvim-config). The pin in `mise.toml` keeps the output from drifting.

### tflint plugins

The plugins for aws, azurerm and google are in `~/.tflint.d`. That folder is not a volume, so the plugins of a `tflint --init` at runtime are lost when the container is created again. `tflint --init` reads `GITHUB_TOKEN` for its calls to the GitHub API.

## Extras (`Dockerfile.extras`)

### Playwright

One `uv run` does both Playwright commands, so uv resolves the temporary environment one time. The uv cache is a cache mount, so the download of the driver is reused and is not in the image. `--no-shell` skips the `chromium-headless-shell` build, which halves the browser download.

### CloakBrowser

[CloakBrowser](https://github.com/CloakHQ/CloakBrowser) is a stealth Chromium that replaces the one of Playwright. Its install line is commented out. The `geoip` extra detects the timezone and locale from the IP address of the proxy. To use it as a library, run `uv run --with 'cloakbrowser[geoip]' python ...`. It fetches its Chromium, about 200 MB, on the first use.

### Emacs

Agents run tests with `emacs --batch -l ert -l foo-test.el -f ert-run-tests-batch-and-exit`. The conda-forge package includes its libraries and a GCC toolchain for native compilation, so the build compiles nothing. It has its own step, so a version bump of the other tools does not download it again. `mise.toml` pins only Emacs, and its 113 conda dependencies resolve again on each build. So the step fails when native compilation, tree-sitter or TLS does not work.

### ACP adapters

The adapters run Codex, Claude Code and Pi as agents of the Agent Client Protocol. agent-shell in Emacs on the Mac starts them with `docker exec`. Nothing does that in a cloud sandbox, so they are in this layer. If agent-shell reaches a cloud sandbox later, through `sbx exec`, move them to `Dockerfile.node`.

## Agent (`Dockerfile.agent`)

### herdr-core

With `hc`, an agent can start terminals in the container, and Herdr on the host can add the container as a machine. The install script checks the sha256 of the download and does not start a core. The settings are in `config/herdr-core/config.toml`. The build creates the state folder as `agent`, because a named volume takes the owner of the folder on its first use.
