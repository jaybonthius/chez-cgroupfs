# Fixtures

Each folder is laid out as `/sys/fs/cgroup` is.

- `cgroup/`: the root group's and `user.slice`'s files, and `user.slice/user-1000.slice`'s list of controllers and processes, copied from a Linux 6.8 x86-64 machine, unedited.
- `synthetic/`: written by hand from Linux's `Documentation/admin-guide/cgroup-v2.rst`: a group with no memory controller and no CPU quota (`nomemory.slice`), and one with a quota that throttled it (`quota.slice`).
