#' Test if string is punycode encoded
#'
#' Determines whether a given string or domain name is already encoded
#' in punycode format (starts with xn-- prefix).
#'
#' Only the prefix counts, not what follows it. So `TRUE` doesn't mean that
#' [puny_decode()] can decode the label, and a label with non-ASCII characters
#' after `xn--` gives `TRUE` too.
#'
#' @param x Character vector to test
#' @return A logical vector the same length as \code{x}, where \code{TRUE}
#'   indicates the element contains a punycode-encoded label (xn-- prefix).
#'   Never \code{NA} and never an error: an element that is not well-formed
#'   UTF-8 is reported as \code{FALSE}, matching \code{\link{is_idn}} and
#'   base R's own \code{\link{validUTF8}}. For text in UTF-8, use
#'   \code{validUTF8(x)} to tell "not punycode" apart from "not well-formed
#'   text".
#' @seealso \code{\link{is_idn}} for detecting Unicode domains,
#'   \code{\link{puny_decode}} for decoding punycode domains.
#' @examples
#' is_punycode("xn--example") # TRUE
#' is_punycode("example.com") # FALSE
#' is_punycode(c("xn--caf-dma.com", "regular.com")) # c(TRUE, FALSE)
#' @export
is_punycode <- function(x) {
  .assert_character(x)

  # Deliberately NOT `perl = TRUE`, unlike `is_idn()` below: PCRE adds no
  # matching capability a fixed "xn--" marker needs. The engines used to
  # disagree on ill-formed UTF-8 -- on "xn--a" followed by an encoded UTF-16
  # surrogate (ED A0 80) the default engine matched bytewise and returned TRUE
  # while PCRE warned and returned FALSE -- but `.detect_valid_utf8()` now
  # settles that before either engine runs, so the choice is free.
  .detect_valid_utf8(x, "(^|\\.)xn--", ignore.case = TRUE)
}

#' Test if domain contains internationalized characters
#'
#' Determines whether a domain name contains Unicode characters that
#' would require punycode encoding for ASCII compatibility.
#'
#' @param x Character vector of domain names to test
#' @return A logical vector the same length as \code{x}, where \code{TRUE}
#'   indicates the element contains non-ASCII Unicode characters. Never
#'   \code{NA} and never an error: an element that is not well-formed UTF-8 is
#'   reported as \code{FALSE}, matching \code{\link{is_punycode}} and base R's
#'   own \code{\link{validUTF8}}. For text in UTF-8, use \code{validUTF8(x)}
#'   to tell "not internationalized" apart from "not well-formed text".
#' @seealso \code{\link{is_punycode}} for detecting punycode domains,
#'   \code{\link{puny_encode}} for encoding Unicode domains.
#' @examples
#' is_idn("caf\u00E9.com") # TRUE
#' is_idn("example.com") # FALSE
#' is_idn(c(
#'   "caf\u00E9.com",
#'   "\u043C\u043E\u0441\u043A\u0432\u0430.\u0440\u0444",
#'   "test.com"
#' )) # c(TRUE, TRUE, FALSE)
#' @export
is_idn <- function(x) {
  .assert_character(x)

  # Portable non-ASCII check across regex engines. `.detect_valid_utf8()`
  # keeps ill-formed bytes away from PCRE, so the "invalid UTF-8" warning this
  # call used to emit is now structurally impossible rather than suppressed.
  .detect_valid_utf8(x, "[^\\x00-\\x7F]", perl = TRUE)
}

#' Check the form of domain names
#'
#' Checks each name, in Unicode or in ASCII form, for what a host name needs: no
#' empty label, no ASCII characters but letters, digits and hyphens, no hyphen
#' at the start or end of a label or of what an `xn--` label decodes to,
#' well-formed UTF-8, `xn--` labels that decode, and the DNS length limits.
#'
#' This is **not an IDNA check.** Any non-ASCII character in well-formed UTF-8
#' is accepted. So is a symbol or an emoji: `"\u2603.de"` and its `xn--` form
#' `"xn--n3h.de"` are valid here, although IDNA2008 (RFC 5892) disallows U+2603.
#' A zero-width space or a fullwidth slash is valid here, and an ideographic
#' full stop (U+3002) doesn't end a label. Use `!is.na(host_normalize(x))` for
#' the check of UTS #46. Neither of the two looks for letters that look alike.
#'
#' Two hyphens in the third and fourth position of a label aren't checked,
#' though RFC 5891, section 4.2.3.1, forbids them in the Unicode form:
#' `"ab--c"` is valid here, and so is an `xn--` label that decodes to such a
#' label.
#' [host_normalize()] gives `NA` for both by default.
#'
#' Input that looks like a URL (\code{"https://example.com/"},
#' \code{"user@example.com"}, \code{"example.com:80"}) is invalid whatever
#' \code{strict} is, with the error code \code{"looks_like_url"}, as
#' \code{\link{puny_encode}} refuses it too. Extract the host first, for example
#' with \code{rurl::get_host()}. Any \code{/}, \code{?}, \code{#}, \code{@}
#' or \code{:} counts, so an IPv6 address is reported this way too.
#'
#' @param x Character vector of domain names to validate
#' @param strict Logical. `TRUE`, the default, applies every rule above. The DNS
#'   length limits are 63 octets per label and 253 per name without the root
#'   dot, on the encoded (`xn--`) form. `FALSE` drops them and the rules on
#'   ASCII characters and hyphens; a label may then have 1024 octets as given,
#'   and [puny_encode()] can still refuse a valid name whose `xn--` form is
#'   longer than that. The option `punycoder.strict` changes the default.
#' @return An object of class \code{"punycoder_validation"} (a named list)
#'   with components:
#'   \describe{
#'     \item{domains}{Character vector of the input domain names.}
#'     \item{valid}{Logical vector indicating whether each domain is valid.}
#'     \item{errors}{List of character vectors, each containing error messages
#'       for the corresponding domain (empty for valid domains).}
#'     \item{error_codes}{List of character vectors, each containing stable
#'       machine-readable error codes for the corresponding domain (empty for
#'       valid domains). Missing input uses \code{"domain_na"}.}
#'   }
#' @seealso \code{\link{puny_encode}} for encoding validated domains.
#' @examples
#' validate_domain("example.com")
#' validate_domain("caf\u00E9.example.com")
#' long_label <- paste(rep("x", 250), collapse = "")
#' validate_domain(c("valid.com", "invalid..com", long_label))
#' @export
validate_domain <- function(x, strict = getOption("punycoder.strict", TRUE)) {
  .assert_character(x)
  .assert_strict(strict)

  text <- .as_utf8(x)
  result <- validate_domain_cpp(text, strict)
  # Name what the caller gave, not the byte that stands for a refused one.
  ill_formed <- !validUTF8(text)
  result$domains[ill_formed] <- x[ill_formed]
  .new_validation_result(result, strict)
}
