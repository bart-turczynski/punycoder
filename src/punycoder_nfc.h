// Unicode Normalization Form C (NFC) for canonical-host normalization.
// See dev/normalization-contract.md section 4 step 3b.
#ifndef PUNYCODER_NFC_H
#define PUNYCODER_NFC_H

#include <cstdint>
#include <vector>

namespace punycoder {

// Return the NFC (canonical decomposition followed by canonical composition,
// per UAX #15) of a code-point sequence, under the tables of the newest shipped
// version. For the characters of an older one the answer is the same (ADR-021).
std::vector<uint32_t> nfc(const std::vector<uint32_t> &input);

}  // namespace punycoder

#endif  // PUNYCODER_NFC_H
