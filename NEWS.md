# punycoder (development version)

## Breaking changes

* `host_normalize()` now uses Unicode 18.0.0 by default, not 17.0.0: a name with one of its new characters gets a value instead of `NA`. With `unicode_version = "17.0.0"`, UTF-8 text keeps its 1.3.0 result.

* In names with right-to-left text, `host_normalize()` refuses U+1B3A, U+1B3C and U+1B42 (Balinese) in right-to-left labels, and accepts them last in other labels, also after a symbol or hyphen (RFC 5893 §2).

* The profile token is now `uts46-nontransitional-std3-v7` (was `-v2`). Rebuild anything stored under the old one: the Unicode version changed, and so did some results with a flag set to `FALSE`.

* `normalization_profile_info()` has a new column before `backend`, `label_length_cap`: the longest `xn--` label where no DNS limit applies. Add it to rows saved under 1.3.0 before you `rbind()` them.

* `host_normalize(verify_dns_length = FALSE)` keeps empty labels: `""` and `a..b` come back as they are, not as `NA` (UTS #46 §4.2).

* `host_normalize(verify_dns_length = FALSE)` returns `NA` for a label whose `xn--` form is longer than 1024 octets; `cap_label_length = FALSE` allows 16384.

* `host_normalize(use_std3 = FALSE)` accepts an `xn--` label that holds other ASCII characters, such as `?` (UTS #46 `toAsciiN`).

* `host_normalize(check_hyphens = FALSE)` returns `NA` for a label that decodes to one starting with `xn--` (UTS #46 §4.1, criterion 4).

* `validate_domain(strict = TRUE)` counts the DNS limits, 63 octets per label and 253 per name, on the full `xn--` form: some non-ASCII names become invalid, some long ones valid (RFC 1035 §2.3.4).

* With `strict = TRUE`, `puny_encode()`, `puny_decode()` and `validate_domain()` refuse an `xn--` label that decodes to one starting or ending with a hyphen, such as `xn----bga` (RFC 5891 §4.2.3.1).

* `puny_encode()`, `puny_decode()` and `validate_domain()` refuse any name with a `:` as a URL, so remove a port first. With `strict = FALSE`, 1.3.0 accepted `bücher.example:80` and IPv6 addresses.

* `validate_domain()` reports URL-shaped input as `looks_like_url`. With `strict = FALSE` such input could pass; with `strict = TRUE` it had another code, mostly `ascii_domain_characters`.

* `validate_domain()` has other codes for some malformed `xn--` labels: `invalid_punycode_digit` for `xn---a`, `decoded_code_point_out_of_range` for a surrogate, `punycode_overflow` for a value past 2^31 - 1.

* `puny_encode()` refuses a name with a label whose `xn--` form is longer than 1024 octets, which `puny_decode()` refuses too.

* punycoder requires R 4.1.0 or later, up from 3.5.0, and Rcpp 1.0.10 or later, up from 1.0.0.

* The option `punycoder.encoding` is gone. It never had an effect.

## New features

* `validate_domain()` has a new argument, `idna2008`: `TRUE` also applies the lookup rules of IDNA2008, so `\u2603.de` is refused (RFC 5891 §5.4). The default, `FALSE`, changes no answer.

* `host_normalize(verify_dns_length = FALSE, cap_label_length = FALSE)` converts `xn--` labels up to 16384 octets instead of 1024, for callers that follow the WHATWG URL Standard.

* `puny_encode()` and `puny_decode()` keep the names of `x`, as `host_normalize()` does.

* An error of `puny_encode()` or `puny_decode()` ends with the position of the name that failed, unless there is only one.

* A call on many names can be interrupted, by hand or by `setTimeLimit()`; 1.3.0 ran to its end.

* A new Unicode version no longer retires the oldest one that punycoder ships: 16.0.0 stays selectable and is not deprecated.

* The installed package is smaller, although it holds one more Unicode version: older versions are stored as differences, and Unicode's test files are no longer installed.

* New `vignette("comparison")` compares punycoder with other Punycode libraries.

## Bug fixes

* `puny_encode()`, `puny_decode()` and `validate_domain()` accept `xn--` labels in capitals, such as `XN--P1AI`, by default; 1.3.0 did only with `strict = FALSE` (RFC 5891 §3.1).

* With `strict = FALSE`, `_` in an `xn--` label gets the same answer with and without libidn2: accepted in the literal part (`xn--foo_-epa`), refused among the Punycode digits (RFC 3492 §5).

* With `strict = FALSE`, an `xn--` label is refused when it stands for a surrogate (RFC 3629 §3) or its only hyphen follows the prefix, as in `xn---a` (RFC 3492 §6.2).

* In the C locale (`LC_ALL=C`), every function reads non-ASCII input as UTF-8. 1.3.0 gave `NA`, `FALSE` or an error, or returned a damaged name as valid, such as `b<c3><bc>cher.test`.

* On Windows in the C locale, no host is read as another one any more: 1.3.0 read `españa.com` as `espaC1a.com`, in every function.

* Text marked `latin1` with a byte that stands for no character is refused; 1.3.0 read `a\x81.com` as `a<81>.com`, or on Windows as `a\u0081.com`.

* Running out of memory is an error, not `NA` under `strict = FALSE` or an invalid name in `validate_domain()`; a result over 2 GB has its own error.

* `host_normalize()` no longer takes time that grows with the square of the length for long runs of combining marks or labels with many different characters.

* `host_normalize(verify_dns_length = FALSE)` needs about a quarter of the memory for a long name with many labels.

* `host_normalize()` refuses a label or name that is too long for DNS faster: it no longer encodes it first.

* `normalization_profile_info()` gives a flag that carries a name, as `opts["use_std3"]` does, the same row as a plain one.

* The error for URL-shaped input advises `rurl::get_host("https://example.com:80")`, a full address, which works with every version of rurl.

* A validation result prints a name with its control characters escaped, a line break as `\n`, and cuts it after 253 characters.

* Printing a validation result gives no warning under `options(OutDec = ",")`, and a part of its summary prints as a plain data frame.

* `rbind()` of validation summaries gives a plain data frame. 1.3.0 could print the total of one of them as that of all.

* No function writes `.Random.seed` into the workspace any more.

* punycoder installs with its in-tree backend where libidn2 is found but can't be used, for example one for another processor type.

* punycoder installs again with libidn2 older than 2.3.5 (Ubuntu 20.04 and 22.04, Debian 12), using its in-tree backend.

# punycoder 1.3.0

## Breaking changes

* The pinned Unicode version moved from 16.0.0 to 17.0.0 and the profile token to `uts46-nontransitional-std3-v2`; results only gain values, and token-keyed caches must re-key.

* punycoder ships the current and the previous Unicode version; a version is deprecated for one release cycle, still selectable, before it is dropped (ADR-017).

* `url_encode()`, `url_decode()` and `parse_url()`, deprecated in 1.2.0, are removed; use `rurl` for URLs, or pass the host to `host_normalize()`, `puny_encode()` or `puny_decode()`.

* `is_punycode()` and `is_idn()` now both return `FALSE`, with no warning, for input that is not well-formed UTF-8; `is_punycode()` used to return `TRUE`.

## New features

* `host_normalize()` and `normalization_profile_info()` gain `unicode_version`, and `unicode_versions()` lists the shipped versions; a non-default version appends `+unicode-<version>` to the token (ADR-016).

* `validate_domain()` results print a count header, stop after 10 domains and show each error's code; a new `summary()` method tallies errors by code.

* `host_normalise()` and `normalisation_profile_info()` are exported as British-spelling aliases of `host_normalize()` and `normalization_profile_info()` (`SEOR-qwomlgjd`).

## Bug fixes

* `URL:`, `BugReports:`, the documentation site (<https://bart-turczynski.gitlab.io/punycoder/>) and the vignette's tracker links moved from the suspended GitHub account to GitLab (PUNY-rsxtbbln).

* `puny_decode()` with the in-tree backend now rejects malformed A-labels (non-LDH literal characters, an empty `xn---` payload), so both backends agree on every input.

* `puny_encode()`, `puny_decode()` and `validate_domain()` transcode input to UTF-8 and mark Unicode output as UTF-8, so a Latin-1-marked host gets the same answer (#67).

## Performance

* `host_normalize()` returns input already in NFC untouched (UAX #15 quick check), about 1.2x faster on any mix of ASCII and non-ASCII hosts.

* `host_normalize()` looks up canonical composition through a trie, up to 1.05x faster on non-ASCII hosts.

* `host_normalize()` looks up four Unicode tables through two-stage tries, up to 1.25x faster on non-ASCII hosts, and the installed shared object is 64 KB smaller.

* `host_normalize()` answers ASCII without searching the Unicode tables: 1.75x faster on all-ASCII hosts, 1.12x on all-non-ASCII.

* `host_normalize()` is roughly 25-30% faster: labels from the label split are no longer re-normalized to NFC.

# punycoder 1.2.1

Maintenance release over the 1.2.0 development tag; the public API is unchanged.

* Unicode 17.0.0 tables ship alongside 16.0.0, unused by the public API, so normalization is unchanged; the installed shared object grows by about 250 KB (ADR-015).

# punycoder 1.2.0

## Breaking changes

* `host_normalize()` no longer takes a `strict` argument; it was inert, and the three flags below provide the relaxed variant.

## New features

* `host_normalize()` gains the UTS #46 flags `check_hyphens`, `use_std3` and `verify_dns_length`, each defaulting to `TRUE`; pass the same values to `normalization_profile_info()` for the matching profile.

## Deprecated

* `url_encode()`, `url_decode()` and `parse_url()` are deprecated with a warning and will be removed next release; use `rurl` for URL parsing, or pass the host to `host_normalize()`.

## Minor improvements

* `host_normalize()` is verified against UTS #46 IdnaTestV2 (16.0.0); a trailing root dot is accepted, unlike strict `VerifyDnsLength`.
* `puny_encode()` and `puny_decode()` reject URL-shaped input with a dedicated `looks_like_url` error pointing at `rurl::get_host()`; URLs were always rejected.

# punycoder 1.1.0

## New Features

* `host_normalize()` converts hostnames to a canonical comparison form under a pinned UTS-46 profile, returning lowercase A-labels or `NA`, on vendored Unicode 16.0.0 data with or without libidn2.
* `normalization_profile_info()` exposes the machine-readable profile identity (`profile`, `unicode_version`, and the profile parameters) for downstream reproducibility keys.

# punycoder 1.0.0

First CRAN release.

## Bug Fixes

* `puny_decode()` and the URL/domain decoders now bound label length in both strict and non-strict mode, rejecting oversized `xn--` labels that drove the fallback decoder into quadratic time.

## New Features

* Strict decoding now enforces RFC 5891 canonical A-label form (a decoded label must re-encode to itself); non-strict decoding stays lenient.
* Initial release of punycoder package
* Core punycode encoding and decoding functions (`puny_encode()`, `puny_decode()`)
* URL-aware processing functions (`url_encode()`, `url_decode()`, `parse_url()`)
* Domain validation and utility functions (`is_punycode()`, `is_idn()`, `validate_domain()`)
* Comprehensive test suite with RFC 3492 compliance testing
* High-performance C++ backend with Rcpp
* Vectorized operations for bulk processing
* Robust error handling and validation
* Complete documentation with vignettes
* Cross-platform: Windows, macOS and Linux.
