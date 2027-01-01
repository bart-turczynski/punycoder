test_that("validate_domain preserves result attributes", {
  result <- validate_domain("example.com", strict = FALSE)

  expect_s3_class(result, "punycoder_validation")
  expect_false(attr(result, "strict"))
  expect_named(result, c("domains", "valid", "errors", "error_codes"))
})

test_that("strict wrappers preserve user-facing error prefixes", {
  expect_error(
    puny_encode("https://example.com", strict = TRUE),
    "^Error encoding domain:"
  )
  expect_error(
    puny_decode("https://example.com", strict = TRUE),
    "^Error decoding domain:"
  )
})

test_that("puny_* reject URL-shaped input across every guard branch", {
  # looks_like_url_input() screens each URL marker so a full URL is never
  # mistaken for a bare domain label. Every branch must reject; a plain label
  # must pass straight through.
  url_shaped <- c(
    "https://foo.com", # scheme with a hierarchical marker
    "//foo.com",       # protocol-relative form
    "a/b",             # path separator
    "a?b",             # query delimiter
    "a#b",             # fragment delimiter
    "a@b",             # userinfo delimiter
    "tel:123"          # colon
  )
  for (u in url_shaped) {
    expect_error(puny_encode(u, strict = TRUE), "looks like a URL")
    expect_error(puny_decode(u, strict = TRUE), "looks like a URL")
  }

  # A bare label is not URL-shaped and encodes normally (the guard's FALSE arm).
  expect_identical(puny_encode("example", strict = TRUE), "example")
  expect_identical(puny_encode("münchen", strict = TRUE), "xn--mnchen-3ya")
})

test_that("strict = FALSE gives NA only for what is wrong with a name (#31)", {
  # The hook's codec returns a name as it is, has no memory for "", and fails
  # on "?" for a reason of its own. Four bytes stand for the 2^31 - 1 that R can
  # hold.
  limits <- function(x, strict) {
    punycoder:::transform_limits_cpp(x, strict, max_bytes = 4L)
  }
  for (strict in c(TRUE, FALSE)) {
    expect_identical(limits(c("a", "abcd", NA), strict), c("a", "abcd", NA))
    expect_error(limits(c("a", ""), strict), "bad_alloc")
    expect_error(limits(c("a", "?"), strict), "not about the name")
    expect_error(limits(c("a", "abcde"), strict), "longer than R can hold")
  }
})

test_that("a colon looks like a URL wherever it stands (#32)", {
  # Only a name that could be a URL scheme used to count: "example.com:80" was
  # refused, and these were not.
  x <- c(
    "bücher.example:80", "κ.gr:80", "1.2.3.4:80", "3com.com:443", "a_b.com:80",
    "example.com.:80", "bücher:80.example", "bücher:a.example",
    "bücher.example:", ":80",
    "2001:db8::1", "[::1]:80"
  )
  for (name in x) {
    expect_error(puny_encode(name, strict = TRUE), "looks like a URL")
    expect_error(puny_decode(name, strict = TRUE), "looks like a URL")
  }
  expect_true(all(is.na(puny_encode(x, strict = FALSE))))
  expect_true(all(is.na(puny_decode(x, strict = FALSE))))
  for (strict in c(TRUE, FALSE)) {
    expect_identical(
      unlist(validate_domain(x, strict = strict)$error_codes),
      rep("looks_like_url", length(x)), info = strict
    )
  }
  # A fullwidth colon is no colon to the codec, which maps nothing.
  expect_false(is.na(puny_encode("a\uff1a80", strict = FALSE)))
})

test_that("non-strict decode of a non-ACE Unicode label passes through", {
  # A non-ASCII label with no xn-- prefix has nothing to decode. In non-strict
  # mode the decoder still validates its UTF-8 (rejecting ill-formed bytes) and
  # otherwise returns it unchanged.
  expect_identical(puny_decode("café", strict = FALSE), "café")
  expect_true(is.na(puny_decode(raw_utf8(0xFF), strict = FALSE)))
})

test_that("the codecs keep names", {
  # As host_normalize() does (#44).
  x <- c(home = "b\u00fccher.test", shop = "a.test", bad = "a b")
  expect_identical(
    puny_encode(x[1:2]), c(home = "xn--bcher-kva.test", shop = "a.test")
  )
  expect_identical(puny_decode(puny_encode(x[1:2])), x[1:2])
  expect_named(puny_encode(x, strict = FALSE), names(x))
  expect_null(names(puny_encode(unname(x[1:2]))))
})

