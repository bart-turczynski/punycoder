// Canonical-host normalization (UTS-46, non-transitional, STD3).
// Implements dev/normalization-contract.md section 4 over the vendored Unicode
// tables: UTS-46 mapping, NFC, label validation, A-label canonical check,
// Punycode encode, and DNS length verification. CheckBidi and CheckJoiners
// (contract section 3) are implemented in full and always on.
#ifndef PUNYCODER_NORMALIZE_H
#define PUNYCODER_NORMALIZE_H

#include <string>

#include "punycoder_label.h"
#include "punycoder_unicode_version.h"

namespace punycoder {

// Outcome of normalizing one host. `valid == false` is the contract's
// NA-on-invalid signal; the caller chooses what to do with it. `value` holds
// the canonical lowercase ASCII A-label host only when `valid == true`.
struct HostNormalizeResult {
    bool valid;
    std::string value;
};

// What determines the output of host_normalize_one(): three UTS #46 processing
// flags, plus the Unicode version whose data they are applied over.
//
// The flags each default to the strict profile (true); flipping one off relaxes
// exactly the corresponding UTS #46 check and nothing else. CheckBidi and
// CheckJoiners are deliberately NOT knobs (they stay on under every profile,
// PUNY-xghzvkuw), so they do not appear here. These are UTS #46 parameters, not
// a browser mode: full WHATWG host policy lives upstack in rurl.
//
// `unicode_version` is a different kind of member from the three flags -- it
// does not relax a check, it says which Unicode data the checks answer by. It
// lives here because UTS #46 treats the Unicode version as a parameter of
// conformance, so it is part of the profile identity that
// normalization_profile_info() reports, exactly as the flags are.
struct NormalizeOptions {
    bool check_hyphens = true;      // V2/V3: "--" in 3rd/4th, leading/trailing;
                                    // off, V4: no decoded label begins "xn--"
    bool use_std3 = true;           // UseSTD3ASCIIRules: ASCII restricted to LDH
    bool verify_dns_length = true;  // label 1-63 octets (none empty), host <= 253
    // Not a UTS #46 flag: the opt-in uncapped profile (PUNY-usyzlrmo). false
    // raises the A-label cap, decoded and emitted, from kMaxLabelLength to the
    // kMaxUncappedLabelLength ceiling. Only meaningful with verify_dns_length
    // off, which already bounds every label at 63 octets; the R layer refuses
    // the other combination.
    bool cap_label_length = true;
    const UnicodeVersion* unicode_version =
        find_unicode_version(kDefaultUnicodeVersion);

    // The longest A-label decoded or emitted where verify_dns_length, which caps
    // it at 63 octets, is off.
    std::size_t label_length_limit() const noexcept {
        return cap_label_length ? kMaxLabelLength : kMaxUncappedLabelLength;
    }
};

// Normalize a single host to its canonical comparison form per the ratified
// contract under the given profile flags. Never throws on invalid *data*
// (returns {false, ""}); for ill-formed UTF-8 that means catching an internal
// PunycoderError, so embedders must compile this code with C++ exception
// handling enabled. The input is a well-formed
// (possibly empty) UTF-8 std::string. With the default `opts` (all flags true)
// this is the default profile (dev/normalization-contract.md section 3).
HostNormalizeResult host_normalize_one(const std::string& input,
                                       const NormalizeOptions& opts);

// What the lookup rules of IDNA2008 say of a name.
enum class Idna2008Verdict {
    passes,
    disallowed_character,  // DISALLOWED or UNASSIGNED (RFC 5892)
    label_rule             // another rule of RFC 5891 section 5.4
};

// The rules of RFC 5891 section 5.4 for every label with a non-ASCII character,
// given in Unicode or as an A-label: no DISALLOWED or UNASSIGNED character, NFC,
// no "--" in the third and fourth position, no combining mark at the start, the
// joiner rules and the Bidi rule. They are those of host_normalize_one(), but
// nothing is mapped first. The CONTEXTO rules, which lookup may leave out, are
// not tested. ASCII labels are not tested.
//
// `domain` is a name that check_domain() has passed with `strict`, so its
// A-labels decode and are canonical. The answer is that of the first label at
// fault; the Bidi rule, which is about the whole name, comes last.
Idna2008Verdict check_idna2008(const std::string& domain);

}  // namespace punycoder

#endif  // PUNYCODER_NORMALIZE_H
