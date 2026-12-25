# punycoder (development version)

## Breaking changes

* The normalization profile token is now `uts46-nontransitional-std3-v3` (was `-v2`) because `verify_dns_length = FALSE` now keeps empty labels (below); default results are unchanged, but a key storing the token must be rebuilt (ADR-018).

* The profile token is now `uts46-nontransitional-std3-v4` because `host_normalize(use_std3 = FALSE)` now accepts `xn--` labels holding non-LDH ASCII such as `?`, per UTS #46 `toAsciiN` (`PUNY-nqbqcgow`).

* The profile token is now `uts46-nontransitional-std3-v5` because `host_normalize(verify_dns_length = FALSE)` now returns `NA` for a label whose A-label would exceed 1024 octets, so every result normalizes again (`PUNY-pcjmitrh`).

* The profile token is now `uts46-nontransitional-std3-v6` because `host_normalize(check_hyphens = FALSE)` now returns `NA` for a label whose decoded form begins with `xn--`, per UTS #46 §4.1 criterion 4 (#16).

* `host_normalize()` uses Unicode 18.0.0 by default (was 17.0.0) and accepts its new characters. The profile token is now `uts46-nontransitional-std3-v7`; `unicode_version` still takes `"17.0.0"` and `"16.0.0"` (#24).

* In names with right-to-left text, Unicode 18.0.0 refuses the Balinese signs U+1B3A, U+1B3C and U+1B42 in right-to-left labels, but lets them end others after a symbol or hyphen (RFC 5893 §2).

* `validate_domain()` reports URL-shaped input as `looks_like_url`: with `strict = FALSE` it was valid, with `strict = TRUE` it had another code, mostly `ascii_domain_characters` (#19).

* punycoder now requires R >= 4.1.0, up from 3.5.0 (`SEOR-wxelnnmt`).

* The option `punycoder.encoding` is gone; the package set it but never read it (#12).

## New features

* `host_normalize(verify_dns_length = FALSE, cap_label_length = FALSE)` converts A-labels up to 16384 octets instead of 1024, for WHATWG-style callers; the default is unchanged (`PUNY-usyzlrmo`).

* `normalization_profile_info()` gains a `label_length_cap` column, the longest A-label read or written where no DNS limit applies (`PUNY-usyzlrmo`).

* A new Unicode version no longer retires the oldest one that punycoder ships: 16.0.0 stays selectable and is not deprecated. The compiled library is smaller all the same (#22).

## Bug fixes

* `validate_domain(strict = TRUE)` counts the DNS limits, 63 octets per label and 253 per name, on the full `xn--` form, prefix included (RFC 1035 §2.3.4, #15).

* `puny_encode()`, `puny_decode()` and `validate_domain()` refuse any name with a `:` as a URL; under `strict = FALSE`, 1.3.0 accepted `1.2.3.4:80` and `bücher.example:80` (#32).

* With libidn2 and `strict = FALSE`, `puny_encode()`, `puny_decode()` and `validate_domain()` refuse an `xn--` label for a surrogate; 1.3.0 decoded it to ill-formed UTF-8 (RFC 3629 §3, #27).

* Under `strict = FALSE`, `puny_encode()`, `puny_decode()` and `validate_domain()` accept `_` in an `xn--` label (`xn--foo_-epa`) on every build; 1.3.0 did only with libidn2 (#21).

* With libidn2 and `strict = FALSE`, `puny_encode()`, `puny_decode()` and `validate_domain()` refuse `_` among the Punycode digits; 1.3.0 read it as `a` (RFC 3492 §5, #28).

* Under `strict = FALSE`, `puny_encode()`, `puny_decode()` and `validate_domain()` refuse a label whose only hyphen is straight after the prefix; 1.3.0 read `xn---a` as `xn--a` (RFC 3492 §6.2, #29).

* Running out of memory is now an error, not `NA` under `strict = FALSE` or an invalid name in `validate_domain()`; a result over 2 GB has its own error (#31).

* `validate_domain()` and `puny_decode()` report `punycode_overflow` for a malformed `xn--` label whose Punycode value passes 2^31 - 1, as `punycode.js` does, instead of a truncation or range error (`PUNY-usyzlrmo`).

* Under the C locale (`LC_ALL=C`), `host_normalize()`, `validate_domain()`, the codecs and the predicates now read non-ASCII input as UTF-8, as other locales do, instead of returning `NA` or `FALSE` (`PUNY-slkxnbzu`).

* On Windows under the C locale, no host is read as another one any more: 1.3.0 read `españa.com` as `espaC1a.com`, in every function (#26).

* Text marked `latin1` with a byte that stands for no character is refused; 1.3.0 read `a\x81.com` as `a<81>.com`, or on Windows as `a\u0081.com` (#30).

* punycoder installs again with libidn2 older than 2.3.5 (Ubuntu 20.04 and 22.04, Debian 12), using its in-tree backend (`SEOR-wxelnnmt`).

* `host_normalize(verify_dns_length = FALSE)` now keeps empty labels instead of returning `NA`, per UTS #46 §4.2 step 4 and as Node's `url.domainToASCII()` does; the default is unchanged (`PUNY-fffgkhoj`).

* `host_normalize()` now reorders long runs of combining marks in linear rather than quadratic time, so such input no longer stalls; results are unchanged (`PUNY-zyycvyhb`).

* Under `verify_dns_length = TRUE`, `host_normalize()` returns `NA` at once for a label or host too long for DNS, without Punycode-encoding it first; results are unchanged (`PUNY-ttjakmgu`).

* Punycode-encoding a label with many distinct non-ASCII characters now runs in near-linear rather than quadratic time; results are unchanged (`PUNY-yndiwtxb`).

* `puny_encode()` no longer emits an A-label over 1024 octets, which `puny_decode()` refuses; it returns `NA`, or errors under `strict = TRUE` (`PUNY-rsnffxky`).

## Documentation

* New `vignette("comparison")` compares punycoder with other Punycode libraries (`SEOR-kqmqosji`).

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
