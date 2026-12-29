#include <Rcpp.h>

#include <cstdint>
#include <limits>
#include <new>
#include <stdexcept>
#include <string>
#include <vector>

#include "punycoder_core.h"
#include "punycoder_label.h"
#include "punycoder_nfc.h"
#include "punycoder_normalize.h"
#include "punycoder_unicode_version.h"
#include "unicode_tables.h"

// Every export says rng = false: nothing here is random, and by default Rcpp
// writes .Random.seed into the user's workspace on each call (#45).

namespace {

// punycoder::encode_domain or punycoder::decode_domain.
using DomainFn = std::string (*)(
    const std::string& domain, const punycoder::LabelBackend& backend, bool strict);

// The longest string R holds, in bytes.
constexpr std::size_t kMaxRString = std::numeric_limits<int>::max();

// A result as an R string. Rcpp::String hands R the length as an int: that of a
// longer one would turn negative, or wrap and cut the string short (#31).
Rcpp::String r_string(
    const std::string& value, std::size_t max_bytes = kMaxRString
) {
    if (value.size() > max_bytes) {
        Rcpp::stop("a result is longer than R can hold in one string");
    }
    return Rcpp::String(value, CE_UTF8);
}

// Called for element `i` of a loop over names: lets R act on Ctrl-C and on
// setTimeLimit() once in 1,024 names (#45). Rcpp::checkUserInterrupt() would
// turn the error of a time limit into an interrupt, which
// tryCatch(error = ) doesn't catch.
void check_interrupt(R_xlen_t i) {
    if (i % 1024 == 1023) {
        Rcpp::unwindProtect([]() -> SEXP {
            R_CheckUserInterrupt();
            return R_NilValue;
        });
    }
}

// The result has the names of `input`. A strict error ends with the position of
// the element, unless there is only one (#44).
//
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
        check_interrupt(i);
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
                const std::string where = input.size() == 1
                    ? "" : " (element " + std::to_string(i + 1) + ")";
                Rcpp::stop("%s: %s%s", error_prefix, e.what(), where);
            }
            output[i] = NA_STRING;
        }
    }

    output.attr("names") = input.attr("names");
    return output;
}

