#ifndef X79_TSC_POLICY_HPP
#define X79_TSC_POLICY_HPP
#include <stdint.h>

namespace X79TscPolicy {
constexpr bool hasTscAdjust(uint32_t maxLeaf, uint32_t leaf7Ebx) {
    return maxLeaf >= 7 && (leaf7Ebx & (1U << 1)) != 0;
}
constexpr bool legacyTarget(uint32_t signature, uint16_t threads,
                            uint32_t maxLeaf, uint32_t leaf7Ebx) {
    return signature == 0x306E4U && threads == 20 &&
           !hasTscAdjust(maxLeaf, leaf7Ebx);
}
constexpr uint16_t lastTargetCpu() { return 19; }
}
#endif
