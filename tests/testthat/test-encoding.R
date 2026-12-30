test_that("puny_encode handles ASCII domains", {
  # ASCII domains should pass through unchanged
  expect_identical(puny_encode("example.com"), "example.com")
  expect_identical(puny_encode("test.org"), "test.org")
  expect_identical(
    puny_encode("subdomain.example.net"), "subdomain.example.net"
  )
})

test_that("puny_encode encodes common Unicode domains", {
  expect_identical(puny_encode("café.com"), "xn--caf-dma.com")
  expect_identical(puny_encode("москва.рф"), "xn--80adxhks.xn--p1ai")
})

test_that("puny_encode handles NA values", {
  expect_warning(result <- puny_encode(c("test.com", NA, "example.org")))
  expect_identical(result[1], "test.com")
  expect_true(is.na(result[2]))
  expect_identical(result[3], "example.org")
})

test_that("puny_encode validates input types", {
  expect_rejects_non_character(puny_encode)
})

test_that("puny_decode handles ASCII domains", {
  # Non-punycode domains should pass through unchanged
  expect_identical(puny_decode("example.com"), "example.com")
  expect_identical(puny_decode("test.org"), "test.org")
})

test_that("puny_decode handles punycode domains", {
  expect_identical(puny_decode("xn--caf-dma.com"), "café.com")
  expect_identical(puny_decode("xn--80adxhks.xn--p1ai"), "москва.рф")
})

test_that("puny_decode validates input types", {
  expect_rejects_non_character(puny_decode)
})

test_that("encoding and decoding are symmetric for ASCII", {
  ascii_domains <- c("example.com", "test.org", "subdomain.example.net")

  for (domain in ascii_domains) {
    encoded <- puny_encode(domain)
    decoded <- puny_decode(encoded)
    expect_identical(decoded, domain)
  }
})

test_that("encoding and decoding are symmetric for Unicode domains", {
  unicode_domains <- c("café.com", "москва.рф")

  for (domain in unicode_domains) {
    encoded <- puny_encode(domain)
    decoded <- puny_decode(encoded)
    expect_identical(decoded, domain)
  }
})

test_that("strict parameter works", {
  # These should not throw errors regardless of strict setting
  expect_no_error(puny_encode("example.com", strict = TRUE))
  expect_no_error(puny_encode("example.com", strict = FALSE))
  expect_no_error(puny_decode("example.com", strict = TRUE))
  expect_no_error(puny_decode("example.com", strict = FALSE))

  # Non-strict mode should return NA for invalid input elements
  expect_strict_contract(puny_encode, "invalid..domain")
})

test_that("puny domain helpers reject full URLs", {
  unicode_url <- "https://παράδειγμα.ελ"
  ascii_url <- "https://xn--hxajbheg2az3al.xn--qxam"

  # The URL guard emits a dedicated, actionable message pointing at the
  # upstack host extractor rather than the generic label-character error.
  url_guard <- 'looks like a URL.*rurl::get_host\\("https://example.com:80"\\)'

  expect_strict_contract(puny_encode, unicode_url, url_guard)
  expect_strict_contract(puny_decode, unicode_url, url_guard)
  expect_strict_contract(puny_decode, ascii_url, url_guard)
})

test_that("multi-label IDN round-trips cleanly", {
  # urltools 1.7.3.1 mis-decodes the second label of this name, bleeding the
  # first label's output across; punycoder must decode each label independently
  # and round-trip exactly. See dev comparison against urltools/punycode.
  unicode <- "ελράδειγμα.ελ"
  ascii <- "xn--hxakfddc2amo8b.xn--qxam"

  expect_identical(puny_encode(unicode), ascii)
  expect_identical(puny_decode(ascii), unicode)
  expect_identical(puny_decode(puny_encode(unicode)), unicode)
})

test_that("encoding an already-encoded A-label is idempotent", {
  # urltools 1.7.3.1 re-encodes xn-- input into "xn--xn--..." garbage; the raw
  # A-label codec must treat a valid xn-- label as a fixed point.
  ascii <- "xn--hxakfddc2amo8b.xn--qxam"

  expect_identical(puny_encode(ascii), ascii)
  expect_identical(puny_encode(ascii, strict = FALSE), ascii)
})

test_that("vectorized operations work", {
  domains <- c("example.com", "café.com", "москва.рф")

  encoded <- puny_encode(domains)
  expect_length(encoded, 3)
  expect_type(encoded, "character")
  expect_identical(encoded[2], "xn--caf-dma.com")

  decoded <- puny_decode(encoded)
  expect_length(decoded, 3)
  expect_type(decoded, "character")
  expect_identical(decoded, domains)
})

test_that("mixed ASCII, Unicode, xn labels keep strict decode behavior", {
  inputs <- c("example.com", "xn--caf-dma.com", "bücher.de")

  expect_identical(
    puny_decode(inputs, strict = TRUE),
    c("example.com", "café.com", "bücher.de")
  )
  expect_identical(
    puny_encode(inputs, strict = TRUE),
    c("example.com", "xn--caf-dma.com", "xn--bcher-kva.de")
  )
})

