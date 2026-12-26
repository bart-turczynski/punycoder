# Canonical-host normalization contract fixtures.
# Seeds: dev/normalization-contract.md section 5. Source uses \u escapes so
# the file stays ASCII-clean for CRAN.

test_that("contract section 5 worked examples normalize as specified", {
  expect_identical(host_normalize("Example.COM"), "example.com")
  expect_identical(host_normalize("example.com."), "example.com.")
  # The umlaut host muenchen.de (with u-umlaut) maps to its A-label.
  expect_identical(host_normalize("m\u00fcnchen.de"), "xn--mnchen-3ya.de")
  expect_identical(host_normalize("xn--mnchen-3ya.de"), "xn--mnchen-3ya.de")
  # ACE prefix case is folded by UTS-46 mapping.
  expect_identical(host_normalize("XN--MNCHEN-3YA.de"), "xn--mnchen-3ya.de")
  # STD3 rejects "_".
  expect_identical(host_normalize("a_b.com"), NA_character_)
  # Leading dot -> empty label.
  expect_identical(host_normalize(".com"), NA_character_)
  # Consecutive dots -> empty label.
  expect_identical(host_normalize("a..b"), NA_character_)
  # IP literal is not rejected here; that is the caller's policy.
  expect_identical(host_normalize("1.2.3.4"), "1.2.3.4")
  expect_identical(host_normalize(""), NA_character_)
  expect_identical(host_normalize(NA_character_), NA_character_)
})

test_that("canonical fass.de keeps the sharp s (non-transitional)", {
  # Contract section 5 correction: non-transitional UTS-46 keeps U+00DF, so the
  # canonical output is the A-label xn--fa-hia.de (NOT the transitional
  # fass.de). This is the load-bearing transitional/non-transitional fixture.
  expect_identical(host_normalize("fa\u00df.de"), "xn--fa-hia.de")
  expect_identical(host_normalize("xn--fa-hia.de"), "xn--fa-hia.de")
})

test_that("a non-canonical A-label payload is rejected", {
  # An xn-- payload whose decoded U-label does not round-trip to the same
  # canonical A-label is rejected.
  expect_identical(host_normalize("xn--abc.com"), NA_character_)
})

test_that("V1 (NFC) holds for U-labels and is enforced on A-label payloads", {
  # Pins the invariant that lets validate_label() skip re-normalizing labels
  # that came straight from the split: NFC runs on the whole string before the
  # split, and U+002E is a safe break, so those labels are already NFC.
  #
  # "cafe" + U+0301 COMBINING ACUTE ACCENT is not NFC; whole-string NFC
  # composes it to U+00E9 before the label is ever validated, so the decomposed
  # spelling yields the same canonical host as the precomposed one.
  expect_identical(host_normalize("cafe\u0301.com"), "xn--caf-dma.com")
  expect_identical(host_normalize("caf\u00e9.com"), "xn--caf-dma.com")

  # A Punycode payload never goes through that pass, so V1 is still the
  # operative check there. xn--cafe-yvc is the A-label of the *decomposed*
  # sequence: it decodes to a non-NFC U-label and must be rejected, while the
  # A-label of the composed form is accepted unchanged.
  expect_identical(host_normalize("xn--cafe-yvc.com"), NA_character_)
  expect_identical(host_normalize("xn--caf-dma.com"), "xn--caf-dma.com")
})

test_that("the NFC quick check does not skip input that needs normalizing", {
  # nfc() short-circuits when UAX #15 NFC_Quick_Check says the input is already
  # normalized. That is an optimization the conformance corpus cannot localize:
  # a quick check that skips too much is silently wrong only on the input that
  # needed the pipeline. One case per way it can be wrong. Escapes rather than
  # literals throughout -- the spellings would otherwise look identical.

  # NFC_QC = Maybe: U+0301 may compose with what precedes it. Folding Maybe
  # into Yes would leave "cafe" + acute uncomposed, giving a different A-label
  # from the precomposed spelling.
  expect_identical(host_normalize("cafe\u0301.com"), "xn--caf-dma.com")
  expect_identical(host_normalize("caf\u00e9.com"), "xn--caf-dma.com")

  # NFC_QC = No: U+0340 COMBINING GRAVE TONE MARK is a canonical singleton for
  # U+0300, so "a" + U+0340 must normalize to U+00E0. Skipping it would encode
  # the deprecated character instead.
  expect_identical(host_normalize("a\u0340.com"), "xn--0ca.com")
  expect_identical(host_normalize("\u00e0.com"), "xn--0ca.com")

  # Canonical ORDER, which is not a property lookup at all. U+0316 (ccc 220)
  # before U+0334 (ccc 1) is out of canonical order, and BOTH marks are
  # NFC_QC=Yes -- so the property test passes them and only the combining-class
  # comparison can catch it. Marks that are NFC_QC=Maybe cannot test this: the
  # property test bails out first and the order test is never reached.
  expect_identical(
    host_normalize("a\u0316\u0334.com"),
    host_normalize("a\u0334\u0316.com")
  )
  expect_identical(host_normalize("a\u0316\u0334.com"), "xn--a-4cb3g.com")

  # The same invariant where both marks are NFC_QC=Maybe (ccc 230 before 220),
  # which exercises reordering inside the full pipeline rather than the check.
  expect_identical(
    host_normalize("a\u0301\u0323.com"),
    host_normalize("a\u0323\u0301.com")
  )
  expect_identical(host_normalize("a\u0301\u0323.com"), "xn--lsa752l.com")

  # Input already in NFC takes the skip and must come back untouched --
  # including a combining mark that composes with nothing, and a script with no
  # combining marks at all.
  expect_identical(host_normalize("x\u0301.com"), "xn--x-xbb.com")
  expect_identical(host_normalize("\u4e2d\u6587.com"), "xn--fiq228c.com")
})

