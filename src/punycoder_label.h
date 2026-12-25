// xn-- labels: the Punycode codec (RFC 3492) and the backends that run it.
// A decoded label is code points, as host_normalize() works on them, and an
// A-label is ASCII text. A label that is refused comes back as a value with its
// ErrorCode, not as an exception, which costs about 100 times what an accepted
// name does (#18). See ADR-009 for why this is not in punycoder_core.h.
#ifndef PUNYCODER_LABEL_H
#define PUNYCODER_LABEL_H

#include <cstddef>
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

#include "punycoder_core.h"

namespace punycoder {

// The longest A-label the codec reads or writes, in octets, enforced regardless
// of the strict flag. Legitimate DNS labels never exceed 63 octets (RFC 1035);
// this deliberately generous cap exists only to stop adversarial oversized
// input from driving the O(n^2) decoder into quadratic-time /
// unbounded-allocation territory on the non-strict path, where the precise
// RFC limits are not applied. The encoder is O(n log n) (PUNY-yndiwtxb). See
// punycoder_domain.cpp and punycoder_algorithm.cpp. host_normalize() also caps
// the A-labels it emits at this length, so its output always normalizes again
// (PUNY-pcjmitrh; see punycoder_normalize.cpp). The domain layer caps both the
// U-label it is given and the A-label it encodes, so its length never stops
// puny_decode() from reading what puny_encode() emits (PUNY-rsnffxky).
constexpr std::size_t kMaxLabelLength = 1024;

// The hard ceiling for host_normalize(cap_label_length = FALSE), the opt-in
// profile with neither kMaxLabelLength cap (PUNY-usyzlrmo). The decoder's
// insert loop is O(n^2). Its worst case is a long run of basic code points
// followed by one-digit inserts that each shift nearly all of them:
// "xn--" + 32765 letters + "-" + 32766 letters, 65536 octets, took 65 ms on an
// -O2 build. At 16384 octets the worst label costs a sixteenth of that, about
// 4 ms, and a host's total cost stays linear in its length, since no label may
// exceed this. That is far above any URL host. Both sides use it, as
// kMaxLabelLength above, so that profile stays idempotent too.
constexpr std::size_t kMaxUncappedLabelLength = 16384;

// What the codec made of a label: `value` or, where `ok` is false, the reason
// there is none. `detail` is a backend's own words for backend_failure, "" for
// every other code; it points at static text.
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

bool starts_with_xn_prefix(const std::string& label);

// The in-tree codec. Encoding expects a label with a non-ASCII code point,
// since an ASCII label is its own encoded form, and gives the A-label with its
// "xn--". Decoding expects a label that starts_with_xn_prefix().
//
// require_ldh_basic = false admits non-LDH ASCII in the basic code points
// (host_normalize under use_std3 = FALSE); non-ASCII there is always rejected.
// max_length is the longest label decoded (label_length_limit beyond it); only
// host_normalize(cap_label_length = FALSE) passes more than kMaxLabelLength.
Encoded punycode_encode(const std::vector<uint32_t>& ulabel);
Decoded punycode_decode(const std::string& alabel,
                        bool require_ldh_basic = true,
                        std::size_t max_length = kMaxLabelLength);

// Test-only probe: how many times punycode_encode() has been called in this
// process (PUNY-vfmujwzc). Monotonic; compare two readings.
std::size_t punycode_encode_call_count() noexcept;

// A codec for the domain layer, on the terms of the in-tree one above. The
// libidn2 path is compiled in only when PUNYCODER_USE_LIBIDN2 is defined (see
// punycoder_backend.cpp).
struct LabelBackend {
    Encoded (*encode)(const std::vector<uint32_t>& ulabel);
    Decoded (*decode)(const std::string& alabel);
    const char* name;
};

enum class BackendPreference {
    automatic,
    libidn2,
    fallback
};

bool libidn2_backend_available() noexcept;
LabelBackend select_label_backend(
    BackendPreference preference = BackendPreference::automatic
);

}  // namespace punycoder

#endif  // PUNYCODER_LABEL_H
