test_that("is_punycode correctly identifies punycode domains", {
  # Should identify punycode domains
  expect_true(is_punycode("xn--example"))
  expect_true(is_punycode("xn--caf-dma.com"))
  expect_true(is_punycode("subdomain.xn--example.com"))

  # Should not identify regular domains as punycode
  expect_false(is_punycode("example.com"))
  expect_false(is_punycode("test.org"))
  expect_false(is_punycode("subdomain.example.net"))
})

test_that("is_punycode handles vectorized input", {
  domains <- c("xn--example", "regular.com", "xn--test", "normal.org")
  result <- is_punycode(domains)

  expect_length(result, 4)
  expect_identical(result, c(TRUE, FALSE, TRUE, FALSE))
})

test_that("is_punycode validates input", {
  expect_rejects_non_character(is_punycode)
})

test_that("is_idn correctly identifies internationalized domains", {
  # ASCII domains should not be considered IDN
  expect_false(is_idn("example.com"))
  expect_false(is_idn("test.org"))
  expect_false(is_idn("subdomain.example.net"))

  expect_true(is_idn("café.com"))
  expect_true(is_idn("москва.рф"))
})

test_that("is_idn handles vectorized input", {
  domains <- c("example.com", "test.org", "another.net")
  result <- is_idn(domains)

  expect_length(result, 3)
  expect_type(result, "logical")
})

test_that("is_idn validates input", {
  expect_rejects_non_character(is_idn)
})

test_that("validate_domain returns proper structure", {
  result <- validate_domain("example.com")

  expect_type(result, "list")
  expect_s3_class(result, "punycoder_validation")
  expect_named(result, c("domains", "valid", "errors", "error_codes"))
})

test_that("validate_domain handles valid domains", {
  valid_domains <- c("example.com", "test.org", "subdomain.example.net")
  result <- validate_domain(valid_domains)

  expect_length(result$domains, 3)
  expect_length(result$valid, 3)
  expect_length(result$errors, 3)

  # All should be valid for basic ASCII domains
  expect_true(all(result$valid))
})

test_that("validate_domain handles invalid domains", {
  result <- validate_domain(NA_character_)

  expect_false(result$valid[1])
  expect_length(result$errors[[1]], 1)
  expect_identical(result$errors[[1]][1], "Domain is NA")
  expect_identical(result$error_codes[[1]], "domain_na")

  invalid <- validate_domain("invalid..domain")
  expect_false(invalid$valid[1])
  expect_true(any(
    grepl("empty label", invalid$errors[[1]], fixed = TRUE)
  ))
  expect_identical(invalid$error_codes[[1]], "domain_empty_label")
})

test_that("validate_domain exposes machine-readable error codes", {
  result <- validate_domain(c(
    "example.com",
    "-bad.com",
    "bad_label.com",
    "xn--z.com"
  ))

  expect_true(result$valid[1])
  expect_identical(result$errors[[1]], character())
  expect_identical(result$error_codes[[1]], character())

  expect_identical(result$error_codes[[2]], "domain_label_hyphen")
  expect_identical(result$error_codes[[3]], "ascii_domain_characters")
  expect_identical(result$error_codes[[4]], "truncated_punycode_input")
  expect_true(all(lengths(result$errors[-1]) == 1L))
})

test_that("validate_domain strict parameter works", {
  expect_no_error(validate_domain("example.com", strict = TRUE))
  expect_no_error(validate_domain("example.com", strict = FALSE))
})

test_that("validate_domain validates input", {
  expect_rejects_non_character(validate_domain)
})

test_that("print method for validation results works", {
  result <- validate_domain(c("example.com", NA_character_))

  # Capture output to verify it contains expected elements. The assignment also
  # verifies that printing does not error.
  output <- capture.output(returned <- print(result))
  expect_identical(returned, result)
  expect_true(any(grepl(
    "Punycoder Domain Validation Results", output, fixed = TRUE
  )))
  expect_true(any(grepl("example.com", output, fixed = TRUE)))
  expect_true(any(grepl("Domain is NA", output, fixed = TRUE)))
  expect_true(any(grepl("Valid:  TRUE", output, fixed = TRUE)))
  expect_true(any(grepl("Valid:  FALSE", output, fixed = TRUE)))
})

test_that("print method shows a count header and error codes", {
  result <- validate_domain(c("example.com", "-bad.com"))
  output <- capture.output(print(result))

  expect_true(any(grepl(
    "2 domains: 1 valid, 1 invalid (strict = TRUE)", output, fixed = TRUE
  )))
  expect_true(any(grepl("[domain_label_hyphen]", output, fixed = TRUE)))
})