test_that("canonical ordering is a stable sort by ccc within each mark run", {
  # UAX #15 D108/D109: within each maximal run of non-starters, reorder by
  # canonical combining class, keeping equal classes in input order. Expected
  # code points are derived by hand from those rules and encoded with
  # puny_encode(), which applies no normalization, so the expectation does not
  # come from the implementation under test. Base "x" and the digit "1" compose
  # with none of these marks, so composition leaves the reordered run alone.
  # ccc: U+0334/U+0335 = 1, U+031B = 216, U+0316/U+0317 = 220,
  #      U+0300/U+0301/U+0302 = 230.
  #
  # canonical_order() takes two paths: runs of up to 32 marks are insertion-
  # sorted, longer ones go to a counting sort. Each property below is pinned on
  # both sides of that threshold. Long runs exceed 63 octets as an A-label, so
  # they are checked with verify_dns_length = FALSE.
  expect_ordered <- function(input, expected) {
    host <- function(cps) paste0(intToUtf8(cps), ".com")
    expect_identical(
      host_normalize(host(input), verify_dns_length = FALSE),
      puny_encode(host(expected))
    )
  }
  ccc <- c(
    "334" = 1, "335" = 1, "31B" = 216, "316" = 220, "317" = 220,
    "300" = 230, "301" = 230, "302" = 230
  )
  # The rule itself, applied by hand: the marks of each class, in input order,
  # concatenated in increasing class order.
  by_class <- function(marks) {
    cls <- ccc[sprintf("%X", marks)]
    unlist(lapply(sort(unique(cls)), function(k) marks[cls == k]))
  }
  mixed <- c(0x301, 0x316, 0x300, 0x334, 0x317, 0x335, 0x302, 0x31B)

  # Mixed classes with ties at three classes; the run starts right after the
  # label's first code point, so marks move all the way to the left boundary.
  expect_ordered(
    c(0x78, mixed),
    c(0x78, 0x334, 0x335, 0x31B, 0x316, 0x317, 0x301, 0x300, 0x302)
  )

  # A starter bounds each run: nothing crosses the "1".
  expect_ordered(
    c(0x78, 0x301, 0x316, 0x31, 0x300, 0x334),
    c(0x78, 0x316, 0x301, 0x31, 0x334, 0x300)
  )

  # Out of order with ties at two classes, so stability decides the order
  # within each class: short path.
  expect_ordered(
    c(0x78, 0x302, 0x301, 0x316, 0x300, 0x317),
    c(0x78, 0x316, 0x317, 0x302, 0x301, 0x300)
  )

  # The same properties on the long path: 72 marks of mixed classes, eight
  # ties per position, then 65 marks where one ccc-220 mark at the end
  # reorders 64 ccc-230 ties that must keep their input order.
  long_mixed <- rep(mixed, 9)
  expect_length(long_mixed, 72L)
  expect_ordered(c(0x78, long_mixed), c(0x78, by_class(long_mixed)))

  long_ties <- c(rep(c(0x302, 0x301, 0x300, 0x301), 16), 0x316)
  expect_length(long_ties, 65L)
  expect_ordered(
    c(0x78, long_ties),
    c(0x78, 0x316, rep(c(0x302, 0x301, 0x300, 0x301), 16))
  )
})

test_that("a long combining-mark run is reordered in bounded time", {
  skip_on_cran()

  # PUNY-zyycvyhb. Alternating ccc 230 / 220 marks is the worst case for an
  # insertion sort, which took 7.1 s at 2e5 marks on an -O2 build and 31 s
  # under devtools::test. The bound is loose enough for an -O0 build on a
  # loaded machine, and is a smoke check, not a benchmark (see
  # test-performance.R).
  marks <- rep(c("\u0301", "\u0316"), length.out = 2e5)
  host <- paste0("a", paste(marks, collapse = ""))

  expect_lt(cpu_seconds(result <- host_normalize(host)), 3)
  expect_identical(result, NA_character_) # far past the DNS length limit

  # And the long path's output: with "x", which composes with neither mark,
  # 300 alternating marks come out as the 150 ccc-220 marks, then the 150
  # ccc-230 ones. 300 keeps the label under puny_encode()'s 1024-octet cap.
  long <- paste0("x", paste(marks[1:300], collapse = ""), ".com")
  expected <- paste0(
    "x", strrep("\u0316", 150), strrep("\u0301", 150), ".com"
  )
  expect_identical(
    host_normalize(long, verify_dns_length = FALSE),
    puny_encode(expected)
  )
})

test_that("mixed-case A-label payload normalizes via UTS-46 mapping", {
  # dev/normalization-contract.md section 5 lists "xn--MNCHEN-3ya.de" -> NA as
  # a "non-canonical A-label payload" row. That row is inconsistent with the
  # adjacent "XN--MNCHEN-3YA.de" -> valid row: UTS-46 mapping case-folds the
  # whole label before any canonical check, so both inputs map identically to
  # "xn--mnchen-3ya" and no single rule can accept one and reject the other.
  # We implement standard UTS-46 (both valid) and have flagged the contract
  # defect on PSLR-pwwtqowh; update this assertion if the contract is revised.
  expect_identical(host_normalize("xn--MNCHEN-3ya.de"), "xn--mnchen-3ya.de")
})

test_that("CheckBidi accepts valid RTL labels and rejects rule violations", {
  # U+0634 U+0628 U+0643 U+0629 = the Arabic word "network"; .com is LTR.
  expect_identical(
    host_normalize("\u0634\u0628\u0643\u0629.com"),
    "xn--ngbc5azd.com"
  )
  # An RTL label (starts with U+0627, an AL character) must not end in an L
  # character (rule 3).
  expect_identical(host_normalize("\u0627a.com"), NA_character_)
})

