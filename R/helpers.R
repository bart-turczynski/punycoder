#' Validate that input is a character vector
#' @param x Value to check
#' @param arg Parameter name for error messages
#' @keywords internal
#' @noRd
.assert_character <- function(x, arg = "x") {
  if (!is.character(x)) {
    stop("'", arg, "' must be a character vector", call. = FALSE)
  }
}

#' Validate that input is a single logical flag
#' @param x Value to check
#' @param arg Parameter name for error messages
#' @keywords internal
#' @noRd
.assert_flag <- function(x, arg) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    stop(arg, " must be TRUE or FALSE", call. = FALSE)
  }
}

#' The tag a setting adds to the profile token when it is `FALSE`
#'
#' In the order the token has them. A tag never changes once released: the
#' tokens are cache keys.
#' @keywords internal
#' @noRd
.profile_tags <- c(
  check_hyphens = "no-check-hyphens",
  use_std3 = "no-std3",
  verify_dns_length = "no-verify-dns-length",
  # Not a UTS #46 flag, but it changes which labels convert (PUNY-usyzlrmo).
  cap_label_length = "no-label-cap"
)

#' Check the settings of a normalization and make them one value
#'
#' `host_normalize()` hands the result to C++ and `normalization_profile_info()`
#' describes it, so the profile token can't name a normalization that didn't
#' run (#23). No argument has a default: one that is forgotten is an error.
#'
#' The order of the checks is part of the contract: a call with several bad
#' flags reports the first, a combination is checked once each flag is valid,
#' and the version comes last.
#'
#' The values come out plain. `opts["use_std3"]` carries a name and a matrix has
#' dimensions; `data.frame()` in `normalization_profile_info()` would take row
#' and column names from them (#39). `.subset2()` is `[[` without methods, so a
#' class of the value's own has no say.
#' @param check_hyphens,use_std3,verify_dns_length,cap_label_length As given to
#'   `host_normalize()`
#' @param unicode_version As given to `host_normalize()`
#' @return A named list: the four flags, and `unicode_version` as a string
#' @keywords internal
#' @noRd
.normalize_settings <- function(check_hyphens, use_std3, verify_dns_length,
                                cap_label_length, unicode_version) {
  .assert_flag(check_hyphens, "check_hyphens")
  .assert_flag(use_std3, "use_std3")
  .assert_flag(verify_dns_length, "verify_dns_length")
  .assert_flag(cap_label_length, "cap_label_length")
  settings <- list(
    check_hyphens = .subset2(check_hyphens, 1L),
    use_std3 = .subset2(use_std3, 1L),
    verify_dns_length = .subset2(verify_dns_length, 1L),
    cap_label_length = .subset2(cap_label_length, 1L)
  )
  # With VerifyDnsLength on every label is at most 63 octets, so lifting the
  # 1024-octet cap would change nothing but the profile token (PUNY-usyzlrmo).
  if (!settings$cap_label_length && settings$verify_dns_length) {
    stop("cap_label_length = FALSE requires verify_dns_length = FALSE.",
         call. = FALSE)
  }
  settings$unicode_version <-
    .subset2(.resolve_unicode_version(unicode_version), 1L)
  settings
}

#' The `profile` token of a normalization
#'
#' The default profile gives the bare token. Every setting that is relaxed and
#' every other Unicode version than the pinned one adds a tag, in a fixed order,
#' so two profiles never share a token. The columns of
#' `normalization_profile_info()` spell the same identity out (PUNY-nblrvplp).
#' `check_bidi`, `check_joiners` and `transitional` are fixed, so they never
#' enter it.
#'
#' Choosing another Unicode version doesn't change the revision, `-vN`. Moving
#' the pin does, because the bare token means "whatever the pin is" (ADR-017):
#' see `kProfileRevision` in src/punycoder_unicode_version.h.
#' @param settings A value of `.normalize_settings()`
#' @keywords internal
#' @noRd
.normalization_profile_token <- function(settings) {
  info <- .unicode_version_info()
  # vapply() stops where a setting is missing.
  relaxed <- !vapply(settings[names(.profile_tags)], identity, NA)
  other_version <- if (settings$unicode_version != info$default) {
    paste0("unicode-", settings$unicode_version)
  }
  paste(
    c(paste0("uts46-nontransitional-std3-v", info$revision),
      .profile_tags[relaxed], other_version),
    collapse = "+"
  )
}

