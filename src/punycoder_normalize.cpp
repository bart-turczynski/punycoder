#include "punycoder_normalize.h"

#include <algorithm>
#include <string>
#include <utility>
#include <vector>

#include "punycoder_core.h"
#include "punycoder_label.h"
#include "punycoder_nfc.h"
#include "punycoder_unicode_version.h"
#include "unicode_tables.h"

namespace punycoder {

namespace {

constexpr uint32_t kFullStop = 0x2E;  // U+002E FULL STOP, the label separator.
constexpr uint32_t kHyphen = 0x2D;    // U+002D HYPHEN-MINUS.
constexpr uint32_t kZwnj = 0x200C;    // ZERO WIDTH NON-JOINER.
constexpr uint32_t kZwj = 0x200D;     // ZERO WIDTH JOINER.
constexpr uint8_t kVirama = 9;        // canonical combining class of viramas.

// The host limit of VerifyDnsLength (contract section 3/5); the label limit is
// kMaxDnsLabelLength.
//
// It lets host_normalize_one() refuse a long host before any label is decoded
// or encoded (PUNY-ttjakmgu), and refuses nothing that step 5 would accept:
// every output label has at least as many octets as the U-label piece it came
// from has code points. An ASCII label is copied, an A-label is emitted as its
// own input in UTF-8, at least one octet per code point (has_ace_prefix checks
// only the prefix, so "xn--" + U+00FC reaches it), and an encoded label has >=
// 4 + n (write_alabel()). The pieces plus the separating dots are exactly the
// mapped, NFC code points, so a host with more than 253 of those cannot join to
// 253 octets or fewer. The root dot is stripped before that count and is not
// part of the total.
constexpr std::size_t kMaxHostOctets = 253;

// How this profile reads and writes A-labels. The codec is always the in-tree
// one (ADR-003). Under VerifyDnsLength no A-label past the DNS limit can be in
// the result, so none is decoded either.
LabelRules label_rules(const NormalizeOptions& opts) {
    return {select_label_backend(BackendPreference::fallback),
            opts.verify_dns_length ? kMaxDnsLabelLength
                                   : opts.label_length_limit(),
            !opts.use_std3};
}

HostNormalizeResult invalid() { return {false, std::string()}; }

// True for a label that begins with the lowercase ACE prefix. Mapping has
// already lowercased the input, so only "xn--" (never "XN--") reaches here.
bool has_ace_prefix(const std::vector<uint32_t>& label) {
    return label.size() >= 4 && label[0] == 'x' && label[1] == 'n' &&
           label[2] == kHyphen && label[3] == kHyphen;
}

using ucd::BidiClass;
using ucd::IdnaStatus;
using ucd::JoiningType;

// Bidi_Class of a character that the version has (ADR-021).
BidiClass bidi_class_in(uint32_t cp, const UnicodeVersion& version) {
    for (std::size_t i = 0; i < version.bidi_count; ++i) {
        if (version.bidi[i].cp == cp) return version.bidi[i].value;
    }
    return ucd::bidi_class(cp);
}

// UTS-46 mapping (contract step 3a). Returns false if any code point is
// disallowed. UseSTD3ASCIIRules has no part here: Unicode's table marks the
// ASCII characters it forbids as valid, and check_characters() refuses them.
bool map_codepoints(const std::vector<uint32_t>& in,
                    std::vector<uint32_t>& out) {
    out.clear();
    out.reserve(in.size());
    for (uint32_t cp : in) {
        const uint32_t* map = nullptr;
        uint32_t len = 0;
        switch (ucd::idna_lookup(cp, map, len)) {
        case IdnaStatus::valid:
        case IdnaStatus::deviation:  // non-transitional: keep ß, ς, ZWJ, ZWNJ
            out.push_back(cp);
            break;
        case IdnaStatus::ignored:
            break;  // dropped
        case IdnaStatus::mapped:
            for (uint32_t i = 0; i < len; ++i) out.push_back(map[i]);
            break;
        case IdnaStatus::disallowed:
            return false;
        }
    }
    return true;
}

// CheckJoiners (UTS-46 §4.1 / RFC 5892 Appendix A): every ZWNJ/ZWJ in the
// label must satisfy its contextual rule.
bool check_joiners(const std::vector<uint32_t>& label) {
    for (std::size_t i = 0; i < label.size(); ++i) {
        const uint32_t cp = label[i];
        if (cp != kZwnj && cp != kZwj) continue;

        // Both rules: valid if the preceding character is a Virama.
        const bool virama_before =
            i > 0 && ucd::combining_class(label[i - 1]) == kVirama;

        if (cp == kZwj) {  // RFC 5892 A.2
            if (!virama_before) return false;
            continue;
        }

        // ZWNJ, RFC 5892 A.1. Virama-before is sufficient; otherwise the
        // context must match (L|D) T* ZWNJ T* (R|D).
        if (virama_before) continue;

        bool ok_left = false;
        for (std::size_t j = i; j-- > 0;) {
            const JoiningType jt = ucd::joining_type(label[j]);
            if (jt == JoiningType::T) continue;
            ok_left = jt == JoiningType::L || jt == JoiningType::D;
            break;
        }
        bool ok_right = false;
        for (std::size_t j = i + 1; j < label.size(); ++j) {
            const JoiningType jt = ucd::joining_type(label[j]);
            if (jt == JoiningType::T) continue;
            ok_right = jt == JoiningType::R || jt == JoiningType::D;
            break;
        }
        if (!ok_left || !ok_right) return false;
    }
    return true;
}

constexpr uint32_t bit(BidiClass c) {
    return uint32_t{1} << static_cast<unsigned>(c);
}

// The Bidi rule (RFC 5893 section 2) for one label: the class of its first
// character, that of its last one that is not NSM, and the set of all of them.
bool meets_bidi_rule(BidiClass first, BidiClass last, uint32_t seen) {
    constexpr uint32_t either =
        bit(BidiClass::EN) | bit(BidiClass::ES) | bit(BidiClass::CS) |
        bit(BidiClass::ET) | bit(BidiClass::ON) | bit(BidiClass::BN) |
        bit(BidiClass::NSM);
    constexpr uint32_t rtl = bit(BidiClass::R) | bit(BidiClass::AL);
    constexpr uint32_t numbers = bit(BidiClass::EN) | bit(BidiClass::AN);

    // Rule 1: the first character fixes the direction. Rules 5 and 6: what a
    // left-to-right label may hold, and end in.
    if (first == BidiClass::L) {
        return (seen & ~(either | bit(BidiClass::L))) == 0 &&
               (bit(last) & (bit(BidiClass::L) | bit(BidiClass::EN))) != 0;
    }
    // Rules 2 to 4, the same for a right-to-left label, which must not hold both
    // kinds of numbers.
    return (bit(first) & rtl) != 0 &&
           (seen & ~(either | rtl | bit(BidiClass::AN))) == 0 &&
           (bit(last) & (rtl | numbers)) != 0 && (seen & numbers) != numbers;
}

// CheckBidi. The rule counts only in a Bidi domain name, one where some label
// holds an R, AL or AN character (RFC 5893 section 1.4). Which it is may show in
// the last label only, so this keeps two facts about the labels read so far,
// and no label has to be kept for it (#38).
class BidiCheck {
public:
    explicit BidiCheck(const UnicodeVersion& version) : version_(version) {}