test_that("count headers use the singular noun at exactly one domain", {
  one <- validate_domain("example.com")
  two <- validate_domain(c("example.com", "test.org"))

  expect_true(any(grepl(
    "1 domain: 1 valid, 0 invalid (strict = TRUE)",
    capture.output(print(one)),
    fixed = TRUE
  )))
  expect_true(any(grepl(
    "1 domain: 1 valid, 0 invalid",
    capture.output(print(summary(one))),
    fixed = TRUE
  )))

  expect_true(any(grepl(
    "2 domains: 2 valid, 0 invalid (strict = TRUE)",
    capture.output(print(two)),
    fixed = TRUE
  )))
  expect_true(any(grepl(
    "2 domains: 2 valid, 0 invalid",
    capture.output(print(summary(two))),
    fixed = TRUE
  )))
})

test_that("print method truncates above 10 elements", {
  domains <- sprintf("example%d.com", seq_len(12))
  output <- capture.output(print(validate_domain(domains)))

  expect_true(any(grepl(
    "... and 2 more. Use summary() for counts by error code.",
    output,
    fixed = TRUE
  )))
  expect_true(any(grepl("Domain: example10.com", output, fixed = TRUE)))
  expect_false(any(grepl("Domain: example11.com", output, fixed = TRUE)))
})

test_that("print method does not truncate at exactly 10 elements", {
  domains <- sprintf("example%d.com", seq_len(10))
  output <- capture.output(print(validate_domain(domains)))

  expect_false(any(grepl("more. Use summary()", output, fixed = TRUE)))
  expect_true(any(grepl(
    "10 domains: 10 valid, 0 invalid", output, fixed = TRUE
  )))
  expect_true(any(grepl("Domain: example10.com", output, fixed = TRUE)))
})

test_that("print method formats large counts with thousands separators", {
  n <- 1500L
  big <- structure(
    list(
      domains = sprintf("d%d.example", seq_len(n)),
      valid = rep(TRUE, n),
      errors = rep(list(character()), n),
      error_codes = rep(list(character()), n)
    ),
    class = c("punycoder_validation", "list"),
    strict = TRUE
  )
  output <- capture.output(print(big))

  expect_true(any(grepl(
    "1,500 domains: 1,500 valid, 0 invalid", output, fixed = TRUE
  )))
  expect_true(any(grepl("... and 1,490 more.", output, fixed = TRUE)))
})

test_that("print method shows control characters escaped and cuts long names", {
  # Printed as it was, the first name looked like a valid domain of its own, and
  # the second cleared the screen (#43).
  x <- c("a.test\nValid:  TRUE\n\nDomain: b.test", "a\033[2J.test",
         strrep("a", 254), strrep("b", 253), NA)
  output <- capture.output(print(validate_domain(x)))
  expect_identical(
    grep("^Domain", output, value = TRUE),
    paste("Domain:", c(
      "a.test\\nValid:  TRUE\\n\\nDomain: b.test", "a\\033[2J.test",
      paste(strrep("a", 253), "... [cut]"), strrep("b", 253), "<NA>"
    ), "")
  )
  expect_identical(sum(startsWith(output, "Valid:")), 5L)
})

test_that("printing a very long name takes no longer than its start", {
  # The whole name was escaped before the cut: 7 s for this one (#61).
  long <- validate_domain(strrep("\u00fc", 524288))
  expect_lt(cpu_seconds(output <- capture.output(print(long))), 1)
  start <- encodeString(strrep("\u00fc", 254))
  # cat() writes the text in the locale's own way.
  expect_identical(
    grep("^Domain", output, value = TRUE),
    capture.output(cat("Domain:", substr(start, 1L, 253L), "... [cut] \n"))
  )
})

test_that("a long name prints as if all of it had been escaped", {
  whole <- function(x) {
    x <- encodeString(x)
    if (nchar(x) > 253L) paste(substr(x, 1L, 253L), "... [cut]") else x
  }
  # Characters of 1 to 4 bytes, escapes, and bytes that are not UTF-8. The
  # letters in front move the place where the start ends inside a character.
  units <- c("a", "\n", "\u00fc", "\u4e2d", "\U0001f600", "\u200b", "\xfc")
  for (unit in units) {
    for (lead in c("", "a", "ab", "abc")) {
      for (times in c(1, 252, 253, 254, 255, 1016, 1100)) {
        name <- paste0(lead, strrep(unit, times))
        Encoding(name) <- "UTF-8"
        expect_identical(.fmt_domain(name), whole(name))
      }
    }
  }
  # R drops these marks from a part that is ASCII.
  ascii_start <- paste0("\n", strrep("a\\", 508), "\xff")
  for (mark in c("latin1", "bytes")) {
    for (name in c(strrep("\xfc", 1100), ascii_start)) {
      Encoding(name) <- mark
      expect_identical(.fmt_domain(name), whole(name))
    }
  }
  expect_identical(.fmt_domain(NA_character_), "<NA>")
})