#' Resolve and validate a requested Unicode version
#'
#' `NULL` means the version this build pins, which is the only implicit answer
#' allowed. Anything else must name a version the build actually shipped: an
#' unsupported version is a hard error listing what is available, never a silent
#' fall back to the default. Silent fallback would let a caller record a
#' reproducibility key describing a normalization that never ran, which is the
#' failure PUNY-nblrvplp exists to prevent.
#'
#' @param unicode_version `NULL` or a single version string
#' @return The resolved version string
#' @keywords internal
#' @noRd
.resolve_unicode_version <- function(unicode_version) {
  info <- .unicode_version_info()
  if (is.null(unicode_version)) {
    return(info$default)
  }
  if (!is.character(unicode_version) || length(unicode_version) != 1L ||
        is.na(unicode_version)) {
    stop("`unicode_version` must be NULL or a single non-NA character string",
         call. = FALSE)
  }
  if (!unicode_version %in% info$version) {
    stop(sprintf(
      paste0("Unsupported Unicode version: \"%s\". This build of punycoder ",
             "ships %s (default \"%s\")."),
      unicode_version, paste0("\"", info$version, "\"", collapse = ", "),
      info$default
    ), call. = FALSE)
  }
  unicode_version
}

#' Lexical predicate matching restricted to well-formed UTF-8
#'
#' Shared engine for `is_punycode()` and `is_idn()`, which promise a strictly
#' logical answer: an element that is not valid UTF-8 cannot be a match, so it
#' reports `FALSE` rather than `NA`, a warning, or an error.
#'
#' Matching runs only over the valid subset, which keeps ill-formed bytes away
#' from the regex engines entirely. That is what makes the two predicates
#' agree. Handed the same ill-formed bytes, R's engines answer differently ---
#' the default TRE engine matches bytewise and reports `TRUE`, while PCRE
#' (`perl = TRUE`) warns and reports `FALSE` --- and that divergence, not a
#' deliberate design choice, is why the predicates used to disagree.
#'
#' Both steps are load-bearing, and neither works alone. The first is
#' `.as_utf8()`, which is `enc2utf8()` except for bytes that are no text.
#' `enc2utf8()` is a no-op on bytes already *marked* UTF-8, so it cannot detect
#' ill-formed input; `validUTF8()` inspects raw bytes, so on its own it would
#' reject a perfectly good string merely *marked* `latin1` (whose bytes are not
#' UTF-8 but which R transcodes before matching). Transcoding first and testing
#' the result gets both: `latin1` input is judged on what it means,
#' UTF-8-marked garbage on what it is. This also matches the boundary
#' discipline of `.call_with_validation()`, which likewise transcodes before
#' dispatching.
#'
#' `NA_character_` is well-formed as far as `validUTF8()` is concerned, so it
#' reaches `grepl()` and yields `FALSE`, unchanged from previous releases.
#' @param x Character vector to test
#' @param pattern Regular expression passed to `grepl()`
#' @param ... Further arguments passed to `grepl()`, e.g. `perl` or
#'   `ignore.case`
#' @keywords internal
#' @noRd
.detect_valid_utf8 <- function(x, pattern, ...) {
  x <- .as_utf8(x)
  out <- logical(length(x))
  ok <- validUTF8(x)
  out[ok] <- grepl(pattern, x[ok], ...)
  out
}

