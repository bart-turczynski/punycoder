#include <Rcpp.h>

#include <cstdint>
#include <limits>
#include <new>
#include <string>
#include <vector>

#include "punycoder_core.h"
#include "punycoder_label.h"
#include "punycoder_nfc.h"
#include "punycoder_normalize.h"
#include "punycoder_unicode_version.h"

namespace {

// punycoder::encode_domain or punycoder::decode_domain.
using DomainFn = std::string (*)(
    const std::string& domain, const punycoder::LabelBackend& backend, bool strict);

// The longest string R holds, in bytes.
constexpr std::size_t kMaxRString = std::numeric_limits<int>::max();

// A result as an R string. Rcpp::String hands R the length as an int, so a
// longer one would come back negative or cut short (#31).
Rcpp::String r_string(
    const std::string& value, std::size_t max_bytes = kMaxRString
) {
    if (value.size() > max_bytes) {
        Rcpp::stop("a result is longer than R can hold in one string");
    }
    return Rcpp::String(value, CE_UTF8);
}

// Only a PunycoderError says something about the name. Any other exception, for
// example for a lack of memory, leaves here and is an R error in both modes
// (#31).
Rcpp::CharacterVector transform_strings(
    const Rcpp::CharacterVector& input,
    bool strict,
    const char* error_prefix,
    DomainFn fn,
    std::size_t max_bytes = kMaxRString
) {
    const punycoder::LabelBackend backend = punycoder::select_label_backend();
    Rcpp::CharacterVector output(input.size());

    for (R_xlen_t i = 0; i < input.size(); ++i) {
        try {
            if (Rcpp::CharacterVector::is_na(input[i])) {
                output[i] = NA_STRING;
                continue;
            }

            const std::string value =
                fn(Rcpp::as<std::string>(input[i]), backend, strict);
            output[i] = r_string(value, max_bytes);
        } catch (const punycoder::PunycoderError& e) {
            if (strict) {
                Rcpp::stop("%s: %s", error_prefix, e.what());
            }
            output[i] = NA_STRING;
        }
    }

    return output;
}

// One backend's answers for compare_backends_cpp(): for each name the result
// or, when the backend refuses it, NA there and the reason in `errors`.
struct BackendAnswers {
    Rcpp::CharacterVector results;
    Rcpp::CharacterVector errors;
};

BackendAnswers ask_backend(
    const Rcpp::CharacterVector& input,
    punycoder::BackendPreference preference,
    DomainFn fn,
    bool strict
) {
    BackendAnswers answers{
        Rcpp::CharacterVector(input.size(), NA_STRING),
        Rcpp::CharacterVector(input.size(), NA_STRING)
    };
    if (preference == punycoder::BackendPreference::libidn2 &&
        !punycoder::libidn2_backend_available()) {
        return answers;  // # nocov (only on builds without libidn2, e.g. Windows)
    }
    const punycoder::LabelBackend backend =
        punycoder::select_label_backend(preference);

    for (R_xlen_t i = 0; i < input.size(); ++i) {
        if (Rcpp::CharacterVector::is_na(input[i])) {
            continue;
        }
        try {
            const std::string value =
                fn(Rcpp::as<std::string>(input[i]), backend, strict);
            answers.results[i] = r_string(value);
        } catch (const punycoder::PunycoderError& e) {
            answers.errors[i] = Rcpp::String(e.what(), CE_UTF8);
        }
    }

    return answers;
}

}  // namespace

// [[Rcpp::export]]
Rcpp::CharacterVector puny_encode_cpp(Rcpp::CharacterVector domains, bool strict = true) {
    return transform_strings(
        domains, strict, "Error encoding domain", punycoder::encode_domain);
}

// [[Rcpp::export]]
Rcpp::CharacterVector puny_decode_cpp(Rcpp::CharacterVector domains, bool strict = true) {
    return transform_strings(
        domains, strict, "Error decoding domain", punycoder::decode_domain);
}

