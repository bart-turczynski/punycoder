#include "punycoder_nfc.h"

#include <algorithm>

#include "unicode_tables_registry.h"

namespace punycoder {
namespace {

// Hangul algorithmic (de)composition constants (UAX #15, section 16). These and
// the two functions below owe nothing to any table, so they stay at namespace
// scope: one copy, however many versions ship.
constexpr uint32_t SBase = 0xAC00, LBase = 0x1100, VBase = 0x1161,
                   TBase = 0x11A7;
constexpr uint32_t LCount = 19, VCount = 21, TCount = 28;
constexpr uint32_t NCount = VCount * TCount;  // 588
constexpr uint32_t SCount = LCount * NCount;  // 11172

bool is_hangul_syllable(uint32_t cp) { return cp >= SBase && cp < SBase + SCount; }

// Hangul canonical composition; returns 0 if (a, b) is not a Hangul pair.
uint32_t hangul_compose(uint32_t a, uint32_t b) {
  if (a >= LBase && a < LBase + LCount && b >= VBase && b < VBase + VCount) {
    return SBase + ((a - LBase) * VCount + (b - VBase)) * TCount;
  }
  if (is_hangul_syllable(a) && (a - SBase) % TCount == 0 && b > TBase &&
      b < TBase + TCount) {
    return a + (b - TBase);
  }
  return 0;
}

// The table-dependent half of the pipeline, gathered into one class template so
// each helper is parameterized once rather than at every call site: as static
// members they still call each other unqualified, exactly as the free functions
// they replaced did.
//
// This stays in the unnamed namespace on purpose. Using an internal-linkage
// entity inside an external-linkage function template would normally be an ODR
// hazard -- two translation units instantiating the same specialization against
// different internal entities -- but that cannot arise here, because nfc<T>'s
// definition is not in a header, so no other TU can instantiate it. That is the
// same reason the definition must stay in this file.
template <class T>
struct Nfc {
  typedef typename T::NfcQuickCheck NfcQuickCheck;

  // Append the canonical decomposition of cp to out, recursing through Hangul.
  static void decompose_into(uint32_t cp, std::vector<uint32_t> &out) {
    if (is_hangul_syllable(cp)) {
      uint32_t s = cp - SBase;
      out.push_back(LBase + s / NCount);
      out.push_back(VBase + (s % NCount) / TCount);
      uint32_t t = s % TCount;
      if (t != 0) out.push_back(TBase + t);
      return;
    }
    uint32_t len = 0;
    const uint32_t *d = T::canonical_decomposition(cp, len);
    if (d == nullptr) {
      out.push_back(cp);  // table holds fully-expanded decompositions already
      return;
    }
    for (uint32_t i = 0; i < len; ++i) out.push_back(d[i]);
  }

  // Canonical ordering (UAX #15 D108/D109): stable-sort each maximal run of
  // combining marks (ccc != 0) by combining class. Starters (ccc == 0) are
  // fixed points that bound the runs.
  //
  // A run's length is bounded only by the input, so one sort cannot serve
  // both cases (PUNY-zyycvyhb). Real text has runs of one to a few marks, where
  // an in-place insertion sort over classes already in hand is cheapest; its
  // cost is bounded by kShortRun^2 per run, so it stays linear in the input.
  // Longer runs go to a stable counting sort by class: O(run + 256), with one
  // scratch buffer that the common path never allocates. 32 covers the 30
  // consecutive non-starters UAX #15's Stream-Safe Text Format allows, and is
  // small enough that the quadratic bound stays noise.
  static constexpr size_t kShortRun = 32;

  static void canonical_order(std::vector<uint32_t> &v) {
    const size_t n = v.size();
    uint8_t ccs[kShortRun];  // classes of the current run, while it is short
    size_t i = 0;
    while (i < n) {
      uint8_t cc = T::combining_class(v[i]);
      if (cc == 0) {
        ++i;
        continue;
      }
      // One pass finds the run's end and whether it is already in order,
      // looking each class up once and copying nothing.
      const size_t start = i;
      bool ordered = true;
      uint8_t last = cc;
      ccs[0] = cc;
      for (++i; i < n; ++i) {
        cc = T::combining_class(v[i]);
        if (cc == 0) break;
        if (cc < last) ordered = false;
        last = cc;
        if (i - start < kShortRun) ccs[i - start] = cc;
      }
      const size_t len = i - start;
      if (i < n) ++i;  // v[i] is a starter: its class is already known
      if (ordered) continue;
      if (len <= kShortRun) {
        insertion_sort(&v[start], ccs, len);
      } else {
        counting_sort(&v[start], len);
      }
    }
  }

  // Stable in-place insertion sort of cps[0, len) by the classes in ccs.
  static void insertion_sort(uint32_t *cps, uint8_t *ccs, size_t len) {
    for (size_t k = 1; k < len; ++k) {
      const uint32_t cp = cps[k];
      const uint8_t cc = ccs[k];
      size_t j = k;
      while (j > 0 && ccs[j - 1] > cc) {  // stable: stop at equal class
        cps[j] = cps[j - 1];
        ccs[j] = ccs[j - 1];
        --j;
      }
      cps[j] = cp;
      ccs[j] = cc;
    }
  }

