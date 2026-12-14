# Investigation: what do the devcontainer and the sandbox cost on the Mac?

The repository has two environments for the agents: the devcontainer, which Docker runs in the OrbStack VM, and the sandbox, which Docker Sandboxes (`sbx`) runs in a microVM of its own. This note records what each one uses on the Mac in normal work, and how fast the usual commands are in each. See [docker-sandboxes.md](../guides/docker-sandboxes.md) for the sandbox setup.

## Verdict

The two cost about the same, and neither is slow. The sandbox is the better one for most measures, with two exceptions.

- **Sandbox is better:** idle CPU (2.5% against 4.3% of one core), idle memory (0.8 GB against 1.0 GB), `git status` and file walks on the project folders (2.5 and 5 times faster), a `docker run` in the environment (189 ms against 349 ms), and the cold start (1.6 s against 3.0 s).
- **Devcontainer is better:** one command from the Mac takes 45 ms with `docker exec` and 0.2 s to 1.3 s with `sbx exec`. After the sessions end, OrbStack gives the memory back in 2 minutes, and the sandbox VM keeps 2.0 GB.
- **Equal:** CPU speed, reads of file content, writes of small files on a project folder, and the memory of an agent session.

The slow `sbx exec` is the result with the most effect: a script on the Mac that runs many commands in the sandbox must put them in one `sbx exec` call.

## Conditions

Measured on 2026-12-13, one run, on one Mac.

| Item         | Value                                                                                  |
| ------------ | -------------------------------------------------------------------------------------- |
| Mac          | Apple M1 Pro, 10 cores, 16 GB, macOS 27.2.1                                            |
| Devcontainer | OrbStack 2.2.5 with three containers: the devcontainer, its Docker sidecar, Watchtower |
| Sandbox      | `sbx` 0.56.0 with one sandbox, which has its own Docker daemon                         |
| Limits       | Each VM has 10 CPUs and 8 GB                                                           |
| Mounts       | Both mount the project folders of the Mac with `virtiofs`                              |
| Image        | Both run the same agent image. The sandbox template adds one layer (15.7 GB, 15.9 GB). |

Before the measurements, OrbStack, the three containers and the sandbox were stopped and started again. Herdr on the Mac was connected to both during all measurements.

## Start and stop

| Measure                                          | Devcontainer                     | Sandbox                              |
| ------------------------------------------------ | -------------------------------- | ------------------------------------ |
| Start to the first command, median               | 3.0 s (3 runs)                   | 1.6 s (7 runs)                       |
| Parts of the start                               | OrbStack 2.3 s, containers 0.8 s | One `sbx exec` on a stopped sandbox  |
| Slowest start                                    | 3.8 s                            | 63 s, one time in 7, cause not found |
| Stop                                             | 4.4 s to 11.9 s                  | 1.6 s to 4.4 s                       |
| One command from the Mac, sandbox runs (20 runs) | 45 ms ± 4 ms                     | 633 ms ± 412 ms, from 208 to 1261 ms |

## Idle, with no agent

A window of 5 minutes, which started 90 seconds or more after the start.

| Measure                               | Devcontainer    | Sandbox       |
| ------------------------------------- | --------------- | ------------- |
| Memory on the Mac                     | 1011 to 1066 MB | 781 to 887 MB |
| CPU on the Mac, as a part of one core | 4.3%            | 2.5%          |
| Memory in use in the VM               | 455 MB          | 231 MB        |
| CPU in the VM, as a part of one core  | 3.5%            | 0.5%          |

## Five idle agent sessions

Each environment had 2 Claude sessions and 1 session each of Pi, Codex and Oh My Pi. Each session waited at its prompt in this repository. The window of 3 minutes started 60 seconds after the last session.

| Measure                                    | Devcontainer    | Sandbox         |
| ------------------------------------------ | --------------- | --------------- |
| Memory on the Mac                          | 2369 to 2737 MB | 2991 to 3088 MB |
| CPU on the Mac, as a part of one core      | 17.8%           | 19.6%           |
| Memory in use in the VM                    | 1419 to 1503 MB | 1029 to 1185 MB |
| Memory of the five sessions (PSS)          | 1099 MB         | 1283 MB         |
| Memory on the Mac, 2 minutes after the end | 999 MB          | 2012 MB         |