test_that("each class the Bidi and joiner rules allow is accepted", {
  # One valid name per class that no IdnaTestV2 row needs (RFC 5893 section 2,
  # RFC 5892 appendix A.1). A rule that is too strict refuses it (#25).
  accepted <- c(
    "ZWNJ after Joining_Type L" = "\U10ACD\u200C\u0628",
    "ZWNJ between Joining_Type D" = "\u0628\u200C\u0628",
    "ES in an RTL label" = "\u05D0-\u05D1",
    "ET in an RTL label" = "\u05D0\u0609\u05D1",
    "CS in an RTL label" = "\u05D0\u060C\u05D1",
    "EN in an LTR label" = "a1b.\u05D0",
    "ES in an LTR label" = "a-b.\u05D0",
    "ET in an LTR label" = "a\u20ACb.\u05D0",
    "CS in an LTR label" = "a\u060Cb.\u05D0",
    "ON in an LTR label" = "a\u00B7b.\u05D0",
    "BN in an LTR label" = "\u0915\u094D\u200C\u0937.\u05D0",
    "EN at the end of an LTR label" = "a1.\u05D0"
  )
  for (v in unicode_versions()) {
    got <- host_normalize(accepted, unicode_version = v)
    expect_identical(names(accepted)[is.na(got)], character(), info = v)
  }
})

test_that("CheckJoiners rejects context-free ZWNJ/ZWJ", {
  # U+200C = ZWNJ, U+200D = ZWJ. With no Virama and no joining context both
  # are invalid.
  expect_identical(host_normalize("a\u200cb.com"), NA_character_)
  expect_identical(host_normalize("a\u200db.com"), NA_character_)
})

test_that("CheckHyphens rejects leading, trailing, 3rd-4th hyphens", {
  expect_identical(host_normalize("-ab.com"), NA_character_)
  expect_identical(host_normalize("ab-.com"), NA_character_)
  expect_identical(host_normalize("ab--cd.com"), NA_character_)
})

test_that("a decoded label may not begin with xn-- when CheckHyphens is off", {
  # UTS #46 section 4.1, criterion 4 (IdnaTestV2 status V4, #16). These decode
  # to "xn--" + U+00E9, "xn--a-" + U+00E4 and "xn--_" + U+00E4. With
  # CheckHyphens on, criterion 2 refuses them for the "--" in positions 3 and 4.
  nested <- c("xn--xn---epa", "xn--xn--a--gua.pt", "a.XN--XN---EPA",
              "xn--xn--_-kra")
  # The controls differ from them in one thing each: "--" in positions 3 and 4
  # without the prefix, the prefix elsewhere in the label, no second prefix.
  fine <- c(host_normalize("yn--\u00e9", check_hyphens = FALSE),
            host_normalize("axn--\u00e9", check_hyphens = FALSE),
            "xn--bcher-kva")
  expect_false(anyNA(fine))
  for (std3 in c(TRUE, FALSE)) {
    for (dns in c(TRUE, FALSE)) {
      relaxed <- function(x, ...) {
        host_normalize(x, check_hyphens = FALSE, use_std3 = std3,
                       verify_dns_length = dns, ...)
      }
      label <- paste("use_std3", std3, "verify_dns_length", dns)
      expect_identical(relaxed(nested), rep(NA_character_, 4), info = label)
      expect_identical(relaxed(fine), fine, info = label)
      if (!dns) {
        expect_identical(relaxed(nested, cap_label_length = FALSE),
                         rep(NA_character_, 4), info = label)
      }
    }
  }
  expect_identical(host_normalize(nested), rep(NA_character_, 4))
})

test_that("host_normalize rejects ill-formed UTF-8 input", {
  # Step 1 of host_normalize_one rejects non-UTF-8 input up front, surfacing the
  # contract's NA-on-invalid signal rather than throwing.
  expect_identical(host_normalize(raw_utf8(0xFF)), NA_character_)
  expect_identical(host_normalize(raw_utf8(0xC0, 0x80)), NA_character_)
})

test_that("terminal-dot handling matches the contract", {
  expect_identical(host_normalize("."), NA_character_)
  expect_identical(host_normalize("example.com.."), NA_character_)
})

test_that("verify_dns_length = TRUE keeps rejecting empty labels", {
  # UTS #46 section 4.2 step 4 rejects an empty label (A4_2) and an empty domain
  # (A4_1) when VerifyDnsLength is on. That holds whatever the other two flags
  # say: leading, inner, doubled-trailing and bare empty labels stay NA. U+3002
  # IDEOGRAPHIC FULL STOP maps to U+002E, so it makes empty labels too. The b +
  # u-umlaut hosts are "buecher" spelled with U+00FC.
  empty_label_hosts <- c(
    "a..b.example", ".bücher.example", "a..bücher.example",
    "bücher.example..", ".", "", "。", "a。。b"
  )
  for (hyphens in c(TRUE, FALSE)) {
    for (std3 in c(TRUE, FALSE)) {
      expect_identical(
        host_normalize(empty_label_hosts, check_hyphens = hyphens,
                       use_std3 = std3, verify_dns_length = TRUE),
        rep(NA_character_, length(empty_label_hosts)),
        info = paste("check_hyphens", hyphens, "use_std3", std3)
      )
    }
  }

  # The single trailing root dot is the one empty label every profile keeps
  # (ADR-010), relaxed or not.
  expect_identical(
    host_normalize("bücher.example."), "xn--bcher-kva.example."
  )
  expect_identical(
    host_normalize("bücher.example.", check_hyphens = FALSE,
                   use_std3 = FALSE, verify_dns_length = FALSE),
    "xn--bcher-kva.example."
  )

  # "xn--" is an A-label with an empty payload, not an empty label: it fails
  # Processing (P4) and stays NA under every profile.
  expect_identical(
    host_normalize(c("xn--", "a.xn--.b"), check_hyphens = FALSE,
                   use_std3 = FALSE, verify_dns_length = FALSE),
    c(NA_character_, NA_character_)
  )
})