#' Convert input to UTF-8 at the boundary to C++
#'
#' `enc2utf8()`, except for bytes that are no text. `enc2utf8()` rewrites those,
#' so the answer was for another host.
#'
#' Unmarked bytes may be no text in the session's charset. In a C session on
#' Unix, `"\u00fc"` is unmarked UTF-8 and became the escape text `<c3><bc>`, so
#' every non-ASCII host came back `NA` (PUNY-slkxnbzu); on Windows each byte
#' lost its top bit, and one valid host became another (#26). Such an element
#' keeps its bytes, marked UTF-8 when they are valid UTF-8, and left as they are
#' when not, so `validUTF8()` and the C++ side reject them. Text marked Latin-1
#' with a byte that stands for no character is rejected too (#30).
#'
#' A UTF-8 session needs only the `validUTF8()` test, which is the fast one.
#'
#' The elements are replaced in a plain vector, so a method for `[<-` of a class
#' of the caller's own has no say (#62). The result has that class again.
#' @param x Character vector
#' @keywords internal
#' @noRd
.as_utf8 <- function(x) {
  if (is.object(x)) {
    return(.with_class_of(.as_utf8(unclass(x)), x))
  }
  encoding <- Encoding(x)
  latin1 <- encoding == "latin1"
  if (any(latin1)) {
    x[latin1] <- .latin1_to_utf8(x[latin1])
  }
  suspect <- if (l10n_info()[["UTF-8"]]) {
    !validUTF8(x)
  } else {
    grepl("[^\001-\177]", x, useBytes = TRUE)
  }
  suspect <- suspect & !is.na(x) & encoding == "unknown"
  if (!any(suspect)) {
    return(enc2utf8(x))
  }
  x[!suspect] <- enc2utf8(x[!suspect])
  x[suspect] <- .native_to_utf8(x[suspect])
  x
}

#' Give a vector the class of another one, S4 or not
#' @param text Character vector
#' @param x The vector that `text` was made from with `unclass()`
#' @keywords internal
#' @noRd
.with_class_of <- function(text, x) {
  oldClass(text) <- oldClass(x)
  asS4(text, isS4(x))
}

#' Translate unmarked non-ASCII text from the session's charset
#' @param x Character vector; each element holds a byte above 7f
#' @return `x` in UTF-8. An element that is no text in the session's charset
#'   keeps its bytes, see `.as_utf8()`. In a Latin-1 session R itself reads
#'   unmarked text as it reads marked text, see `.latin1_to_utf8()`.
#' @keywords internal
#' @noRd
.native_to_utf8 <- function(x) {
  if (!.drops_top_bit()) {
    text <- if (l10n_info()[["Latin-1"]]) {
      .latin1_to_utf8(`Encoding<-`(x, "latin1"))
    } else {
      iconv(x, from = "", to = "UTF-8")
    }
    x[!is.na(text)] <- text[!is.na(text)]
  }
  Encoding(x[validUTF8(x)]) <- "UTF-8"
  x
}

#' Translate text marked Latin-1
#'
#' R reads it as Windows-1252, where the byte 9a is an s with caron and no
#' control character, and where five bytes stand for no character. Each
#' system does something else with those: `enc2utf8()` writes the escape text
#' `<81>` where it does not give a control character (#30). Keeping them is not
#' enough either, for c3 81 is an A with acute in UTF-8. So each becomes the
#' byte ff, which is in no UTF-8 text.
#' @param x Character vector, marked Latin-1
#' @return `x` in UTF-8, and ill-formed where it held such a byte
#' @keywords internal
#' @noRd
.latin1_to_utf8 <- function(x) {
  undefined <- rawToChar(as.raw(c(0x5b, 0x81, 0x8d, 0x8f, 0x90, 0x9d, 0x5d)))
  bad <- grepl(undefined, x, useBytes = TRUE)
  x[!bad] <- enc2utf8(x[!bad])
  x[bad] <- gsub(undefined, rawToChar(as.raw(0xff)), x[bad], useBytes = TRUE)
  Encoding(x[bad]) <- "UTF-8"
  x
}

