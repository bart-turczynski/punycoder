# One set of generated Unicode tables ships, that of the newest version. An
# older version is that set and a list of differences: the characters that came
# later, and the characters whose Bidi_Class was another one (ADR-021). The
# generator checks each list against the version's own data, for every code
# point and every property; the conformance corpora of each version are the
# second check, in test-idna-conformance.R and test-nfc.R.
#
# This file is ASCII-clean: every non-ASCII input comes from the fixture or from
# an explicit intToUtf8() of a named code point.

test_that("the shipped versions are in order and end with the tables' own", {
  info <- punycoder:::.unicode_version_info()

  expect_gt(length(info$version), 1L)
  expect_identical(info$version,
                   info$version[order(numeric_version(info$version))])
  expect_false(anyDuplicated(info$version) > 0L)
  expect_true(info$default %in% info$version)

  # src/unicode_versions.cpp and src/unicode_tables.cpp are written by one run
  # of the generator. Commit only one of them, and this fails.
  expect_identical(info$tables, info$version[[length(info$version)]])
})

test_that("the package names whose data it ships, and each version of it", {
  # The Unicode License v3 lets the tables be shipped with this notice (#37).
  path <- system.file("COPYRIGHTS", package = "punycoder")
  notice <- paste(readLines(path, encoding = "UTF-8"), collapse = "\n")
  parts <- c(unicode_versions(), "Unicode, Inc.", "UNICODE LICENSE V3",
             "Permission is hereby granted, free of charge")
  for (part in parts) expect_match(notice, part, fixed = TRUE)
  expect_match(utils::packageDescription("punycoder")$Copyright,
               "Unicode, Inc.", fixed = TRUE)
})

test_that("unicode_versions() reports the shipped set", {
  expect_identical(unicode_versions(),
                   punycoder:::.unicode_version_info()$version)
  expect_type(unicode_versions(), "character")
})

test_that("the default version is the one the profile reports", {
  info <- punycoder:::.unicode_version_info()
  expect_identical(normalization_profile_info()$unicode_version, info$default)
  # NULL is the only implicit answer, and it means the pin -- not "whatever is
  # newest", which would change behavior under the caller on a version bump.
  expect_identical(host_normalize("Example.COM", unicode_version = NULL),
                   host_normalize("Example.COM",
                                  unicode_version = info$default))
})

test_that("selecting the default version reproduces host_normalize exactly", {
  x <- c("Example.COM", "example.com.", "a_b.com", "xn--mnchen-3ya.de",
         "not..valid", "", NA_character_)
  default <- punycoder:::.unicode_version_info()$default

  expect_identical(host_normalize(x, unicode_version = default),
                   host_normalize(x))
  # ... and under a relaxed profile too: the version rides on the same options
  # struct as the flags, so a mix-up there would show up only here.
  expect_identical(
    host_normalize(x, use_std3 = FALSE, unicode_version = default),
    host_normalize(x, use_std3 = FALSE)
  )
})

test_that("names are preserved when a version is selected", {
  x <- c(a = "Example.COM", b = "über.de")
  expect_named(host_normalize(x, unicode_version = "17.0.0"), c("a", "b"))
})

test_that("an unshipped Unicode version is an actionable error, not NA", {
  # host_normalize()'s NA-on-invalid contract covers invalid host DATA. A
  # version that was never compiled in is a bad argument, so it stops -- and it
  # must never silently fall back to the pin, which would let a caller record a
  # profile identity describing a normalization that never ran (PUNY-nblrvplp).
  expect_error(host_normalize("example.com", unicode_version = "15.0.0"),
               "Unsupported Unicode version")
  expect_error(host_normalize("example.com", unicode_version = "16"),
               "Unsupported Unicode version")

  # The message names what IS available, so the fix needs no documentation.
  err <- tryCatch(host_normalize("example.com", unicode_version = "15.0.0"),
                  error = conditionMessage)
  for (v in unicode_versions()) expect_match(err, v, fixed = TRUE)

  expect_error(host_normalize("example.com", unicode_version = NA_character_),
               "single non-NA character string")
  expect_error(host_normalize("example.com", unicode_version = 16),
               "single non-NA character string")
  expect_error(host_normalize("example.com",
                              unicode_version = c("16.0.0", "17.0.0")),
               "single non-NA character string")
  expect_error(
    normalization_profile_info(unicode_version = "15.0.0"),
    "Unsupported Unicode version"
  )
})

