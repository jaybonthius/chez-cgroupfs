# chez-cgroupfs

Linux's cgroup v2 tree for Chez Scheme 10.4.1: each group's CPU time, memory, input and output, process count and pressure, in base units. A group is a path from the tree's root, as `/proc/PID/cgroup` names it (`"/user.slice"`; `"/"` is the root). A handle holds only the root it reads, so a program reads a copied tree as easily as the machine's own, and the library keeps no state. It needs [chez-host](https://github.com/jaybonthius/chez-host) and [chez-procfs](https://github.com/jaybonthius/chez-procfs), whose pressure reader it shares, and no C of its own.

```scheme
(import (chezscheme) (cgroupfs))

(define fs (make-cgroupfs))
(cgroup-memory-current (cgroupfs-memory fs "/user.slice"))    ; 42442104832
(cgroup-cpu-usage (cgroupfs-cpu-stat fs "/user.slice"))       ; 5480849594842/1000000
```

A reader returns `#f` when its file is absent, as when the group's controller is off; one that is refused raises `&i/o-file-protection`, any other failure `&i/o-filename`, and a bad argument `&assertion`. A limit written `max` reads as `+inf.0`.

| Form | What it reads and returns |
|---|---|
| `(make-cgroupfs)`, `(make-cgroupfs root)`, `cgroupfs?`, `cgroupfs-root` | a handle on `/sys/fs/cgroup`, or on `root`, which must name a directory |
| `(cgroupfs-controllers fs group)` | `cgroup.controllers` as symbols |
| `(cgroupfs-children fs group)` | the groups directly under `group` |
| `(cgroupfs-processes fs group)` | `cgroup.procs`: the processes in the group itself |
| `(cgroupfs-cpu-stat fs group)` | `cpu.stat`: `cgroup-cpu-usage`, `-user`, `-system` in seconds; `-periods`, `-throttled-periods` and `-throttled-time`, which are `#f` without a quota in `cpu.max` |
| `(cgroupfs-memory fs group)` | `memory.current` and the like: `cgroup-memory-current`, `-peak`, `-high`, `-max`, `-swap-current`, `-swap-max` in bytes |
| `(cgroupfs-memory-stat fs group)`, `(cgroupfs-memory-events fs group)` | `memory.stat` and `memory.events` as association lists of symbols, such as `kernel-stack`, and the files' numbers: sizes in bytes, events as counts |
| `(cgroupfs-io-stat fs group)` | `io.stat`: `cgroup-io-major`, `-minor`, `-bytes-read`, `-bytes-written`, `-reads`, `-writes`, `-bytes-discarded`, `-discards` per device |
| `(cgroupfs-pids fs group)` | `pids.current` and `pids.max`: `cgroup-pids-current`, `-max` |
| `(cgroupfs-cpu-pressure fs group)`, `(cgroupfs-memory-pressure fs group)`, `(cgroupfs-io-pressure fs group)` | the group's pressure files, as `(procfs)`'s `pressure-read` gives them |

## Building and testing

```sh
make SCHEME=/path/to/chez-10.4.1/scheme deps build
make SCHEME=/path/to/chez-10.4.1/scheme test
```

The tests read trees copied from a machine into `tests/fixtures/`, and the machine itself. They need chez-host, chez-procfs and [chez-test](https://github.com/jaybonthius/chez-test), found beside this library or at `HOST_DIR`, `PROCFS_DIR` and `TEST_DIR`. Programs import `(cgroupfs)` with `--libdirs /path/to/chez-cgroupfs/src::/path/to/chez-cgroupfs/build/obj/src` and the other two libraries' directories. `CAP` prefixes every build and test process.