test_that("a name with ASCII in overlong UTF-8 prints escaped", {
  # encodeString() returns these two bytes as they are, and nchar() stopped.
  name <- "a\xc1\x94.test"
  Encoding(name) <- "UTF-8"
  output <- capture.output(print(validate_domain(name)))
  # In another locale, the two bytes can be characters.
  shown <- if (l10n_info()[["UTF-8"]]) "a\\xc1\\x94.test" else "a"
  expect_length(grep(paste("Domain:", shown), output, fixed = TRUE), 1L)
})

test_that("counts print without a warning where the decimal mark is a comma", {
  old <- options(OutDec = ",")
  on.exit(options(old))
  result <- validate_domain(c("a.test", "-b.test"))
  expect_no_warning(output <- capture.output(print(result)))
  expect_true("2 domains: 1 valid, 1 invalid (strict = TRUE)" %in% output)
  expect_no_warning(output <- capture.output(print(summary(result))))
  expect_true("2 domains: 1 valid, 1 invalid" %in% output)
})

test_that("a part of a summary prints as a plain data frame", {
  aggregate <- summary(validate_domain(c("a.test", "-b.test", "-c.test",
                                         "c..test")))
  # The first three drop the counts, the others keep those of the whole (#43).
  for (part in list(subset(aggregate, n > 1), aggregate["error_code"],
                    aggregate["n"], aggregate[aggregate$n > 1, ],
                    head(aggregate, 0L), rbind(aggregate, aggregate))) {
    expect_no_warning(output <- capture.output(returned <- print(part)))
    expect_identical(returned, part)
    expect_identical(output, capture.output(print(as.data.frame(part))))
  }
  # The same rows in another order are still the whole.
  output <- capture.output(print(aggregate[2:1, ]))
  expect_true("4 domains: 1 valid, 3 invalid" %in% output)
})

test_that("summaries bound with rbind() are a plain data frame", {
  bad <- summary(validate_domain("-a.test"))
  other <- summary(validate_domain(c("b_.test", "-b.test", "c.test")))
  ok <- summary(validate_domain(c("a.org", "b.org")))
  bare <- function(x) {
    data.frame(error_code = x$error_code, n = x$n, stringsAsFactors = FALSE)
  }
  plain <- bare(list(error_code = "own", n = 5L))

  # A summary without errors has no rows, so base R keeps nothing of it.
  cases <- list(
    list(bad, ok), list(ok, bad), list(ok, ok), list(bad, other),
    list(bad, ok, other), list(bad, plain), list(plain, bad),
    list(ok, plain), list(plain, ok), list(plain, bad, ok),
    list(a = bad, b = other), list(bad, NULL, ok), list(NULL, bad, ok)
  )
  for (case in cases) {
    is_summary <- vapply(case, inherits, NA, "punycoder_validation_summary")
    expected <- case
    expected[is_summary] <- lapply(case[is_summary], bare)
    bound <- do.call(rbind, case)
    expect_identical(bound, do.call(rbind, expected))
    expect_identical(attr(bound, "class"), "data.frame")
  }
  expect_identical(rbind(bad, ok), bare(bad))
  expect_identical(rbind(ok, ok), bare(ok))
  expect_identical(
    rbind(a = bad, b = other, deparse.level = 0, make.row.names = FALSE,
          stringsAsFactors = TRUE),
    rbind(bare(bad), bare(other), make.row.names = FALSE,
          stringsAsFactors = TRUE)
  )

  # The counts of a single one are right.
  for (one in list(bad, ok)) {
    expect_identical(rbind(one), one)
    expect_identical(do.call(rbind, list(one)), one)
  }
})

test_that("summary() aggregates error codes in descending order", {
  result <- validate_domain(c(
    "example.com", "-bad.com", "-worse.com", "bad_label.com"
  ))
  aggregate <- summary(result)

  expect_s3_class(aggregate, "punycoder_validation_summary")
  expect_s3_class(aggregate, "data.frame")
  expect_named(aggregate, c("error_code", "n"))
  expect_type(aggregate$error_code, "character")
  expect_type(aggregate$n, "integer")
  expect_identical(
    aggregate$error_code,
    c("domain_label_hyphen", "ascii_domain_characters")
  )
  expect_identical(aggregate$n, c(2L, 1L))
})