test_that("the profile token distinguishes a non-default version", {
  info <- punycoder:::.unicode_version_info()
  other <- setdiff(info$version, info$default)
  skip_if(length(other) == 0L, "build ships only one version")

  # The pinned default leaves the token bare, at the current profile revision.
  # Shipping a further version must never move it; only moving the pin
  # itself does, and then by incrementing -vN (ADR-017).
  expect_identical(normalization_profile_info()$profile,
                   "uts46-nontransitional-std3-v7")
  expect_identical(
    normalization_profile_info(unicode_version = info$default)$profile,
    "uts46-nontransitional-std3-v7"
  )

  # Anything else appends a tag, on the same rule as a relaxed flag, so two
  # genuinely different normalizations can never mint identical() tokens.
  alt <- normalization_profile_info(unicode_version = other[[1L]])
  expect_identical(alt$profile,
                   paste0("uts46-nontransitional-std3-v7+unicode-",
                          other[[1L]]))
  expect_identical(alt$unicode_version, other[[1L]])
  expect_false(identical(alt$profile, normalization_profile_info()$profile))

  # The version tag composes with the flag tags in fixed order.
  expect_identical(
    normalization_profile_info(use_std3 = FALSE,
                               unicode_version = other[[1L]])$profile,
    paste0("uts46-nontransitional-std3-v7+no-std3+unicode-", other[[1L]])
  )
})

test_that("the pinned version and the profile revision move together", {
  # Which Unicode version each profile revision stood for. The bare token means
  # "whatever the pin is", so a pin that moves without a new revision would make
  # one token name two normalizations (ADR-017). Released rows never change: add
  # one.
  history <- c(v1 = "16.0.0", v2 = "17.0.0", v3 = "17.0.0", v4 = "17.0.0",
               v5 = "17.0.0", v6 = "17.0.0", v7 = "18.0.0")
  info <- punycoder:::.unicode_version_info()
  expect_identical(info$revision, length(history))
  expect_identical(info$default, history[[info$revision]])
  expect_identical(
    normalization_profile_info()$profile,
    paste0("uts46-nontransitional-std3-", names(history)[[info$revision]])
  )
})

test_that("one set of settings drives the result and its profile (#23)", {
  # Each host is one that its own setting refuses, so a setting that reaches
  # only one of the two functions, or reaches it as another, shows up here.
  hosts <- c(
    check_hyphens = "-a.com",
    use_std3 = "a_b.com",
    verify_dns_length = "a..b",
    # An A-label longer than 1024 octets.
    cap_label_length = strrep(intToUtf8(0xFC), 1100L)
  )
  flags <- expand.grid(rep(list(c(TRUE, FALSE)), length(hosts)))
  names(flags) <- names(hosts)
  # The one combination that is refused.
  flags <- flags[flags$cap_label_length | !flags$verify_dns_length, ]
  expect_identical(nrow(flags), 12L)

  # A character that is new in each shipped version tells the versions apart.
  first_in <- c("16.0.0" = 0x1C8A, "17.0.0" = 0x20C1, "18.0.0" = 0x20C2)
  expect_named(first_in, unicode_versions(), ignore.order = TRUE)
  newer <- vapply(first_in, intToUtf8, "")

  tokens <- character()
  for (version in unicode_versions()) {
    for (i in seq_len(nrow(flags))) {
      settings <- c(as.list(flags[i, ]), unicode_version = version)
      label <- paste(names(settings), settings, collapse = ", ")
      out <- do.call(host_normalize, c(list(hosts), settings))
      info <- do.call(normalization_profile_info, settings)

      # No other setting refuses a host, apart from the length check: it refuses
      # the long label too, and the cap is always on beside it.
      expect_identical(is.na(out), unlist(settings[names(hosts)]), info = label)
      expect_identical(
        is.na(do.call(host_normalize, c(list(newer), settings))),
        numeric_version(names(newer)) > version,
        ignore_attr = TRUE, info = label
      )
      shown <- intersect(names(settings), names(info))
      expect_identical(as.list(info[shown]), settings[shown], info = label)
      expect_identical(info$label_length_cap,
                       if (settings$cap_label_length) 1024L else 16384L,
                       info = label)
      tokens <- c(tokens, info$profile)
    }
  }
  expect_length(tokens, 12L * length(unicode_versions()))
  expect_identical(anyDuplicated(tokens), 0L)
})

