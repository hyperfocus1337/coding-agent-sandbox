# Tests

The Python files use standard library `unittest`. The naming extension check uses Node.js with TypeScript support. These checks need no Docker, running container, or model requests. Run each file from the repository root:

```sh
python3 scripts/test/agent-usage.py
python3 scripts/test/confirm-kill.py
python3 scripts/test/exec.py
python3 scripts/test/pi-cmux.py
node scripts/test/pi-cmux-naming.mjs
python3 scripts/test/resolve.py
python3 scripts/test/transcript.py
```

| File                 | Tests                                           |
| -------------------- | ----------------------------------------------- |
| `agent-usage.py`     | `../container/agent-usage.py`                   |
| `confirm-kill.py`    | `../container/confirm-kill.sh`                  |
| `exec.py`            | `../agents/exec.sh`                             |
| `pi-cmux.py`         | `../cmux/pi-cmux.py`                            |
| `pi-cmux-naming.mjs` | `../cmux/pi-cmux-naming.ts`                     |
| `resolve.py`         | `../projects/resolve.sh`, `../projects/list.sh` |
| `transcript.py`      | `../agents/transcript.py`                       |