test_that("summary() carries counts as attributes", {
  aggregate <- summary(validate_domain(c("example.com", "-bad.com")))

  expect_identical(attr(aggregate, "n"), 2L)
  expect_identical(attr(aggregate, "n_valid"), 1L)
  expect_identical(attr(aggregate, "n_invalid"), 1L)
  expect_true(attr(aggregate, "strict"))
  expect_false(attr(
    summary(validate_domain("example.com", strict = FALSE)), "strict"
  ))
})

test_that("summary() reports zero rows when every domain is valid", {
  aggregate <- summary(validate_domain(c("example.com", "test.org")))

  expect_identical(nrow(aggregate), 0L)
  expect_named(aggregate, c("error_code", "n"))
  expect_identical(attr(aggregate, "n_invalid"), 0L)

  output <- capture.output(returned <- print(aggregate))
  expect_identical(returned, aggregate)
  expect_true(any(grepl("No errors.", output, fixed = TRUE)))
  expect_false(any(grepl("error_code", output, fixed = TRUE)))
})

test_that("summary() prints an aggregate and stays programmable", {
  aggregate <- summary(validate_domain(c(
    "example.com", "-bad.com", "-worse.com"
  )))
  output <- capture.output(returned <- print(aggregate))

  expect_identical(returned, aggregate)
  expect_true(any(grepl(
    "Punycoder validation summary (strict = TRUE)", output, fixed = TRUE
  )))
  expect_true(any(grepl(
    "3 domains: 1 valid, 2 invalid", output, fixed = TRUE
  )))
  expect_true(any(grepl("error_code", output, fixed = TRUE)))

  # The aggregate is data, not just console output.
  expect_identical(aggregate$error_code[1], "domain_label_hyphen")
  expect_identical(attr(aggregate, "n_invalid"), 2L)
})

test_that("validate_domain exposes lower-level domain error messages", {
  long_unicode_label <- strrep("é", 70)
  label_over_internal_cap <- strrep("a", 1025)

  result <- validate_domain(c(
    "",
    "a..b",
    "-bad.com",
    "bad_label.com",
    long_unicode_label,
    label_over_internal_cap,
    "xn--z"
  ))

  expect_identical(result$error_codes[[1]], "domain_empty")
  expect_match(result$errors[[1]], "cannot be empty")

  expect_identical(result$error_codes[[2]], "domain_empty_label")
  expect_match(result$errors[[2]], "empty label")

  expect_identical(result$error_codes[[3]], "domain_label_hyphen")
  expect_match(result$errors[[3]], "start or end with hyphen")

  expect_identical(result$error_codes[[4]], "ascii_domain_characters")
  expect_match(result$errors[[4]], "letters, numbers and hyphens")

  expect_identical(result$error_codes[[5]], "encoded_label_too_long")
  expect_match(result$errors[[5]], "exceeds 63 characters")

  expect_identical(result$error_codes[[6]], "domain_too_long")
  expect_match(result$errors[[6]], "max 253 characters in xn-- form")

  expect_identical(result$error_codes[[7]], "truncated_punycode_input")
  expect_match(result$errors[[7]], "Truncated punycode input")
})

test_that("strict domain validation catches length and character constraints", {
  long_label <- strrep("a", 64)
  overlong_domain <- paste0(long_label, ".com")
  expect_identical(puny_encode(overlong_domain, strict = TRUE), overlong_domain)
  expect_false(validate_domain(overlong_domain, strict = TRUE)$valid)

  huge_domain <- paste0(strrep("a", 254), ".com")
  expect_identical(puny_encode(huge_domain, strict = TRUE), huge_domain)
  expect_false(validate_domain(huge_domain, strict = TRUE)$valid)

  expect_error(puny_encode("bad_label.com", strict = TRUE), "hyphens")
  expect_false(is.na(puny_encode("bad_label.com", strict = FALSE)))
  expect_error(puny_encode(".", strict = TRUE), "cannot be empty")
})