test_that("C++ refuses settings that R would refuse (#23)", {
  settings <- punycoder:::.normalize_settings(TRUE, TRUE, TRUE, TRUE, NULL)
  both <- utils::modifyList(settings, list(cap_label_length = FALSE))
  expect_error(punycoder:::host_normalize_cpp("a.com", both),
               "requires verify_dns_length = FALSE")
  unshipped <- utils::modifyList(settings, list(unicode_version = "15.0.0"))
  expect_error(punycoder:::host_normalize_cpp("a.com", unshipped),
               "Unsupported Unicode version")
})

test_that("a setting that is missing is an error, not a default (#23)", {
  settings <- punycoder:::.normalize_settings(TRUE, TRUE, FALSE, TRUE, NULL)
  expect_error(punycoder:::.normalize_settings(TRUE, TRUE, FALSE, TRUE),
               "unicode_version")
  for (name in names(settings)) {
    expect_error(
      punycoder:::host_normalize_cpp("a.com", settings[names(settings) != name])
    )
    expect_error(
      punycoder:::.normalization_profile_token(
        settings[names(settings) != name]
      )
    )
  }
})

test_that("each shipped version is idempotent over the conformance corpus", {
  # Each version runs over the corpus Unicode published WITH it, so a version's
  # own newly assigned code points are actually exercised.
  for (v in unicode_versions()) {
    corpus <- idna_v2_corpus(v)
    expect_gt(length(corpus), 6000L)

    once <- host_normalize(corpus, unicode_version = v)
    keep <- !is.na(once)
    twice <- host_normalize(once[keep], unicode_version = v)
    expect_identical(twice, once[keep],
                     info = paste("not idempotent under Unicode", v))
  }
})

# A newer version accepts the characters it added, and gives a host that both
# versions accept the same value (dev/normalization-contract.md section 8). It
# refuses nothing that an older one accepts, apart from the names in the next
# test, which the corpora don't hold.
test_that("a newer version only ever accepts more, never differently", {
  versions <- unicode_versions()
  skip_if(length(versions) < 2L, "build ships only one version")

  for (i in seq_len(length(versions) - 1L)) {
    older <- versions[[i]]
    newer <- versions[[i + 1L]]

    # Over every corpus: the newer ones carry the newly assigned code points,
    # the older ones guard the inputs that already worked.
    for (cv in versions) {
      corpus <- idna_v2_corpus(cv)
      a <- host_normalize(corpus, unicode_version = older)
      b <- host_normalize(corpus, unicode_version = newer)
      label <- paste(older, "->", newer, "over the", cv, "corpus")

      # Nothing the older version accepts may become NA under the newer one ...
      expect_false(any(!is.na(a) & is.na(b)), info = label)
      # ... and nothing may come back with a different value.
      expect_false(any(!is.na(a) & !is.na(b) & a != b), info = label)
    }
  }
})

