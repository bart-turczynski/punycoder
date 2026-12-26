# Parser for the official UTS #46 corpus, vendored per shipped version as
# fixtures/IdnaTestV2-<version>.txt.xz by data-raw/fetch_idna_fixtures.R.
# Format reference: the file header (Columns c1..c7, status-code legend).
# Kept in a helper so the conformance test reads as assertions, not parsing.

# One vendored corpus per shipped Unicode version, so each engine is checked
# against the expectations published WITH it (PUNY-qfautzhz). The filename holds
# the version exactly as unicode_versions() returns it.
idna_fixture_path <- function(version) {
  test_path("fixtures", sprintf("IdnaTestV2-%s.txt.xz", version))
}

# Unescape \uXXXX and \x{H+} to the actual character, positionally (so a
# replacement that is itself a backslash cannot be misinterpreted).
.idna_unescape <- function(s) {
  pat <- "\\\\x\\{[0-9A-Fa-f]+\\}|\\\\u[0-9A-Fa-f]{4}"
  m <- gregexpr(pat, s, perl = TRUE)[[1]]
  if (m[1] == -1) return(s)
  lens <- attr(m, "match.length")
  out <- ""
  prev <- 1L
  for (i in seq_along(m)) {
    st <- m[i]
    out <- paste0(out, substr(s, prev, st - 1L))
    tok <- substr(s, st, st + lens[i] - 1L)
    hex <- gsub("[\\\\xu{}]", "", tok)
    out <- paste0(out, intToUtf8(strtoi(hex, 16L)))
    prev <- st + lens[i]
  }
  paste0(out, substr(s, prev, nchar(s)))
}

# Rows whose source contains an unpaired surrogate are ill-formed; per the
# file's CONFORMANCE notes, implementations that cannot represent them skip it.
.idna_has_surrogate <- function(s) {
  grepl("\\\\u[Dd][89ABabCDcdEFef][0-9A-Fa-f]{2}", s)
}

# Extract the set of status codes from a resolved status field, e.g.
# "[V3, A4_2]" -> c("V3", "A4_2"). Returns character(0) for a blank or "[]".
.idna_codes <- function(stat) {
  br <- regmatches(stat, regexpr("\\[.*\\]", stat))
  if (length(br) == 0L) return(character(0))
  inner <- trimws(gsub("^\\[|\\]$", "", br))
  if (!nzchar(inner)) return(character(0))
  trimws(strsplit(inner, ",", fixed = TRUE)[[1]])
}

# Parse IdnaTestV2.txt into a data.frame with the resolved non-transitional
# ToASCII expectation. Columns: source, to_ascii (resolved toAsciiN string),
# codes (resolved toAsciiNStatus, a list of code vectors), root_dot (see
# .idna_only_root_dot()). Ill-formed (surrogate) rows are dropped.
idna_load_v2 <- function(path) {
  lines <- readLines(path, encoding = "UTF-8", warn = FALSE)
  lines <- sub("#.*$", "", lines)              # strip trailing comment
  lines <- lines[nzchar(trimws(lines))]
  # Columns c1..c5; a row may stop early, which leaves the rest blank.
  fields <- vapply(
    strsplit(lines, ";", fixed = TRUE), function(x) x[1:5], character(5)
  )
  fields[is.na(fields)] <- ""
  fields <- trimws(fields)
  fields <- fields[, !.idna_has_surrogate(fields[1L, ])]

  # A blank value inherits: toAsciiN from toUnicode, toUnicode from the source,
  # and toAsciiNStatus from toUnicodeStatus. An explicit "" is the empty string.
  inherit <- function(x, from) ifelse(nzchar(x), x, from)
  to_ascii <- inherit(fields[4L, ], inherit(fields[2L, ], fields[1L, ]))
  status <- inherit(fields[5L, ], fields[3L, ])
  df <- data.frame(
    source = .idna_value(fields[1L, ]),
    to_ascii = .idna_value(to_ascii),
    stringsAsFactors = FALSE
  )
  df$codes <- lapply(status, .idna_codes)
  df$root_dot <- .idna_only_root_dot(df$source, df$to_ascii)
  df
}

# The strings a column of fields denotes.
.idna_value <- function(x) {
  x[x == '""'] <- ""
  escaped <- grepl("\\", x, fixed = TRUE)
  x[escaped] <- vapply(x[escaped], .idna_unescape, character(1))
  x
}

# Is the root label the only label of the ToASCII form that VerifyDnsLength
# refuses? host_normalize() takes one final "." of the input for the root and
# keeps it (ADR-010), so on these rows, and on no others, an A4_2 is not an
# error.
.idna_only_root_dot <- function(source, to_ascii) {
  name <- sub("\\.$", "", to_ascii)
  # The added dot keeps a final empty label, which strsplit() would drop.
  labels <- strsplit(paste0(name, "."), ".", fixed = TRUE)
  labels_fit <- vapply(
    labels, function(x) all(nzchar(x) & nchar(x) <= 63L), logical(1)
  )
  endsWith(source, ".") & labels_fit & nchar(name) <= 253L
}

# The corpus of one shipped version, parsed once per run. A version shipped
# without its corpus, or with another version's, is an error, never a skip.
.idna_corpora <- new.env(parent = emptyenv())
idna_corpus <- function(version) {
  if (is.null(.idna_corpora[[version]])) {
    path <- idna_fixture_path(version)
    if (!file.exists(path)) stop("no IdnaTestV2 corpus for Unicode ", version)
    head <- readLines(path, n = 20L, encoding = "UTF-8")
    stopifnot(paste("# Version:", version) %in% head)
    .idna_corpora[[version]] <- idna_load_v2(path)
  }
  .idna_corpora[[version]]
}

# The corpus as a plain vector of distinct host inputs: both the source column
# and the expected A-label column, since a valid output is itself a valid input
# and doubling the pool costs nothing. Used by the tests that compare two
# versions or two builds against each other rather than against an expectation.
idna_v2_corpus <- function(version) {
  df <- idna_corpus(version)
  corpus <- unique(c(df$source, df$to_ascii))
  corpus[nzchar(corpus)]
}

# Status codes a profile must IGNORE when a flag is false (file legend).
# CheckJoiners (Cn) and CheckBidi (Bn) are not flags of host_normalize().
.idna_flag_codes <- list(
  check_hyphens     = c("V2", "V3"),
  use_std3          = "U1",
  verify_dns_length = c("A4_1", "A4_2")
)

# Every combination of the three flags, one row each.
idna_settings <- function() {
  expand.grid(lapply(.idna_flag_codes, function(codes) c(TRUE, FALSE)))
}

# What host_normalize() must return for every row of a corpus under one row of
# idna_settings(): the ToASCII form when the relaxed flags cover every code the
# row carries, else NA.
idna_expected <- function(df, setting) {
  relaxed <- names(setting)[!unlist(setting)]
  ignored <- unlist(.idna_flag_codes[relaxed], use.names = FALSE)
  only <- function(codes) {
    vapply(df$codes, function(x) all(x %in% codes), logical(1))
  }
  accepted <- only(ignored) | (df$root_dot & only(c(ignored, "A4_2")))
  ifelse(accepted, df$to_ascii, NA_character_)
}