test_that("a strict error says which element failed", {
  x <- c("a.test", NA, "a..b", "-b")
  for (f in c(puny_encode, puny_decode)) {
    message <- tryCatch(suppressWarnings(f(x)), error = conditionMessage)
    expect_match(message, "contains empty label (element 3)", fixed = TRUE)
    # Nothing to tell apart: the text is that of 1.3.0.
    message <- tryCatch(f("a..b"), error = conditionMessage)
    expect_match(message, "contains empty label$")
  }
})

test_that("a wrong `strict` names the option it may come from", {
  old <- options(punycoder.strict = "no")
  on.exit(options(old))
  for (f in c(puny_encode, puny_decode, validate_domain)) {
    expect_error(f("a.test"), "^strict must be TRUE or FALSE.*punycoder.strict")
    expect_error(f("a.test", strict = NA), "^strict must be TRUE or FALSE")
  }
})

test_that("no call writes .Random.seed", {
  # Rcpp's default for an exported function does (#45).
  seed <- globalenv()$.Random.seed
  on.exit(if (!is.null(seed)) assign(".Random.seed", seed, globalenv()))
  if (!is.null(seed)) rm(".Random.seed", envir = globalenv())
  x <- "caf\u00e9.test"
  puny_decode(puny_encode(x))
  validate_domain(x)
  host_normalize(x)
  normalization_profile_info()
  unicode_versions()
  is_idn(x)
  is_punycode(x)
  expect_false(exists(".Random.seed", globalenv(), inherits = FALSE))
})

test_that("a long call stops at a time limit, with an error", {
  # Rcpp's own check for Ctrl-C would make an interrupt of it, which
  # tryCatch(error = ) doesn't catch (#45). The input takes seconds without it,
  # and goes to C++ at once, so that no R code can meet the limit first.
  skip_on_cran()
  x <- rep(paste0(strrep("caf\u00e9.", 40), "test"), 1e5)
  settings <- punycoder:::.normalize_settings(TRUE, TRUE, TRUE, TRUE, NULL)
  loops <- list(
    function() punycoder:::puny_encode_cpp(x, TRUE),
    function() punycoder:::validate_domain_cpp(x, TRUE),
    function() punycoder:::host_normalize_cpp(x, settings)
  )
  stopped <- function(loop) {
    on.exit(setTimeLimit())
    tryCatch({
      setTimeLimit(elapsed = 0.2, transient = TRUE)
      loop()
      "ran to its end"
    }, error = conditionMessage)
  }
  for (loop in loops) {
    expect_match(stopped(loop), "elapsed time limit")
  }
})

test_that("strict = FALSE lets through what its help lists (#36)", {
  kept <- c("-x.test", "x-.test", "a b.test", "a\nb.test", "a$b.test",
            "a_b.test")
  expect_identical(puny_encode(kept, strict = FALSE), kept)
  expect_identical(puny_decode(kept, strict = FALSE), kept)
  expect_identical(validate_domain(kept, strict = FALSE)$valid, rep(TRUE, 6L))
  expect_identical(puny_encode("xn--a-", strict = FALSE), "xn--a-")
  expect_identical(puny_decode("xn----bga", strict = FALSE), "-\u00e9")

  refused <- c("a..b", raw_utf8(0xFF), "xn--", strrep("a", 1025), "a/b", "a:b")
  expect_identical(puny_encode(refused, strict = FALSE), rep(NA_character_, 6L))
  expect_identical(puny_decode(refused, strict = FALSE), rep(NA_character_, 6L))
  # What the help offers instead refuses every one of them.
  expect_identical(validate_domain(kept, strict = TRUE)$valid, rep(FALSE, 6L))
  expect_identical(host_normalize(kept), rep(NA_character_, 6L))
})

test_that("fallback decode rejects non-LDH A-label input (PUNY-ypjwnagl)", {
  # The ASCII an A-label holds as it is must be letters, digits, hyphens or `_`
  # (#21); '(' ')' ',' '%' etc. are refused, not passed on, as libidn2 does.
  # Strict mode refuses them earlier, in the domain layer.
  non_ldh <- c(
    "xn--(o)-ge4ax01c3t74t",  # parentheses
    "xn--6,-r4e6182wo1ra",    # comma
    "xn---%-u4o"              # percent sign
  )
  for (lab in non_ldh) {
    expect_strict_contract(puny_decode, lab, "^Error decoding domain:")
  }
})

