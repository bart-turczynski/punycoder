# Conformance check for host_normalize against the official UTS #46 corpus
# IdnaTestV2.txt, once per SHIPPED Unicode version, each against the corpus
# Unicode published with that version -- pairing the 17.0.0 engine with the
# 16.0.0 expectations would silently under-test both. We compare the
# non-transitional ToASCII column toAsciiN, which matches punycoder's profile.
# The parser and the per-version fixture path live in helper-idna.R; this file
# is ASCII-clean and all Unicode inputs come from the fixture.
#
# The corpus names, for every row, each rule the row breaks, so the right answer
# is known for every row under every combination of the three flags, not only
# under the strict profile. CONTEXTO is not enforced and the corpus does not
# test it.

# The two rows that carry V4: a U-label may not begin with "xn--" when
# CheckHyphens is off (UTS #46 section 4.1, criterion 4). host_normalize() does
# not check that yet, so with check_hyphens = FALSE it accepts them. Same two
# rows in every shipped corpus. The rule is #16, which removes this exception.
.idna_v4_rows <- c("xn--xn--a--gua.pt", "xn--xn---epa")

test_that("host_normalize() is right on every IdnaTestV2 row and setting", {
  settings <- idna_settings()
  for (version in unicode_versions()) {
    df <- idna_corpus(version)
    # Guard against a silent parse failure masquerading as a pass.
    expect_gt(nrow(df), 6000L)

    strict <- sum(!is.na(idna_expected(df, settings[1L, ])))
    accepted <- character(0)
    runs <- lapply(seq_len(nrow(settings)), function(i) {
      c(as.list(settings[i, ]), unicode_version = version)
    })
    for (i in seq_along(runs)) {
      run <- runs[[i]]
      label <- paste(names(run), run, collapse = ", ")
      expected <- idna_expected(df, settings[i, ])
      # Each relaxed flag has rows of its own, or its setting tests nothing new.
      if (i > 1L) expect_gt(sum(!is.na(expected)), strict)
      got <- do.call(host_normalize, c(list(df$source), run))

      same <- ifelse(is.na(expected) | is.na(got),
                     is.na(expected) & is.na(got), expected == got)
      exceptions <- if (run$check_hyphens) character(0) else .idna_v4_rows
      expect_identical(
        sort(encodeString(df$source[!same]), method = "radix"),
        sort(exceptions, method = "radix"), info = label
      )

      # Every result is its own normal form under the same setting.
      result <- unique(got[!is.na(got)])
      again <- do.call(host_normalize, c(list(result), run))
      expect_identical(again, result, info = label)
      accepted <- union(accepted, result)
    }

    # The ToASCII forms not fed in yet, as a source or as a result. Each belongs
    # to a row that breaks a rule no flag relaxes, and breaks it too.
    unseen <- setdiff(df$to_ascii, c(accepted, df$source))
    expect_gt(length(unseen), 0L)
    for (run in runs) {
      got <- do.call(host_normalize, c(list(unseen), run))
      expect_identical(
        unseen[!is.na(got)], character(0),
        info = paste(names(run), run, collapse = ", ")
      )
    }
  }
})

test_that("cap_label_length = FALSE changes no IdnaTestV2 result", {
  # PUNY-usyzlrmo, contract section 8 (monotone). No corpus label reaches
  # 1024 octets, so lifting the cap must leave every row as it was, under
  # each combination of the other two flags it can be paired with.
  for (version in unicode_versions()) {
    df <- idna_corpus(version)
    for (check_hyphens in c(TRUE, FALSE)) {
      for (use_std3 in c(TRUE, FALSE)) {
        run <- function(cap) {
          host_normalize(df$source, check_hyphens = check_hyphens,
                         use_std3 = use_std3, verify_dns_length = FALSE,
                         unicode_version = version, cap_label_length = cap)
        }
        expect_identical(
          run(FALSE), run(TRUE),
          info = paste("check_hyphens", check_hyphens, "use_std3", use_std3,
                       "under Unicode", version)
        )
      }
    }
  }
})

# Pins the documented UTS-46-vs-IDNA2008 stance: host_normalize is UTS #46
# compatibility processing, not IDNA2008 conformance, so it ACCEPTS symbol
# code points that IDNA2008 / libidn-backed registry checks (e.g. punycode's
# puny_tld_check) reject. EURO SIGN (U+20AC) is "valid" under UTS #46 and must
# normalize, not return NA. Keep this file ASCII-clean: euros via \u escapes.
test_that("host_normalize accepts UTS-46-valid symbols IDNA2008 rejects", {
  # euro_host spells green.no with two EURO SIGN (U+20AC) code points
  euro_host <- "gr\u20ac\u20acn.no"
  expect_identical(host_normalize(euro_host), "xn--grn-l50aa.no")

  # The same name as a raw A-label round-trips and is idempotent under
  # host_normalize (already-encoded input is a fixed point).
  expect_identical(host_normalize("xn--grn-l50aa.no"), "xn--grn-l50aa.no")
})