    // `label` is not empty. An empty one has no part in this.
    void add(const std::vector<uint32_t>& label) {
        const BidiClass first = bidi_class_in(label.front(), version_);
        BidiClass last = first;
        uint32_t seen = 0;
        for (uint32_t cp : label) {
            const BidiClass c = bidi_class_in(cp, version_);
            seen |= bit(c);
            if (c != BidiClass::NSM) last = c;
        }
        constexpr uint32_t bidi =
            bit(BidiClass::R) | bit(BidiClass::AL) | bit(BidiClass::AN);
        bidi_domain_ = bidi_domain_ || (seen & bidi) != 0;
        all_meet_rule_ = all_meet_rule_ && meets_bidi_rule(first, last, seen);
    }

    bool passes() const { return all_meet_rule_ || !bidi_domain_; }

private:
    const UnicodeVersion& version_;
    bool bidi_domain_ = false;
    bool all_meet_rule_ = true;
};

// V2/V3 (CheckHyphens): no "--" in the 3rd/4th positions, and no leading or
// trailing hyphen. Gated by check_hyphens; WHATWG beStrict=false drops it.
// V4 (not CheckHyphens): must not begin with "xn--". Only a decoded A-label
// can, since append_label() decodes or refuses any other label with that
// prefix. With the flag on, V2 covers it.
bool check_hyphens(const std::vector<uint32_t>& label, bool flag) {
    if (!flag) return !has_ace_prefix(label);
    if (label.size() >= 4 && label[2] == kHyphen && label[3] == kHyphen) {
        return false;
    }
    return label.front() != kHyphen && label.back() != kHyphen;
}

// V7. STD3 (UseSTD3ASCIIRules): ASCII labels may contain only letters, digits,
// and hyphen. Mapping has already case-folded A-Z to a-z, so only lowercase
// letters appear here. With the flag off, any ASCII passes.
//
// `from_alabel`: a canonical A-label decodes only to valid/deviation code
// points. A mapped/ignored/disallowed code point here means the A-label was not
// in canonical form. In any other label step 3a has seen to it.
bool check_characters(const std::vector<uint32_t>& label, bool from_alabel,
                      bool use_std3) {
    for (uint32_t cp : label) {
        if (cp < 0x80) {
            const bool ldh = (cp >= 'a' && cp <= 'z') ||
                             (cp >= '0' && cp <= '9') || cp == kHyphen;
            if (use_std3 && !ldh) return false;
        } else if (from_alabel) {
            const uint32_t* map = nullptr;
            uint32_t len = 0;
            const IdnaStatus st = ucd::idna_lookup(cp, map, len);
            if (st != IdnaStatus::valid && st != IdnaStatus::deviation) {
                return false;
            }
        }
    }
    return true;
}

// Validate one U-label, which is not empty, against the profile (contract step
// 3d, UTS-46 §4.1 criteria 1-8; "Vn" is criterion n, as in IdnaTestV2.txt's
// status codes, and STD3 is part of criterion 7). `from_alabel` is true when the
// label is the Punycode-decoded payload of an xn-- label. V5 (no U+002E inside a
// label) holds by construction: labels are the pieces between full stops.
// CheckBidi is about the whole name: see BidiCheck.
bool validate_label(const std::vector<uint32_t>& label, bool from_alabel,
                    const NormalizeOptions& opts) {
    // V7, as far as it depends on the version, and V1: label must be in NFC.
    //
    // Only decoded A-label payloads need either check. host_normalize_one()
    // asks the first of the whole name in step 3a, and applies NFC to it (step
    // 3b) *before* splitting on U+002E, which is a safe break: it is a starter
    // (ccc 0) that appears in no canonical decomposition and in no composition
    // pair, so canonical ordering never reorders across it and composition
    // never spans it. NFC(a "." b) is therefore NFC(a) "." NFC(b), and a label
    // taken straight from that split is already in NFC by construction.
    // Re-normalizing it here allocated two vectors and walked the Unicode
    // tables per label for a result that could not differ.
    if (from_alabel && (has_later_character(label, *opts.unicode_version) ||
                        nfc(label) != label)) {
        return false;
    }
    return !ucd::is_combining_mark(label.front()) &&  // V6
           check_hyphens(label, opts.check_hyphens) &&
           check_characters(label, from_alabel, opts.use_std3) &&
           check_joiners(label);  // V8
}

// Steps 3d and 4 for one label (already mapped + NFC): decode it if it begins
// with xn--, validate it, and append its canonical A-label form to `out`.
// Returns false for a label that makes the name invalid.
bool append_label(const std::vector<uint32_t>& label,
                  const NormalizeOptions& opts, const LabelRules& rules,
                  BidiCheck& bidi, std::string& out) {
    // UTS #46 section 4.1 states its validity criteria (CheckBidi included)
    // for a non-empty label, so an empty label passes them and encodes to
    // itself; VerifyDnsLength alone decides whether it may stay (step 5 in
    // append_labels()). "xn--" with an empty payload is not an empty label:
    // read_alabel() refuses it, as a Processing error (P4).
    if (label.empty()) return true;

    if (has_ace_prefix(label)) {
        // With UseSTD3ASCIIRules off, the part before the last hyphen may hold
        // any ASCII that survived mapping, as a U-label may.
        const std::string alabel = codepoints_to_utf8(label);
        const Decoded decoded = read_alabel(alabel, rules);
        if (!decoded.ok || !validate_label(decoded.value, true, opts) ||
            !is_canonical_alabel(alabel, decoded.value, rules)) {
            return false;
        }
        bidi.add(decoded.value);
        out += alabel;
        return true;
    }

    if (!validate_label(label, false, opts)) return false;
    bidi.add(label);
    if (!has_non_ascii(label)) {
        out += codepoints_to_utf8(label);  // already lowercased by mapping
        return true;
    }
    // Applies the A-label cap whatever VerifyDnsLength says, so an A-label
    // emitted here always decodes when normalized again under the same
    // profile and host_normalize() stays idempotent (PUNY-pcjmitrh).
    const Encoded encoded = write_alabel(label, rules);
    out += encoded.value;
    return encoded.ok;
}

// Steps 3c to 6: split the mapped, NFC name into labels on U+002E and join
// what they become. A label is done with before the next one is read, so a name
// costs no more memory for having many (#38).
//
// Step 5: VerifyDnsLength (UTS #46 section 4.2 step 4). Each A-label 1-63
// octets, so an empty label is rejected here (A4_2); total joined (the labels
// plus the separating dots, excluding the root dot) <= 253. With the flag off
// none of this applies and empty labels are kept, so "a..b", ".a", "a.." and ""
// all convert (IdnaTestV2 rows whose only errors are A4_1 / A4_2).
bool append_labels(const std::vector<uint32_t>& name,
                   const NormalizeOptions& opts, std::string& out) {
    const LabelRules rules = label_rules(opts);
    BidiCheck bidi(*opts.unicode_version);
    std::vector<uint32_t> label;
    auto begin = name.begin();
    for (;;) {
        const auto end = std::find(begin, name.end(), kFullStop);
        label.assign(begin, end);
        const std::size_t before = out.size();
        if (!append_label(label, opts, rules, bidi, out)) return false;
        const std::size_t octets = out.size() - before;
        if (opts.verify_dns_length &&
            (octets == 0 || octets > kMaxDnsLabelLength)) {
            return false;
        }
        if (end == name.end()) break;
        out.push_back('.');
        begin = end + 1;
    }
    return bidi.passes() &&
           (!opts.verify_dns_length || out.size() <= kMaxHostOctets);
}

// Step 2: terminal-dot capture, under VerifyDnsLength only. Strip exactly one
// trailing root dot and report it. "." alone and two or more trailing dots
// leave an empty label, which step 5 refuses. With VerifyDnsLength off every
// empty label is kept (UTS #46 section 4.2 step 4), the root label included, so
// there is nothing to capture: "x." splits into "x" and an empty label and
// reassembles to "x." on its own.
bool strip_root_dot(std::vector<uint32_t>& cps, const NormalizeOptions& opts) {
    if (!opts.verify_dns_length || cps.empty() || cps.back() != kFullStop) {
        return false;
    }
    cps.pop_back();
    return true;
}

}  // namespace

HostNormalizeResult host_normalize_one(const std::string& input,
                                       const NormalizeOptions& opts) {
    // Step 1: reject ill-formed / non-UTF-8 input.
    std::vector<uint32_t> cps;
    try {
        cps = utf8_to_codepoints(input);
    } catch (const PunycoderError&) {
        return invalid();
    }

    const bool had_root = strip_root_dot(cps, opts);

    // Step 3a: UTS-46 map. A character that the version doesn't have yet is
    // disallowed there. Step 3b: NFC.
    if (has_later_character(cps, *opts.unicode_version)) return invalid();
    std::vector<uint32_t> mapped;
    if (!map_codepoints(cps, mapped)) return invalid();
    const std::vector<uint32_t> normalized = nfc(mapped);

    // The joined output has at least one octet per code point here, so a
    // longer host cannot pass step 5; reject it before any label is
    // decoded, validated or encoded (see kMaxHostOctets above).
    if (opts.verify_dns_length && normalized.size() > kMaxHostOctets) {
        return invalid();
    }

    std::string result;
    result.reserve(normalized.size() + 1);
    if (!append_labels(normalized, opts, result)) return invalid();
    if (had_root) result.push_back('.');
    return {true, std::move(result)};
}

Idna2008Verdict check_idna2008(const std::string& domain) {
    const NormalizeOptions opts;  // the default profile: every rule is on
    const LabelRules rules = label_rules(opts);
    BidiCheck bidi(*opts.unicode_version);
    std::size_t start = 0;
    while (start < domain.size()) {
        const std::size_t end = std::min(domain.find('.', start), domain.size());
        std::string text(domain, start, end - start);
        start = end + 1;

        std::vector<uint32_t> label = utf8_to_codepoints(text);
        if (!has_non_ascii(label)) {
            if (!starts_with_xn_prefix(text)) continue;
            // An A-label counts in lowercase (RFC 5891 section 5.3): the
            // capitals of "XN--BCHER-KVA" are not capitals of its U-label.
            std::transform(text.begin(), text.end(), text.begin(), ascii_lower);
            Decoded decoded = read_alabel(text, rules);
            // check_domain() has decoded it before.
            if (!decoded.ok) return Idna2008Verdict::label_rule;  // # nocov
            label = std::move(decoded.value);
        }

        if (has_later_character(label, *opts.unicode_version) ||
            !std::all_of(label.begin(), label.end(), ucd::idna2008_allows)) {
            return Idna2008Verdict::disallowed_character;
        }
        // As if decoded, for a label that is not mapped can fail each rule.
        if (!validate_label(label, true, opts)) {
            return Idna2008Verdict::label_rule;
        }
        bidi.add(label);
    }
    return bidi.passes() ? Idna2008Verdict::passes : Idna2008Verdict::label_rule;
}

}  // namespace punycoder
