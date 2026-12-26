#include "punycoder_label.h"

#include <algorithm>

namespace punycoder {

namespace {

// By range, not with <cctype>, which follows the locale.
char ascii_lower(char c) {
    return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c;
}

}  // namespace

Decoded read_alabel(const std::string& alabel, const LabelRules& rules) {
    if (alabel.size() > rules.max_length) {
        return ErrorCode::label_length_limit;
    }
    // "xn--" alone. An ACE prefix with an empty payload is no label.
    if (alabel.size() <= kAcePrefixLength) {
        return ErrorCode::invalid_punycode_label;
    }
    return rules.backend.decode(alabel, rules.any_ascii);
}

bool is_canonical_alabel(const std::string& alabel,
                         const std::vector<uint32_t>& ulabel,
                         const LabelRules& rules) {
    if (!has_non_ascii(ulabel)) {
        return false;
    }
    const Encoded again = rules.backend.encode(ulabel);
    return again.ok && again.value.size() == alabel.size() &&
           std::equal(alabel.begin(), alabel.end(), again.value.begin(),
                      [](char a, char b) {
                          return ascii_lower(a) == ascii_lower(b);
                      });
}

Encoded write_alabel(const std::vector<uint32_t>& ulabel,
                     const LabelRules& rules) {
    // An A-label is "xn--", then its b basic code points, then a delimiter if
    // b > 0, then at least one digit per non-basic code point (each insertion
    // emits a variable-length integer of >= 1 digit, RFC 3492 section 6.3). For
    // n code points that is >= 4 + b + (n - b) = 4 + n octets, so a label of
    // more than max_length - 4 code points is refused without encoding it. That
    // saves work: the encoder is O(n log n) (PUNY-yndiwtxb), and was quadratic
    // when a 96 KB label took it 1.7 s (PUNY-ttjakmgu).
    if (ulabel.size() > rules.max_length - kAcePrefixLength) {
        return ErrorCode::label_length_limit;
    }

    Encoded alabel = rules.backend.encode(ulabel);
    if (!alabel.ok) {
        return alabel;  // punycode_overflow, which only a label over 1024 can reach
    }
    if (alabel.value.size() > rules.max_length) {
        return ErrorCode::label_length_limit;
    }

    // The codec bounds each emitted delta by 2^31 - 1 when encoding, but
    // i = oldi + delta when decoding, so a delta just under the bound can encode
    // to an A-label that does not decode (punycode.js shares the asymmetry).
    // Only labels past kMaxLabelLength get near the bound, so only they pay for
    // decoding the result back (PUNY-usyzlrmo).
    if (alabel.value.size() > kMaxLabelLength) {
        const Decoded back = read_alabel(alabel.value, rules);
        if (!back.ok) {
            return back.error;
        }
    }
    return alabel;
}

}  // namespace punycoder