test_that("verify_dns_length = TRUE agrees with the length check it skips to", {
  # PUNY-ttjakmgu rejects a label or host before Punycode-encoding it when its
  # code point count alone rules out the 63/253-octet limits. The result must
  # be what encoding first and checking after gives, which is the
  # verify_dns_length = FALSE output put through the same limits. Every input
  # here has no empty label, so the flag differs on length alone.
  dns_limited <- function(x) {
    out <- host_normalize(x, verify_dns_length = FALSE)
    core <- sub("[.]$", "", out)
    labels <- strsplit(core, ".", fixed = TRUE)
    ok <- !is.na(out) & nchar(core, "bytes") <= 253L & vapply(
      labels, function(l) all(nchar(l, "bytes") <= 63L), logical(1)
    )
    ifelse(ok, out, NA_character_)
  }

  # Around the 63-octet label: k ASCII letters then one non-ASCII code point
  # encodes to 4 + k + 1 + its digits, so the sweep crosses 63 octets. Then
  # all-non-ASCII labels of 55-65 code points, ASCII ones of 60-66, and the
  # same with a mapped (fullwidth) and an ignored (soft hyphen) code point,
  # which mapping turns into one or zero code points.
  hangul <- intToUtf8(0xAC00 + 0:69, multiple = TRUE)
  labels <- c(
    vapply(50:62, function(k) paste0(strrep("a", k), "\u00fc"), ""),
    vapply(55:65, function(n) paste(hangul[seq_len(n)], collapse = ""), ""),
    vapply(55:65, function(n) strrep("\u00fc", n), ""),
    vapply(60:66, function(n) strrep("a", n), ""),
    paste0(strrep("a", 62), "\uff41"),
    paste0(strrep("a", 63), "\u00ad"),
    paste0(strrep("a", 54), "\u00ad\u00fc"),
    # Decomposed u + U+0308 composes to one code point under NFC, so these
    # are 110-120 code points as typed and 55-60 as encoded; 57 encodes to
    # exactly 63 octets.
    vapply(55:60, function(n) strrep("u\u0308", n), ""),
    # U+00A1 encodes one octet shorter than U+00FC, so 58 of them make a
    # valid 63-octet label: the largest non-ASCII label the early bound must
    # still let through. 59 gives 64 octets.
    vapply(57:59, function(n) strrep("\u00a1", n), ""),
    # U+FB03 maps to "ffi", three code points for one, across 59.
    vapply(17:21, function(k) paste0(strrep("\ufb03", k), "\u00fc"), ""),
    # Over 59 and under 253: only the label bound can reject these early.
    vapply(c(60L, 120L, 250L), function(n) {
      intToUtf8(0xAC00 + seq_len(n) - 1L)
    }, "")
  )
  hosts <- c(labels, paste0(labels, ".example"), paste0(labels, ".example."))

  # Around the 253-octet host, in 50-character labels: ASCII only, with a
  # non-ASCII label, and with ignored code points that take a host over 253
  # code points before mapping and back under it after.
  fifty <- strrep("b", 50)
  for (tail_len in 45:52) {
    stem <- paste(rep(fifty, 4), collapse = ".")
    hosts <- c(
      hosts,
      paste(stem, strrep("c", tail_len), sep = "."),
      paste(stem, paste0(strrep("c", tail_len - 10), "\u00fc"), sep = "."),
      paste(
        stem, paste0(strrep("c", tail_len), strrep("\u00ad", 8)),
        sep = "."
      ),
      paste(stem, paste0(strrep("c", tail_len), strrep("\ufb03", 2)), sep = ".")
    )
  }
  # Decomposed u + U+0308 again, this time across 253: over it as typed and
  # mapped, under it after NFC, and still valid once encoded.
  nfc_hosts <- vapply(24:34, function(k) {
    paste(stem, paste0(strrep("c", k), strrep("u\u0308", 10)), sep = ".")
  }, "")
  expect_true(any(
    nchar(nfc_hosts) > 253L & !is.na(host_normalize(nfc_hosts))
  ))
  hosts <- c(hosts, nfc_hosts)

  expect_identical(host_normalize(hosts), dns_limited(hosts))
  # The sweep has to straddle both limits to mean anything.
  expect_true(anyNA(host_normalize(hosts)))
  expect_true(any(nchar(host_normalize(hosts[seq_along(labels)])) == 63L,
                  na.rm = TRUE))
  expect_true(any(nchar(host_normalize(hosts)) == 253L, na.rm = TRUE))
})

test_that("verify_dns_length = FALSE keeps empty labels (UTS #46 4.2 step 4)", {
  # ToASCII checks for empty labels only when VerifyDnsLength is true, so with
  # it off a leading, inner, trailing or repeated empty label converts and is
  # kept. Every expected value below matches Node 26's url.domainToASCII().
  hosts <- c(
    "a..b.example", ".bücher.example", "a..bücher.example",
    "bücher.example..", "bücher.example.", "...a..", "。a"
  )
  expected <- c(
    "a..b.example", ".xn--bcher-kva.example", "a..xn--bcher-kva.example",
    "xn--bcher-kva.example..", "xn--bcher-kva.example.", "...a..", ".a"
  )
  expect_identical(
    host_normalize(hosts, check_hyphens = FALSE, use_std3 = FALSE,
                   verify_dns_length = FALSE),
    expected
  )
  # Relaxing VerifyDnsLength alone is enough; the other two flags are unrelated.
  expect_identical(host_normalize(hosts, verify_dns_length = FALSE), expected)

  # "" and "." are the empty domain and a domain of two empty labels. The
  # IdnaTestV2 rows for them carry only [A4_1, A4_2], and their toAsciiN is ""
  # and "." -- so they convert to themselves rather than to NA.
  expect_identical(
    host_normalize(c("", ".", "。"), verify_dns_length = FALSE),
    c("", ".", ".")
  )
  expect_identical(
    host_normalize(c("", "."), check_hyphens = FALSE, use_std3 = FALSE,
                   verify_dns_length = FALSE),
    c("", ".")
  )

  # The other checks still apply to the non-empty labels around them.
  expect_identical(
    host_normalize("a..b_c", verify_dns_length = FALSE), NA_character_
  )
  expect_identical(
    host_normalize("a..-b", verify_dns_length = FALSE), NA_character_
  )
  # An empty label in a Bidi domain is not itself checked (UTS #46 section 4.1
  # applies its criteria to non-empty labels); U+05D0 is HEBREW LETTER ALEF.
  expect_identical(
    host_normalize("א..com", verify_dns_length = FALSE), "xn--4db..com"
  )
})