test_that("the xn-- prefix and nothing but a hyphen is refused (rxvwqsou)", {
  # With no letter before it the hyphen is no delimiter but a digit, and "-" is
  # none (#29). Echoing the label back would hide a failure from the caller, so
  # non-strict returns NA and strict errors.
  expect_strict_contract(puny_decode, "xn---", "^Error decoding domain:")
})

test_that("the label cap is 1024 octets", {
  at_cap <- strrep("a", 1024)
  expect_identical(puny_encode(at_cap, strict = FALSE), at_cap)
  expect_identical(puny_decode(at_cap, strict = FALSE), at_cap)
  over <- strrep("a", 1025)
  expect_identical(puny_encode(over, strict = FALSE), NA_character_)
  expect_identical(puny_decode(over, strict = FALSE), NA_character_)
})

test_that("oversized labels are bounded in both strict and non-strict mode", {
  # A crafted xn-- label far beyond the 63-octet DNS limit must not drive the
  # O(n^2) reference decoder into a quadratic-time / unbounded-allocation DoS.
  # The length cap fires regardless of the strict flag. Each digit after the
  # last hyphen inserts before nearly all the letters: seconds of decoding.
  oversized <- paste0("xn--", strrep("a", 2.5e5), "-", strrep("a", 2.5e5))

  expect_lt(cpu_seconds(result <- puny_decode(oversized, strict = FALSE)), 1)
  expect_true(is.na(result))

  expect_error(
    puny_decode(oversized, strict = TRUE),
    "^Error decoding domain:"
  )

  # The same bound applies to the encode path's oversized non-ASCII input.
  oversized_unicode <- paste0(strrep("é", 5e5), ".com")
  expect_true(is.na(puny_encode(oversized_unicode, strict = FALSE)))
})

test_that("puny_encode() caps its A-labels at the decoder's 1024 octets", {
  # PUNY-rsnffxky. The input cap bounds the U-label at 1024 bytes, not the
  # A-label: a label within it could encode to more, which puny_decode() then
  # refused. The encoder now applies the same cap to its output.
  # U+00E9 then 1015 "a" encodes to exactly 1024 octets; one more "a" to 1025.
  at_cap <- paste0("é", strrep("a", 1015L))
  over_cap <- paste0("é", strrep("a", 1016L))

  for (strict in c(TRUE, FALSE)) {
    encoded <- puny_encode(paste0(at_cap, ".example"), strict = strict)
    expect_identical(nchar(sub("\\..*", "", encoded)), 1024L)
    expect_identical(
      puny_decode(encoded, strict = strict), paste0(at_cap, ".example")
    )
  }

  # The input is 1018 bytes, inside the input cap, so only the check on the
  # encoder's output rejects it.
  expect_lt(nchar(over_cap, type = "bytes"), 1024L)
  expect_strict_contract(
    puny_encode, over_cap, "exceeds maximum supported length"
  )
  expect_strict_contract(
    puny_encode, paste0("a.", over_cap), "exceeds maximum supported length"
  )

  # Decode gives a non-ASCII label back as it is, so the cap on the encoded form
  # does not apply: both modes pass it through unchanged.
  for (strict in c(TRUE, FALSE)) {
    expect_identical(puny_decode(over_cap, strict = strict), over_cap)
  }

  # Spread-out code points before basic ones: a 1024-byte U-label whose
  # A-label would be 1200 octets.
  spread <- paste0(intToUtf8(0x10000 + 4111L * 0:199), strrep("a", 224L))
  expect_identical(nchar(spread, type = "bytes"), 1024L)
  expect_strict_contract(
    puny_encode, spread, "exceeds maximum supported length"
  )
})

# Runs `code` with LC_CTYPE set to the first of `locales` this system has, and
# restores the caller's LC_CTYPE afterwards. `code` is a promise, so it is
# evaluated inside, after the switch.
with_ctype <- function(locales, code) {
  old <- Sys.getlocale("LC_CTYPE")
  on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  for (locale in locales) {
    if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", locale)))) {
      return(force(code))
    }
  }
  skip(paste("no locale of", toString(locales)))
}
with_c_ctype <- function(code) with_ctype("C", code)
with_utf8_ctype <- function(code) with_ctype(c("C.UTF-8", "en_US.UTF-8"), code)

