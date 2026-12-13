#include "../CpuTscSync/X79TscPolicy.hpp"
using namespace X79TscPolicy;
static_assert(!hasTscAdjust(6, 2), "Do not query unsupported CPUID leaves");
static_assert(!hasTscAdjust(7, 0), "Absent feature forbids MSR 0x3B");
static_assert(hasTscAdjust(7, 2), "Supported CPUs retain the upstream path");
static_assert(legacyTarget(0x306E4, 20, 0xD, 0), "This real Ivy Bridge-E target");
static_assert(!legacyTarget(0x306E4, 16, 0xD, 0), "Do not borrow another Xeon profile");
static_assert(!legacyTarget(0x206D7, 20, 0xD, 0), "Do not borrow Sandy Bridge settings");
static_assert(!legacyTarget(0x306E4, 20, 0xD, 2), "Never choose legacy with TSC_ADJUST");
static_assert(lastTargetCpu() == 19, "This target has 20 enabled logical CPUs");
int main() { return 0; }