test_that("validate_domain surfaces backend-invariant codec error codes", {
  # validate_domain() runs the full validation pipeline and reports the stable
  # ErrorCode name per element. These inputs fail in code paths that both label
  # backends share (UTF-8 decoding in the encoder, and the domain-layer length
  # cap), so the exact code is identical whether or not libidn2 is present.
  code <- function(x, strict = TRUE) {
    validate_domain(x, strict = strict)$error_codes[[1]]
  }

  # Ill-formed UTF-8 in a would-be U-label: both backends validate UTF-8 via the
  # same utf8_to_codepoints() before handing off to the codec.
  expect_identical(code(raw_utf8(0xFF)), "invalid_utf8_sequence")
  expect_identical(code(raw_utf8(0xC3)), "truncated_utf8_sequence")
  expect_identical(code(raw_utf8(0xC3, 0x61)), "invalid_utf8_continuation")
  expect_identical(code(raw_utf8(0xC0, 0x80)), "overlong_utf8_sequence")

  # Internal label-length DoS cap is a domain-layer guard, backend-independent
  # (strict = FALSE skips the DNS-length guard that would otherwise mask it).
  expect_identical(
    code(strrep("a", 2000), strict = FALSE), "label_length_limit"
  )
})

test_that("validate_domain reports a decode error for malformed A-labels", {
  # Malformed xn-- labels are rejected by both backends, but the *specific*
  # ErrorCode is deliberately not part of the cross-backend contract: libidn2
  # and the in-tree fallback word rejections differently (see test-backends.R).
  # Assert the decision (rejected, with a code from the punycode-decode family)
  # rather than a single value that would differ on libidn2-less platforms.
  decode_error_codes <- c(
    "invalid_punycode_label", "invalid_punycode_digit", "punycode_overflow",
    "decoded_code_point_out_of_range", "invalid_utf8_code_point",
    "truncated_punycode_input"
  )
  check_rejected <- function(x, strict = TRUE) {
    res <- validate_domain(x, strict = strict)
    expect_false(res$valid[[1]])
    expect_length(res$error_codes[[1]], 1L)
    expect_true(res$error_codes[[1]] %in% decode_error_codes)
  }

  check_rejected(paste0("xn--", strrep("z", 40)))        # out-of-range decode
  check_rejected("xn--a*b", strict = FALSE)              # invalid digit
  check_rejected(paste0("xn--", strrep("9", 20)), strict = FALSE) # overflow
  check_rejected(paste0("xn--", strrep("z", 30)), strict = FALSE) # out of range
})

test_that("the characters of a non-ASCII label are not checked", {
  # validate_domain() is no IDNA check, and its help says so (#36). Zero-width
  # space, right-to-left override, fullwidth slash, U+FFFD, a leading accent,
  # private use, a prefix before a non-ASCII letter, an ideographic full stop.
  x <- c("\u200b.test", "a\u202eb.test", "a\uff0fb.test", "\ufffd.test",
         "\u0301a.test", "\ue000.test", "xn--\u00fc", "\u4f8b\u3002test")
  expect_identical(validate_domain(x)$valid, rep(TRUE, 8L))
  expect_identical(host_normalize(x), c(rep(NA, 7L), "xn--fsq.test"))
})

test_that("a symbol is valid in Unicode", {
  # RFC 5892 disallows U+2603; the help says that it is accepted here (#50).
  expect_true(validate_domain("\u2603.de", strict = TRUE)$valid)
})

test_that("a symbol is valid in its xn-- form", {
  expect_true(validate_domain("xn--n3h.de", strict = TRUE)$valid)
  expect_identical(puny_encode("\u2603.de"), "xn--n3h.de")
})

test_that("an A-label in capitals is as valid as in lowercase", {
  # RFC 5891 section 3.1: A-labels are compared as case-insensitive ASCII (#33).
  x <- c("xn--p1ai", "XN--P1AI", "Xn--p1AI", "XN--BCHER-KVA.EXAMPLE")
  expect_identical(validate_domain(x)$valid, rep(TRUE, 4L))
  expect_identical(validate_domain(x, strict = FALSE)$valid, rep(TRUE, 4L))
})

test_that("domain at 253-char boundary", {
  # 63 + 1 + 63 + 1 + 63 + 1 + 59 = 251; add 2 more to hit 253
  domain_253 <- paste0(
    strrep("a", 63), ".",
    strrep("b", 63), ".",
    strrep("c", 63), ".",
    strrep("d", 61)
  )
  stopifnot(nchar(domain_253) == 253)
  expect_no_error(puny_encode(domain_253, strict = TRUE))

  domain_254 <- paste0(
    strrep("a", 63), ".",
    strrep("b", 63), ".",
    strrep("c", 63), ".",
    strrep("d", 62)
  )
  stopifnot(nchar(domain_254) == 254)
  expect_identical(puny_encode(domain_254, strict = TRUE), domain_254)
  expect_false(validate_domain(domain_254, strict = TRUE)$valid)
})