// [[Rcpp::export]]
Rcpp::List validate_domain_cpp(Rcpp::CharacterVector domains, bool strict = true) {
    R_xlen_t n = domains.size();
    Rcpp::LogicalVector valid(n);
    Rcpp::List errors(n);
    Rcpp::List error_codes(n);
    punycoder::LabelBackend backend = punycoder::select_label_backend();

    for (R_xlen_t i = 0; i < n; ++i) {
        if (Rcpp::CharacterVector::is_na(domains[i])) {
            valid[i] = false;
            errors[i] = Rcpp::CharacterVector::create("Domain is NA");
            error_codes[i] = Rcpp::CharacterVector::create("domain_na");
            continue;
        }

        std::string domain = Rcpp::as<std::string>(domains[i]);

        try {
            punycoder::check_domain(domain, backend, strict);
            valid[i] = true;
            errors[i] = Rcpp::CharacterVector::create();
            error_codes[i] = Rcpp::CharacterVector::create();
        } catch (const punycoder::PunycoderError& e) {
            valid[i] = false;
            errors[i] = Rcpp::CharacterVector::create(e.what());
            error_codes[i] = Rcpp::CharacterVector::create(
                punycoder::error_code_name(e.code())
            );
        }
    }

    return Rcpp::List::create(
        Rcpp::Named("domains") = domains,
        Rcpp::Named("valid") = valid,
        Rcpp::Named("errors") = errors,
        Rcpp::Named("error_codes") = error_codes
    );
}

// [[Rcpp::export]]
Rcpp::List backend_info_cpp() {
    punycoder::LabelBackend backend = punycoder::select_label_backend();

    return Rcpp::List::create(
        Rcpp::Named("automatic") = backend.name,
        Rcpp::Named("has_libidn2") = punycoder::libidn2_backend_available()
    );
}

// Test-only: both backends' answers to the same names, each forced on its own.
// `mode` is "encode_domain" or "decode_domain". The libidn2 columns are all NA
// in a build without it.
//
// [[Rcpp::export]]
Rcpp::List compare_backends_cpp(
    Rcpp::CharacterVector input,
    std::string mode,
    bool strict = true
) {
    DomainFn fn = nullptr;
    if (mode == "encode_domain") {
        fn = punycoder::encode_domain;
    } else if (mode == "decode_domain") {
        fn = punycoder::decode_domain;
    } else {
        Rcpp::stop("Unknown backend comparison mode: " + mode);
    }

    const BackendAnswers fallback = ask_backend(
        input, punycoder::BackendPreference::fallback, fn, strict);
    const BackendAnswers libidn2 = ask_backend(
        input, punycoder::BackendPreference::libidn2, fn, strict);

    return Rcpp::List::create(
        Rcpp::Named("available") = punycoder::libidn2_backend_available(),
        Rcpp::Named("fallback") = fallback.results,
        Rcpp::Named("fallback_error") = fallback.errors,
        Rcpp::Named("libidn2") = libidn2.results,
        Rcpp::Named("libidn2_error") = libidn2.errors
    );
}

// Canonical-host normalization (dev/normalization-contract.md). NA inputs pass
// through as NA (missing); invalid inputs return NA (the contract's
// NA-on-invalid signal). The result is always lowercase ASCII, so no element
// encoding needs to be set. Names are preserved.
//
// `unicode_version` selects the table set and is always an explicit string: R
// resolves its own NULL-means-the-pin default before calling, so no version
// argument is ever absent by the time it reaches here. An unshipped version
// stops rather than returning NA -- that is a caller error, not invalid host
// data, and silently falling back to the default would make a reproducibility
// key describe a normalization that never happened (PUNY-nblrvplp). R checks
// first and produces the actionable message; this check is the backstop for
// the internal callers that bypass it.
//
// [[Rcpp::export]]
Rcpp::CharacterVector host_normalize_cpp(Rcpp::CharacterVector x,
                                         std::string unicode_version,
                                         bool check_hyphens = true,
                                         bool use_std3 = true,
                                         bool verify_dns_length = true,
                                         bool cap_label_length = true) {
    R_xlen_t n = x.size();
    Rcpp::CharacterVector out(n);

    punycoder::NormalizeOptions opts;
    opts.check_hyphens = check_hyphens;
    opts.use_std3 = use_std3;
    opts.verify_dns_length = verify_dns_length;
    // R refuses this combination first, with the actionable message; this is
    // the backstop for internal callers (PUNY-usyzlrmo).
    if (!cap_label_length && verify_dns_length) {
        Rcpp::stop("cap_label_length = FALSE requires verify_dns_length = FALSE");
    }
    opts.cap_label_length = cap_label_length;
    if (!punycoder::unicode_version_from_string(unicode_version.c_str(),
                                                opts.unicode_version)) {
        Rcpp::stop("Unsupported Unicode version: " + unicode_version);
    }

    for (R_xlen_t i = 0; i < n; ++i) {
        if (Rcpp::CharacterVector::is_na(x[i])) {
            out[i] = NA_STRING;
            continue;
        }

        const punycoder::HostNormalizeResult result =
            punycoder::host_normalize_one(Rcpp::as<std::string>(x[i]), opts);
        out[i] = result.valid ? r_string(result.value) : NA_STRING;
    }

    out.attr("names") = x.attr("names");
    return out;
}