test_that("strict and non-strict paths handle malformed punycode differently", {
  expect_strict_contract(puny_decode, "xn--", "Error decoding domain")
  expect_strict_contract(puny_decode, "xn--z", "Error decoding domain")

  expect_strict_contract(puny_encode, "", "Error encoding domain")
})

test_that("strict defaults follow global punycoder.strict option", {
  old <- options(punycoder.strict = FALSE)
  on.exit(options(old), add = TRUE)

  expect_true(is.na(puny_encode("invalid..domain")))

  options(punycoder.strict = TRUE)
  expect_error(puny_encode("invalid..domain"), "Error encoding domain")
})

test_that("punycode handles uppercase and trailing dots", {
  # Capitals are no difference in an A-label (RFC 5891 section 3.1, #33): IANA's
  # list of top-level domains is in capitals. The ASCII characters of the label
  # keep the case they came in, as those of any other label do.
  expect_identical(
    puny_decode(c("XN--caf-dma.com", "XN--CAF-DMA.COM", "xn--caf-dMA.com")),
    c("caf\u00E9.com", "CAF\u00E9.COM", "caf\u00E9.com")
  )
  expect_identical(
    puny_decode(c("XN--P1AI", "Xn--P1aI")), rep("\u0440\u0444", 2L)
  )
  # Given as an A-label already, so it comes back as given, like EXAMPLE.COM.
  expect_identical(
    puny_encode(c("XN--P1AI", "EXAMPLE.COM")), c("XN--P1AI", "EXAMPLE.COM")
  )
  expect_identical(host_normalize("XN--P1AI"), "xn--p1ai")

  expect_identical(puny_encode("caf\u00E9.com."), "xn--caf-dma.com.")
  expect_identical(puny_decode("xn--caf-dma.com."), "caf\u00E9.com.")

  expect_warning(decoded <- puny_decode(c("xn--caf-dma.com", NA_character_)))
  expect_identical(decoded[[1]], "café.com")
  expect_true(is.na(decoded[[2]]))
})

test_that("punycode decode reports invalid payload characters", {
  expect_strict_contract(puny_decode, "xn--ab*", "hyphens")
})

test_that("strict decode enforces canonical A-label round-trip", {
  # Canonical A-labels decode unchanged in strict mode.
  expect_identical(puny_decode("xn--caf-dma.com", strict = TRUE), "café.com")
  expect_identical(
    puny_decode("xn--80adxhks.xn--p1ai", strict = TRUE), "москва.рф"
  )

  # "xn--a-" has a delimiter and no digits, so it stands for "a", which has no
  # A-label. Every label of this kind ends in a hyphen, and is refused for that.
  for (x in c("xn--a-.com", "XN--A-.COM")) {
    expect_error(puny_decode(x, strict = TRUE), "Error decoding domain")
    expect_error(puny_encode(x, strict = TRUE), "Error encoding domain")
    expect_false(validate_domain(x)$valid)
  }

  # Non-strict mode keeps the lenient best-effort decode.
  expect_identical(puny_decode("xn--a-.com", strict = FALSE), "a.com")
})

test_that("a strict verdict is the same for both spellings of a label", {
  # Every label of up to three of these characters. A label may not start or end
  # with a hyphen in either form (RFC 5891 section 4.2.3.1, #34): "xn----bga" is
  # "-" and U+00E9.
  chars <- c("a", "-", "\u00E9", "\u4E2D")
  labels <- unlist(lapply(1:3, function(n) {
    do.call(paste0, expand.grid(rep(list(chars), n), stringsAsFactors = FALSE))
  }))
  unicode <- labels[is_idn(labels)]
  encoded <- puny_encode(unicode, strict = FALSE)
  expect_identical(puny_decode(encoded, strict = FALSE), unicode)

  good <- !grepl("^-|-$", unicode)
  expect_identical(sum(good), 44L)
  expect_identical(validate_domain(unicode)$valid, good)
  expect_identical(validate_domain(encoded)$valid, good)
  expect_identical(
    unlist(validate_domain(encoded)$error_codes),
    rep("domain_label_hyphen", sum(!good))
  )
  # What strict decoding gives, strict encoding takes back. (Not from a label
  # that decodes to more than 1024 bytes of UTF-8, which no DNS name has.)
  expect_identical(puny_encode(puny_decode(encoded[good])), encoded[good])
  for (x in encoded[!good]) {
    expect_error(puny_decode(x), "start or end with hyphen")
    expect_error(puny_encode(x), "start or end with hyphen")
  }
  # host_normalize() always had one answer, with and without its hyphen rule.
  expect_identical(is.na(host_normalize(encoded)), !good)
  expect_identical(
    host_normalize(encoded, check_hyphens = FALSE),
    host_normalize(unicode, check_hyphens = FALSE)
  )
})

test_that("empty string edge cases", {
  expect_strict_contract(puny_encode, "", "Error encoding domain")
  expect_strict_contract(puny_decode, "", "Error decoding domain")
})

test_that("mixed valid/invalid/NA in same vector", {
  expect_warning(
    result <- puny_encode(
      c("example.com", "invalid..com", NA, "caf\u00E9.com"),
      strict = FALSE
    )
  )
  expect_identical(result[1], "example.com")
  expect_true(is.na(result[2]))
  expect_true(is.na(result[3]))
  expect_identical(result[4], "xn--caf-dma.com")
})
