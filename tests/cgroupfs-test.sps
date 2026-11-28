(import (chezscheme) (test) (procfs) (cgroupfs))

(define fixture (make-cgroupfs "tests/fixtures/cgroup"))
(define synthetic (make-cgroupfs "tests/fixtures/synthetic"))
(define machine (make-cgroupfs))

(test "a group's CPU time in exact seconds; without a quota the throttling counts are #f"
  (let ([cpu (cgroupfs-cpu-stat fixture "/user.slice")])
    (check-equal? 5480849594842/1000000 (cgroup-cpu-usage cpu))
    (check-equal? 4572855988476/1000000 (cgroup-cpu-user cpu))
    (check-equal? 907993606366/1000000 (cgroup-cpu-system cpu))
    (check-equal? #f (cgroup-cpu-periods cpu))
    (check-equal? #f (cgroup-cpu-throttled-time cpu))))

(test "under a quota the throttling counts are read"
  (let ([cpu (cgroupfs-cpu-stat synthetic "/quota.slice")])
    (check-equal? 40 (cgroup-cpu-periods cpu))
    (check-equal? 4 (cgroup-cpu-throttled-periods cpu))
    (check-equal? 1/4 (cgroup-cpu-throttled-time cpu))))

(test "a group's memory in bytes, where the word max is no limit"
  (let ([m (cgroupfs-memory fixture "/user.slice")])
    (check-equal? 42442104832 (cgroup-memory-current m))
    (check-equal? 57634443264 (cgroup-memory-peak m))
    (check-equal? +inf.0 (cgroup-memory-max m))
    (check-equal? +inf.0 (cgroup-memory-swap-max m)))
  (check-equal? 17076920320 (cdr (assq 'anon (cgroupfs-memory-stat fixture "/user.slice"))))
  (check-equal? 26705920 (cdr (assq 'kernel-stack (cgroupfs-memory-stat fixture "/user.slice"))))
  (check-equal? 0 (cdr (assq 'low (cgroupfs-memory-events fixture "/user.slice")))))

(test "a group whose memory controller is off has no memory reading"
  (check-equal? '(cpu io pids) (cgroupfs-controllers synthetic "/nomemory.slice"))
  (check-equal? #f (cgroupfs-memory synthetic "/nomemory.slice"))
  (check-equal? #f (cgroupfs-memory-stat synthetic "/nomemory.slice")))

(test "a group's pressure is read as /proc's is"
  (let ([p (cgroupfs-cpu-pressure fixture "/user.slice")])
    (check (pressure? p))
    (check-equal? 103/10000 (pressure-line-avg10 (pressure-some p)))
    (check-equal? (pressure-line-total (pressure-full (pressure-read "tests/fixtures/cgroup/user.slice/io.pressure")))
      (pressure-line-total (pressure-full (cgroupfs-io-pressure fixture "/user.slice")))))
  (check (pressure? (cgroupfs-memory-pressure fixture "/"))))

(test "input and output per device, process counts, controllers and children"
  (let ([io (car (cgroupfs-io-stat fixture "/user.slice"))])
    (check-equal? '(259 0) (list (cgroup-io-major io) (cgroup-io-minor io)))
    (check-equal? 895576322048 (cgroup-io-bytes-read io))
    (check-equal? 12827342 (cgroup-io-writes io)))
  (let ([pids (cgroupfs-pids fixture "/user.slice")])
    (check-equal? 1642 (cgroup-pids-current pids))
    (check-equal? +inf.0 (cgroup-pids-max pids)))
  (check-equal? '(cpuset cpu io memory hugetlb pids rdma misc) (cgroupfs-controllers fixture "/"))
  (check-equal? '("/user.slice") (cgroupfs-children fixture "/"))
  (check-equal? '("/user.slice/user-1000.slice") (cgroupfs-children fixture "/user.slice")))

(test "on this machine the test's own group lists the test's process"
  (let ([group (process-cgroup-path (car (procfs-process-cgroup (make-procfs) (get-process-id))))])
    (check (memv (get-process-id) (cgroupfs-processes machine group)))
    (check (number? (cgroup-cpu-usage (cgroupfs-cpu-stat machine "/user.slice"))))))

(test "a handle reads under its root, which must be a directory; a group is a path from the root"
  (check-equal? "/sys/fs/cgroup" (cgroupfs-root machine))
  (check-raises assertion-violation? (make-cgroupfs "tests/fixtures/missing"))
  (check-raises assertion-violation? (cgroupfs-memory fixture "user.slice"))
  (check-equal? #f (cgroupfs-memory fixture "/missing.slice")))