test_that("verify_dns_length = FALSE caps A-labels at 1024 octets", {
  # PUNY-pcjmitrh. The decoder refuses an xn-- label over 1024 octets, so an
  # encoder output past that length came back NA when normalized again. The
  # encode side now applies the same cap. U+00E9 then 1015 "a" encodes to
  # exactly 1024 octets; one more "a" encodes to 1025.
  relaxed <- function(x) host_normalize(x, verify_dns_length = FALSE)
  at_cap <- paste0("é", strrep("a", 1015L))
  over_cap <- paste0("é", strrep("a", 1016L))

  first <- relaxed(at_cap)
  expect_identical(nchar(first), 1024L)
  expect_identical(relaxed(first), first)
  host <- paste0(first, ".example")
  expect_identical(relaxed(host), host)

  # Over the cap the first pass is NA, so a second pass has nothing to undo.
  # over_cap is 1017 code points, within the 1020 that may encode to 1024
  # octets, so the check on the encoder's output is what rejects it.
  expect_identical(relaxed(over_cap), NA_character_)
  expect_identical(relaxed(relaxed(over_cap)), relaxed(over_cap))
  # Past 1020 code points the >= 4 + n bound rejects a label before encoding;
  # test-performance.R pins that it never reaches the encoder.
  expect_identical(relaxed(paste0("é", strrep("a", 1020L))), NA_character_)
  # One label over the cap makes the whole host NA.
  expect_identical(relaxed(paste0(over_cap, ".example")), NA_character_)

  # The decoder's own cap: an xn-- input over 1024 octets is NA, even the
  # canonical 1025-octet A-label of over_cap, which every other check would
  # accept. puny_encode() no longer emits it (PUNY-rsnffxky), so it is spelled
  # out from at_cap's: one more basic "a", and the delta suffix "-9c1g" becomes
  # "-9f1g". Both were checked against Python's RFC 3492 "punycode" codec.
  expect_identical(first, paste0("xn--", strrep("a", 1015L), "-9c1g"))
  over_alabel <- paste0(sub("-9c1g$", "", first), "a-9f1g")
  expect_identical(over_alabel, paste0("xn--", strrep("a", 1016L), "-9f1g"))
  expect_identical(relaxed(over_alabel), NA_character_)

  # An ASCII label is not encoded, so it is not capped, and stays idempotent.
  ascii <- strrep("a", 2000L)
  expect_identical(relaxed(ascii), ascii)
})

test_that("cap_label_length = FALSE converts A-labels over 1024 octets", {
  # PUNY-usyzlrmo. The opt-in uncapped profile, for callers (rurl) that follow
  # UTS #46 ToASCII with VerifyDnsLength off for labels of any length. The
  # U-label and its xn-- spelling, alone and in a mixed host, give the same
  # A-label, which the default profile refuses.
  capped <- function(x) host_normalize(x, verify_dns_length = FALSE)
  uncapped <- function(x) {
    host_normalize(x, verify_dns_length = FALSE, cap_label_length = FALSE)
  }
  ulabel <- paste0("é", strrep("a", 1016L))
  # The canonical 1025-octet A-label, as in the capped test above.
  alabel <- paste0("xn--", strrep("a", 1016L), "-9f1g")

  expect_identical(uncapped(ulabel), alabel)
  expect_identical(uncapped(alabel), alabel)
  expect_identical(capped(ulabel), NA_character_)
  expect_identical(capped(alabel), NA_character_)

  # Mixed hosts: a U-label beside the over-long label, in either spelling.
  expected <- paste0("xn--9ca.", alabel, ".com")
  expect_identical(uncapped(paste0("é.", ulabel, ".com")), expected)
  expect_identical(uncapped(paste0("é.", alabel, ".com")), expected)
  expect_identical(uncapped(expected), expected)
  expect_identical(capped(paste0("é.", alabel, ".com")), NA_character_)

  # Results the capped profile gives are unchanged.
  short <- c(
    "example.com", "münchen.de", "a..b", paste0("é", strrep("a", 1015L))
  )
  expect_identical(uncapped(short), capped(short))
})

test_that("cap_label_length = FALSE stops at 16384 octets, both ways", {
  # PUNY-usyzlrmo. The ceiling bounds the decoder's O(n^2) insert loop; the
  # encode side applies it too, so the profile stays idempotent. U+00E9 then
  # 16374 "a" encodes to exactly 16384 octets; one more "a" to 16385. Both
  # A-labels were checked against Python's RFC 3492 "punycode" codec.
  uncapped <- function(x) {
    host_normalize(x, verify_dns_length = FALSE, cap_label_length = FALSE)
  }
  at_ceiling <- paste0("é", strrep("a", 16374L))
  over_ceiling <- paste0("é", strrep("a", 16375L))

  first <- uncapped(at_ceiling)
  expect_identical(first, paste0("xn--", strrep("a", 16374L), "-9t71l"))
  expect_identical(nchar(first), 16384L)
  expect_identical(uncapped(first), first)

  expect_identical(uncapped(over_ceiling), NA_character_)
  over_alabel <- paste0("xn--", strrep("a", 16375L), "-9w71l")
  expect_identical(uncapped(over_alabel), NA_character_)
})