# DNS counts 63 octets per label and 253 per name on the xn-- form (RFC 1035
# section 2.3.4, RFC 5891 section 4.2.4), not on the text as typed (#15).
test_that("strict validation counts a label with its xn-- prefix", {
  labels <- paste0("é", strrep("a", 50:62))
  octets <- nchar(puny_encode(labels))
  expect_identical(range(octets), c(58L, 70L)) # both sides of 63

  result <- validate_domain(paste0(labels, ".com"))
  expect_identical(result$valid, octets <= 63L)
  expect_identical(
    unique(unlist(result$error_codes)), "encoded_label_too_long"
  )
  # One digit a character is the least a label can encode to: 59 and the prefix
  # are 63.
  shortest <- validate_domain(strrep("\u0080", 59:60))
  expect_identical(shortest$valid, c(TRUE, FALSE))
  # The same label given as an A-label gets the same verdict.
  encoded <- validate_domain(paste0(puny_encode(labels), ".com"))
  expect_identical(encoded$valid, result$valid)
  expect_identical(
    !is.na(host_normalize(paste0(labels, ".com"))), result$valid
  )
})

test_that("strict validation counts a name in its xn-- form", {
  # "é" is xn--9ca: 7 octets in DNS, 2 as typed. The last label brings the
  # encoded name to 252, 253 and 254 octets, and the typed one to 5 fewer.
  start <- paste(c("é", strrep(c("a", "b", "c"), 63)), collapse = ".")
  names <- paste(start, strrep("d", 52:54), sep = ".")
  expect_identical(nchar(puny_encode(names)), 252:254)
  result <- validate_domain(names)
  expect_identical(result$valid, c(TRUE, TRUE, FALSE))
  expect_identical(result$error_codes[[3]], "domain_too_long")
  # The root dot is not part of the length.
  expect_identical(validate_domain(paste0(names, "."))$valid, result$valid)
  expect_identical(!is.na(host_normalize(names)), result$valid)

  # An A-label counts as given, next to a label that has to be encoded.
  mixed <- paste(
    paste(c("xn--9ca", strrep(c("a", "b"), 63), "é", strrep("c", 63)),
          collapse = "."),
    strrep("d", 45:46), sep = "."
  )
  expect_identical(nchar(puny_encode(mixed)), 253:254)
  expect_identical(validate_domain(mixed)$valid, c(TRUE, FALSE))

  # Longer than 253 octets as typed, but not in DNS.
  han <- vapply(1:5, function(i) intToUtf8(0x4E00 + 37 * i + 1:20), "")
  han <- paste(han, collapse = ".")
  expect_gt(nchar(han, "bytes"), 253L)
  expect_lte(nchar(puny_encode(han)), 253L)
  expect_true(validate_domain(han)$valid)
})

test_that("a name with more than one fault reports a stable code", {
  code <- function(...) {
    validate_domain(paste(c(...), collapse = "."))$error_codes[[1]]
  }
  # Over 253 characters: too long however it is encoded, so checked first.
  expect_identical(code(rep(strrep("é", 25), 10), "a_b"), "domain_too_long")
  # Over 253 octets, but not 253 characters: the first label at fault.
  expect_identical(
    code(rep(strrep("é", 25), 9), "a_b"), "ascii_domain_characters"
  )
  expect_identical(code(strrep("é", 130)), "encoded_label_too_long")
})

test_that("strict checks name the rule a label breaks", {
  # Planted bugs that no other test caught (#17).
  code <- function(x) validate_domain(x, strict = TRUE)$error_codes[[1]]
  expect_identical(code("ab-.com"), "domain_label_hyphen")
  expect_identical(code("www.ab-"), "domain_label_hyphen")
  expect_error(puny_encode("ab-.com", strict = TRUE), "end with hyphen")
  # The hyphen rule is checked before the characters.
  expect_identical(code("-a_b.com"), "domain_label_hyphen")
  # An ASCII label is too long as it stands, not in its encoded form.
  expect_identical(code(strrep("a", 64)), "domain_label_too_long")
})

test_that("an empty last label is an error, the root dot is not", {
  # A planted bug that no other test caught (#17).
  for (strict in c(TRUE, FALSE)) {
    r <- validate_domain(c("example.com.", "example.com..", "a..."), strict)
    expect_identical(r$valid, c(TRUE, FALSE, FALSE), info = strict)
    expect_identical(unlist(r$error_codes), rep("domain_empty_label", 2))
  }
  for (convert in list(puny_encode, puny_decode)) {
    expect_error(convert("example.com..", strict = TRUE), "empty label")
    expect_identical(convert("example.com..", strict = FALSE), NA_character_)
  }
})

