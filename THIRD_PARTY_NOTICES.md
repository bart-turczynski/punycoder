# Third-Party Notices and Acknowledgments

Project: punycoder\
Copyright (c) 2026 Bart Turczynski\
Contact: bartek+punycoder@turczynski.pl

## Third-party libraries

- Rcpp (`Imports`, `LinkingTo`): used for the R/C++ interface layer.
  - Homepage: https://cran.r-project.org/package=Rcpp
  - License: GPL (>= 2)
- GNU libidn2 (optional system dependency): used as an optional native
  punycode backend when available at build time.
  - Homepage: https://www.gnu.org/software/libidn/#libidn2
  - License: dual-licensed under LGPLv3+ or GPLv2+

## Unicode Character Database

- The canonical-host normalization tables in `src/unicode_tables.cpp`, and the
  differences of the older versions in `src/unicode_versions.cpp`, are
  mechanically derived from the Unicode Character Database (UCD) by
  `data-raw/generate_unicode_tables.R` (UnicodeData.txt,
  DerivedNormalizationProps.txt, DerivedBidiClass.txt, DerivedJoiningType.txt,
  and IdnaMappingTable.txt for UTS #46).
  - The tables: UCD version 18.0.0
    - Homepage: https://www.unicode.org/Public/18.0.0/
  - The differences: UCD versions 16.0.0 and 17.0.0
    - Homepage: https://www.unicode.org/Public/16.0.0/
    - Homepage: https://www.unicode.org/Public/17.0.0/
  - SHA-256 of every source file, those of the conformance files below included:
    `data-raw/unicode-files.sha256`
  - License: Unicode License v3 (`inst/COPYRIGHTS` has the text)
- `tests/testthat/fixtures/IdnaTestV2-<version>.txt.xz` are the official UTS #46
  conformance corpora, one per shipped Unicode version, from the Unicode
  Character Database, compressed but otherwise unchanged by
  `data-raw/fetch_idna_fixtures.R`. They are used by
  `tests/testthat/test-idna-conformance.R` to verify `host_normalize()` against
  the standard at each version it can normalize with, and are not installed with
  the package.
  - `IdnaTestV2-16.0.0.txt.xz`, version 16.0.0 (dated 2024-07-03)
    - Homepage: https://www.unicode.org/Public/idna/16.0.0/IdnaTestV2.txt
  - `IdnaTestV2-17.0.0.txt.xz`, version 17.0.0 (dated 2025-05-01)
    - Homepage: https://www.unicode.org/Public/17.0.0/idna/IdnaTestV2.txt
  - `IdnaTestV2-18.0.0.txt.xz`, version 18.0.0 (dated 2026-02-04)
    - Homepage: https://www.unicode.org/Public/18.0.0/idna/IdnaTestV2.txt
  - License: Unicode License v3 (`inst/COPYRIGHTS` has the text)
- `tests/testthat/fixtures/NormalizationTest-<version>.txt.xz` are the official
  UAX #15 conformance files, one per shipped Unicode version, from the Unicode
  Character Database. `data-raw/fetch_idna_fixtures.R` removes the comment at
  the end of each row, keeps the header with Unicode's notice, and compresses
  the result. They are used by `tests/testthat/test-nfc.R` and are not
  installed with the package.
  - `NormalizationTest-16.0.0.txt.xz`, version 16.0.0 (dated 2024-04-30)
    - Homepage: https://www.unicode.org/Public/16.0.0/ucd/NormalizationTest.txt
  - `NormalizationTest-17.0.0.txt.xz`, version 17.0.0 (dated 2025-06-30)
    - Homepage: https://www.unicode.org/Public/17.0.0/ucd/NormalizationTest.txt
  - `NormalizationTest-18.0.0.txt.xz`, version 18.0.0 (dated 2026-06-24)
    - Homepage: https://www.unicode.org/Public/18.0.0/ucd/NormalizationTest.txt
  - License: Unicode License v3 (`inst/COPYRIGHTS` has the text)

## Inspiration and compatibility notes

- This package is inspired by `urltools`.
- `punycoder` aims to provide a robust fix for punycode encode/decode issues
  that may arise in `urltools` workflows.