  // Stable counting sort of cps[0, len) by combining class: ties keep their
  // input order because the scatter walks the run front to back.
  static void counting_sort(uint32_t *cps, size_t len) {
    size_t offset[257] = {0};
    for (size_t k = 0; k < len; ++k) ++offset[T::combining_class(cps[k]) + 1];
    for (size_t c = 1; c < 257; ++c) offset[c] += offset[c - 1];
    std::vector<uint32_t> sorted(len);
    for (size_t k = 0; k < len; ++k) {
      sorted[offset[T::combining_class(cps[k])]++] = cps[k];
    }
    std::copy(sorted.begin(), sorted.end(), cps);
  }

  static uint32_t compose_pair(uint32_t a, uint32_t b) {
    uint32_t h = hangul_compose(a, b);
    if (h != 0) return h;
    // Most attempted compositions end here: b is any character following a
    // starter, and only a combining character can be the second element of a
    // pair. Measured over a 20k-host corpus, 87% of the attempts nfc() makes
    // never reach the table -- so applying the bound here rather than inside
    // canonical_compose() removes the call, not just the lookup. The bound
    // itself is derived and emitted with the table (ADR-011); the Hangul test
    // above stays in front of it because Hangul composition is algorithmic and
    // owes nothing to the pair table's bounds.
    if (!T::composes_as_second(b)) return 0;
    return T::canonical_compose(a, b);
  }

  // UAX #15 "Detecting Normalization Forms". A sequence is already in NFC when
  // every character is NFC_Quick_Check=Yes and no run of combining marks is out
  // of canonical order.
  //
  // `maybe` is a real third value -- the character MAY compose with what
  // precedes it -- so it falls through to the full pipeline alongside `no`.
  // Folding it into `yes` would be silently correct on almost every input and
  // wrong on exactly the input the pipeline exists to fix.
  //
  // The pass pays for itself because nearly all real host text is already in
  // NFC: it replaces two vector allocations and three passes with one pass and
  // none. For ASCII, nfc_inert() answers every character with one compare and
  // no table read -- which is why the bound is applied here, inlined, rather
  // than left to the guards inside combining_class() and nfc_quick_check(),
  // where it would sit behind a function call.
  static bool is_nfc(const std::vector<uint32_t> &v) {
    uint8_t last_cc = 0;
    for (uint32_t cp : v) {
      if (T::nfc_inert(cp)) {
        last_cc = 0;
        continue;
      }
      const uint8_t cc = T::combining_class(cp);
      if (cc != 0 && cc < last_cc) return false;  // out of canonical order
      if (T::nfc_quick_check(cp) != NfcQuickCheck::yes) return false;
      last_cc = cc;
    }
    return true;
  }

  static std::vector<uint32_t> run(const std::vector<uint32_t> &input) {
    if (input.empty()) return {};

    // 0. Quick check. NFC is idempotent, so a sequence that is already in NFC
    //    is its own answer and the three passes below would only rebuild it.
    if (is_nfc(input)) return input;

    // 1. Full canonical decomposition.
    std::vector<uint32_t> d;
    d.reserve(input.size() * 2);
    for (uint32_t cp : input) decompose_into(cp, d);

    // 2. Canonical ordering of combining marks.
    canonical_order(d);

    // 3. Canonical composition (UAX #15 D117). A non-blocked combining mark can
    //    compose with the last starter; lastCC is left unchanged on composition
    //    because the consumed mark is removed from the sequence.
    std::vector<uint32_t> out;
    out.reserve(d.size());
    size_t starter = SIZE_MAX;  // index in out of the last starter
    uint8_t last_cc = 0;        // ccc of the char most recently appended to out
    for (uint32_t cp : d) {
      uint8_t cc = T::combining_class(cp);
      if (starter != SIZE_MAX && (last_cc == 0 || last_cc < cc)) {
        uint32_t composed = compose_pair(out[starter], cp);
        if (composed != 0) {
          out[starter] = composed;
          continue;  // cp consumed; last_cc unchanged
        }
      }
      if (cc == 0) starter = out.size();
      last_cc = cc;
      out.push_back(cp);
    }
    return out;
  }
};

}  // namespace

template <class T>
std::vector<uint32_t> nfc(const std::vector<uint32_t> &input) {
  return Nfc<T>::run(input);
}

// One instantiation per shipped version, from the same list the dispatch switch
// in punycoder_normalize.cpp expands. Namespace scope inside punycoder (an
// explicit instantiation of an internal-linkage template would produce a symbol
// no other TU could name), and after the definition.
#define PUNYCODER_NFC_INSTANTIATE(name, str, facade) \
  template std::vector<uint32_t> nfc<facade>(const std::vector<uint32_t> &);
PUNYCODER_UNICODE_VERSIONS(PUNYCODER_NFC_INSTANTIATE)
#undef PUNYCODER_NFC_INSTANTIATE

// No `default:`, as in host_normalize_one(): a version without a case is a
// -Wswitch warning, not a silent fall-through.
std::vector<uint32_t> nfc_at_version(const std::vector<uint32_t> &input,
                                     UnicodeVersion v) {
  switch (v) {
#define PUNYCODER_NFC_CASE(name, str, facade) \
  case UnicodeVersion::name:                  \
    return nfc<facade>(input);
    PUNYCODER_UNICODE_VERSIONS(PUNYCODER_NFC_CASE)
#undef PUNYCODER_NFC_CASE
  }
  return input;  // # nocov (unreachable; satisfies -Wreturn-type)
}

}  // namespace punycoder
