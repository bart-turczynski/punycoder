#!/usr/bin/env Rscript
#
# Fetch Unicode's two conformance files for every Unicode version punycoder
# ships, and vendor one copy of each per version under tests/testthat/fixtures/,
# which is not installed (#13, #40), compressed with xz:
#
# - IdnaTestV2.txt, the UTS #46 corpus;
# - NormalizationTest.txt, the UAX #15 corpus.
#
# Run from the package root:  Rscript data-raw/fetch_idna_fixtures.R
#
# Network access happens HERE, at generation time only, exactly as in
# data-raw/generate_unicode_tables.R. The vendored corpora are committed; the
# package never downloads anything at build, check, or run time. Downloads are
# cached under data-raw/.idna-cache/<version>/ (git-ignored) -- keyed by
# version, because the file NAME is identical across versions and a flat cache
# would silently serve one version's corpus to another version's run.
#
# IdnaTestV2 is kept VERBATIM: the expectations are only meaningful as the
# bytes Unicode published, and the parser in tests/testthat/helper-idna.R reads
# the upstream format directly. What `xz -dc` gives has the SHA-256 that
# data-raw/unicode-files.sha256 lists. NormalizationTest keeps its header
# (Unicode's notice) and every row, but not the comment that spells each row out
# in characters and names: that is two thirds of 2.8 MB per version.

# The versions to vendor: those that data-raw/generate_unicode_tables.R wrote,
# which is also what unicode_versions() reports.
unicode_versions <- readLines(file.path("src", "unicode_versions.cpp"))
unicode_versions <- regmatches(
  unicode_versions,
  regexpr('(?<=^  \\{")[0-9.]+', unicode_versions, perl = TRUE)
)
stopifnot(length(unicode_versions) > 0L)

# Every output name derives from the version string alone, in the same
# derived-not-hand-written spirit as the table generator (ADR-011/ADR-012). The
# DOTTED form is used verbatim in the filename so a test can build the path from
# unicode_versions() with no translation step.
fixture_path <- function(name, version) {
  file.path("tests", "testthat", "fixtures",
            sprintf("%s-%s.txt.xz", name, version))
}

# The bytes of a vendored file, compressed.
write_fixture <- function(bytes, dest) {
  con <- xzfile(dest, "wb", compression = 9L)
  on.exit(close(con))
  writeBin(bytes, con)
}

# The IDNA directory MOVED in Unicode 17: Public/idna/<ver> became
# Public/<ver>/idna. Both layouts are tried, newest-first, so this script can
# still fetch a <=16.0.0 corpus. Deliberately NOT Public/idna/latest/ -- which
# is byte-identical to the current release but would defeat the entire point of
# vendoring a pinned version.
idna_bases <- function(version) {
  c(
    sprintf("https://www.unicode.org/Public/%s/idna", version),
    sprintf("https://www.unicode.org/Public/idna/%s", version)
  )
}

fetch <- function(name, base, cache_dir) {
  dest <- file.path(cache_dir, name)
  if (!file.exists(dest)) {
    ok <- FALSE
    for (b in base) {
      url <- sprintf("%s/%s", b, name)
      message("downloading ", url)
      ok <- tryCatch({
        utils::download.file(url, dest, mode = "wb", quiet = TRUE)
        TRUE
      }, error = function(e) {
        message("  failed: ", conditionMessage(e))
        FALSE
      }, warning = function(w) {
        # R reports a download that broke off as a warning, and would leave the
        # partial file in the cache for the next run.
        message("  failed: ", conditionMessage(w))
        FALSE
      })
      if (ok) break
      unlink(dest)
    }
    if (!ok) {
      stop(sprintf("could not fetch %s from any of: %s", name, toString(base)))
    }
  }
  dest
}

# NormalizationTest.txt without its row comments. Read and written as bytes,
# so the notice's non-ASCII characters survive any locale.
strip_normalization_test <- function(lines, version) {
  first_part <- grep("^@Part0", lines)
  title <- sprintf("# NormalizationTest-%s.txt", version)
  if (length(first_part) != 1L || !identical(lines[[1L]], title) ||
        !identical(lines[[length(lines)]], "# EOF")) {
    stop("not a complete NormalizationTest file for Unicode ", version)
  }
  header <- lines[seq_len(first_part - 1L)]
  body <- sub("[[:space:]]*#.*$", "", lines[first_part:length(lines)],
              useBytes = TRUE)
  body <- body[nzchar(body)]
  # Everything left is a part marker or five fields of code points.
  row <- "^([0-9A-F]{4,6}( [0-9A-F]{4,6})*;){5}$"
  is_part <- grepl("^@Part[0-9]+$", body)
  if (sum(!is_part) < 19000L || !all(is_part | grepl(row, body))) {
    stop("unexpected line in NormalizationTest for Unicode ", version)
  }
  c(
    header,
    "# punycoder: row comments removed by data-raw/fetch_idna_fixtures.R",
    "#",
    body
  )
}

vendor_normalization_test <- function(version, cache_dir) {
  src <- fetch(
    "NormalizationTest.txt",
    sprintf("https://www.unicode.org/Public/%s/ucd", version),
    cache_dir
  )
  lines <- strip_normalization_test(
    readLines(src, encoding = "bytes", warn = FALSE), version
  )
  dest <- fixture_path("NormalizationTest", version)
  write_fixture(charToRaw(paste0(lines, "\n", collapse = "")), dest)
  message(sprintf("wrote %s (%d lines)", dest, length(lines)))
}

for (version in unicode_versions) {
  cache_dir <- file.path("data-raw", ".idna-cache", version)
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)

  src <- fetch("IdnaTestV2.txt", idna_bases(version), cache_dir)
  dest <- fixture_path("IdnaTestV2", version)

  # A corpus that arrives truncated or as an HTML error page would otherwise be
  # committed and then quietly weaken every conformance assertion, so sanity
  # check the shape before overwriting the vendored copy.
  lines <- readLines(src, encoding = "UTF-8", warn = FALSE)
  if (length(lines) < 6000L || !grepl("^# IdnaTestV2.txt", lines[[1L]])) {
    stop(sprintf("%s does not look like an IdnaTestV2 corpus (%d lines)",
                 src, length(lines)))
  }

  write_fixture(readBin(src, "raw", file.size(src)), dest)
  message(sprintf("wrote %s (%d lines, %s)", dest, length(lines),
                  sub("^#\\s*", "", lines[[2L]])))

  vendor_normalization_test(version, cache_dir)
}
