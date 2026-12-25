# Canonical-host normalization contract

> Status: **ratified 2026-06-14** (normative). Drives the punycoder
> normalization API that `pslr` depends on (tracker: PSLR-bibhwmuf, parent
> PSLR-ncplpipo). `pslr` must not infer any of this; punycoder owns and
> documents it.
>
> Audience: punycoder maintainer and the implementation/parity-test agents for
> PSLR-encodgsk and PSLR-gnmvyymh.

## 0. Ratified decisions

The maintainer ratified these three load-bearing choices on 2026-06-14. They
are normative; changing any of them follows section 8 versioning.

1. **Profile = UTS-46, non-transitional, STD3-restricted.** Unicode Technical
   Standard #46 (IDNA Compatibility Processing) is the normalization package
   rather than bare IDNA2008 or IDNA2003. Non-transitional processing matches
   current browser behavior. `UseSTD3ASCIIRules = true` restricts ASCII labels
   to letters/digits/hyphen (rejects `_`, etc.). See section 3.
2. **punycoder owns the mapping/NFC/validation pipeline; libidn2 is optional
   only for the deterministic Punycode (RFC 3492) transform.** This is the only
   architecture that makes behavior provably backend-independent, because the
   in-tree fallback today performs *no* normalization. See section 6.
3. **One pinned Unicode version per release: Unicode 18.0.0.** The vendored
   UTS-46 + NFC data fixes the default `unicode_version = "18.0.0"`. Moving the
   *pin* is a behavior change requiring a punycoder release, a `-vN` profile
   revision bump, and a `pslr` compatibility review; it last moved from
   `"17.0.0"`, after 1.3.0 (ADR-017, #24). A build may additionally ship other
   versions, which a caller selects per call
   (`host_normalize(unicode_version = )`); that never moves the pin and never
   changes a default-path result. See sections 4 and 7.

## 1. Purpose and scope

punycoder exposes one documented function that converts a DNS hostname to its
canonical comparison form: Unicode NFC normalization, case normalization,
UTS-46 label mapping and validation, and conversion to lowercase ASCII
A-labels, while preserving whether the input carried exactly one terminal root
dot. With `verify_dns_length = FALSE` empty labels are kept as they are, so
every dot is preserved (section 4).

In scope:

- whole-host normalization of a character vector of hostnames;
- U-label, A-label (`xn--`), mixed-case, single-label, and single-terminal-dot
  inputs;
- a stable, machine-readable profile identity (`normalization_profile`,
  `unicode_version`) for reproducibility.

Out of scope (the caller's concern, e.g. `pslr`):

- URL parsing, authority extraction, port/path handling;
- IP-address-literal detection and rejection — under STD3 rules `1.2.3.4`
  normalizes to `1.2.3.4`; rejecting IP literals is the caller's job;
- the policy for what to *do* with an invalid element (return `NA` vs. abort) —
  this function reports invalidity; the caller chooses the policy;
- **spoof / homograph / mixed-script / display-safety detection** — see the
  Non-goals section below.

### Non-goals: spoofing and display safety (normative)

`host_normalize()` is **not a safety gate.** Confusable, homograph,
mixed-script, and display-safety detection — the concerns of **UTS #39**
(Unicode Security Mechanisms) and **UTR #36** (Unicode Security
Considerations) — are explicitly **not part of this function's acceptance
criteria.** A successful (non-`NA`) result asserts only that the host is valid
and normalized under the pinned UTS #46 profile; it asserts **nothing** about
whether the host is visually safe, non-deceptive, or distinguishable from
another host.

This is a deliberate scope boundary, not an oversight. UTS #46 §6 itself
*recommends* applying UTR #36 / UTS #39 confusable and restriction-level checks
as additional **application/UI-layer** steps on top of normalization — which is
precisely the argument for placing them upstack (in `rurl` or a dedicated
policy layer), not inside the normalization primitive. "Not part of the
acceptance criteria" means not in punycoder, not "never relevant".

## 2. Signature

```r
host_normalize(x, check_hyphens = TRUE, use_std3 = TRUE, verify_dns_length = TRUE,
               unicode_version = NULL, cap_label_length = TRUE)
```

- `x`: character vector of hostnames. `NA_character_` is passed through as
  `NA_character_` (missing, not invalid).
- `check_hyphens`, `use_std3`, `verify_dns_length`: logical scalars, the three
  UTS #46 processing flags exposed as knobs. Each defaults to `TRUE` (the full
  `uts46-nontransitional-std3-v7` profile); each may be relaxed independently.
  Behavior must **not** read the process-wide `punycoder.strict` option
  (PRD §4). `CheckBidi` and `CheckJoiners` always apply and are **not** knobs.
  These are UTS #46 parameters, not a browser mode: full WHATWG host policy
  (where `beStrict = false` flips exactly these three) lives upstack in `rurl`.