#' Whether R drops the top bit of an unmarked byte above 7f in this session
#'
#' Windows does so in a C session and in one with the US-ASCII code page, 20127,
#' where it also stops `iconv()` on the byte 80. So one byte is tried, not the
#' locale's name: b1 becomes "1" there, and in every other session a non-ASCII
#' character or `NA`. The same helper is in pslr (pslr#27).
#' @keywords internal
#' @noRd
.drops_top_bit <- function() {
  probe <- iconv(rawToChar(as.raw(0xb1)), from = "", to = "UTF-8")
  identical(probe, "1")
}

#' Validate `strict`, whose default is an option the user may have set (#44)
#' @param strict Value to check
#' @keywords internal
#' @noRd
.assert_strict <- function(strict) {
  if (!is.logical(strict) || length(strict) != 1L || is.na(strict)) {
    stop("strict must be TRUE or FALSE. Its default is the option ",
         "`punycoder.strict`.", call. = FALSE)
  }
}

#' Warn if input contains NA values
#' @param x Value to check
#' @keywords internal
#' @noRd
.warn_if_na <- function(x) {
  if (anyNA(x)) {
    warning("NA values detected in input", call. = FALSE)
  }
}

#' Validate inputs and dispatch to C++ function
#' @param x Character input
#' @param strict Logical flag
#' @param cpp_fn C++ function to call
#' @param x_arg Parameter name for error messages
#' @keywords internal
#' @noRd
.call_with_validation <- function(x, strict, cpp_fn, x_arg = "x") {
  .assert_character(x, x_arg)
  .assert_strict(strict)
  .warn_if_na(x)
  cpp_fn(.as_utf8(x), strict)
}

#' Wrap domain validation results with package classes and attributes
#' @keywords internal
#' @noRd
.new_validation_result <- function(result, strict) {
  structure(
    result,
    class = c("punycoder_validation", "list"),
    strict = strict
  )
}

# Internal backend metadata helper used by tests.
# @keywords internal
# @noRd
.backend_info <- function() {
  backend_info_cpp()
}

# Internal backend comparison helper used by tests.
# @keywords internal
# @noRd
.compare_backends <- function(x, mode, strict = TRUE) {
  .assert_character(x, "x")
  .assert_flag(strict, "strict")
  compare_backends_cpp(.as_utf8(x), mode, strict)
}

# The shipped Unicode versions, the version that the tables say they are of (for
# a test), the pinned default and the profile revision that goes with it. The
# public unicode_versions() exposes only the first of those.
#
# Memoized because .resolve_unicode_version() consults it on every
# host_normalize() call, and the answer is fixed at build time, so nothing in a
# session can change it. Measured at ~0.75us per call, which is ~19% of a
# single-host host_normalize(); invisible on a vectorized call and not on a loop
# over scalars. The cache is per session, filled on first use rather than in
# .onLoad(), so it cannot run before the shared object is loaded.
# @keywords internal
# @noRd
.unicode_version_cache <- new.env(parent = emptyenv())

.unicode_version_info <- function() {
  info <- .unicode_version_cache$info
  if (is.null(info)) {
    info <- unicode_versions_cpp()
    .unicode_version_cache$info <- info
  }
  info
}

# Internal probe used by tests: how many times the Punycode encoder has run in
# this session. Monotonic, so compare two readings (PUNY-vfmujwzc).
# @keywords internal
# @noRd
.encode_call_count <- function() {
  encode_call_count_cpp()
}

# Internal hook used by tests: Unicode NFC of each string, without the mapping
# and validation host_normalize() wraps around it (#13).
# @keywords internal
# @noRd
.nfc <- function(x) {
  .assert_character(x)
  nfc_cpp(.as_utf8(x))
}
