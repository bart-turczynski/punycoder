# nfc() against Unicode's own NormalizationTest file (UAX #15), once per shipped
# version, each against the file published with it (#13). Runs everywhere, CRAN
# included: of six bugs planted in src/punycoder_nfc.cpp, three passed every
# other test here, and one of those turned a host into a different host.
#
# This file is ASCII-clean: all Unicode input comes from the fixture.

test_that("nfc() meets NormalizationTest's NFC conditions on every row", {
  for (version in unicode_versions()) {
    path <- nfc_fixture_path(version)
    # Not a skip: a table set shipped without its file must fail here.
    expect_true(file.exists(path), info = version)

    test <- nfc_load_test(path)
    rows <- test$rows
    # Guard against a silent parse failure masquerading as a pass.
    expect_gt(nrow(rows), 19000L)
    expect_identical(test$parts, paste0("@Part", 0:5), info = version)

    # c2 == NFC(c1) == NFC(c2) == NFC(c3); c4 == NFC(c4) == NFC(c5)
    expected <- c(c1 = "c2", c2 = "c2", c3 = "c2", c4 = "c4", c5 = "c4")
    for (input in names(expected)) {
      got <- punycoder:::.nfc(rows[[input]], version)
      expect_identical(
        which(got != rows[[expected[[input]]]]), integer(0),
        info = paste("rows whose NFC of", input, "is wrong under", version)
      )
    }
  }
})

test_that("nfc() changes no code point that Part 1 does not list", {
  # Every Unicode scalar value except U+0000, which an R string cannot hold.
  scalars <- c(1:0xD7FF, 0xE000:0x10FFFF)
  for (version in unicode_versions()) {
    part1 <- nfc_load_test(nfc_fixture_path(version))$part1
    expect_gt(length(part1), 17000L)

    others <- setdiff(scalars, part1)
    chars <- intToUtf8(others, multiple = TRUE)
    changed <- others[punycoder:::.nfc(chars, version) != chars]
    expect_identical(sprintf("U+%04X", changed), character(0), info = version)
  }
})

test_that(".nfc() passes NA through and refuses an unshipped version", {
  expect_identical(
    punycoder:::.nfc(c("A\u0300", NA), unicode_versions()[[1L]]),
    c("\u00c0", NA)
  )
  expect_error(punycoder:::.nfc("a", "15.0.0"), "Unsupported Unicode version")
})
