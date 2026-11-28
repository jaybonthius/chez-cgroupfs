(library (cgroupfs)
  (export
    make-cgroupfs cgroupfs? cgroupfs-root
    cgroupfs-controllers cgroupfs-children cgroupfs-processes
    cgroupfs-cpu-stat cgroup-cpu? cgroup-cpu-usage cgroup-cpu-user cgroup-cpu-system cgroup-cpu-periods
    cgroup-cpu-throttled-periods cgroup-cpu-throttled-time
    cgroupfs-memory cgroup-memory? cgroup-memory-current cgroup-memory-peak cgroup-memory-high cgroup-memory-max
    cgroup-memory-swap-current cgroup-memory-swap-max
    cgroupfs-memory-stat cgroupfs-memory-events
    cgroupfs-io-stat cgroup-io? cgroup-io-major cgroup-io-minor cgroup-io-bytes-read cgroup-io-bytes-written
    cgroup-io-reads cgroup-io-writes cgroup-io-bytes-discarded cgroup-io-discards
    cgroupfs-pids cgroup-pids? cgroup-pids-current cgroup-pids-max
    cgroupfs-cpu-pressure cgroupfs-memory-pressure cgroupfs-io-pressure)
  (import (chezscheme) (host) (only (procfs) pressure-read))

  (define-record-type (cgroupfs new-cgroupfs cgroupfs?)
    (sealed #t)
    (fields root))

  (define make-cgroupfs
    (case-lambda
      [() (make-cgroupfs "/sys/fs/cgroup")]
      [(root)
       (unless (and (string? root) (file-directory? root))
         (assertion-violation 'make-cgroupfs "not the path of a directory" root))
       (new-cgroupfs root)]))

  (define (check who fs group)
    (unless (cgroupfs? fs) (assertion-violation who "not a cgroupfs handle" fs))
    (unless (and (string? group) (fx> (string-length group) 0) (char=? (string-ref group 0) #\/))
      (assertion-violation who "not a group path" group)))

  (define (folder fs group)
    (if (string=? group "/") (cgroupfs-root fs) (string-append (cgroupfs-root fs) group)))

  (define (file fs group name) (string-append (folder fs group) "/" name))

  (define (split s separator?)
    (let ([n (string-length s)])
      (let loop ([i 0] [start 0] [acc '()])
        (cond
          [(fx= i n) (reverse (if (fx> i start) (cons (substring s start i) acc) acc))]
          [(separator? (string-ref s i))
           (loop (fx+ i 1) (fx+ i 1) (if (fx> i start) (cons (substring s start i) acc) acc))]
          [else (loop (fx+ i 1) start acc)]))))

  (define (words s) (split s char-whitespace?))

  (define (lines s) (split s (lambda (c) (char=? c #\newline))))

  (define (text fs group name) (host-read-file (file fs group name)))

  ;; The word max, for no limit, reads as +inf.0.
  (define (limit s) (if (string=? s "max") +inf.0 (string->number s 10)))

  (define (number fs group name)
    (let ([t (text fs group name)])
      (and t (limit (car (words t))))))

  (define (key-values t)
    (map (lambda (line) (let ([w (words line)]) (cons (car w) (string->number (cadr w) 10))))
         (filter (lambda (line) (fx= (length (words line)) 2)) (lines t))))

  (define (key->symbol key)
    (string->symbol (list->string (map (lambda (c) (if (char=? c #\_) #\- c)) (string->list key)))))

  (define (cgroupfs-controllers fs group)
    (check 'cgroupfs-controllers fs group)
    (let ([t (text fs group "cgroup.controllers")])
      (and t (map string->symbol (words t)))))

  (define (cgroupfs-children fs group)
    (check 'cgroupfs-children fs group)
    (let ([f (folder fs group)])
      (map (lambda (name) (if (string=? group "/") (string-append "/" name) (string-append group "/" name)))
           (filter (lambda (name) (file-exists? (string-append f "/" name "/cgroup.controllers")))
                   (sort string<? (directory-list f))))))

  (define (cgroupfs-processes fs group)
    (check 'cgroupfs-processes fs group)
    (let ([t (text fs group "cgroup.procs")])
      (and t (map (lambda (s) (string->number s 10)) (words t)))))

  (define-record-type cgroup-cpu
    (sealed #t)
    (fields usage user system periods throttled-periods throttled-time))

  ;; The throttling counts mean something only under a quota, which cpu.max
  ;; sets; without one they are #f.
  (define (cgroupfs-cpu-stat fs group)
    (check 'cgroupfs-cpu-stat fs group)
    (let ([t (text fs group "cpu.stat")])
      (and t
           (let* ([kv (key-values t)]
                  [value (lambda (key) (let ([p (assoc key kv)]) (and p (cdr p))))]
                  [seconds (lambda (key) (let ([v (value key)]) (and v (/ v 1000000))))]
                  [quota? (let ([cpu-max (text fs group "cpu.max")]) (and cpu-max (not (string=? (car (words cpu-max)) "max"))))])
             (make-cgroup-cpu (seconds "usage_usec") (seconds "user_usec") (seconds "system_usec")
                              (and quota? (value "nr_periods")) (and quota? (value "nr_throttled"))
                              (and quota? (seconds "throttled_usec")))))))

  (define-record-type cgroup-memory
    (sealed #t)
    (fields current peak high max swap-current swap-max))

  (define (cgroupfs-memory fs group)
    (check 'cgroupfs-memory fs group)
    (let ([current (number fs group "memory.current")])
      (and current
           (make-cgroup-memory current (number fs group "memory.peak") (number fs group "memory.high")
                               (number fs group "memory.max") (number fs group "memory.swap.current")
                               (number fs group "memory.swap.max")))))

  (define (symbol-alist fs group name)
    (let ([t (text fs group name)])
      (and t (map (lambda (kv) (cons (key->symbol (car kv)) (cdr kv))) (key-values t)))))

  (define (cgroupfs-memory-stat fs group)
    (check 'cgroupfs-memory-stat fs group)
    (symbol-alist fs group "memory.stat"))

  (define (cgroupfs-memory-events fs group)
    (check 'cgroupfs-memory-events fs group)
    (symbol-alist fs group "memory.events"))

  (define-record-type cgroup-io
    (sealed #t)
    (fields major minor bytes-read bytes-written reads writes bytes-discarded discards))

  (define (cgroupfs-io-stat fs group)
    (check 'cgroupfs-io-stat fs group)
    (let ([t (text fs group "io.stat")])
      (and t
           (map (lambda (line)
                  (let* ([w (words line)]
                         [device (split (car w) (lambda (c) (char=? c #\:)))]
                         [kv (map (lambda (p) (let ([eq (split p (lambda (c) (char=? c #\=)))])
                                                (cons (car eq) (string->number (cadr eq) 10))))
                                  (cdr w))]
                         [value (lambda (key) (let ([p (assoc key kv)]) (and p (cdr p))))])
                    (make-cgroup-io (string->number (car device) 10) (string->number (cadr device) 10)
                                    (value "rbytes") (value "wbytes") (value "rios") (value "wios")
                                    (value "dbytes") (value "dios"))))
                (lines t)))))

  (define-record-type cgroup-pids
    (sealed #t)
    (fields current max))

  (define (cgroupfs-pids fs group)
    (check 'cgroupfs-pids fs group)
    (let ([current (number fs group "pids.current")])
      (and current (make-cgroup-pids current (number fs group "pids.max")))))

  (define (cgroupfs-cpu-pressure fs group)
    (check 'cgroupfs-cpu-pressure fs group)
    (pressure-read (file fs group "cpu.pressure")))

  (define (cgroupfs-memory-pressure fs group)
    (check 'cgroupfs-memory-pressure fs group)
    (pressure-read (file fs group "memory.pressure")))

  (define (cgroupfs-io-pressure fs group)
    (check 'cgroupfs-io-pressure fs group)
    (pressure-read (file fs group "io.pressure")))

  (record-writer (record-type-descriptor cgroupfs)
    (lambda (fs p wr) (fprintf p "#<cgroupfs ~a>" (cgroupfs-root fs)))))