test_that("Punycode arithmetic stops at 2^31 - 1, as browsers' does", {
  # PUNY-usyzlrmo. RFC 3492 leaves the integer size open; punycode.js, ICU
  # and ada overflow past 2^31 - 1, and labels under the uncapped profile are
  # long enough to get there. "a" x 10660 then U+3134A encodes in
  # punycode.js to the A-label below; with one more "a" it throws "Overflow:
  # input needs wider integers to process". The over-bound A-label is the one
  # Python's arbitrary-precision codec gives.
  uncapped <- function(x) {
    host_normalize(x, verify_dns_length = FALSE, cap_label_length = FALSE)
  }
  last <- intToUtf8(0x3134AL)
  at_bound <- paste0("xn--", strrep("a", 10660L), "-n143046o")
  expect_identical(uncapped(paste0(strrep("a", 10660L), last)), at_bound)
  expect_identical(uncapped(at_bound), at_bound)

  expect_identical(uncapped(paste0(strrep("a", 10661L), last)), NA_character_)
  over_bound <- paste0("xn--", strrep("a", 10661L), "-hh99146o")
  expect_identical(uncapped(over_bound), NA_character_)

  # The encoder bounds each delta, the decoder i = oldi + delta. This label's
  # last delta fits, so it encodes (punycode.js gives the A-label below), but
  # decoding it overflows (punycode.js throws too). The profile must not emit
  # what it cannot read back.
  near <- paste0(strrep("a", 10665L), "é", intToUtf8(0x31351L))
  expect_identical(uncapped(near), NA_character_)
  near_alabel <- paste0("xn--", strrep("a", 10665L), "-z663g99604043a")
  expect_identical(uncapped(near_alabel), NA_character_)
})

test_that("cap_label_length = FALSE requires verify_dns_length = FALSE", {
  # With VerifyDnsLength on every label is at most 63 octets, so the flag
  # would change nothing but the profile token.
  msg <- "cap_label_length = FALSE requires verify_dns_length = FALSE"
  expect_error(host_normalize("a", cap_label_length = FALSE), msg)
  expect_error(normalization_profile_info(cap_label_length = FALSE), msg)
  expect_error(host_normalize("a", cap_label_length = NA),
               "cap_label_length must be")
  # Each flag is checked before the combination.
  expect_error(
    host_normalize("a", verify_dns_length = NA, cap_label_length = FALSE),
    "verify_dns_length must be"
  )
})

test_that("use_std3 = FALSE keeps non-LDH ASCII in an xn-- basic part", {
  # IdnaTestV2 rows whose only toASCII error is U1 (V3 too for the last two):
  # the literal basic part of an xn-- label holds "," or "?", and toAsciiN is
  # the input itself (PUNY-nqbqcgow).
  u1 <- c("xn--8,-g9oy26fzu4d.xn--kmb6733w", "xn--88e732c.xn--1-?-pzc",
          "xn--88e732c.xn--1-?-lzc", "xn--?-fwsr13r.xn--1chz659f")
  v3_u1 <- c("8ss.xn---?-261a", "xn--8-qfa.xn---?-261a")
  # The output is the input: the non-LDH code point stays literal and visible,
  # as Bootstring inserts only code points >= 0x80.
  expect_identical(host_normalize(u1, use_std3 = FALSE), u1)
  expect_identical(
    host_normalize(v3_u1, use_std3 = FALSE, check_hyphens = FALSE), v3_u1
  )
  # Relaxing VerifyDnsLength as well changes nothing.
  expect_identical(
    host_normalize(c(u1, v3_u1), check_hyphens = FALSE, use_std3 = FALSE,
                   verify_dns_length = FALSE),
    c(u1, v3_u1)
  )

  # Control: with UseSTD3ASCIIRules on, mapping rejects all six first.
  for (hyphens in c(TRUE, FALSE)) {
    for (dns in c(TRUE, FALSE)) {
      expect_identical(
        host_normalize(c(u1, v3_u1), check_hyphens = hyphens,
                       verify_dns_length = dns),
        rep(NA_character_, 6),
        info = paste("check_hyphens", hyphens, "verify_dns_length", dns)
      )
    }
  }
  # The V3 rows still need CheckHyphens off.
  expect_identical(
    host_normalize(v3_u1, use_std3 = FALSE), rep(NA_character_, 2)
  )

  # Edge inputs stay NA under every flag set: a non-LDH basic part with an
  # empty Bootstring payload ("?" re-encodes to itself, not to "xn--?-"), the
  # bare prefix, and a basic part holding non-ASCII (UTS #46 makes it an
  # error). These pin the outcome only: the re-encode compare rejects a
  # non-ASCII A-label on its own, so they do not single out the decoder's
  # >= 0x80 guard, which nothing reachable from R can.
  edge <- c("xn--?-", "xn--", "xn--bücher-kva", "xn--ü-kva")
  for (std3 in c(TRUE, FALSE)) {
    for (hyphens in c(TRUE, FALSE)) {
      for (dns in c(TRUE, FALSE)) {
        expect_identical(
          host_normalize(edge, check_hyphens = hyphens, use_std3 = std3,
                         verify_dns_length = dns),
          rep(NA_character_, 4),
          info = paste(std3, hyphens, dns)
        )
      }
    }
  }

  # The U-label form encodes to the corpus A-label under use_std3 = FALSE, and
  # normalizing that output again is a fixed point.
  # Built from code points: in a non-UTF-8 locale R's parser double-encodes a
  # literal's non-ASCII text when it also holds a \U escape (PUNY-slkxnbzu).
  ulabel <- intToUtf8(c(0x61A1, 0x3F, 0x2D14, 0x2E, 0x102EE, 0x2260))
  alabel <- host_normalize(ulabel, use_std3 = FALSE)
  expect_identical(alabel, "xn--?-fwsr13r.xn--1chz659f")
  expect_identical(host_normalize(alabel, use_std3 = FALSE), alabel)
})

test_that("use_std3 = FALSE lets in any ASCII that a character maps to", {
  # UTS #46 leaves ASCII to the caller here, and the help says so (#35).
  x <- c("a\uff0fb.test", "a\uff20b.test", "a.test\uff1a80", "a\u2100b.test",
         "a\u3000b.test")
  expect_identical(
    host_normalize(x, use_std3 = FALSE),
    c("a/b.test", "a@b.test", "a.test:80", "aa/cb.test", "a b.test")
  )
  expect_identical(host_normalize(x), rep(NA_character_, length(x)))
})

