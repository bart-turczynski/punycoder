#ifndef PUNYCODER_CORE_H
#define PUNYCODER_CORE_H

#include <cstddef>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <vector>

namespace punycoder {

enum class ErrorCode {
    invalid_punycode_digit,
    invalid_utf8_sequence,
    truncated_utf8_sequence,
    invalid_utf8_continuation,
    overlong_utf8_sequence,
    invalid_utf8_code_point,
    invalid_unicode_code_point,
    invalid_punycode_label,
    punycode_overflow,
    invalid_basic_code_point,
    truncated_punycode_input,
    decoded_code_point_out_of_range,
    domain_empty,
    domain_too_long,
    domain_empty_label,
    domain_label_too_long,
    domain_label_hyphen,
    ascii_domain_characters,
    looks_like_url,
    encoded_label_too_long,
    label_length_limit,
    idna2008_disallowed,
    idna2008_label,
    backend_failure
};

class PunycoderError : public std::runtime_error {
public:
    // `detail` is the text for backend_failure, the one code without its own.
    explicit PunycoderError(ErrorCode code, const char* detail = "");
    ErrorCode code() const noexcept;

private:
    ErrorCode code_;
};

[[noreturn]] void throw_error(ErrorCode code);
const char* error_code_name(ErrorCode code) noexcept;

// UTF-8 codec utilities. Used by every encode/decode path and by the
// label/domain validators.
std::vector<uint32_t> utf8_to_codepoints(const std::string& input);
std::string codepoints_to_utf8(const std::vector<uint32_t>& codepoints);
bool has_non_ascii(const std::vector<uint32_t>& codepoints);

constexpr inline bool is_valid_unicode_scalar(uint32_t cp) noexcept {
    return cp <= 0x10FFFF && (cp < 0xD800 || cp > 0xDFFF);
}

struct LabelBackend;  // punycoder_label.h

// The domain layer: a name, label by label. Each throws PunycoderError for a
// name it refuses, a URL among them. encode_domain() and decode_domain() back
// puny_encode() and puny_decode() and apply no DNS length limit.
// check_domain() backs validate_domain(): under `strict` it applies the DNS
// limits, and it returns when the name is valid. `idna2008`, which needs
// `strict`, adds check_idna2008() (punycoder_normalize.h) for a name that passes.
std::string encode_domain(
    const std::string& domain, const LabelBackend& backend, bool strict);
std::string decode_domain(
    const std::string& domain, const LabelBackend& backend, bool strict);
void check_domain(
    const std::string& domain, const LabelBackend& backend, bool strict,
    bool idna2008);

}  // namespace punycoder

#endif
