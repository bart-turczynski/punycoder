// xn-- labels: the rules for reading and writing them, and the Punycode codecs
// (RFC 3492) that do the work. host_normalize() and the codec functions both
// come through read_alabel(), is_canonical_alabel() and write_alabel(). They
// differ in the LabelRules they pass and in when they ask the second (ADR-020). A U-label is code points,
// as host_normalize() works on them, and an A-label is ASCII text. A label that
// is refused comes back as a value with its ErrorCode, not as an exception,
// which costs about 100 times what an accepted name does (#18).
#ifndef PUNYCODER_LABEL_H
#define PUNYCODER_LABEL_H

#include <cstddef>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

#include "punycoder_core.h"

namespace punycoder {

constexpr std::size_t kAcePrefixLength = 4;  // "xn--"

// The longest label DNS carries (RFC 1035 section 2.3.4), counted in octets on
// the xn-- form with its prefix.
constexpr std::size_t kMaxDnsLabelLength = 63;

// The longest A-label read or written where no DNS limit applies, so that what
// is written can be read again (PUNY-pcjmitrh, PUNY-rsnffxky). Legitimate DNS
// labels never exceed 63 octets; this deliberately generous cap exists only to
// stop adversarial oversized input from driving the O(n^2) decoder into
// quadratic-time / unbounded-allocation territory. The encoder is O(n log n)
// (PUNY-yndiwtxb).
constexpr std::size_t kMaxLabelLength = 1024;

// The hard ceiling for host_normalize(cap_label_length = FALSE), the opt-in
// profile without the kMaxLabelLength cap (PUNY-usyzlrmo). The decoder's
// insert loop is O(n^2). Its worst case is a long run of basic code points
// followed by one-digit inserts that each shift nearly all of them:
// "xn--" + 32765 letters + "-" + 32766 letters, 65536 octets, took 65 ms on an
// -O2 build. At 16384 octets the worst label costs a sixteenth of that, about
// 4 ms, and a host's total cost stays linear in its length, since no label may
// exceed this. That is far above any URL host.
constexpr std::size_t kMaxUncappedLabelLength = 16384;

// What reading or writing a label gave: `value` or, where `ok` is false, the
// reason there is none. `detail` is a backend's own words for backend_failure,
// "" for every other code; it points at static text.
template <class T>
struct LabelResult {
    // Not explicit, so that a function can return either one plainly.
    LabelResult(T&& result) : value(std::move(result)), ok(true) {}
    LabelResult(ErrorCode code, const char* words = "")
        : ok(false), error(code), detail(words) {}

    T value;
    bool ok;
    ErrorCode error = ErrorCode::backend_failure;  // only when !ok
    const char* detail = "";
};
using Encoded = LabelResult<std::string>;
using Decoded = LabelResult<std::vector<uint32_t>>;

// The raw RFC 3492 transform, by one of two codecs. No length limit applies
// here: only the three functions below call these.
//
// `encode` expects a label with a non-ASCII code point, since an ASCII label is
// its own encoded form, and gives the A-label with its "xn--". `decode` expects
// a label that starts_with_xn_prefix(); `any_ascii` is LabelRules'.
struct LabelBackend {
    Encoded (*encode)(const std::vector<uint32_t>& ulabel);
    Decoded (*decode)(const std::string& alabel, bool any_ascii);
    const char* name;
};

enum class BackendPreference {
    automatic,
    libidn2,
    fallback
};

// The libidn2 path is compiled in only when PUNYCODER_USE_LIBIDN2 is defined
// (see punycoder_backend.cpp).
bool libidn2_backend_available() noexcept;
LabelBackend select_label_backend(
    BackendPreference preference = BackendPreference::automatic
);

// Where the callers differ on purpose (ADR-020). The fourth difference is the
// caller's own: whether it asks is_canonical_alabel().
struct LabelRules {
    // host_normalize(): the in-tree codec only (ADR-003). The codec functions:
    // libidn2 first where it is compiled in.
    LabelBackend backend;
    // The longest A-label read or written, in octets.
    std::size_t max_length;
    // Whether an A-label may hold ASCII other than letters, digits, hyphens and
    // "_" before its last hyphen: host_normalize(use_std3 = FALSE)
    // (PUNY-nqbqcgow).
    bool any_ascii;
};

// By range, not with <cctype>, which follows the locale.
inline char ascii_lower(char c) {
    return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c;
}

bool starts_with_xn_prefix(const std::string& label);

// Decodes an A-label, a label that starts_with_xn_prefix().
Decoded read_alabel(const std::string& alabel, const LabelRules& rules);

// Whether `ulabel`, which read_alabel() made of `alabel`, encodes to it again,
// as it must in a valid A-label (RFC 5891 section 5.3, UTS #46 section 4).
// Capitals are no difference: "A-labels MUST be compared as case-insensitive
// ASCII" (RFC 5891 section 3.1), and IANA's list of top-level domains is in
// capitals (#33). An ASCII label has no A-label, so what decodes to one never
// passes.
bool is_canonical_alabel(const std::string& alabel,
                         const std::vector<uint32_t>& ulabel,
                         const LabelRules& rules);

// Encodes a label that has a non-ASCII code point. The length and the numbers of
// what it gives never stop read_alabel() from reading it again under the same
// rules. ASCII that LabelRules::any_ascii is about still can.
Encoded write_alabel(const std::vector<uint32_t>& ulabel,
                     const LabelRules& rules);

// The in-tree codec, for punycoder_backend.cpp.
Encoded punycode_encode(const std::vector<uint32_t>& ulabel);
Decoded punycode_decode(const std::string& alabel, bool any_ascii);

// Test-only probe: how many times punycode_encode() has been called in this
// process (PUNY-vfmujwzc). Monotonic; compare two readings.
std::size_t punycode_encode_call_count() noexcept;

}  // namespace punycoder

#endif  // PUNYCODER_LABEL_H