test_that("host_normalize is vectorized and preserves names", {
  x <- c(a = "Example.COM", b = NA, c = "a_b.com")
  out <- host_normalize(x)
  expect_identical(
    out,
    c(a = "example.com", b = NA_character_, c = NA_character_)
  )
  expect_named(out, c("a", "b", "c"))
  expect_length(host_normalize(character(0)), 0L)
})

test_that("host_normalize validates its arguments", {
  expect_error(host_normalize(1L), "must be a character vector")
  expect_error(host_normalize("x", check_hyphens = NA), "check_hyphens must be")
  expect_error(
    host_normalize("x", use_std3 = c(TRUE, FALSE)), "use_std3 must be"
  )
  expect_error(
    host_normalize("x", verify_dns_length = 1L), "verify_dns_length must be"
  )
})

test_that("host_normalize relaxes exactly the named UTS #46 flag", {
  # use_std3: "_" is STD3-disallowed-but-valid; default rejects, flag admits it.
  expect_identical(host_normalize("a_b.com"), NA_character_)
  expect_identical(host_normalize("a_b.com", use_std3 = FALSE), "a_b.com")

  # check_hyphens: leading/trailing hyphen and "--" in 3rd/4th positions.
  expect_identical(host_normalize("-lead.com"), NA_character_)
  expect_identical(
    host_normalize("-lead.com", check_hyphens = FALSE), "-lead.com"
  )
  expect_identical(host_normalize("trail-.com"), NA_character_)
  expect_identical(
    host_normalize("ab--cd.com", check_hyphens = FALSE), "ab--cd.com"
  )

  # verify_dns_length: a label over 63 octets, host within other limits.
  long_label <- strrep("a", 64L)
  long_host <- paste0(long_label, ".com")
  expect_identical(host_normalize(long_host), NA_character_)
  expect_identical(
    host_normalize(long_host, verify_dns_length = FALSE), long_host
  )

  # Each flag is independent: relaxing one does not relax the others.
  expect_identical(
    host_normalize("a_b.com", check_hyphens = FALSE), NA_character_
  )
  expect_identical(host_normalize("-lead.com", use_std3 = FALSE), NA_character_)
})

test_that("relaxing a flag never changes an already-accepted result", {
  accepted <- c("Example.COM", "münchen.de", "example.com.", "a.b.c")
  strict <- host_normalize(accepted)
  relaxed <- host_normalize(
    accepted, check_hyphens = FALSE, use_std3 = FALSE, verify_dns_length = FALSE
  )
  expect_identical(relaxed, strict)
})

test_that("normalization_profile_info reports the ratified profile identity", {
  info <- normalization_profile_info()
  expect_s3_class(info, "data.frame")
  expect_identical(nrow(info), 1L)
  expect_named(info, c(
    "profile", "unicode_version", "idna", "transitional", "use_std3",
    "check_hyphens", "check_bidi", "check_joiners", "verify_dns_length",
    "label_length_cap", "backend"
  ))
  expect_identical(info$profile, "uts46-nontransitional-std3-v7")
  # Hardcoded on purpose: the pin is profile identity, so moving it must be a
  # deliberate edit here and in dev/normalization-contract.md, never something a
  # newly shipped version can do on its own (ADR-016, ADR-017).
  expect_identical(info$unicode_version, "18.0.0")
  expect_identical(info$idna, "uts46")
  expect_false(info$transitional)
  expect_true(info$use_std3)
  expect_true(info$check_hyphens)
  expect_true(info$check_bidi)
  expect_true(info$check_joiners)
  expect_true(info$verify_dns_length)
  expect_identical(info$label_length_cap, 1024L)
})

test_that("normalization_profile_info reports identity for a flag set", {
  # Each knob is reflected in its own column.
  expect_false(normalization_profile_info(check_hyphens = FALSE)$check_hyphens)
  expect_false(normalization_profile_info(use_std3 = FALSE)$use_std3)
  expect_false(
    normalization_profile_info(verify_dns_length = FALSE)$verify_dns_length
  )
  expect_identical(
    normalization_profile_info(verify_dns_length = FALSE)$label_length_cap,
    1024L
  )
  expect_identical(
    normalization_profile_info(
      verify_dns_length = FALSE, cap_label_length = FALSE
    )$label_length_cap,
    16384L
  )

  # Fixed (non-knob) columns never move.
  relaxed <- normalization_profile_info(
    check_hyphens = FALSE, use_std3 = FALSE, verify_dns_length = FALSE
  )
  expect_false(relaxed$transitional)
  expect_true(relaxed$check_bidi)
  expect_true(relaxed$check_joiners)
})

test_that("profile token is stable for defaults, distinct per flag set", {
  # The default call yields the bare token at the current profile revision. It
  # went -v1 -> -v2 when the pin moved to 17.0.0 (ADR-017): the bare token is
  # default-relative, so leaving it at -v1 would have let one string denote two
  # different normalizations across that release.
  expect_identical(
    normalization_profile_info()$profile, "uts46-nontransitional-std3-v7"
  )

  # Any deviation appends a deterministic, fixed-order tag.
  expect_identical(
    normalization_profile_info(check_hyphens = FALSE)$profile,
    "uts46-nontransitional-std3-v7+no-check-hyphens"
  )
  expect_identical(
    normalization_profile_info(use_std3 = FALSE)$profile,
    "uts46-nontransitional-std3-v7+no-std3"
  )
  expect_identical(
    normalization_profile_info(verify_dns_length = FALSE)$profile,
    "uts46-nontransitional-std3-v7+no-verify-dns-length"
  )
  expect_identical(
    normalization_profile_info(
      check_hyphens = FALSE, use_std3 = FALSE, verify_dns_length = FALSE
    )$profile,
    paste0(
      "uts46-nontransitional-std3-v7",
      "+no-check-hyphens+no-std3+no-verify-dns-length"
    )
  )
  expect_identical(
    normalization_profile_info(
      verify_dns_length = FALSE, cap_label_length = FALSE
    )$profile,
    "uts46-nontransitional-std3-v7+no-verify-dns-length+no-label-cap"
  )

  # Distinct flag sets never collide on the token.
  tokens <- vapply(
    list(
      normalization_profile_info(),
      normalization_profile_info(check_hyphens = FALSE),
      normalization_profile_info(use_std3 = FALSE),
      normalization_profile_info(verify_dns_length = FALSE),
      normalization_profile_info(
        verify_dns_length = FALSE, cap_label_length = FALSE
      )
    ),
    function(info) info$profile, character(1)
  )
  expect_identical(anyDuplicated(tokens), 0L)
})