test_that("predicates answer FALSE for ill-formed UTF-8 (PUNY-cewysjxi)", {
  # The predicates promise a strictly logical answer, so malformed input is
  # FALSE -- not NA (which would break `if (is_punycode(x))`), not an error.
  # This deliberately differs from host_normalize()'s NA contract: that returns
  # a *value*, where NA is a natural "absent", while a third truth value from a
  # predicate has no precedent in base R, in stringi, or in any other language's
  # IDNA library. Both predicates must agree; they previously did not, purely
  # because is_punycode() used TRE and is_idn() used PCRE.
  ill_formed <- raw_utf8(0x78, 0x6E, 0x2D, 0x2D, 0x61, 0xED, 0xA0, 0x80)
  expect_false(validUTF8(ill_formed))

  # The regression: this used to report TRUE, steering callers into puny_decode
  # for input the rest of the package refuses to process.
  expect_false(is_punycode(ill_formed))
  expect_false(is_idn(ill_formed))

  # ...and neither predicate warns any more. is_idn() used to, because PCRE saw
  # the bytes; it no longer does.
  expect_silent(is_punycode(ill_formed))
  expect_silent(is_idn(ill_formed))

  # The third row of the issue's table: bytes with no encoding mark at all. In a
  # UTF-8 locale enc2utf8() cannot repair these either, so they are FALSE too.
  # In a Latin-1 or a Cyrillic one they are text.
  unmarked <- rawToChar(as.raw(c(0x63, 0x61, 0x66, 0xE9)))
  with_utf8_ctype({
    expect_false(is_punycode(unmarked))
    expect_false(is_idn(unmarked))
    expect_silent(is_idn(unmarked))
  })
})

test_that("unmarked UTF-8 input is read as UTF-8 under the C locale", {
  # Under LC_ALL=C, R leaves "\u00fc"-style text as valid UTF-8 bytes with no
  # encoding mark, and enc2utf8() turned them into "<c3><bc>" escape text, so
  # every non-ASCII host came back NA (PUNY-slkxnbzu).
  munchen <- rawToChar(as.raw(c(
    0x6D, 0xC3, 0xBC, 0x6E, 0x63, 0x68, 0x65, 0x6E, 0x2E, 0x64, 0x65
  )))
  with_c_ctype({
    expect_false(l10n_info()[["UTF-8"]])
    expect_identical(Encoding(munchen), "unknown")
    expect_identical(
      host_normalize(c(a = munchen, b = NA, c = "example.com")),
      c(a = "xn--mnchen-3ya.de", b = NA, c = "example.com")
    )
    expect_true(is_idn(munchen))
    expect_false(is_punycode(munchen))
    expect_true(validate_domain(munchen)$valid)
    expect_identical(puny_encode(munchen), "xn--mnchen-3ya.de")
    expect_identical(puny_decode(munchen), "m\u00fcnchen.de")
    expect_true(is_punycode(paste0("xn--mnchen-3ya.", munchen)))
    # Bytes that are not UTF-8 get the answers a UTF-8 locale gives them: not
    # a match, NA, an error. They used to become "caf<e9>"-style escape text,
    # which is valid UTF-8 and so passed the predicates' gate.
    unmarked <- rawToChar(as.raw(c(0x63, 0x61, 0x66, 0xE9)))
    ill_xn <- rawToChar(as.raw(c(0x78, 0x6E, 0x2D, 0x2D, 0xFF)))
    expect_false(is_idn(unmarked))
    expect_false(is_punycode(ill_xn))
    expect_identical(host_normalize(unmarked), NA_character_)
    expect_identical(host_normalize(unmarked, use_std3 = FALSE), NA_character_)
    expect_error(puny_encode(ill_xn), "Invalid UTF-8")
  })
})

# Every byte above 7f alone between ASCII is no UTF-8, so these are no hosts.
stray_hosts <- vapply(0x80:0xFF, function(byte) {
  rawToChar(as.raw(c(0x61, byte, 0x62, 0x2E, 0x63)))
}, "")