- `cap_label_length`: logical scalar, not a UTS #46 flag. `TRUE` (the default)
  caps every A-label the function decodes or emits at 1024 octets. `FALSE`
  selects the opt-in uncapped profile, which raises that cap to a hard ceiling
  of 16384 octets (section 4, steps 3d and 5); it requires
  `verify_dns_length = FALSE` and is an error otherwise, since `VerifyDnsLength`
  already bounds every label at 63 octets (ADR-019).
- Returns: character vector, `length(x)`, names preserved. Each element is the
  canonical lowercase ASCII A-label host, or `NA_character_` when the input is
  invalid under the profile. With `verify_dns_length = FALSE` the host may hold
  empty labels, and may be `""` or `"."` (section 4). The function never aborts on invalid *data*; it
  aborts only on programming errors (wrong type, non-scalar flag).

Returning `NA` for invalid input — rather than throwing under `strict = TRUE`,
as the existing `puny_encode()` does — is intentional and lets the caller layer
its own `invalid = c("na", "error")` policy. This new function does not inherit
`puny_encode()`'s throw-on-strict convention.

Profile identity is read separately (section 7), not returned per element.

## 3. Normalization profile (normative)

The profile is **UTS-46** with these parameters, fixed for the current revision:

| Parameter | Value |
|---|---|
| `Transitional_Processing` | `false` (non-transitional) |
| `UseSTD3ASCIIRules` | `true` |
| `CheckHyphens` | `true` |
| `CheckBidi` | `true` |
| `CheckJoiners` | `true` |
| `VerifyDnsLength` | `true` (label 1–63 octets; total ≤ 253, excluding the root dot) |

`normalization_profile = "uts46-nontransitional-std3-v7"`. The `-vN` suffix is a
profile revision: any change to the parameters above, to the accept/reject or
output of the algorithm in section 4, **or to the pinned Unicode version**,
increments it.

Selecting a non-default Unicode version does **not** increment `-vN`: the
parameters above are unchanged and the `unicode_version` column carries the
difference. It appends `+unicode-<version>` to the token instead, on the same
rule as a relaxed flag, so a token minted under one version can never
`identical()`-match one minted under another. A call at the pinned default
yields the bare token.

