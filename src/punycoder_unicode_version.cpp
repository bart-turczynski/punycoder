#include "punycoder_unicode_version.h"

#include <algorithm>
#include <cstring>

namespace punycoder {

const UnicodeVersion* find_unicode_version(const char* name) noexcept {
    for (std::size_t i = 0; i < UNICODE_VERSION_COUNT; ++i) {
        if (std::strcmp(name, UNICODE_VERSIONS[i].name) == 0) {
            return &UNICODE_VERSIONS[i];
        }
    }
    return nullptr;
}

bool has_later_character(const std::vector<uint32_t>& cps,
                         const UnicodeVersion& version) noexcept {
    if (version.later_count == 0) return false;
    const CodePointRange* const begin = version.later;
    const CodePointRange* const end = begin + version.later_count;
    return std::any_of(cps.begin(), cps.end(), [=](uint32_t cp) {
        if (cp < begin->first) return false;  // all of ASCII
        // The last range that starts at or before cp.
        const CodePointRange* const range =
            std::upper_bound(begin, end, cp,
                             [](uint32_t x, const CodePointRange& r) {
                                 return x < r.first;
                             }) - 1;
        return cp <= range->last;
    });
}

}  // namespace punycoder