test_that("normalization_profile_info validates its flag arguments", {
  expect_error(
    normalization_profile_info(check_hyphens = NA), "check_hyphens must be"
  )
  expect_error(
    normalization_profile_info(use_std3 = c(TRUE, FALSE)), "use_std3 must be"
  )
  expect_error(
    normalization_profile_info(verify_dns_length = 1L),
    "verify_dns_length must be"
  )
})

test_that("a setting that carries attributes counts as a plain one", {
  # opts["use_std3"], say: its name would become the row's or a column's (#39).
  carry <- list(
    function(x, name) stats::setNames(x, name),
    function(x, name) matrix(x, 1L, 1L, dimnames = list("row", name))
  )
  for (f in carry) {
    expect_identical(
      normalization_profile_info(
        check_hyphens = f(FALSE, "x"), use_std3 = f(FALSE, "check_joiners"),
        verify_dns_length = f(FALSE, "y"), unicode_version = f("16.0.0", "z"),
        cap_label_length = f(FALSE, "profile")
      ),
      normalization_profile_info(FALSE, FALSE, FALSE, "16.0.0", FALSE)
    )
    expect_identical(
      host_normalize(c("a_b.com", "-a.com"), use_std3 = f(FALSE, "x")),
      c("a_b.com", NA)
    )
  }

  # `[[` keeps the class "Date", which has a `!` of its own.
  no <- structure(FALSE, class = "Date")
  expect_identical(
    normalization_profile_info(no, no, no, cap_label_length = no),
    normalization_profile_info(FALSE, FALSE, FALSE, cap_label_length = FALSE)
  )
  expect_identical(host_normalize("a_b.com", use_std3 = no), "a_b.com")
})

# --- Unicode table fast paths (PUNY-zgaqusnu) -------------------------------
# The table accessors in src/unicode_tables.cpp answer ASCII without a binary
# search: the tables that cover ASCII (UTS-46 mapping, Bidi_Class) through a
# two-stage trie, the rest through a bounds test against their own first listed
# code point. Every one of those constants and arrays is DERIVED in
# data-raw/generate_unicode_tables.R from the UCD data, so no fast path can
# disagree with the data by construction.
#
# These tests exist to catch a break in that construction -- a hand-edited
# boundary, an off-by-one in an emitted table -- which would otherwise show up
# only as a wrong answer on one code point. They assert the UTS-46 spec, not a
# snapshot of the tables.

test_that("every ASCII code point maps per UTS-46", {
  # Exhaustive over ASCII. NUL is excluded: R strings cannot
  # carry an embedded zero byte, so it is unreachable through this surface.
  cps <- 1:127
  mid <- vapply(cps, intToUtf8, character(1))
  got <- host_normalize(paste0("a", mid, "b.com"))

  # Under the strict profile ASCII is LDH-only, with A-Z case-folded by
  # mapping and U+002E splitting the label.
  lower <- chartr(
    paste(LETTERS, collapse = ""), paste(letters, collapse = ""), mid
  )
  ldh <- grepl("^[a-z0-9-]$", lower)
  expected <- ifelse(ldh, paste0("a", lower, "b.com"), NA_character_)
  expected[cps == utf8ToInt(".")] <- "a.b.com"

  expect_identical(got, expected)

  # A-Z must actually be folded, not merely accepted.
  upper <- LETTERS
  expect_identical(
    host_normalize(paste0("a", upper, "b.com")),
    paste0("a", letters, "b.com")
  )
})

test_that("ASCII characters have their Bidi_Class", {
  # An Arabic label makes the whole domain a Bidi domain, so CheckBidi runs and
  # reads Bidi_Class for the ASCII characters of every other label too.
  # Digits are EN, letters L, hyphen ES.
  arabic <- "\u0645\u062b\u0627\u0644" # "mithal", Arabic script (Bidi AL)
  expect_false(is.na(host_normalize(paste0(arabic, ".com"))))
  # RFC 5893 rule 2 admits EN in an RTL label; rule 3 requires it to end in
  # R/AL/EN/AN, so a trailing ASCII digit is accepted.
  expect_false(is.na(host_normalize(paste0(arabic, "1.com"))))
  # Rule 6: an LTR label in a Bidi domain may not end in a hyphen (ES). With
  # CheckHyphens on, that check would refuse the label first, whatever the
  # Bidi rule says; the control shows that only the Arabic label matters.
  expect_identical(
    host_normalize(paste0(arabic, ".ex-.com"), check_hyphens = FALSE),
    NA_character_
  )
  expect_identical(
    host_normalize("ex-.com", check_hyphens = FALSE), "ex-.com"
  )
})

test_that("code points at the derived table bounds keep their properties", {
  # U+00C0 is the first code point with a canonical decomposition (DECOMP_FIRST)
  # and U+0300 the first with a nonzero combining class (CCC_FIRST) and the
  # smallest second element of any composition pair (COMP_B_FIRST). A guard
  # that were off by one here would silently stop composing.
  expect_identical(
    host_normalize("A\u0300.com"), # A + combining grave, composes under NFC
    host_normalize("\u00c0.com")   # precomposed A-grave
  )
  expect_identical(host_normalize("\u00c0.com"), "xn--0ca.com")

  # U+0301 (ccc 230) must still reorder/compose after the guard.
  expect_identical(
    host_normalize("e\u0301.com"),
    host_normalize("\u00e9.com")
  )

  # V6 (label must not begin with a combining mark) still fires: U+0300 is the
  # first entry of the combining-mark table (MARK_FIRST).
  expect_identical(host_normalize("\u0300abc.com"), NA_character_)
})