test_that("validate_domain() reports a URL in both modes (#19)", {
  urls <- c(
    "https://example.com/", "user@example.com", "example.com:80",
    "//example.com", "example.com?q", "example.com#top", "mailto:example.com"
  )
  for (strict in c(TRUE, FALSE)) {
    r <- validate_domain(urls, strict = strict)
    expect_false(any(r$valid), info = strict)
    expect_identical(
      r$error_codes, rep(list("looks_like_url"), length(urls)), info = strict
    )
    expect_match(
      unlist(r$errors),
      'looks like a URL.*rurl::get_host\\("https://example.com:80"\\)'
    )
    # Checked before every other rule, as in puny_encode().
    r <- validate_domain(c("a..b/", "-a_b.com/", strrep("a/", 200)), strict)
    expect_identical(unlist(r$error_codes), rep("looks_like_url", 3))
    # Other characters are what they were: invalid only when strict.
    r <- validate_domain(c("a_b.com", "a b.com"), strict)
    expect_identical(r$valid, rep(!strict, 2), info = strict)
  }
  expect_identical(
    validate_domain("a_b.com", strict = TRUE)$error_codes[[1]],
    "ascii_domain_characters"
  )
})

test_that("strict = FALSE does not check DNS lengths", {
  long <- c(
    paste0("é", strrep("a", 60), ".com"),
    paste0(strrep("a", 64), ".com"),
    paste(rep(strrep("a", 60), 5), collapse = ".")
  )
  expect_false(any(validate_domain(long, strict = TRUE)$valid))
  expect_true(all(validate_domain(long, strict = FALSE)$valid))
})

# validate_domain(idna2008 = TRUE): the lookup rules of RFC 5891 section 5.4 for
# each label with a non-ASCII character, in either spelling (#50).
idna2008_codes <- function(x) {
  result <- validate_domain(x, idna2008 = TRUE)
  codes <- vapply(result$error_codes, paste, "", collapse = ";")
  testthat::expect_identical(result$valid, codes == "")
  codes
}

# The names in Unicode and in their xn-- form, which must get the same answer.
expect_idna2008 <- function(x, code) {
  encoded <- puny_encode(x)
  testthat::expect_true(all(is_punycode(encoded)))
  testthat::expect_identical(validate_domain(x)$valid, rep(TRUE, length(x)))
  testthat::expect_identical(idna2008_codes(x), rep(code, length(x)))
  testthat::expect_identical(idna2008_codes(encoded), rep(code, length(x)))
}

test_that("idna2008 = TRUE refuses characters that IDNA2008 disallows", {
  # A symbol, an emoji, a capital, a fullwidth letter, a zero-width space, an
  # ideographic full stop, an unassigned and a private-use code point, and the
  # one character that Unicode's table marks XV8, not NV8.
  expect_idna2008(
    c("\u2603.de", "i\u2764.ws", "B\u00dcCHER.de", "\uff41.de", "a\u200bb.de",
      "\u4f8b\u3002test", "\u0378.de", "\ue000.de", "\u19da.de"),
    "idna2008_disallowed"
  )
  # An ASCII capital in a label with a non-ASCII character. Its xn-- form is
  # the same A-label as that of the lowercase name.
  expect_identical(idna2008_codes("B\u00fccher.de"), "idna2008_disallowed")
  expect_identical(idna2008_codes(c("xn--Bcher-kva.de", "XN--BCHER-KVA.DE")),
                   c("", ""))
  # Mapped first, the names that only need mapping pass.
  mapped <- host_normalize(c("B\u00dcCHER.de", "\uff41.de", "\u2603.de"))
  expect_identical(idna2008_codes(mapped), c("", "", "idna2008_disallowed"))
  result <- validate_domain("\u2603.de", idna2008 = TRUE)
  expect_false(result$valid)
  expect_match(result$errors[[1]], "IDNA2008 does not allow")
})

test_that("idna2008 = TRUE accepts names that IDNA2008 allows", {
  expect_idna2008(
    c("b\u00fccher.de", "stra\u00dfe.de", "\u03b2\u03cc\u03bb\u03bf\u03c2.com",
      "\u043c\u043e\u0441\u043a\u0432\u0430.\u0440\u0444", "\u4f8b\u5b50.test",
      "\u05d0\u05d1.test", "b\u00fccher.de."),
    ""
  )
  # CONTEXTO rules are not tested: a middle dot belongs between two l.
  expect_idna2008(c("l\u00b7l.cat", "a\u00b7b.cat"), "")
})

