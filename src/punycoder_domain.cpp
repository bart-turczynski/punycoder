#include "punycoder_core.h"

#include <algorithm>
#include <cctype>
#include <utility>

namespace punycoder {

namespace {

std::vector<std::string> split_on_dot(const std::string& domain) {
    std::vector<std::string> parts;
    parts.reserve(static_cast<size_t>(
        std::count(domain.begin(), domain.end(), '.') + 1
    ));
    size_t start = 0;

    for (size_t i = 0; i <= domain.size(); ++i) {
        if (i == domain.size() || domain[i] == '.') {
            parts.push_back(domain.substr(start, i - start));
            start = i + 1;
        }
    }

    return parts;
}

bool is_valid_ascii_domain_char(unsigned char c) {
    return std::isalnum(c) != 0 || c == '-';
}

// DNS limits (RFC 1035 section 2.3.4), counted on the name as DNS carries it:
// every label in its xn-- form, prefix included, and the name with its
// separating dots but without the root dot.
constexpr size_t kMaxDnsLabelOctets = 63;
constexpr size_t kMaxDnsNameOctets = 253;

// Code points in UTF-8 text: every byte but the continuation bytes. Never more
// than the bytes, ill-formed text included; the labels are checked later.
size_t count_codepoints(const std::string& utf8) {
    return static_cast<size_t>(std::count_if(utf8.begin(), utf8.end(),
        [](char c) { return (static_cast<unsigned char>(c) & 0xC0) != 0x80; }
    ));
}

LabelInfo classify_label(
    const std::string& label,
    bool strict,
    bool verify_dns_length
) {
    if (label.empty()) {
        throw_error(ErrorCode::domain_empty_label);
    }

    // Hard length cap applied independently of DNS validation. This guard
    // keeps non-DNS raw codec modes from handing pathologically long labels to
    // the O(n^2) decoder (the encoder is O(n log n)) unbounded.
    if (label.size() > kMaxLabelLength) {
        throw_error(ErrorCode::label_length_limit);
    }

    LabelInfo info;
    info.value = label;
    info.has_xn_prefix = starts_with_xn_prefix(label);

    if (strict) {
        if (label.front() == '-' || label.back() == '-') {
            // Behaviorally covered (see test-validators.R), but the coverage
            // tool does not credit this nested guard throw.
            throw_error(ErrorCode::domain_label_hyphen);  // # nocov
        }
    }

    for (unsigned char c : label) {
        if (c >= 0x80) {
            info.is_ascii = false;
            continue;
        }
        if (strict && !is_valid_ascii_domain_char(c)) {
            throw_error(ErrorCode::ascii_domain_characters);
        }
    }

    info.needs_encoding = !info.is_ascii;
    info.needs_decoding = info.is_ascii && info.has_xn_prefix;

    if (strict && verify_dns_length && info.is_ascii &&
        label.size() > kMaxDnsLabelOctets) {
        throw_error(ErrorCode::domain_label_too_long);
    }

    return info;
}

// Returns the label's length in octets as DNS counts it. Without `strict` a
// label that needs encoding is not always encoded, and then this is the length
// as given; only strict validation reads it.
size_t plan_label_transform(
    LabelInfo* label,
    const LabelBackend& backend,
    bool strict,
    bool verify_dns_length,
    DomainTransform transform
) {
    if (label->needs_decoding) {
        std::string decoded = backend.decode(label->value);
        if (strict) {
            if (decoded.empty()) {
                throw_error(ErrorCode::invalid_punycode_label);  // # nocov (backends reject empty decodes earlier)
            }
            // RFC 5891 §5.4 / UTS-46: a valid A-label is canonical, i.e. it
            // must re-encode to exactly itself. The xn-- prefix is compared
            // case-insensitively (already guaranteed by the prefix detector);
            // the payload must match byte-for-byte, which rejects uppercase
            // payloads and other non-canonical encodings. Non-strict callers
            // keep the lenient best-effort decode.
            std::string reencoded = backend.encode(decoded);
            if (!starts_with_xn_prefix(reencoded) ||
                reencoded.compare(4, std::string::npos,
                                  label->value, 4, std::string::npos) != 0) {
                // Behaviorally covered (non-canonical A-label test in
                // test-validators.R); the tool does not credit this throw.
                throw_error(ErrorCode::invalid_punycode_label);  // # nocov
            }
        }
        if (transform == DomainTransform::decode) {
            label->transformed = std::move(decoded);
        }
        return label->value.size();
    }

    if (!label->needs_encoding) {
        return label->value.size();
    }

    if (transform != DomainTransform::encode && !strict) {
        // The backend.encode call below would normally walk the UTF-8; on
        // this branch it doesn't run, so validate directly to preserve the
        // contract that any non-ASCII label is checked for well-formed UTF-8.
        utf8_to_codepoints(label->value);
        return label->value.size();
    }

    std::string encoded = backend.encode(label->value);
    const size_t encoded_size = encoded.size();
    if (strict && verify_dns_length && encoded_size > kMaxDnsLabelOctets) {
        throw_error(ErrorCode::encoded_label_too_long);
    }
    // The input cap above bounds the U-label at kMaxLabelLength bytes, not
    // the A-label it encodes to: spread-out code points can encode to more.
    // Cap the output too, so every A-label emitted here decodes again
    // (PUNY-rsnffxky, as finalize_label does for host_normalize() in
    // PUNY-pcjmitrh). The input cap already bounds the encoder's work, so no
    // pre-encode bound is needed. Only an emitted A-label is capped: strict
    // decode and validation also encode a non-ASCII label, as a check, and
    // must accept that U-label as before.
    if (transform == DomainTransform::encode &&
        encoded_size > kMaxLabelLength) {
        throw_error(ErrorCode::label_length_limit);
    }
    if (transform == DomainTransform::encode) {
        label->transformed = std::move(encoded);
    }
    return encoded_size;
}

}  // namespace

bool looks_like_url_input(const std::string& input) {
    // The hierarchical markers below subsume the two forms that used to be
    // tested first: "://" contains a '/', and a protocol-relative "//host"
    // starts with one, so both are still rejected here -- by the '/' scan
    // rather than by a scan of their own. Dropping those two redundant passes
    // measured 1.55x faster on a bare-host corpus (the FALSE arm, which is the
    // one that has to read the whole string).
    //
    // Scanning marker-by-marker looks wasteful next to a hand-rolled single
    // pass, but is not: each find() lowers to a vectorized memchr, while a
    // byte-at-a-time loop measured 0.81x -- i.e. slower than what it replaced.
    if (input.find('/') != std::string::npos ||
        input.find('?') != std::string::npos ||
        input.find('#') != std::string::npos ||
        input.find('@') != std::string::npos) {
        return true;
    }

    size_t colon_pos = input.find(':');
    if (colon_pos != std::string::npos && colon_pos > 0 &&
        std::isalpha(static_cast<unsigned char>(input[0])) != 0) {
        bool scheme_like = std::all_of(
            input.begin() + 1,
            input.begin() + colon_pos,
            [](char c) {
                unsigned char uc = static_cast<unsigned char>(c);
                return std::isalnum(uc) != 0 || c == '+' || c == '-' || c == '.';
            }
        );
        if (scheme_like) {
            return true;
        }
    }

    return false;
}

ParsedDomain validate_and_parse_domain(
    const std::string& domain,
    const LabelBackend& backend,
    bool strict,
    bool verify_dns_length,
    DomainTransform transform
) {
    if (domain.empty()) {
        throw_error(ErrorCode::domain_empty);
    }

    ParsedDomain result;
    result.has_trailing_dot = !domain.empty() && domain.back() == '.';

    std::string core = domain;
    if (result.has_trailing_dot) {
        core.pop_back();
    }

    if (core.empty()) {
        throw_error(ErrorCode::domain_empty);
    }

    // The name's length counts its encoded form (#15), which has at least one
    // octet per code point: an ASCII label is itself, an encoded one is longer.
    // So more than 253 code points are too many whatever they encode to, and
    // such a name is refused before any label is read. For an all-ASCII name
    // this is the whole check.
    const bool verify_name_length = strict && verify_dns_length;
    if (verify_name_length && count_codepoints(core) > kMaxDnsNameOctets) {
        throw_error(ErrorCode::domain_too_long);
    }

    std::vector<std::string> raw_labels = split_on_dot(core);
    result.labels.reserve(raw_labels.size());
    size_t encoded_size = raw_labels.size() - 1;  // the separating dots
    for (const std::string& raw_label : raw_labels) {
        LabelInfo label = classify_label(raw_label, strict, verify_dns_length);
        encoded_size += plan_label_transform(
            &label, backend, strict, verify_dns_length, transform
        );
        result.labels.push_back(std::move(label));
    }

    if (verify_name_length && encoded_size > kMaxDnsNameOctets) {
        throw_error(ErrorCode::domain_too_long);
    }

    return result;
}

}  // namespace punycoder
