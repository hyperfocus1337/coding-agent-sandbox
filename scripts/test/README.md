# Tests

The Python files use standard library `unittest`. These checks need no Docker, running sandbox, or model requests. Some tests of `agent-usage.py` and `exec.py` read `/proc`, so they pass only on Linux. Run each file from the repository root:

```sh
python3 scripts/test/agent-usage.py
python3 scripts/test/entrypoint.py
python3 scripts/test/exec.py
python3 scripts/test/hc-awake.py
python3 scripts/test/projects.py
python3 scripts/test/retry.py
python3 scripts/test/sbx.py
python3 scripts/test/sshd.py
python3 scripts/test/transcript.py
```

`cbx-resume.sh` is a bash script that needs fish. It runs the `cbx` function against stubs of `just`, `fzf` and `pbcopy`:

```sh
scripts/test/cbx-resume.sh
```

| File             | Tests                                |
| ---------------- | ------------------------------------ |
| `agent-usage.py` | `../sbx/run/agent-usage.py`          |
| `cbx-resume.sh`  | `../../host/fish/functions/cbx.fish` |
| `entrypoint.py`  | `../image/entrypoint.sh`             |
| `exec.py`        | `../agents/exec.sh`                  |
| `hc-awake.py`    | `../agents/hc-awake.sh`              |
| `projects.py`    | `../projects/*.sh`                   |
| `retry.py`       | `../image/retry.sh`                  |
| `sbx.py`         | `../../sbx/*.just`, `../sbx/*/*`     |
| `sshd.py`        | `../sbx/run/sshd.sh`                 |
| `transcript.py`  | `../agents/transcript.py`            |