test_that("no stray byte turns a host into another one", {
  # Where Windows' charset is ASCII, R drops the top bit of such a byte: "espa",
  # c3, b1, "a.com" was read as "espac1a.com", and the byte 80 stopped the call
  # with "embedded nul in string" (#26). Other systems cannot show it.
  hosts <- c(
    rawToChar(as.raw(c(0x65, 0x73, 0x70, 0x61, 0xC3, 0xB1, 0x61, 0x2E, 0x63))),
    rawToChar(as.raw(c(0xC3, 0x80, 0x61, 0x2E, 0x63))),
    stray_hosts,
    # Marked text needs no guess and is translated as anywhere.
    latin1_bytes(0x65, 0x73, 0x70, 0x61, 0xF1, 0x61, 0x2E, 0x63)
  )
  stray <- rep(NA, 128)
  alabels <- c("xn--espaa-rta.c", "xn--a-xda.c", stray, "xn--espaa-rta.c")
  valid <- !is.na(alabels)
  check <- function() {
    expect_identical(
      host_normalize(hosts, use_std3 = FALSE),
      replace(alabels, 2, "xn--a-rfa.c")
    )
    expect_identical(puny_encode(hosts, strict = FALSE), alabels)
    expect_identical(
      puny_decode(hosts, strict = FALSE),
      c("espa\u00f1a.c", "\u00c0a.c", stray, "espa\u00f1a.c")
    )
    expect_identical(validate_domain(hosts, strict = FALSE)$valid, valid)
    expect_identical(is_idn(hosts), valid)
    expect_false(any(is_punycode(paste0("xn--a.", stray_hosts))))
  }
  with_utf8_ctype(check())
  with_c_ctype(check())
  if (.Platform$OS.type == "windows") {
    # ASCII too, under another name.
    with_ctype("English_United States.20127", check())
  }
})

test_that("unmarked text in the session's own charset is translated from it", {
  # Neither this charset nor the Japanese one below has U+00E9, for which both
  # were once taken for ASCII on Linux and macOS, and such text gave NA (#26).
  cyrillic <- rawToChar(as.raw(c(0xEF, 0xF0, 0xE8, 0xEC, 0xE5, 0xF0)))
  with_ctype(c("ru_RU.CP1251", "ru_RU.cp1251", "Russian_Russia.1251"), {
    expect_identical(host_normalize(cyrillic), "xn--e1afmkfd")
    expect_identical(puny_encode(cyrillic), "xn--e1afmkfd")
    expect_true(is_idn(cyrillic))
    # The two letters of c3 a9 here, not the one they are in UTF-8.
    both <- rawToChar(as.raw(c(0xC3, 0xA9, 0x2E, 0x63)))
    expect_identical(host_normalize(both), "xn--gba52p.c")
  })
})

test_that("unmarked text in a Latin-1 session is read as Windows-1252", {
  # As R reads it: the byte 9a is U+0161 there and a control character in
  # ISO 8859-1. Windows-1252 has no character for the byte 81.
  latin1 <- vapply(c(0xE9, 0x9A, 0x81), function(byte) {
    rawToChar(as.raw(c(0x61, byte)))
  }, "")
  with_ctype(c("en_US.ISO8859-1", "English_United States.1252"), {
    expect_identical(
      host_normalize(latin1, use_std3 = FALSE), c("xn--a-bga", "xn--a-5ma", NA)
    )
    expect_identical(
      puny_decode(latin1, strict = FALSE), c("a\u00e9", "a\u0161", NA)
    )
    expect_identical(is_idn(latin1), c(TRUE, TRUE, FALSE))
  })
})

test_that("a byte that Latin-1 text cannot hold is refused", {
  # R reads such text as Windows-1252, which has no character for five bytes,
  # and wrote them as escape text: "a<81>.c" (#30). The last name is an A with
  # acute if its two bytes are taken for UTF-8.
  undefined <- c(0x81, 0x8D, 0x8F, 0x90, 0x9D)
  bad <- c(
    vapply(undefined, function(b) latin1_bytes(0x61, b, 0x2E, 0x63), ""),
    latin1_bytes(0xC3, 0x81, 0x2E, 0x63)
  )
  none <- rep(NA, 7)
  refused <- c(rep("invalid_utf8_sequence", 5), "invalid_utf8_continuation")
  check <- function(hosts) {
    expect_identical(
      host_normalize(hosts, use_std3 = FALSE), c("xn--a-bga47a.c", none)
    )
    suppressWarnings({
      encoded <- puny_encode(hosts, strict = FALSE)
      decoded <- puny_decode(hosts, strict = FALSE)
      valid <- validate_domain(hosts, strict = FALSE)
    })
    expect_identical(encoded, c("xn--a-bga47a.c", none))
    expect_identical(decoded, c("a\u00e9\u0161.c", none))
    expect_identical(valid$valid, c(TRUE, rep(FALSE, 7)))
    expect_identical(unlist(valid$error_codes), c(refused, "domain_na"))
    expect_identical(valid$domains[-1], hosts[-1])
    expect_identical(is_idn(hosts), c(TRUE, rep(FALSE, 7)))
    for (host in hosts[2:7]) {
      expect_error(puny_encode(host, strict = TRUE), "Invalid UTF-8")
      expect_error(puny_decode(host, strict = TRUE), "Invalid UTF-8")
    }
  }
  marked <- c(latin1_bytes(0x61, 0xE9, 0x9A, 0x2E, 0x63), bad, NA)
  check(marked)
  with_ctype(c("en_US.ISO8859-1", "English_United States.1252"), {
    check(marked)
    check(`Encoding<-`(marked, "unknown"))
  })
  expect_false(
    is_punycode(latin1_bytes(0x78, 0x6E, 0x2D, 0x2D, 0x61, 0x81, 0x2E, 0x63))
  )
})

