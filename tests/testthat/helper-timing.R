# Processor time that evaluating `expr` takes, in seconds. A limit on elapsed
# time fails when other jobs hold the processor, as when two gates check at once
# (fleet-ci#1); processor time does not count the waiting.
cpu_seconds <- function(expr) {
  sum(system.time(expr)[c("user.self", "sys.self")])
}
