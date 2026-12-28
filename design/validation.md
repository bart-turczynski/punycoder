# Validation

- Run `testthat` locally when a compile toolchain is available.
- For packaging changes, run `R CMD check --as-cran` before release work.
- For performance work, the clean rebuild and the measurement protocol in
  [dev/perf-measurement.md](../dev/perf-measurement.md) are the gate — a timing
  taken without them is not evidence.

## Doc-only changes skip the heavy gate

A change to `.md` / `.Rmd` / vignette prose / roxygen comment blocks cannot
affect the native build, so it does **not** need the clean `rm -f src/*.o`
rebuild or a hand-run `R CMD build` + `R CMD check --as-cran`. Commit, push,
merge. The local gate (`.fleet-ci/gate`) picks its own tier: a diff touching
only `design/**/*.md` (and the like; `_pkgdown.yml` is excluded here) gets the
docs tier, spelling and `pkgdown::check_pkgdown()`; anything else, `README.Rmd`,
vignettes and roxygen included, gets the full tier with one `R CMD check`
(see [ci.md](ci.md)).

Still do the cheap things that *are* implicated, because the full tier checks
them:

- re-knit `README.md` when `README.Rmd` changes (`scripts/check-readme-drift.sh`
  checks they are in sync);
- run `roxygenise()` and commit `man/` when roxygen blocks change
  (`scripts/check-docs-drift.R` checks them);
- keep `NEWS.md` consistent with the `DESCRIPTION` version
  (`scripts/gates-news-version.sh` checks the top heading).

Anything touching `R/`, `src/`, or `tests/` is not doc-only — run the normal
gate there.

## Common commands

All commands run from the package root.

- Build native code & install for dev: `R CMD INSTALL .` (runs `./configure`, which generates src/Makevars from `src/Makevars.in` by asking `pkg-config` for `libidn2` and building a test program with it).
- Regenerate Rcpp glue after touching `// [[Rcpp::export]]` attributes: `Rscript -e 'Rcpp::compileAttributes()'`. This rewrites `src/RcppExports.cpp` (which also registers the routines) and `R/RcppExports.R` — commit both.
- Regenerate Rd man pages after editing roxygen blocks: `Rscript -e 'roxygen2::roxygenise()'`.
- Run full test suite: `Rscript -e 'devtools::test()'` (or `R CMD check` for a CRAN-style check).
- Run a single test file: `Rscript -e 'devtools::test(filter = "backends")'` (matches `tests/testthat/test-backends.R`; substitute the suffix).
- Full release check: `R CMD build . && R CMD check --as-cran punycoder_*.tar.gz`.
- Reset the configure artifact: `./cleanup` (removes generated src/Makevars).

The `libidn2` backend is optional. On macOS: `brew install libidn2 pkg-config`. The fallback C++ path covers the same surface; `./configure` prints which backend was selected.

## Stale objects: clean-rebuild before you trust a build

Leftover `src/*.o` files silently corrupt builds in two different ways. Before benchmarking, before profiling, and after any header edit, clear the objects and reinstall:

```sh
/bin/sh -c 'rm -f src/*.o; R CMD INSTALL .'
```

**Run it through `/bin/sh -c` exactly as written, and do not "simplify" it back to a bare `rm -f src/*.o && R CMD INSTALL .`.** In fish — the maintainer's shell — an unmatched glob is a hard error, not a silent no-op: when `src/` is already clean, `src/*.o` matches nothing, fish aborts with `no matches found: src/*.o`, and the rest of the `&&` chain never runs. The build or benchmark you thought you ran did not run. Wrapping in `/bin/sh -c` also lets `;` replace `&&`, so an already-clean `src/` is not treated as a failure.

- **`-O0` contamination.** `devtools::test()` and `devtools::load_all()` compile via `pkgbuild::compile_dll()`, whose debug flags are `-UNDEBUG -Wall -pedantic -g -O0`. Those unoptimized objects stay in `src/`. A later `R CMD INSTALL .` recompiles only the sources whose `.cpp` changed and links the leftover `-O0` objects into the installed package — measured ~5x slower `host_normalize`, with no warning anywhere.
- **Header staleness.** R's generated `Makevars` tracks `.cpp` mtimes, not header dependencies. Editing a header (especially the `ErrorCode` enum in `src/punycoder_core.h`) leaves objects compiled against the old declarations, producing silent ABI skew rather than a compile error.

Corollary for performance work: **any timing taken without a clean rebuild is meaningless**, and so is any timing taken under `devtools::test()` (which always runs `-O0`). Benchmark against a clean `R CMD INSTALL`, and confirm the compile lines actually show the flags you expect. `tests/testthat/test-performance.R` is deliberately a loose smoke check for this reason — see the note at the top of that file.

The clean rebuild is only the prerequisite. The rest of the protocol — batch the timings, install both builds into separate library trees and alternate rather than rebuilding between samples, report min and the paired win count, sweep the ASCII fraction, instrument a hot function's call mix before optimizing it, and mutation-test any test added to guard an optimization — is in [dev/perf-measurement.md](../dev/perf-measurement.md). That note also records why `--use-LTO` is a silent no-op on this machine, so no result here may be credited to LTO.

## Tests

`tests/testthat/` is grouped by concern: `test-encoding`, `test-validators`, `test-unicode`, `test-rfc3492` (golden vectors), `test-backends` (libidn2 vs fallback parity), `test-contracts` (NA/error policy), `test-normalize` (`host_normalize` behavior + profile flags), `test-idna-conformance` (UTS #46 conformance vectors), `test-nfc` (UAX #15 conformance vectors), `test-internals`, `test-lifecycle`, `test-performance`. Add tests under the matching file for any user-visible change (per CONTRIBUTING.md).

testthat runs the test files in parallel (`Config/testthat/parallel` in `DESCRIPTION`, #49), in two processes unless `TESTTHAT_CPUS` or the option `Ncpus` says otherwise, except on CRAN, where `tests/testthat.R` turns that off. So a test must not rely on state that another file leaves. The setting holds for every `test_dir()` on this tree: set `TESTTHAT_PARALLEL=false` for one process, as when you trace functions or load the source package yourself. `test-performance.R` measures processor time and passed every run on a server with a busy loop on each core; don't force a garbage collection before every sample again (`gc_first = FALSE`), which was most of its running time.