test_that("unmarked text in a charset of two-byte characters is translated", {
  japanese <- rawToChar(as.raw(c(0x93, 0xFA, 0x96, 0x7B)))
  with_ctype(c("ja_JP.SHIFT_JIS", "ja_JP.SJIS", "Japanese_Japan.932"), {
    expect_identical(host_normalize(japanese), "xn--wgv71a")
    expect_true(is_idn(japanese))
  })
})

test_that("predicate UTF-8 gating leaves well-formed input untouched", {
  # Gating on validUTF8() must not disturb the answers that were already
  # correct, including the marked-latin1 case the predicates always handled via
  # R's transcoding, and NA/zero-length, which stay exactly as they were.
  latin1_cafe <- latin1_bytes(0x63, 0x61, 0x66, 0xE9, 0x2E, 0x63, 0x6F, 0x6D)
  expect_false(is_punycode(latin1_cafe))
  expect_true(is_idn(latin1_cafe))

  expect_identical(
    is_punycode(c("xn--caf-dma.com", "example.com", "a.xn--p1ai")),
    c(TRUE, FALSE, TRUE)
  )
  expect_identical(is_idn(c("café.com", "example.com")), c(TRUE, FALSE))

  # expect_false() rather than expect_identical(x, FALSE) per lintr, and it
  # still distinguishes FALSE from NA, which is the point of the assertion.
  expect_false(is_punycode(NA_character_))
  expect_false(is_idn(NA_character_))
  expect_identical(is_punycode(character(0)), logical(0))
  expect_identical(is_idn(character(0)), logical(0))

  # Mixed vectors: a bad element must not perturb its neighbors' answers.
  mixed <- c("xn--caf-dma.com", raw_utf8(0xED, 0xA0, 0x80), "café.com")
  expect_identical(is_punycode(mixed), c(TRUE, FALSE, FALSE))
  expect_identical(is_idn(mixed), c(FALSE, FALSE, TRUE))
})

test_that("a class with methods of its own is only read", {
  method <- function(...) stop("read only")
  registerS3method("[<-", "punycoder_readonly", method, envir = baseenv())
  ill_formed <- c("a.test", "\xff.test", "a\xc3.test")
  Encoding(ill_formed) <- "UTF-8"
  inputs <- list(
    "example.org",
    character(),
    NA_character_,
    c(one = "a.test", two = "b\u00fc.test", three = "xn--bcher-kva.test"),
    latin1_bytes(0x63, 0x61, 0x66, 0xe9, 0x2e, 0x6f, 0x72, 0x67),
    # Mixed: Latin-1, a byte that is no character, unmarked, and missing.
    c(a = latin1_bytes(0xe9, 0x2e, 0x64, 0x65),
      b = latin1_bytes(0x61, 0x81, 0x2e, 0x64, 0x65),
      c = "\xfc.test", d = NA),
    ill_formed
  )
  calls <- list(
    host_normalize, is_idn, is_punycode,
    function(x) puny_encode(x, strict = FALSE),
    function(x) puny_decode(x, strict = FALSE)
  )
  for (x in inputs) {
    classed <- structure(x, class = "punycoder_readonly")
    for (f in calls) {
      expect_identical(
        suppressWarnings(f(classed)), suppressWarnings(f(x))
      )
    }
    result <- validate_domain(classed)
    expect_s3_class(result$domains, "punycoder_readonly", exact = TRUE)
    result$domains <- unclass(result$domains)
    expect_identical(result, validate_domain(x))
  }
})

test_that("validate_domain returns an S4 string as it was given", {
  for (x in c("a.test", "\xff.test")) {
    given <- asS4(structure(x, class = "punycoder_s4"))
    domains <- validate_domain(given)$domains
    expect_true(isS4(domains))
    expect_identical(domains, given)
  }
})
