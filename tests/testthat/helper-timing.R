# Processor time that evaluating `expr` takes, in seconds. A limit on elapsed
# time fails when other jobs hold the processor, as when two gates check at once
# (fleet-ci#1); processor time does not count the waiting.
#
# system.time() collects garbage first, about 70 ms each time in a test session.
# A caller that takes many short timings can do that once, with
# `gc_first = FALSE` for each of them.
cpu_seconds <- function(expr, gc_first = TRUE) {
  sum(system.time(expr, gcFirst = gc_first)[c("user.self", "sys.self")])
}
