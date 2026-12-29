# Install notes

This page gives the reasons behind the install steps of the Dockerfiles: why a step is built the way it is, and what breaks when it changes. For the contents of each layer, see [Image layers](images.md). For the tools of mise, the comments in [`mise.toml`](../../mise.toml) have the reasons.

## Base (`Dockerfile.base`)

### Man pages and locale

`debian:*-slim` ships `/etc/dpkg/dpkg.cfg.d/docker`, which excludes `/usr/share/man` from every apt install. The build removes that line, so the packages of the later steps have man pages. Packages of the Debian image itself stay without them: for `man ls`, install the package again with `--reinstall`. The man pages of git come from its conda-forge package, see [git](#git).

The slim image has only the locales C, C.utf8 and POSIX. Editors and terminals set `LC_CTYPE`, so a tool that asks for `en_US.UTF-8` fails to set it, and perl prints `Setting locale failed` on every run. `locale-gen` compiles that one locale into `/usr/lib/locale`. To add a locale, uncomment it in `/etc/locale.gen` in the same step. The dpkg file still excludes `/usr/share/locale`, so tools have no translated messages.

`ENV LANG` is the only locale setting in this repository. It is `LANG` and not `LC_ALL`, so a sandbox can override it as it does `TZ`, and an `LC_CTYPE` from the terminal still applies.

### Paths outside HOME

The kit of the sandbox mounts folders below `$HOME`, and a mount hides the files that the image has at its path. So the data and config of mise are in `/usr/local/share/mise`, and the global installs of npm and pnpm are in `/usr/local/share/npm-global`. The mise shims are on `PATH`, so the tools work in each shell without activation.

For a login shell, `/etc/profile` resets `PATH` and then reads `/etc/profile.d`. Without a fix, `bash -l` and the commands that an agent starts from it lose the mise shims, the npm-global folder and `~/.local/bin`. The build writes the `PATH` of the image to `/etc/profile.d/00-image-path.sh`. That step must come after the last `ENV PATH` line, and it runs as root because `agent` cannot write to `/etc`.

### sudo

The image has no password for `agent`, so `sudo` is locked in it. The `sbx` template adds passwordless sudo, because the microVM is the isolation boundary. See [The template](../sandboxes/template.md#what-the-adapter-changes).

### fish and nvim config

The kit of the sandbox mounts shared folders in `~/.config`, and a mount hides the files of the image. So the config goes to system paths: fish reads `/etc/fish/conf.d/`, and nvim reads `/etc/xdg/nvim/sysinit.vim`. Both read these before the config of the user, so a file in `~/.config` still overrides them.

nvim 0.10 reads `sysinit.vim` but not `sysinit.lua`, so a file of one line loads `init.lua`.

The build renders the shell hooks of direnv, mise and starship into `/etc/fish/hooks.fish`. This replaces four processes at each start of an interactive shell with one `source`. The output cannot drift, because the image fixes the versions of the three tools. `starship init fish` alone prints a stub that starts starship again, so the step uses `--print-full-init`.

## Node (`Dockerfile.node`)

### pnpm store

The projects are virtiofs mounts of the Mac, and pnpm cannot make hard links across file systems. Without a fixed store, pnpm creates a `.pnpm-store` folder in the root of every project. With the store on `/`, pnpm copies the files into `node_modules`. The setting is an `ENV`, so the bash of the agents gets it too.

`pnpm add -g` links each package from the global virtual store, which is `<store>/links` by default. The store is a cache mount during the build and is not in the image, so every global CLI would point to a missing folder. `pnpm_config_global_virtual_store_dir` puts these links under `PNPM_HOME`, in the image.

### Mermaid CLI

`mmdc` renders diagrams in a headless browser through puppeteer. `PUPPETEER_SKIP_DOWNLOAD` stops the Chromium download of puppeteer, and `PUPPETEER_EXECUTABLE_PATH` points to the apt package, see [Chromium](#chromium). Both also apply to `pnpm dlx @mermaid-js/mermaid-cli`.

### npm-based AI CLIs

`just update-agents` updates Codex and Pi to the latest release in a running container, also past the `ARG` pin. For the reason and the bump steps of the pins, see [version-management.md](../guides/version-management.md#what-is-deliberately-not-on-mise).

### Smoke test

The bump to pnpm 12.28.0 shipped an image in which no global CLI started. So the last step runs each CLI one time, and a failure stops the build before CI publishes the image. Some CLIs write config on their first run, and those files would go into the config volumes, so `HOME` is a tmpfs. `Dockerfile.extras` does the same for the ACP adapters.

## Tooling (`Dockerfile.tooling`)

### git

git comes from the `conda:git` package through mise, with its version in `mise.toml`. For the reasons against apt and other base images, see [base-image-git-version.md](../research/base-image-git-version.md).

The setup has these reasons:

- `/usr/local/bin/git` and `~/.local/bin/git` are links to the binary, so that a call does not go through a mise shim. The shim adds about 22 ms to each call and fails in a folder with an untrusted `mise.toml`. Both links go through the `latest` link of mise, so they also follow a version that `just bump` installs.
- The package has its own system config in its install folder. The `postinstall` in `mise.toml` replaces that file with a link to `/etc/gitconfig`, so each new version keeps the git-lfs filter and `http.sslCAInfo`.
- mise puts a wrapper script in front of each binary of a conda package. The script puts the `bin` folder of the package first on `PATH`, so a hook, an alias, or `git rebase --exec` would get its perl and openssl. The `postinstall` replaces the wrapper of git with a link to the binary, for a shell with `mise activate` too.
- `http.sslCAInfo` points to the CA certificates of the system. The certificates of the package do not include the CA of a proxy, and then HTTPS fails with `self-signed certificate in certificate chain`.
- The `MANPATH_MAP` line lets `man git` find the man pages of the package.

The step does a call to GitHub over HTTPS and looks for a man page, so a package without one of them fails the build.

### Chromium

The apt package always has the correct architecture. The download of puppeteer once fetched an amd64 binary on arm64, which stopped with `Dynamic loader not found: /lib64/ld-linux-x86-64.so.2`.

`chromium-sandbox` has the SUID `chrome-sandbox`, so Chromium runs as `agent` without `--no-sandbox`. `chromium` only recommends that package, so `--no-install-recommends` skips it unless the step names it. Without it, Chromium stops with `No usable sandbox!`, because the container cannot create user namespaces. `fonts-liberation` has the common fonts, so rendered text does not show empty boxes.

### git-lfs

Each new sandbox writes its own `~/.gitconfig`, without a filter that `git lfs install` writes for the user. So the step writes the 4 values of `git lfs install --system` to `/etc/gitconfig`. mise installs the `git-lfs` binary in a later step.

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

The adapters run Codex, Claude Code and Pi as agents of the Agent Client Protocol. agent-shell in Emacs on the Mac starts them with `sbx exec -i` when it resumes a session of the local sandbox. Nothing does that in a cloud sandbox, so they are in this layer. If agent-shell reaches a cloud sandbox later, move them to `Dockerfile.node`.

## Agent (`Dockerfile.agent`)

### herdr-core

With `hc`, an agent can start terminals in the sandbox, and Herdr on the host can add the sandbox as a machine. The install script checks the sha256 of the download and does not start a core. The settings are in `config/herdr-core/config.toml`. The build creates the state folder as `agent`, because the kit mounts a shared folder there.