test_that("three Balinese signs have the Bidi_Class of the version (#24)", {
  # U+1B3A, U+1B3C and U+1B42 went from NSM to L in 18.0.0. That matters only in
  # a name with right-to-left text (RFC 5893 section 2).
  signs <- intToUtf8(c(0x1B3A, 0x1B3C, 0x1B42), multiple = TRUE)
  alef <- intToUtf8(0x5D0)
  symbol <- intToUtf8(0x2615)
  hosts <- c(
    paste0(alef, signs, alef),               # rule 2: no L beside right-to-left
    paste0(alef, signs),                     # the same
    paste0("a", symbol, signs, ".", alef),   # rule 6: a letter must come last
    paste0("a-", signs, ".", alef),          # the same
    paste0("a", symbol, signs)               # no right-to-left text
  )
  expect_length(hosts, 15L)
  hosts <- list(text = hosts, encoded = puny_encode(hosts, strict = FALSE))
  expect_false(anyNA(hosts$encoded))

  for (version in unicode_versions()) {
    is_l <- numeric_version(version) >= "18.0.0"
    refused <- rep(c(is_l, is_l, !is_l, !is_l, FALSE), each = 3L)
    for (form in hosts) {
      out <- host_normalize(form, unicode_version = version)
      expect_identical(is.na(out), refused, info = version)
      expect_identical(out[!refused], hosts$encoded[!refused], info = version)
    }
  }
})

test_that("each version accepts exactly its own code points", {
  # Every code point of the planes in use, as text and in an xn-- label: how
  # many a version accepts, and their sum. First between "a" and "b", then
  # between two alefs, because the Bidi rule refuses a right-to-left character
  # beside a letter such as "a" in every version. The numbers come from commit
  # bae0203, which had a full set of tables for each version, with one for
  # 18.0.0 made by its own generator. A range that is off by one at either end
  # changes them.
  accepted_by <- list(
    "16.0.0" = c(151097, 15883383091, 146024, 15540557143,
                 11428, 740353794, 10094, 646821936),
    "17.0.0" = c(155870, 16822612822, 150768, 16477268297,
                 11601, 754227364, 10267, 660695506),
    "18.0.0" = c(168853, 19880463978, 163663, 19525662920,
                 11734, 766608420, 10400, 673076562)
  )
  expect_named(accepted_by, unicode_versions())

  points <- as.numeric(c(0x80:0xD7FF, 0xE000:0x3FFFF))
  chars <- intToUtf8(points, multiple = TRUE)
  alef <- intToUtf8(0x5D0)
  hosts <- list(paste0("a", chars, "b"), paste0(alef, chars, alef))
  hosts <- unlist(
    lapply(hosts, function(x) list(x, puny_encode(x, strict = FALSE))),
    recursive = FALSE
  )
  accepted <- function(x, version) {
    ok <- !is.na(host_normalize(x, unicode_version = version))
    c(sum(ok), sum(points[ok]))
  }
  for (version in unicode_versions()) {
    expect_identical(unlist(lapply(hosts, accepted, version)),
                     accepted_by[[version]], info = version)
  }
})

test_that("16.0.0 and 17.0.0 differ only on code points 17.0.0 assigns", {
  # The delta count below is a fact about the 16.0.0 CORPUS specifically (the
  # 17.0.0 corpus adds rows for further newly assigned code points and has a
  # different count), so this test names its corpus rather than looping.
  corpus <- idna_v2_corpus("16.0.0")
  v16 <- host_normalize(corpus, unicode_version = "16.0.0")
  v17 <- host_normalize(corpus, unicode_version = "17.0.0")

  same <- (is.na(v16) & is.na(v17)) | (!is.na(v16) & !is.na(v17) & v16 == v17)
  delta <- corpus[!same]

  # U+32931 and U+32B9A are in CJK Unified Ideographs Extension J
  # (U+323B0..U+3347F), added in Unicode 17.0.0. Under 16.0.0 they are
  # unassigned, so UTS #46 maps them to disallowed and the host is NA; under
  # 17.0.0 they are PVALID and the host normalizes. Every difference between
  # the two versions on this corpus is of that one kind -- a newly assigned
  # code point going NA -> value, never a value changing.
  expect_true(all(is.na(v16[!same])))
  expect_false(anyNA(v17[!same]))
  expect_length(delta, 3L)

  new_in_17 <- intToUtf8(c(0x32931L, 0x32B9AL), multiple = TRUE)
  expect_true(all(is.na(host_normalize(new_in_17,
                                            unicode_version = "16.0.0"))))
  expect_false(anyNA(host_normalize(new_in_17, unicode_version = "17.0.0")))
})
