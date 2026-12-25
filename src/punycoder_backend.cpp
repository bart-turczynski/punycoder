#include "punycoder_label.h"

#include <algorithm>

#ifdef PUNYCODER_USE_LIBIDN2
#include <idn2.h>
#endif

namespace punycoder {

namespace {

#ifdef PUNYCODER_USE_LIBIDN2
// A refusal by libidn2, in its own words.
template <class T>
LabelResult<T> libidn2_failure(int rc) {
    const char* words = idn2_strerror(rc);  // static text
    if (words == nullptr) {
        words = "libidn2 returned unknown error";  // # nocov (idn2_strerror is total)
    }
    return {ErrorCode::backend_failure, words};
}

Encoded encode_label_libidn2(const std::vector<uint32_t>& ulabel) {
    size_t buffer_size = std::max<size_t>(32, (ulabel.size() * 5) + 16);
    for (;;) {
        std::vector<char> output(buffer_size);
        size_t output_length = buffer_size;
        int rc = idn2_punycode_encode(
            ulabel.data(),
            ulabel.size(),
            output.data(),
            &output_length
        );

        if (rc == IDN2_OK) {
            return "xn--" + std::string(output.data(), output_length);
        }
        // # nocov start
        // libidn2 error handling: the pre-sized buffer never triggers a resize
        // in practice, and label-level failures are caught and retried on the
        // fallback backend by default_encode_label.
        if (rc == IDN2_PUNYCODE_BIG_OUTPUT) {
            size_t next_size = std::max(buffer_size * 2, output_length + 1);
            if (next_size <= buffer_size) {
                return ErrorCode::punycode_overflow;
            }
            buffer_size = next_size;
            continue;
        }

        return libidn2_failure<std::string>(rc);
        // # nocov end
    }
}

// Whatever `any_ascii` says, libidn2 has its own idea of a basic code point; the
// only caller that sets it never comes here (ADR-003).
Decoded decode_label_libidn2(const std::string& alabel, bool /*any_ascii*/) {
    // libidn2 reads "_" in the digits, after the last hyphen, as the digit "a"
    // (#28). Only letters and 0-9 are digits (RFC 3492 section 5).
    if (alabel.find('_', alabel.rfind('-')) != std::string::npos) {
        return ErrorCode::invalid_punycode_digit;
    }

    const char* payload = alabel.c_str() + kAcePrefixLength;
    const size_t payload_size = alabel.size() - kAcePrefixLength;
    size_t buffer_size = std::max<size_t>(32, payload_size + 16);
    for (;;) {
        std::vector<uint32_t> output(buffer_size);
        size_t output_length = buffer_size;
        int rc = idn2_punycode_decode(
            payload,
            payload_size,
            output.data(),
            &output_length
        );

        if (rc == IDN2_OK) {
            output.resize(output_length);
            // libidn2 refuses a high surrogate but not a low one (#27).
            if (!std::all_of(output.begin(), output.end(),
                             is_valid_unicode_scalar)) {
                return ErrorCode::decoded_code_point_out_of_range;
            }
            return output;
        }
        // # nocov start
        // See encode_label_libidn2: buffer never resizes in practice and
        // label-level failures fall back via default_decode_label.
        if (rc == IDN2_PUNYCODE_BIG_OUTPUT) {
            size_t next_size = std::max(buffer_size * 2, output_length + 1);
            if (next_size <= buffer_size) {
                return ErrorCode::punycode_overflow;
            }
            buffer_size = next_size;
            continue;
        }

        return libidn2_failure<std::vector<uint32_t>>(rc);
        // # nocov end
    }
}

bool has_uppercase_payload(const std::string& alabel) {
    return std::any_of(alabel.begin() + kAcePrefixLength, alabel.end(), [](char c) {
        return c >= 'A' && c <= 'Z';
    });
}

// libidn2 first, then the in-tree codec for whatever it refuses, so a refusal
// carries the in-tree reason. Running out of memory still throws, from either.
Encoded default_encode_label(const std::vector<uint32_t>& ulabel) {
    Encoded encoded = encode_label_libidn2(ulabel);
    if (encoded.ok) {
        return encoded;
    }
    return punycode_encode(ulabel);  // # nocov (libidn2 takes every valid label)
}

Decoded default_decode_label(const std::string& alabel, bool any_ascii) {
    if (has_uppercase_payload(alabel)) {
        return punycode_decode(alabel, any_ascii);
    }

    Decoded decoded = decode_label_libidn2(alabel, any_ascii);
    if (decoded.ok) {
        return decoded;
    }
    return punycode_decode(alabel, any_ascii);
}
#endif

}  // namespace

bool libidn2_backend_available() noexcept {
#ifdef PUNYCODER_USE_LIBIDN2
    return true;
#else
    return false;
#endif
}

LabelBackend select_label_backend(BackendPreference preference) {
    if (preference == BackendPreference::fallback) {
        return {&punycode_encode, &punycode_decode, "fallback"};
    }

#ifdef PUNYCODER_USE_LIBIDN2
    if (preference == BackendPreference::libidn2) {
        return {&encode_label_libidn2, &decode_label_libidn2, "libidn2"};
    }
    return {&default_encode_label, &default_decode_label, "libidn2+fallback"};
#else
    (void) preference;
    return {&punycode_encode, &punycode_decode, "fallback"};
#endif
}

}  // namespace punycoder