*Moving* the pin is the case that does increment it, and it must, precisely
because the bare token is default-relative: without the bump the same string
would denote one Unicode version before the release and another after, while
the outgoing version simultaneously starts carrying a `+unicode-<version>` tag
it did not have. Incrementing makes a stale key miss loudly rather than collide
silently. `-v1` denoted the pin at 16.0.0; `-v2` denoted it at 17.0.0; `-v3`
denoted the same pin with empty labels kept under `verify_dns_length = FALSE`
(PUNY-fffgkhoj). That bump is the same rule applied to a relaxed path: an
accept/reject change to section 4 under any flag combination increments `-vN`,
because the relaxed tokens are built on the same base (ADR-018). `-v4` denotes
`-v3` plus non-LDH ASCII kept in an `xn--` label's basic code points under
`use_std3 = FALSE` (PUNY-nqbqcgow). `-v3` had already shipped from `main`
through r-universe, so keys built with it exist, and this change takes a new
token rather than a second meaning for `-v3`. `-v5` denotes `-v4` plus an
encoded A-label capped at 1024 octets under `verify_dns_length = FALSE`
(section 4, step 5; PUNY-pcjmitrh). `-v4` had shipped from `main` through
r-universe on the same ground, so the cap takes a new token too. `-v6` denotes
`-v5` plus UTS #46 §4.1 criterion 4 under `check_hyphens = FALSE` (section 4,
step 3d; #16), again a new token because `-v5` had shipped that way. `-v7`
denotes `-v6` with the pin at 18.0.0 (#24).

The uncapped profile (`cap_label_length = FALSE`, ADR-019) does not increment
`-vN`: no existing token's results change. It appends `+no-label-cap` to the
token, after `+no-verify-dns-length`, on the same rule as a relaxed flag.

## 4. Algorithm (normative, per element)

For each non-`NA` element of `x`:

1. **Reject non-UTF-8 / ill-formed input** → `NA`.
2. **Terminal-dot capture** (`VerifyDnsLength` only). If the string ends with
   exactly one `.`, record "had root dot" and strip that single dot. A string
   that is only `"."`, ends with two or more dots, or is empty after this step
   is invalid → `NA`. With `verify_dns_length = FALSE` this step does nothing:
   a trailing dot is an empty final label like any other (below).
3. **UTS-46 processing** at the pinned Unicode version, with the section 3
   parameters:
   a. **Map** each code point (case fold, map, or mark disallowed) via the
      pinned `IdnaMappingTable`. A disallowed code point → `NA`.
   b. **Normalize** the mapped string to **NFC**.
   c. **Break** into labels on `U+002E FULL STOP`.
   d. For each label: if it begins with `xn--`, decode the A-label to a U-label
      and verify it is valid and re-encodes to the identical A-label (RFC 5891
      §5.4 canonical form); a non-canonical A-label → `NA`. Validate every label
      against the profile (NFC form, `CheckHyphens`, `CheckBidi`,
      `CheckJoiners`, STD3 for ASCII). With `check_hyphens = FALSE`, a label
      whose decoded form begins with `xn--` → `NA` (UTS #46 §4.1, criterion
      4); with the flag on, `CheckHyphens` refuses that label already. An
      `xn--` label longer than 1024 octets (16384 under
      `cap_label_length = FALSE`) is not decoded → `NA`. An empty label passes
      this step and encodes to itself; an `xn--` label with an empty payload
      does not (it is a Processing error, `NA` under every flag).
4. **Encode** every non-ASCII label back to its `xn--` A-label via Punycode
   (RFC 3492). ASCII labels are emitted lowercased. Punycode arithmetic, here
   and in step 3d, overflows past 2^31 - 1, as in punycode.js, ICU and ada;
   an overflow → `NA`. Only labels past 1024 octets can reach it with an
   otherwise valid result. Under `cap_label_length = FALSE` an A-label encoded
   here that would overflow when decoded in step 3d → `NA` too, so every
   output normalizes to itself (ADR-019).
5. **Length verification** (`VerifyDnsLength`, UTS #46 §4.2 step 4): each
   A-label 1–63 octets, so an empty label is rejected here; total joined length
   ≤ 253 octets. Violation → `NA`. With `verify_dns_length = FALSE` this step is
   skipped, except that an A-label encoded in step 4 that exceeds 1024 octets
   → `NA`. 1024 is the longest `xn--` label step 3d decodes, so every output
   normalizes to itself (PUNY-pcjmitrh). Under `cap_label_length = FALSE` both
   limits are 16384 octets instead, so that profile is idempotent too
   (PUNY-usyzlrmo). 16384 bounds the decoder's worst case, which is quadratic
   in the label's length (ADR-019).
6. **Reassemble** labels with `.`; if "had root dot" was recorded, append one
   `.`. The result is all-lowercase ASCII.

Under the default `verify_dns_length = TRUE`, empty labels (from leading dots
or consecutive dots) are invalid at step 5 → `NA`, and step 2 rejects `"."`,
`""` and multi-terminal dots. This makes leading-dot, consecutive-dot, and
multi-terminal-dot inputs invalid, matching the caller's input contract.

Under `verify_dns_length = FALSE` UTS #46 §4.2 step 4 applies neither check, so
empty labels are kept wherever they sit: `"a..b"` → `"a..b"`, `".bücher.example"`
→ `".xn--bcher-kva.example"`, `"x.."` → `"x.."`. The empty string and `"."`
convert to themselves, as do inputs that map to nothing (`"\u00AD"` → `""`). The
IdnaTestV2 rows for these carry only the `VerifyDnsLength` errors `A4_1` /
`A4_2`. Relaxing the flag therefore only turns rejections into acceptances
(section 8, monotone rule).

## 5. Worked examples (contract test seeds)

| Input | Output | Note |
|---|---|---|
| `"Example.COM"` | `"example.com"` | case fold |
| `"example.com."` | `"example.com."` | single root dot preserved |
| `"münchen.de"` | `"xn--mnchen-3ya.de"` | U-label → A-label |
| `"xn--mnchen-3ya.de"` | `"xn--mnchen-3ya.de"` | canonical A-label kept |
| `"XN--MNCHEN-3YA.de"` | `"xn--mnchen-3ya.de"` | A-label ACE prefix case-folded; payload canonical |
| `"xn--MNCHEN-3ya.de"` | `"xn--mnchen-3ya.de"` | A-label payload case-folded (Punycode basic code points are case-insensitive) |
| `"faß.de"` | `"xn--fa-hia.de"` | non-transitional maps `ß`→`ss`? **No** — non-transitional keeps `ß`; see below |
| `"a_b.com"` | `NA` | STD3 rejects `_` |
| `".com"` | `NA` | leading dot → empty label |
| `"a..b"` | `NA` | consecutive dots → empty label |
| `"1.2.3.4"` | `"1.2.3.4"` | not rejected here; IP-literal policy is the caller's |
| `""` | `NA` | empty |
| `NA` | `NA` | missing, passed through |

Correction on `faß.de`: under **non-transitional** UTS-46, `ß` (U+00DF) is
*valid* and preserved, giving `xn--fa-hia.de`; only **transitional** processing
maps it to `ss`. Because this contract pins non-transitional, the canonical
output is `"xn--fa-hia.de"`. This row is the canonical regression fixture for
the transitional/non-transitional decision and must be asserted directly.

## 6. Backend parity model (normative)

The fallback backend currently performs no normalization (only RFC 3492). To
guarantee behavior is independent of whether libidn2 is present:

- The **mapping, NFC, label validation, and A-label canonical check** (section
  4 steps 1–3, 5, 6) are **always** performed by punycoder's own code using the
  pinned in-tree Unicode data. libidn2 is **not** consulted for these.
- libidn2, when available, may be used **only** for the deterministic Punycode
  encode/decode of an individual label (section 4 step 4 and the decode in 3d).
  RFC 3492 is fully determined by the input code points, so this substitution
  cannot change accept/reject or output.

Consequently `normalization_profile` and `unicode_version` are properties of the
vendored data, not of the backend, and are identical with or without libidn2.
Parity is verified over fixtures (PSLR-gnmvyymh): the PSL rule corpus, official
IDN/UTS-46 fixtures, and the package edge-case fixtures (section 5) must yield
byte-identical output and identical accept/reject under both backends.

This narrows libidn2's role from "IDNA engine" to "Punycode accelerator." That
is a deliberate trade: it is the only way to honor the PRD requirement that
optional libidn2 "must not change behavior."

## 7. Profile identity API (normative)

```r
normalization_profile_info()
```

Returns a one-row base `data.frame` (stable column names and types):

| Column | Type | Meaning |
|---|---|---|
| `profile` | character | `"uts46-nontransitional-std3-v7"` |
| `unicode_version` | character | the data version this call used; the pinned default is `"18.0.0"` |
| `idna` | character | `"uts46"` |
| `transitional` | logical | `FALSE` |
| `use_std3` | logical | `TRUE` |
| `check_hyphens` | logical | `TRUE` |
| `check_bidi` | logical | `TRUE` |
| `check_joiners` | logical | `TRUE` |
| `verify_dns_length` | logical | `TRUE` |
| `label_length_cap` | integer | `1024L`; `16384L` under `cap_label_length = FALSE` |
| `backend` | character | diagnostic only: `"fallback"`, `"libidn2"`, or `"libidn2+fallback"` — **not** part of profile identity |

`pslr::psl_version()` reads `profile` → `normalization_profile` and
`unicode_version` from this, plus the installed punycoder package version as
`normalizer_version`. `backend` is diagnostic and must never enter a
reproducibility key or a cache key.

The pinned `unicode_version` is `"18.0.0"`, fixed at build time from the
vendored UTS-46 + normalization data. There is exactly one *pinned* version per
punycoder release, and it is what a no-argument call reports.

A build may ship further versions; `unicode_versions()` lists them and
`host_normalize(unicode_version = )` selects one. Passing the same value to
`normalization_profile_info()` reports the identity of that exact call, so the
version is reportable for the normalization that actually ran rather than only
for defaults. Naming a version the build does not ship is an error listing what
is available -- never a silent fall back to the pin, which would make a
recorded key describe a normalization that never happened.

## 8. Versioning

- Changing any section 3 parameter, the section 4 algorithm, or the pinned
  Unicode data is a behavior change that alters an existing token's results:
  increment the `-vN` profile revision, bump
  the punycoder version, record old/new `unicode_version` in `NEWS.md`, and
  trigger a `pslr` compatibility review before `pslr` raises its accepted
  punycoder version.
- **Adding** an opt-in profile that no existing call reaches, as
  `cap_label_length = FALSE` (ADR-019), is not that change either: every
  existing token keeps its results, and the new profile gets its own tag
  (section 3).
- **Adding** a version to a build is not that change: the pin does not move,
  no default-path result changes, and the existing `profile` token is unaffected.
  It is additive surface, reported by `unicode_versions()`.
- An older Unicode version ships as a list of differences from the newest one,
  and gives exactly the answers that version's own tables would (ADR-021). It
  stays selectable as long as the list stays exact and short. Removing a version
  is announced in `NEWS.md` one release before it happens, and
  `unicode_versions()` is the check for a caller who named it (ADR-017).
- A newer Unicode version accepts names with the characters it added, and gives
  every name that both versions accept the same value. One update so far also
  changed a property the package reads for characters that existed: in 18.0.0 the
  `Bidi_Class` of U+1B3A, U+1B3C and U+1B42 (Balinese vowel signs) went from NSM
  to L. That changes answers only in names with right-to-left text. By RFC 5893
  these signs are now refused in a right-to-left label (rule 2). In a
  left-to-right label, one of them now counts as the letter that must end it
  (rule 6), so a label may end in one after a character that is neither a letter
  nor a digit, such as a symbol or a hyphen; other marks may stand between them
  or follow.
- The relaxed flags (`check_hyphens`, `use_std3`, `verify_dns_length`), and
  `cap_label_length = FALSE` on top of `verify_dns_length = FALSE`, are
  monotone: relaxing any of them must never change a result the full profile
  already accepts, only ever turn rejections into acceptances. Verified across
  every vendored IdnaTestV2 corpus, one per shipped Unicode version.
- Embedder note: for ill-formed UTF-8 the C++ normalization helpers implement
  their per-input invalid-result contract by catching an internal
  `PunycoderError` exception. R package builds use normal C++ exception support;
  vendored builds, including Emscripten/WASM builds, must compile this code with
  C++ exceptions enabled or such input may abort the embedding module instead of
  returning the row-level invalid result.

## 9. Acceptance criteria for this contract (PSLR-bibhwmuf)

- [x] Maintainer ratifies the three section-0 decisions. (2026-06-14)
- [x] `host_normalize()` signature and `NA`-on-invalid semantics agreed.
- [x] Profile parameters (section 3) and the `normalization_profile` token
      agreed (`uts46-nontransitional-std3-v1`).
- [x] `unicode_version` baseline pinned: `16.0.0`. (Baseline as ratified; the
      pin moved to `17.0.0` in 1.3.0 and to `18.0.0` after it, under the
      section 8 rule — ADR-017.)
- [x] Section 5 examples adopted as the seed contract-test fixtures.
- [x] `normalization_profile_info()` schema agreed, with `pslr::psl_version()`
      consuming `profile` + `unicode_version`.

Contract ratified. Implementation (PSLR-encodgsk), parity tests
(PSLR-gnmvyymh), and release (PSLR-obdfxkqb) may proceed.

## 10. Standards and references

`host_normalize()` implements a **pinned UTS #46 non-transitional ToASCII
profile**. UTS #46 is *compatibility processing* and is **deliberately not
identical to IDNA2008**: it accepts labels IDNA2008 would reject (e.g.
`☕.example` → `xn--53h.example`), and WHATWG specifies UTS #46 "and not
IDNA2008". This function must therefore be described as a UTS #46 profile,
**never** as IDNA2008 / RFC 5891 conformance.

Standards this profile draws on, mapped to where each is used:

- **UTS #46** (*Unicode IDNA Compatibility Processing*) — the overall mapping +
  validation profile (section 3; algorithm steps 3a/3c/3d). UTS #46 §6 also
  *recommends* UTR #36 / UTS #39 confusable checks as application/UI-layer
  steps — out of scope here (section 1, Non-goals).
- **RFC 3492** (*Punycode*, the IDNA parameterization of Bootstring) — the
  deterministic A-label ↔ U-label transform (step 4, and the re-encode check in
  step 3d). The only step the optional libidn2 backend may serve (section 6).
- **RFC 5890** (*IDNA2008 Definitions/Framework*) — the `xn--` ACE prefix and
  the A-label / U-label / LDH vocabulary. `puny_encode()` emitting `xn--` is RFC
  5890 framing, not RFC 3492.
- **RFC 5891** (*IDNA2008 Protocol*) — the §5.4 canonical-A-label requirement
  enforced in step 3d. Cited for that specific check only; see the UTS #46 ≠
  IDNA2008 note above — we do **not** claim RFC 5891 conformance.
- **RFC 5892** (*The Unicode Code Points and IDNA*) — derived property values
  and contextual rules. Our `CheckJoiners` uses the RFC 5892 **ContextJ** rules
  for ZWJ/ZWNJ (`punycoder_normalize.cpp:69-86`, `Joining_Type` tables). We do
  **NOT** implement full RFC 5892 **CONTEXTO** validation: CONTEXTO code points
  that the UTS #46 mapping table marks `valid` (e.g. U+00B7 middle dot, Greek
  keraia U+0375, Hebrew geresh/gershayim, Katakana middle dot U+30FB) are
  accepted with no CONTEXTO check. That is conformant UTS #46 (which mandates
  CheckJoiners, not CONTEXTO); adding CONTEXTO would be a separate, deliberate
  change.
- **RFC 5893** (*Right-to-Left Scripts for IDNA*) — the Bidi rule enforced by
  `CheckBidi`.
- **UAX #15** (*Unicode Normalization Forms*) — NFC (step 3b).
- **UAX #44** (*Unicode Character Database*) — the property tables consumed:
  `Bidi_Class`, `Joining_Type`, `General_Category`, `Canonical_Combining_Class`.
- **STD 3** (= **RFC 952** + **RFC 1123**) — the host-name letter/digit/hyphen
  rules behind `UseSTD3ASCIIRules`.
- **RFC 8753** (*IDNA Review for New Unicode Versions*) — rationale for pinning
  one Unicode version per release (sections 7, 8).

Consciously **not** used (rejected alternative): **RFC 3490 / 3491 / 3454**
(IDNA2003 / Nameprep / Stringprep). The UTS #46 non-transitional profile
supersedes them. **RFC 5894** (IDNA2008 rationale, informational) is background
reading, not a normative dependency.
