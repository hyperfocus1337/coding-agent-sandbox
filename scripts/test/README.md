# Tests

The Python files use standard library `unittest`. These checks need no Docker, running container, or model requests. Run each file from the repository root:

```sh
python3 scripts/test/agent-usage.py
python3 scripts/test/backup.py
python3 scripts/test/confirm-kill.py
python3 scripts/test/entrypoint.py
python3 scripts/test/exec.py
python3 scripts/test/hc-awake.py
python3 scripts/test/projects.py
python3 scripts/test/sbx.py
python3 scripts/test/transcript.py
```

`cas-resume.sh` and `cbx-resume.sh` are bash scripts that need fish. Each runs its function, `cas` or `cbx`, against stubs of `just` and `fzf`. `cas-resume.sh` also has a stub of `docker`, and `cbx-resume.sh` one of `pbcopy`:

```sh
scripts/test/cas-resume.sh
scripts/test/cbx-resume.sh
```

| File              | Tests                                |
| ----------------- | ------------------------------------ |
| `agent-usage.py`  | `../container/agent-usage.py`        |
| `backup.py`       | `../container/backup.sh`             |
| `cas-resume.sh`   | `../../host/fish/functions/cas.fish` |
| `cbx-resume.sh`   | `../../host/fish/functions/cbx.fish` |
| `confirm-kill.py` | `../container/confirm-kill.sh`       |
| `entrypoint.py`   | `../image/entrypoint.sh`             |
| `exec.py`         | `../agents/exec.sh`                  |
| `hc-awake.py`     | `../agents/hc-awake.sh`              |
| `projects.py`     | `../projects/*.sh`                   |
| `sbx.py`          | `../../sbx/mod.just`, `../sbx/*`     |
| `transcript.py`   | `../agents/transcript.py`            |
