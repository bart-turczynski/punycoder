#' Encode Unicode domain labels to ASCII Punycode (low-level)
#'
#' Converts Unicode domain names to their ASCII Punycode (`xn--`)
#' representation: the raw RFC 3492 Bootstring transform wrapped in the RFC
#' 5890/5891 A-label framing, plus letter-digit-hyphen and leading/trailing
#' hyphen checks per label. DNS host length limits are intentionally not
#' applied by this raw codec; use [validate_domain()] or [host_normalize()]
#' when you need DNS host validation. A label longer than 1024 octets, as given
#' or once encoded, is still rejected: 1024 is the longest label
#' [puny_decode()] accepts.
#'
#' An ASCII label comes back as given, capitals included, also one that is an
#' `xn--` label already: `"XN--P1AI"` stays `"XN--P1AI"`.
#'
#' To convert only names that keep every rule, use
#' `x[validate_domain(x, strict = TRUE)$valid]`.
#'
#' With `strict = TRUE` every result decodes again. With `strict = FALSE` it
#' does too, except where the input holds ASCII other than letters, digits,
#' hyphens, underscores and dots: [puny_decode()] gives `NA` for an encoded
#' label with, say, a space or a parenthesis. Input that holds a `/`, `?`, `#`,
#' `@` or `:` is refused, strict or not, because it looks like a URL.
#'
#' This is a **low-level ASCII-Compatible Encoding helper, not an IDNA
#' normalization API.** It does *not* apply Unicode NFC, UTS #46 mapping,
#' case folding, or Bidi/Joiner validation. To map a host name to its
#' canonical comparison form under a UTS #46 profile (the IDNA surface of this
#' package), use [host_normalize()].
#'
#' @param x Character vector of Unicode domain names to encode
#' @section What `strict = FALSE` lets through:
#' `strict = FALSE` does more than give `NA` where `strict = TRUE` stops with an
#' error. It also drops two rules: ASCII characters must be letters, digits or
#' hyphens, and a label must not start or end with a hyphen, nor decode to one
#' that does.
#'
#' So `"-x.test"`, `"a b.test"` and a name with a line break come back
#' unchanged. An empty label, ill-formed UTF-8, an `xn--` label that doesn't
#' decode, a label over 1024 octets and text that looks like a URL still give
#' `NA`.
#'
#' @param strict Logical. `TRUE`, the default, stops at the first name that
#'   breaks a rule, with an error that gives its position if `x` has several
#'   elements. `FALSE` gives `NA` for a name that can't be converted, and
#'   applies fewer rules: see below. The option `punycoder.strict` changes the
#'   default. Neither value applies the DNS length limits.
#' @return A character vector the same length as \code{x}, with each element
#'   containing the ASCII punycode-encoded domain name, and with its names. An
#'   element that is \code{NA} stays \code{NA}, and the call gives a warning.
#'   With \code{strict = FALSE}, a name that can't be encoded gives \code{NA}
#'   too, without a warning.
#' @seealso \code{\link{puny_decode}} for the reverse operation,
#'   \code{\link{host_normalize}} for IDNA/UTS-46 host normalization.
#' @examples
#' # Basic encoding
#' puny_encode("caf\u00E9.com")
#' puny_encode("\u043C\u043E\u0441\u043A\u0432\u0430.\u0440\u0444")
#'
#' # Vectorized encoding
#' domains <- c(
#'   "caf\u00E9.com",
#'   "\u043C\u043E\u0441\u043A\u0432\u0430.\u0440\u0444",
#'   "\u5317\u4EAC.\u4E2D\u56FD"
#' )
#' puny_encode(domains)
#' @export
puny_encode <- function(x, strict = getOption("punycoder.strict", TRUE)) {
  .call_with_validation(x, strict, puny_encode_cpp)
}

#' Decode ASCII Punycode to Unicode domain labels (low-level)
#'
#' Converts ASCII Punycode (`xn--`) domain names back to their Unicode
#' representation. This is the inverse of [puny_encode()] and is the raw RFC
#' 3492 transform with A-label framing checks. DNS host length limits are
#' intentionally not applied by this raw codec; use [validate_domain()] or
#' [host_normalize()] when you need DNS host validation. A label longer than
#' 1024 octets is still rejected, and so is input that holds a `/`, `?`, `#`,
#' `@` or `:`, strict or not, because it looks like a URL.
#'
#' An `xn--` label may be in capitals: `"XN--P1AI"` decodes to the same as
#' `"xn--p1ai"`. ASCII characters of the decoded label keep their case. A label
#' that is not an `xn--` label comes back as given.
#'
#' The result is for display. It can hold any non-ASCII character, a fullwidth
#' slash or a line separator, say, also where [validate_domain()] calls the name
#' valid. With `strict = TRUE` and labels of at most 63 octets, as in DNS,
#' [puny_encode()] turns the result back into the same name, capitals aside.
#'
#' Don't compare names by the result. With `strict = FALSE`, `"xn--abc-"` gives
#' `"abc"`, which is also what the different name `"abc"` gives. Compare the
#' results of [host_normalize()] instead.
#'
#' Like [puny_encode()], this is a **low-level ASCII-Compatible Encoding
#' helper, not an IDNA normalization API**: it does not apply UTS #46 mapping
#' or NFC. For IDNA/UTS-46 host normalization, see [host_normalize()].
#'
#' @param x Character vector of ASCII punycode domains to decode
#' @inheritParams puny_encode
#' @inheritSection puny_encode What `strict = FALSE` lets through
#' @return A character vector the same length as \code{x}, with each element
#'   containing the Unicode-decoded domain name, and with its names. An element
#'   that is \code{NA} stays \code{NA}, and the call gives a warning. With
#'   \code{strict = FALSE}, a name that can't be decoded gives \code{NA} too,
#'   without a warning.
#' @seealso \code{\link{puny_encode}} for the reverse operation,
#'   \code{\link{host_normalize}} for IDNA/UTS-46 host normalization.
#' @examples
#' # Basic decoding
#' puny_decode("xn--caf-dma.com")
#' puny_decode("xn--80adxhks.xn--p1ai")
#'
#' # Vectorized decoding
#' ascii_domains <- c("xn--caf-dma.com", "xn--80adxhks.xn--p1ai")
#' puny_decode(ascii_domains)
#' @export
puny_decode <- function(x, strict = getOption("punycoder.strict", TRUE)) {
  .call_with_validation(x, strict, puny_decode_cpp)
}
