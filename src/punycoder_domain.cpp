#include "punycoder_core.h"

#include <algorithm>
#include <cstddef>
#include <string>
#include <vector>

#include "punycoder_label.h"

namespace punycoder {

namespace {

// By range, not with <cctype>, which follows the locale: in a macOS UTF-8
// locale std::isalpha() calls some bytes of non-ASCII characters letters.
bool is_ascii_letter(unsigned char c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
}

bool is_valid_ascii_domain_char(unsigned char c) {
    return is_ascii_letter(c) || (c >= '0' && c <= '9') || c == '-';
}

// The longest name DNS carries (RFC 1035 section 2.3.4), counted as DNS does:
// every label in its xn-- form, prefix included, and the name with its
// separating dots but without the root dot.
constexpr size_t kMaxDnsNameOctets = 253;

// Why a name is read. The checks are the same but for this: only `check` applies
// the DNS limits, so it encodes a non-ASCII label to count it, as `encode` does
// to give it.
enum class Purpose { encode, decode, check };

// Code points in UTF-8 text: every byte but the continuation bytes. Never more
// than the bytes, ill-formed text included; the labels are checked later.
size_t count_codepoints(const std::string& utf8, size_t end) {
    return static_cast<size_t>(std::count_if(
        utf8.begin(), utf8.begin() + static_cast<std::ptrdiff_t>(end),
        [](char c) { return (static_cast<unsigned char>(c) & 0xC0) != 0x80; }
    ));
}

// The one path for a label: checks it, then appends to `out` what it becomes.
// That is its A-label for `encode`, its U-label for `decode` and, for `check`,
// the form DNS carries, so that the length of `out` is the length DNS counts.
// `decode` appends a non-ASCII label as given, and so does `check` without
// `strict`, which counts nothing.
//
// A refused name costs about 100 times an accepted one, nearly all of it the
// exception on its way out, and every function it has to pass through adds to
// that (#18). So this file throws where it refuses, not through throw_error(),
// and `purpose` is a template argument here and in read_domain(): each of them
// then has one caller and is inlined into encode_domain(), decode_domain() or
// check_domain().
template <Purpose purpose>
void append_label(
    const std::string& label,
    const LabelBackend& backend,
    bool strict,
    std::string& out
) {
    if (label.empty()) {
        throw PunycoderError(ErrorCode::domain_empty_label);
    }

    // The cap on a label as given, an ASCII or non-ASCII one too, whatever the
    // DNS limits say. LabelRules::max_length caps the xn-- form.
    if (label.size() > kMaxLabelLength) {
        throw PunycoderError(ErrorCode::label_length_limit);
    }

    // The label as given: "xn----bga" passes, although it stands for a label
    // that starts with a hyphen. The help says so (#34).
    if (strict && (label.front() == '-' || label.back() == '-')) {
        // Behaviorally covered (see test-validators.R), but the coverage tool
        // does not credit this throw.
        throw PunycoderError(ErrorCode::domain_label_hyphen);  // # nocov
    }

    bool is_ascii = true;
    for (unsigned char c : label) {
        if (c >= 0x80) {
            is_ascii = false;
        } else if (strict && !is_valid_ascii_domain_char(c)) {
            throw PunycoderError(ErrorCode::ascii_domain_characters);
        }
    }

    const bool dns_limits = strict && purpose == Purpose::check;
    LabelRules rules{backend, kMaxLabelLength, false};
    if (is_ascii) {
        if (dns_limits && label.size() > kMaxDnsLabelLength) {
            throw PunycoderError(ErrorCode::domain_label_too_long);
        }
        if (!starts_with_xn_prefix(label)) {
            out += label;
            return;
        }
        const Decoded decoded = read_alabel(label, rules);
        if (!decoded.ok) {
            throw PunycoderError(decoded.error, decoded.detail);
        }
        // Non-strict callers keep the lenient best-effort decode. RFC 5891
        // section 5.3 asks for this check. No label is known that fails it here:
        // a payload decodes to a label of its own unless only its case differs,
        // and one without a non-ASCII character ends in a hyphen, which is
        // refused above.
        if (strict && !is_canonical_alabel(label, decoded.value, rules)) {
            throw PunycoderError(ErrorCode::invalid_punycode_label);  // # nocov
        }
        if (purpose == Purpose::decode) {
            out += codepoints_to_utf8(decoded.value);
        } else {
            out += label;
        }
        return;
    }

    // Refuses ill-formed UTF-8, so it runs even where the label is not encoded.
    const std::vector<uint32_t> ulabel = utf8_to_codepoints(label);
    if (purpose != Purpose::encode && !dns_limits) {
        out += label;
        return;
    }

    if (dns_limits) {
        rules.max_length = kMaxDnsLabelLength;
    }
    const Encoded encoded = write_alabel(ulabel, rules);
    if (!encoded.ok) {
        // Too long is the only way to fail for a label the cap above let in.
        throw PunycoderError(dns_limits ? ErrorCode::encoded_label_too_long
                                        : encoded.error, encoded.detail);
    }
    out += encoded.value;
}

bool looks_like_url_input(const std::string& input) {
    // Characters that no host name holds and that end or precede one in a URL.
    // "://" and a protocol-relative "//host" need no test of their own, since
    // both hold a '/'. A ':' counts wherever it stands: while it had to follow
    // what could be a scheme, "example.com:80" was refused and "1.2.3.4:80" was
    // not (#32).
    //
    // Scanning mark by mark looks wasteful next to a hand-rolled single pass,
    // but is not: each find() lowers to a vectorized memchr, while a
    // byte-at-a-time loop measured 0.81x -- i.e. slower than what it replaced.
    for (const char mark : {'/', '?', '#', '@', ':'}) {
        if (input.find(mark) != std::string::npos) {
            return true;
        }
    }
    return false;
}

// The one path for a name: checks it, puts each label through append_label()
// and keeps the dots, the root dot included.
template <Purpose purpose>
std::string read_domain(
    const std::string& domain,
    const LabelBackend& backend,
    bool strict
) {
    if (looks_like_url_input(domain)) {
        throw PunycoderError(ErrorCode::looks_like_url);
    }

    const bool has_root_dot = !domain.empty() && domain.back() == '.';
    const size_t end = domain.size() - (has_root_dot ? 1 : 0);
    if (end == 0) {
        throw PunycoderError(ErrorCode::domain_empty);
    }

    // The name's length counts its encoded form (#15), which has at least one
    // octet per code point: an ASCII label is itself, an encoded one is longer.
    // So more than 253 code points are too many whatever they encode to, and
    // such a name is refused before any label is read. For an all-ASCII name
    // this is the whole check.
    const bool dns_limits = strict && purpose == Purpose::check;
    if (dns_limits && count_codepoints(domain, end) > kMaxDnsNameOctets) {
        throw PunycoderError(ErrorCode::domain_too_long);
    }

    std::string out;
    out.reserve(domain.size() + 8);
    std::string label;
    size_t start = 0;
    while (start <= end) {
        const size_t dot = std::min(domain.find('.', start), end);
        label.assign(domain, start, dot - start);
        append_label<purpose>(label, backend, strict, out);
        if (dot < domain.size()) {
            out.push_back('.');
        }
        start = dot + 1;
    }

    if (dns_limits && out.size() - (has_root_dot ? 1 : 0) > kMaxDnsNameOctets) {
        throw PunycoderError(ErrorCode::domain_too_long);
    }
    return out;
}

}  // namespace

std::string encode_domain(
    const std::string& domain,
    const LabelBackend& backend,
    bool strict
) {
    return read_domain<Purpose::encode>(domain, backend, strict);
}

std::string decode_domain(
    const std::string& domain,
    const LabelBackend& backend,
    bool strict
) {
    return read_domain<Purpose::decode>(domain, backend, strict);
}

void check_domain(
    const std::string& domain,
    const LabelBackend& backend,
    bool strict
) {
    read_domain<Purpose::check>(domain, backend, strict);
}

}  // namespace punycoder