The memory of one session, with all processes that it started, 4 minutes after its start:

| Agent    | Devcontainer   | Sandbox        |
| -------- | -------------- | -------------- |
| Claude   | 144 and 148 MB | 163 and 169 MB |
| Pi       | 192 MB         | 168 MB         |
| Codex    | 362 MB         | 387 MB         |
| Oh My Pi | 253 MB         | 396 MB         |

The memory of a session changed by up to 150 MB between two samples, so the differences per agent are not reliable. An idle session used 0.1% to 1.9% of one core in both.

## Work in the environment

The file measures ran on the dotfiles repository, which has 4282 files, of which 756 are in git. Each number is a median.

| Measure                                                | Devcontainer | Sandbox | Runs |
| ------------------------------------------------------ | ------------ | ------- | ---- |
| `git status`                                           | 20 ms        | 8 ms    | 14   |
| `fd` over all files                                    | 24 ms        | 5 ms    | 14   |
| `rg` over the content of the files in git              | 23 ms        | 24 ms   | 14   |
| Python CPU loop                                        | 212 ms       | 210 ms  | 14   |
| `pnpm install` of 3306 files on a project folder       | 285 ms       | 309 ms  | 3    |
| `rm -rf node_modules` on a project folder              | 259 ms       | 312 ms  | 4    |
| `pnpm install` of the same files on the disk of the VM | 90 ms        | 60 ms   | 3    |
| `python3 scripts/test/sbx.py`                          | 11.7 s       | 11.6 s  | 1    |
| `docker run --rm hello-world`                          | 349 ms       | 189 ms  | 6    |

The `pnpm install` ran with `--offline` and a filled store, so it measures the file writes and not the network. `sbx.py` takes 26 s on the Mac itself. In both environments, 24 of its 25 tests pass: `test_top_stops_the_view_in_the_sandbox_when_the_terminal_closes` times out on Linux.

## Disk

| Measure        | Devcontainer                                     | Sandbox                             |
| -------------- | ------------------------------------------------ | ----------------------------------- |
| Images         | 32.9 GB for all Docker work, 13.6 GB reclaimable | 33.1 GB, 3.2 GB reclaimable         |
| Disk of the VM | 1.5 GB in the containers                         | 3.7 GB, with 3.3 GB of 20 GB in use |
| Agent state    | 8.6 GB in 30 volumes, for all Docker work        | The shared folders of the kit       |

The two image stores do not share layers, so the agent image is on the Mac two times while both environments exist.

## Limits of the test

- One run on one Mac. A second run can differ, most of all for memory.
- The sessions were idle. The test does not show the cost of a session that works.
- Claude in the devcontainer was not logged in during the test, so its two sessions showed the login notice at the prompt. Claude in the sandbox was logged in.
- The sessions had no terminal on the Mac. A real session adds one `docker exec` or `sbx exec` client on the Mac.
- The numbers of the OrbStack VM include the Docker sidecar and Watchtower. The sandbox has its Docker daemon in the same VM and has no Watchtower.
- No test of network speed, of many sessions that work at the same time, or of load at the limits.

## How the numbers were made

- **Memory on the Mac:** the sum of `phys_footprint` from `footprint -p` for the processes of OrbStack, and for `docker-docklet`, the `sbx` daemon and `llmman`.
- **CPU on the Mac:** the difference of the CPU time from `ps -o time` for the same processes, divided by the length of the window.
- **Memory and CPU in the VM:** `MemTotal` minus `MemAvailable` from `/proc/meminfo`, and the busy time from `/proc/stat`.
- **Memory of a session:** the sum of `Pss` from `/proc/<pid>/smaps_rollup` for the process tree of the session.
- **Sessions:** each agent started under `script`, which gives it a terminal, with the flags of `scripts/sbx/run.sh`.
- **Timings:** a Python loop around each command in the environment, and `hyperfine` on the Mac for `docker exec` and `sbx exec`.
