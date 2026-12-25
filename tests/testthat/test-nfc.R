# nfc() against Unicode's own NormalizationTest file (UAX #15), the file of each
# shipped version (#13). There is one nfc(), on the newest version's tables: an
# older version's file shows that it is right for that version too (ADR-021).
# Runs everywhere, CRAN included: of six bugs planted in src/punycoder_nfc.cpp,
# three passed every other test here, and one of those turned a host into a
# different host.
#
# This file is ASCII-clean: all Unicode input comes from the fixture.

test_that("nfc() meets NormalizationTest's NFC conditions on every row", {
  for (version in unicode_versions()) {
    path <- nfc_fixture_path(version)
    # Not a skip: a version shipped without its file must fail here.
    expect_true(file.exists(path), info = version)

    test <- nfc_load_test(path)
    rows <- test$rows
    # Guard against a silent parse failure masquerading as a pass.
    expect_gt(nrow(rows), 19000L)
    expect_identical(test$parts, paste0("@Part", 0:5), info = version)

    # c2 == NFC(c1) == NFC(c2) == NFC(c3); c4 == NFC(c4) == NFC(c5)
    expected <- c(c1 = "c2", c2 = "c2", c3 = "c2", c4 = "c4", c5 = "c4")
    for (input in names(expected)) {
      got <- punycoder:::.nfc(rows[[input]])
      expect_identical(
        which(got != rows[[expected[[input]]]]), integer(0),
        info = paste("rows whose NFC of", input, "is wrong under", version)
      )
    }
  }
})

test_that("nfc() changes no code point that Part 1 does not list", {
  # The newest version's list: an older one leaves out the characters that came
  # later, which a host under that version can't hold.
  newest <- utils::tail(unicode_versions(), 1L)
  part1 <- nfc_load_test(nfc_fixture_path(newest))$part1
  expect_gt(length(part1), 17000L)

  # Every Unicode scalar value except U+0000, which an R string cannot hold.
  others <- setdiff(c(1:0xD7FF, 0xE000:0x10FFFF), part1)
  chars <- intToUtf8(others, multiple = TRUE)
  changed <- others[punycoder:::.nfc(chars) != chars]
  expect_identical(sprintf("U+%04X", changed), character(0))
})

test_that(".nfc() passes NA through", {
  expect_identical(punycoder:::.nfc(c("A\u0300", NA)), c("\u00c0", NA))
})
