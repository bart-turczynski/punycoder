# Parser for Unicode's NormalizationTest file, vendored per shipped version as
# fixtures/NormalizationTest-<version>.txt.xz by data-raw/fetch_idna_fixtures.R.
# Kept in a helper so the test reads as assertions, not parsing.

nfc_fixture_path <- function(version) {
  test_path("fixtures", sprintf("NormalizationTest-%s.txt.xz", version))
}

# "0044 0307" -> the string of those code points, for a whole column at once: a
# line feed, which no row contains, keeps the rows apart in one conversion.
.nfc_decode <- function(x) {
  cps <- strsplit(paste(x, collapse = " A "), " ", fixed = TRUE)[[1L]]
  cps <- strtoi(cps, 16L)
  # One NA would turn the whole column into NA, which compares equal to all.
  stopifnot(!anyNA(cps))
  out <- strsplit(intToUtf8(cps), "\n", fixed = TRUE)[[1L]]
  stopifnot(length(out) == length(x))
  out
}

# `rows`: columns c1 to c5 (source, NFC, NFD, NFKC, NFKD) as strings.
# `parts`: the parts that have rows.
# `part1`: the code points Part 1 lists, i.e. those that some normalization
# form changes; every other code point must come back unchanged.
# A version shipped without its file, or with another version's, is an error,
# never a skip. The answers alone would not show another version's file.
nfc_load_test <- function(version) {
  lines <- readLines(nfc_fixture_path(version), encoding = "UTF-8",
                     warn = FALSE)
  stopifnot(lines[[1L]] == sprintf("# NormalizationTest-%s.txt", version))
  lines <- lines[!startsWith(lines, "#")]
  is_part <- startsWith(lines, "@")
  part <- lines[is_part][cumsum(is_part)][!is_part]
  fields <- strsplit(lines[!is_part], ";", fixed = TRUE)
  stopifnot(lengths(fields) == 5L)
  columns <- matrix(unlist(fields), ncol = 5L, byrow = TRUE)
  rows <- as.data.frame(apply(columns, 2L, .nfc_decode))
  names(rows) <- paste0("c", 1:5)
  list(
    rows = rows,
    parts = unique(part),
    part1 = strtoi(columns[part == "@Part1", 1L], 16L)
  )
}
