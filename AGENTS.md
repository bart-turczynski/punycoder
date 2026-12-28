# AGENTS.md

`punycoder` is an R package with an RFC 3492 Punycode codec (optional `libidn2`, in-tree fallback) and an in-tree UTS #46 canonical-host normalizer (`pslr`/`rurl` engine).

Gate: local
Verify: .fleet-ci/gate auto

- Clean-rebuild with `/bin/sh -c 'rm -f src/*.o; R CMD INSTALL .'` before benchmarking, profiling, or after header edits (fish fails on unmatched globs; `devtools` leaves `-O0` objects).
- Git follows the `agent-workflow` skill.
- `NEWS.md`: user-visible changes only, each bullet one terse line (one source line, max 32 words, cite standard clause briefly, max one trailing issue/MR ref); no housekeeping bullets or `## Internal` (`scripts/check-news.py`).
- Issues: [GitLab Issues](https://gitlab.com/bart-turczynski/punycoder/-/work_items) (cross-repo: `seor`); new issues use `confidential=true` and one label (`status-todo` or `status-in-progress`). fp: read-only archive (`PUNY-*` IDs resolve to GitLab or fp; last snapshot: `git show 6690141:dev/tracker-snapshot.md`).
- Put off-CRAN dev notes in `dev/` (`.Rbuildignore`d), not repo root.

For system layers, module map, and build pipelines, see ARCHITECTURE.md.
For architectural decision records, see DECISIONS.md.
For the normative normalization specification and versioning, see dev/normalization-contract.md.
For native subsystem rules, contracts, and Unicode tables, see design/internals.md.
For dev commands, clean rebuilds, and test suite rules, see design/validation.md.
For CI tiers, build comparisons, and a red gate on an untouched tree, see design/ci.md.
