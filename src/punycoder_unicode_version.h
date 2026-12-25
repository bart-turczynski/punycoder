// The Unicode versions this build ships, and the two things that depend on
// which one a call asks for.
//
// One set of tables ships, that of the newest version (unicode_tables.h). An
// older version is that set and a short list of differences (ADR-021):
// characters that came later, and characters whose Bidi_Class was another one.
// data-raw/generate_unicode_tables.R writes the lists, src/unicode_versions.cpp,
// and checks each against the older version's own data for every code point.
#ifndef PUNYCODER_UNICODE_VERSION_H
#define PUNYCODER_UNICODE_VERSION_H

#include <cstddef>
#include <cstdint>
#include <vector>

namespace punycoder {

namespace ucd {
enum class BidiClass : uint8_t;  // unicode_tables.h
}

struct CodePointRange {
    uint32_t first, last;
};

struct BidiDifference {
    uint32_t cp;
    ucd::BidiClass value;
};

struct UnicodeVersion {
    const char* name;             // "16.0.0"
    const CodePointRange* later;  // characters that came later, sorted
    std::size_t later_count;
    const BidiDifference* bidi;  // characters with another Bidi_Class then
    std::size_t bidi_count;
};

// Oldest first. The last one is the version of the tables: no differences.
extern const UnicodeVersion UNICODE_VERSIONS[];
extern const std::size_t UNICODE_VERSION_COUNT;

// The version used when a caller does not choose one. Named explicitly: the
// newest shipped version is not automatically the default, and promoting one is
// a deliberate edit here. Moving this pin is a reviewed behavior change under
// section 8 of dev/normalization-contract.md, and it increments
// kProfileRevision too (ADR-017).
constexpr const char* kDefaultUnicodeVersion = "17.0.0";

// The N of the "-vN" in normalization_profile_info()$profile. It goes up by one
// with every change to what the calls behind an existing token answer, a move of
// the pin included, so that no token ever names two normalizations (contract
// section 3, ADR-018).
constexpr int kProfileRevision = 6;

// The shipped version of that name, or nullptr.
const UnicodeVersion* find_unicode_version(const char* name) noexcept;

// True if one of cps is a character that came after the version. There it is
// unassigned, and so disallowed (UTS #46 section 5). A name that passes this
// needs no other check of the version than bidi_class_in(): no character of the
// version maps, decomposes or composes to a later one.
bool has_later_character(const std::vector<uint32_t>& cps,
                         const UnicodeVersion& version) noexcept;

}  // namespace punycoder

#endif  // PUNYCODER_UNICODE_VERSION_H