test_that("idna2008 = TRUE applies the joiner rules", {
  # Joiners after a virama, and a non-joiner between joining letters.
  expect_idna2008(
    c("\u0915\u094d\u200d\u0937.in", "\u0915\u094d\u200c\u0937.in",
      "\u0628\u200c\u0628.ir"),
    ""
  )
  expect_idna2008(c("a\u200db.de", "a\u200cb.de", "\u0915\u200d\u0937.in"),
                  "idna2008_label")
})

test_that("idna2008 = TRUE applies the other label rules", {
  # Not NFC, a leading mark, and hyphens in the third and fourth position.
  expect_idna2008(
    c("a\u0308.de", "\u0301a.de", "ab--\u00fc.de", "\u00fcb--c.de"),
    "idna2008_label"
  )
  expect_identical(idna2008_codes("xn--\u00fc"), "idna2008_label")
  expect_match(validate_domain("a\u0308.de", idna2008 = TRUE)$errors[[1]],
               "breaks a rule of IDNA2008")
  # A disallowed character is reported before the other rules of its label, and
  # the first label at fault before a later one.
  expect_identical(
    idna2008_codes(c("\u0301\u2603.de", "\u0301a.\u2603", "\u2603.\u0301a")),
    c("idna2008_disallowed", "idna2008_label", "idna2008_disallowed")
  )
})

test_that("idna2008 = TRUE applies the Bidi rule", {
  # A digit first, a Latin letter in a right-to-left label, two kinds of digits.
  expect_idna2008(
    c("1\u05d0.de", "\u05d0a.de", "\u05d01\u0661\u05d0.de"), "idna2008_label"
  )
  # The rule counts only where some label is right-to-left (RFC 5893 section
  # 1.4), which the last one can show. Labels in ASCII are not tested.
  expect_idna2008(c("1\u00e9.de", "1a.\u05d0"), "")
  expect_idna2008("1\u00e9.\u05d0", "idna2008_label")
})

test_that("idna2008 = TRUE changes no answer about an ASCII or a bad name", {
  x <- c("example.com", "EXAMPLE.com.", "ab--c.de", "1.2.3.4", NA, "", "a..b",
         "-a.de", "a_b.de", "a/b", strrep("a", 64), "xn--z",
         "\u2603..de", "\u2603.a_b", raw_utf8(0xFF), raw_utf8(0xC3, 0x61))
  expect_identical(validate_domain(x, idna2008 = TRUE), validate_domain(x))
  expect_identical(validate_domain(character(), idna2008 = TRUE),
                   validate_domain(character()))
  # Without the argument, and with FALSE.
  x <- c(x, "\u2603.de", "1\u05d0.de")
  expect_identical(validate_domain(x, idna2008 = FALSE), validate_domain(x))
})

test_that("idna2008 must be a flag, and needs strict = TRUE", {
  for (bad in list(NA, "yes", 1, c(TRUE, TRUE), NULL)) {
    expect_error(validate_domain("a.de", idna2008 = bad),
                 "idna2008 must be TRUE or FALSE")
  }
  expect_error(validate_domain("a.de", strict = FALSE, idna2008 = TRUE),
               "idna2008 = TRUE requires strict = TRUE")
  old <- options(punycoder.strict = FALSE)
  on.exit(options(old))
  expect_error(validate_domain("a.de", idna2008 = TRUE), "punycoder.strict")
  expect_true(validate_domain("a.de", TRUE, TRUE)$valid)
  # A class whose `!` says something else doesn't get around it.
  registerS3method("!", "contrary_flag", function(x) FALSE,
                   envir = asNamespace("base"))
  contrary <- structure(FALSE, class = "contrary_flag")
  expect_error(validate_domain("a_b", strict = contrary, idna2008 = TRUE),
               "requires strict = TRUE")
})

test_that("idna2008 = TRUE and host_normalize() share the label rules", {
  # Without a disallowed character nothing is mapped, so where each label holds
  # a non-ASCII character and the name is in NFC, both give one verdict.
  x <- idna_v2_corpus(normalization_profile_info()$unicode_version)
  x <- x[validate_domain(x)$valid]
  x <- x[idna2008_codes(x) != "idna2008_disallowed" & .nfc(x) == x]
  x <- x[vapply(strsplit(x, ".", fixed = TRUE), function(labels) {
    all(is_idn(labels) | is_punycode(labels))
  }, NA)]
  accepted <- idna2008_codes(x) == ""
  expect_gt(sum(accepted), 100L)
  expect_gt(sum(!accepted), 100L)
  expect_identical(accepted, !is.na(host_normalize(x)))
})
