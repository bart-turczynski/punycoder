#include "punycoder_core.h"

#include <stdexcept>

namespace punycoder {

namespace {

// # nocov start
// Defensive: reached only if a new ErrorCode is added without a switch arm
// below. The exhaustive switches keep this unreachable in practice.
[[noreturn]] void unreachable_error_code(ErrorCode code) {
    throw std::logic_error(
        "punycoder: unhandled ErrorCode value " +
        std::to_string(static_cast<int>(code))
    );
}
// # nocov end

std::string format_error(ErrorCode code, const std::string& detail) {
    switch (code) {
    case ErrorCode::invalid_punycode_digit:
        return "Invalid punycode digit";
    case ErrorCode::invalid_utf8_sequence:
        return "Invalid UTF-8 sequence";
    case ErrorCode::truncated_utf8_sequence:
        return "Truncated UTF-8 sequence";
    case ErrorCode::invalid_utf8_continuation:
        return "Invalid UTF-8 continuation byte";
    case ErrorCode::overlong_utf8_sequence:
        return "Overlong UTF-8 sequence";
    case ErrorCode::invalid_utf8_code_point:
        return "Invalid UTF-8 code point";
    case ErrorCode::invalid_unicode_code_point:
        return "Invalid Unicode code point";  // # nocov (guarded upstream)
    case ErrorCode::empty_domain_label:
        return "Domain label cannot be empty";  // # nocov (guarded upstream)
    case ErrorCode::invalid_punycode_label:
        return "Invalid punycode label";
    case ErrorCode::punycode_overflow:
        return "Punycode overflow";
    // Reached when the fallback decoder rejects a non-LDH literal code point
    // in an A-label (PUNY-ypjwnagl), e.g. non-strict puny_decode("xn--(o)-...").
    case ErrorCode::invalid_basic_code_point:
        return "Invalid basic code point in punycode";
    case ErrorCode::truncated_punycode_input:
        return "Truncated punycode input";
    case ErrorCode::decoded_code_point_out_of_range:
        return "Decoded code point out of range";
    case ErrorCode::domain_empty:
        return "Domain name cannot be empty";
    case ErrorCode::domain_too_long:
        return "Domain name too long (max 253 characters in xn-- form)";
    case ErrorCode::domain_empty_label:
        return "Domain contains empty label";
    case ErrorCode::domain_label_too_long:
        return "Domain label too long (max 63 characters)";
    case ErrorCode::domain_label_hyphen:
        return "Domain label cannot start or end with hyphen";
    case ErrorCode::ascii_domain_characters:
        return "ASCII domain labels may contain only letters, numbers and hyphens";
    case ErrorCode::looks_like_url:
        return "input looks like a URL, not a domain label; "
               "extract the host first (e.g. rurl::get_host())";
    case ErrorCode::encoded_label_too_long:
        return "Encoded punycode label exceeds 63 characters";
    case ErrorCode::label_length_limit:
        return "Domain label exceeds maximum supported length";
    case ErrorCode::backend_failure:
        if (!detail.empty()) {
            return detail;
        }
        return "Backend failure";  // # nocov (backend_failure always carries detail)
    }

    unreachable_error_code(code);  // # nocov
}

}  // namespace

// The text is built in here, not in throw_error(), so that no string is alive
// there when the exception leaves: a cleanup on its way costs almost as much as
// one more function (#18).
PunycoderError::PunycoderError(ErrorCode code)
    : std::runtime_error(format_error(code, "")), code_(code) {}

PunycoderError::PunycoderError(ErrorCode code, const std::string& detail)
    : std::runtime_error(format_error(code, detail)), code_(code) {}

ErrorCode PunycoderError::code() const noexcept {
    return code_;
}

const char* error_code_name(ErrorCode code) noexcept {
    switch (code) {
    case ErrorCode::invalid_punycode_digit:
        return "invalid_punycode_digit";
    case ErrorCode::invalid_utf8_sequence:
        return "invalid_utf8_sequence";
    case ErrorCode::truncated_utf8_sequence:
        return "truncated_utf8_sequence";
    case ErrorCode::invalid_utf8_continuation:
        return "invalid_utf8_continuation";
    case ErrorCode::overlong_utf8_sequence:
        return "overlong_utf8_sequence";
    case ErrorCode::invalid_utf8_code_point:
        return "invalid_utf8_code_point";
    case ErrorCode::invalid_unicode_code_point:
        return "invalid_unicode_code_point";  // # nocov (guarded upstream)
    case ErrorCode::empty_domain_label:
        return "empty_domain_label";  // # nocov (guarded upstream)
    case ErrorCode::invalid_punycode_label:
        return "invalid_punycode_label";
    case ErrorCode::punycode_overflow:
        return "punycode_overflow";
    case ErrorCode::invalid_basic_code_point:
        return "invalid_basic_code_point";  // # nocov (fallback-decoder guard)
    case ErrorCode::truncated_punycode_input:
        return "truncated_punycode_input";
    case ErrorCode::decoded_code_point_out_of_range:
        return "decoded_code_point_out_of_range";
    case ErrorCode::domain_empty:
        return "domain_empty";
    case ErrorCode::domain_too_long:
        return "domain_too_long";
    case ErrorCode::domain_empty_label:
        return "domain_empty_label";
    case ErrorCode::domain_label_too_long:
        return "domain_label_too_long";
    case ErrorCode::domain_label_hyphen:
        return "domain_label_hyphen";
    case ErrorCode::ascii_domain_characters:
        return "ascii_domain_characters";
    // # nocov start
    // Thrown only by the puny_* URL guard, never surfaced through
    // validate_domain's error_code_name path.
    case ErrorCode::looks_like_url:
        return "looks_like_url";
    // # nocov end
    case ErrorCode::encoded_label_too_long:
        return "encoded_label_too_long";
    case ErrorCode::label_length_limit:
        return "label_length_limit";
    // # nocov start
    // backend_failure is caught by the default backend and retried as fallback
    // rather than surfaced through validate_domain's error_code_name path.
    case ErrorCode::backend_failure:
        return "backend_failure";
    }

    return "unknown_error";
    // # nocov end
}

[[noreturn]] void throw_error(ErrorCode code) {
    throw PunycoderError(code);
}

[[noreturn]] void throw_error(ErrorCode code, const std::string& detail) {
    throw PunycoderError(code, detail);
}

}  // namespace punycoder
