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

// DNS limits (RFC 1035 section 2.3.4), counted on the name as DNS carries it:
// every label in its xn-- form, prefix included, and the name with its
// separating dots but without the root dot.
constexpr size_t kMaxDnsLabelOctets = 63;
constexpr size_t kMaxDnsNameOctets = 253;

// Why a name is read. The checks are the same but for these: only `check`
// applies the DNS limits, and only `encode` caps the A-label it makes.
enum class Purpose { encode, decode, check };

// Code points in UTF-8 text: every byte but the continuation bytes. Never more
// than the bytes, ill-formed text included; the labels are checked later.
size_t count_codepoints(const std::string& utf8, size_t end) {
    return static_cast<size_t>(std::count_if(
        utf8.begin(), utf8.begin() + static_cast<std::ptrdiff_t>(end),
        [](char c) { return (static_cast<unsigned char>(c) & 0xC0) != 0x80; }
    ));
}

// RFC 5891 §5.4 / UTS-46: a valid A-label is canonical, i.e. it must re-encode
// to exactly itself. The xn-- prefix is compared case-insensitively (already
// guaranteed by the prefix detector); the payload must match byte-for-byte,
// which rejects uppercase digits and other non-canonical encodings. An ASCII
// label has no A-label, so what decodes to one is not canonical either.
bool is_canonical_alabel(
    const std::string& alabel,
    const std::vector<uint32_t>& decoded,
    const LabelBackend& backend
) {
    if (!has_non_ascii(decoded)) {
        return false;
    }
    const Encoded reencoded = backend.encode(decoded);
    return reencoded.ok &&
           reencoded.value.compare(4, std::string::npos,
                                   alabel, 4, std::string::npos) == 0;
}

// The one path for a label: checks it, then appends to `out` what it becomes.
// That is its A-label for `encode`, its U-label for `decode` and, for `check`,
// the form DNS carries, so that the length of `out` is the length DNS counts.
// Without `strict`, `check` and `decode` do not encode a non-ASCII label but
// append it as given.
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

    // Hard length cap applied independently of DNS validation. This guard
    // keeps non-DNS raw codec modes from handing pathologically long labels to
    // the O(n^2) decoder (the encoder is O(n log n)) unbounded.
    if (label.size() > kMaxLabelLength) {
        throw PunycoderError(ErrorCode::label_length_limit);
    }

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
    if (is_ascii) {
        if (dns_limits && label.size() > kMaxDnsLabelOctets) {
            throw PunycoderError(ErrorCode::domain_label_too_long);
        }
        if (!starts_with_xn_prefix(label)) {
            out += label;
            return;
        }
        // Non-strict callers keep the lenient best-effort decode.
        const Decoded decoded = backend.decode(label);
        if (!decoded.ok) {
            throw PunycoderError(decoded.error, decoded.detail);
        }
        if (strict && !is_canonical_alabel(label, decoded.value, backend)) {
            // Behaviorally covered (non-canonical A-label test in
            // test-validators.R); the tool does not credit this throw.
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
    if (purpose != Purpose::encode && !strict) {
        out += label;
        return;
    }

    const Encoded encoded = backend.encode(ulabel);
    if (!encoded.ok) {
        throw PunycoderError(encoded.error, encoded.detail);  // # nocov (needs a longer label)
    }
    if (dns_limits && encoded.value.size() > kMaxDnsLabelOctets) {
        throw PunycoderError(ErrorCode::encoded_label_too_long);
    }
    // The input cap above bounds the U-label at kMaxLabelLength bytes, not
    // the A-label it encodes to: spread-out code points can encode to more.
    // Cap the output too, so its length never stops an A-label emitted here
    // from decoding again (PUNY-rsnffxky, as finalize_label does for
    // host_normalize() in PUNY-pcjmitrh). The input cap already bounds the encoder's work, so no
    // pre-encode bound is needed. Only an emitted A-label is capped: strict
    // decode and check also encode a non-ASCII label, as a check, and must
    // accept that U-label as before.
    if (purpose == Purpose::encode && encoded.value.size() > kMaxLabelLength) {
        throw PunycoderError(ErrorCode::label_length_limit);
    }
    out += purpose == Purpose::decode ? label : encoded.value;
}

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
        is_ascii_letter(static_cast<unsigned char>(input[0]))) {
        bool scheme_like = std::all_of(
            input.begin() + 1,
            input.begin() + colon_pos,
            [](char c) {
                return is_valid_ascii_domain_char(static_cast<unsigned char>(c)) ||
                       c == '+' || c == '.';
            }
        );
        if (scheme_like) {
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