// The value .normalize_settings() makes in R, as host_normalize_one() takes it.
// A setting that is missing there is an error here. R has checked the two rules
// below, with better messages; these are the backstop for internal callers that
// skip it. An unshipped version stops rather than giving NA: it is the caller's
// error, not invalid host data, and falling back to the default would make a
// reproducibility key describe a normalization that never happened
// (PUNY-nblrvplp).
punycoder::NormalizeOptions read_settings(const Rcpp::List& settings) {
    const auto flag = [&settings](const char* name) {
        return Rcpp::as<bool>(settings[name]);
    };
    punycoder::NormalizeOptions opts;
    opts.check_hyphens = flag("check_hyphens");
    opts.use_std3 = flag("use_std3");
    opts.verify_dns_length = flag("verify_dns_length");
    opts.cap_label_length = flag("cap_label_length");
    if (!opts.cap_label_length && opts.verify_dns_length) {
        Rcpp::stop("cap_label_length = FALSE requires verify_dns_length = FALSE");
    }
    const std::string version =
        Rcpp::as<std::string>(settings["unicode_version"]);
    opts.unicode_version = punycoder::find_unicode_version(version.c_str());
    if (opts.unicode_version == nullptr) {
        Rcpp::stop("Unsupported Unicode version: " + version);
    }
    return opts;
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

// [[Rcpp::export(rng = false)]]
Rcpp::CharacterVector puny_encode_cpp(Rcpp::CharacterVector domains, bool strict = true) {
    return transform_strings(
        domains, strict, "Error encoding domain", punycoder::encode_domain);
}

// [[Rcpp::export(rng = false)]]
Rcpp::CharacterVector puny_decode_cpp(Rcpp::CharacterVector domains, bool strict = true) {
    return transform_strings(
        domains, strict, "Error decoding domain", punycoder::decode_domain);
}

// [[Rcpp::export(rng = false)]]
Rcpp::List validate_domain_cpp(Rcpp::CharacterVector domains, bool strict = true,
                               bool idna2008 = false) {
    R_xlen_t n = domains.size();
    Rcpp::LogicalVector valid(n);
    Rcpp::List errors(n);
    Rcpp::List error_codes(n);
    punycoder::LabelBackend backend = punycoder::select_label_backend();

    for (R_xlen_t i = 0; i < n; ++i) {
        check_interrupt(i);
        if (Rcpp::CharacterVector::is_na(domains[i])) {
            valid[i] = false;
            errors[i] = Rcpp::CharacterVector::create("Domain is NA");
            error_codes[i] = Rcpp::CharacterVector::create("domain_na");
            continue;
        }

        std::string domain = Rcpp::as<std::string>(domains[i]);

        try {
            punycoder::check_domain(domain, backend, strict, idna2008);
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

// [[Rcpp::export(rng = false)]]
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
// [[Rcpp::export(rng = false)]]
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
// `settings` is a value of .normalize_settings().
//
// [[Rcpp::export(rng = false)]]
Rcpp::CharacterVector host_normalize_cpp(Rcpp::CharacterVector x,
                                         Rcpp::List settings) {
    const punycoder::NormalizeOptions opts = read_settings(settings);
    R_xlen_t n = x.size();
    Rcpp::CharacterVector out(n);

    for (R_xlen_t i = 0; i < n; ++i) {
        check_interrupt(i);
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

// The longest A-label host_normalize() decodes or emits under these settings:
// the label_length_cap column of normalization_profile_info(), read from
// NormalizeOptions so the column and the pipeline cannot disagree
// (PUNY-usyzlrmo).
//
// [[Rcpp::export(rng = false)]]
int normalization_label_length_limit_cpp(Rcpp::List settings) {
    return static_cast<int>(read_settings(settings).label_length_limit());
}

// The shipped Unicode versions, oldest first, the one that the tables say they
// are of, which one is the pinned default, and the profile revision that goes
// with that pin. Backs the exported unicode_versions(), the profile token, and
// the actionable "shipped versions are ..." half of an unsupported-version error.
//
// [[Rcpp::export(rng = false)]]
Rcpp::List unicode_versions_cpp() {
    Rcpp::CharacterVector shipped(punycoder::UNICODE_VERSION_COUNT);
    for (std::size_t i = 0; i < punycoder::UNICODE_VERSION_COUNT; ++i) {
        shipped[i] = punycoder::UNICODE_VERSIONS[i].name;
    }
    return Rcpp::List::create(
        Rcpp::Named("version") = shipped,
        Rcpp::Named("tables") = punycoder::ucd::UNICODE_VERSION,
        Rcpp::Named("default") = punycoder::kDefaultUnicodeVersion,
        Rcpp::Named("revision") = punycoder::kProfileRevision
    );
}

// Test-only: the Punycode encoder's call count, so a test can prove that a
// label is rejected before it is encoded rather than after (PUNY-vfmujwzc).
// A double, not an int, because the count is a std::size_t.
//
// [[Rcpp::export(rng = false)]]
double encode_call_count_cpp() {
    return static_cast<double>(punycoder::punycode_encode_call_count());
}

// Test-only: what puny_encode() and puny_decode() do with a result over the
// length R can hold, without making one of 2 GB, and with a lack of memory
// (#31). The codec here returns the name as it is, has no memory for the empty
// one, and fails on "?" for a reason that is not about the name.
//
// [[Rcpp::export(rng = false)]]
Rcpp::CharacterVector transform_limits_cpp(Rcpp::CharacterVector x, bool strict,
                                           int max_bytes) {
    const DomainFn codec = [](const std::string& domain,
                              const punycoder::LabelBackend&, bool) {
        if (domain.empty()) {
            throw std::bad_alloc();
        }
        if (domain == "?") {
            throw std::runtime_error("not about the name");
        }
        return domain;
    };
    return transform_strings(x, strict, "Error", codec,
                             static_cast<std::size_t>(max_bytes));
}

// Test-only: NFC of each string, so the suite can check nfc() alone against
// Unicode's NormalizationTest files (#13).
// host_normalize() cannot stand in for it: mapping runs first there, and most
// of that file's strings are not hosts. Ill-formed UTF-8 is an error.
//
// [[Rcpp::export(rng = false)]]
Rcpp::CharacterVector nfc_cpp(Rcpp::CharacterVector x) {
    Rcpp::CharacterVector out(x.size());
    for (R_xlen_t i = 0; i < x.size(); ++i) {
        if (Rcpp::CharacterVector::is_na(x[i])) {
            out[i] = NA_STRING;
            continue;
        }
        const std::vector<uint32_t> cps =
            punycoder::utf8_to_codepoints(Rcpp::as<std::string>(x[i]));
        out[i] = r_string(punycoder::codepoints_to_utf8(punycoder::nfc(cps)));
    }
    return out;
}
