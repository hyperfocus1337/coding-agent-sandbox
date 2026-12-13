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

`cas-resume.sh` is a bash script that needs fish. It runs the `cas` function against stubs of `just`, `docker` and `fzf`:

```sh
scripts/test/cas-resume.sh
```

| File              | Tests                                   |
| ----------------- | --------------------------------------- |
| `agent-usage.py`  | `../container/agent-usage.py`           |
| `backup.py`       | `../container/backup.sh`                |
| `cas-resume.sh`   | `../../host/fish/functions/cas.fish`    |
| `confirm-kill.py` | `../container/confirm-kill.sh`          |
| `entrypoint.py`   | `../image/entrypoint.sh`                |
| `exec.py`         | `../agents/exec.sh`                     |
| `hc-awake.py`     | `../agents/hc-awake.sh`                 |
| `projects.py`     | `../projects/*.sh`                      |
| `sbx.py`          | `../../sbx/mod.just`, `../sbx/paths.py` |
| `transcript.py`   | `../agents/transcript.py`               |