// Unicode version of the table set host_normalize() uses by default -- the
// single source of truth read by normalization_profile_info() (contract
// section 7). Reported from the version registry rather than from a table
// header, so this file does not recompile when a table set is added.
//
// [[Rcpp::export]]
std::string normalization_unicode_version_cpp() {
    return std::string(
        punycoder::unicode_version_string(punycoder::kDefaultUnicodeVersion));
}

// The longest A-label host_normalize() decodes or emits under the given
// cap_label_length: the label_length_cap column of normalization_profile_info(),
// read from NormalizeOptions so the column and the pipeline cannot disagree
// (PUNY-usyzlrmo).
//
// [[Rcpp::export]]
int normalization_label_length_limit_cpp(bool cap_label_length = true) {
    punycoder::NormalizeOptions opts;
    opts.cap_label_length = cap_label_length;
    return static_cast<int>(opts.label_length_limit());
}

// Every shipped table set: the string the registry gives it, the string its own
// table unit reports (see table_reported_version(), which is how a facade
// paired with the wrong version is caught), and which one is the pinned
// default. Backs the exported unicode_versions() and the actionable
// "shipped versions are ..." half of an unsupported-version error.
//
// [[Rcpp::export]]
Rcpp::List unicode_versions_cpp() {
    const std::size_t n = punycoder::unicode_version_count();
    Rcpp::CharacterVector registry(n);
    Rcpp::CharacterVector reported(n);

    for (std::size_t i = 0; i < n; ++i) {
        const punycoder::UnicodeVersion v = punycoder::unicode_version_at(i);
        registry[i] = punycoder::unicode_version_string(v);
        reported[i] = punycoder::table_reported_version(v);
    }

    return Rcpp::List::create(
        Rcpp::Named("version") = registry,
        Rcpp::Named("reported") = reported,
        Rcpp::Named("default") = std::string(punycoder::unicode_version_string(
            punycoder::kDefaultUnicodeVersion))
    );
}

// Test-only: the Punycode encoder's call count, so a test can prove that a
// label is rejected before it is encoded rather than after (PUNY-vfmujwzc).
// A double, not an int, because the count is a std::size_t.
//
// [[Rcpp::export]]
double encode_call_count_cpp() {
    return static_cast<double>(punycoder::punycode_encode_call_count());
}

// Test-only: what puny_encode() and puny_decode() do with a result over the
// length R can hold, without making one of 2 GB, and with a lack of memory
// (#31). The codec here returns the name as it is, and the empty name is the one
// it has no memory for.
//
// [[Rcpp::export]]
Rcpp::CharacterVector transform_limits_cpp(Rcpp::CharacterVector x, bool strict,
                                           int max_bytes) {
    const DomainFn codec = [](const std::string& domain,
                              const punycoder::LabelBackend&, bool) {
        if (domain.empty()) {
            throw std::bad_alloc();
        }
        return domain;
    };
    return transform_strings(x, strict, "Error", codec,
                             static_cast<std::size_t>(max_bytes));
}

// Test-only: NFC of each string under one shipped version's tables, so the
// suite can check nfc() alone against Unicode's NormalizationTest file (#13).
// host_normalize() cannot stand in for it: mapping runs first there, and most
// of that file's strings are not hosts. Ill-formed UTF-8 is an error.
//
// [[Rcpp::export]]
Rcpp::CharacterVector nfc_cpp(Rcpp::CharacterVector x,
                              std::string unicode_version) {
    punycoder::UnicodeVersion version = punycoder::kDefaultUnicodeVersion;
    if (!punycoder::unicode_version_from_string(unicode_version.c_str(),
                                                version)) {
        Rcpp::stop("Unsupported Unicode version: " + unicode_version);
    }

    Rcpp::CharacterVector out(x.size());
    for (R_xlen_t i = 0; i < x.size(); ++i) {
        if (Rcpp::CharacterVector::is_na(x[i])) {
            out[i] = NA_STRING;
            continue;
        }
        const std::vector<uint32_t> cps =
            punycoder::utf8_to_codepoints(Rcpp::as<std::string>(x[i]));
        out[i] = r_string(
            punycoder::codepoints_to_utf8(punycoder::nfc_at_version(cps, version))
        );
    }
    return out;
}
