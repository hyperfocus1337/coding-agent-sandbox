# Tests

Standard library `unittest` tests. They do not need Docker or a running container. Run each file from the repository root:

```sh
python3 scripts/test/agent-usage.py
python3 scripts/test/exec.py
python3 scripts/test/pi-cmux.py
python3 scripts/test/transcript.py
```

| File             | Tests                         |
| ---------------- | ----------------------------- |
| `agent-usage.py` | `../container/agent-usage.py` |
| `exec.py`        | `../agents/exec.sh`           |
| `pi-cmux.py`     | `../agents/pi-cmux.py`        |
| `transcript.py`  | `../agents/transcript.py`     |
