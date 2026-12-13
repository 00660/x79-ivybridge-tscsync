# Ivy Bridge-E TSC Capability Patch

Upstream: acidanthera/CpuTscSync stable 1.1.2, commit
`92f2ee5fb063b822962fbe6a1288b9dbcd070e99`. License and original credits retained.

Revision 1 uses CPUID leaf 7 EBX bit 1 before writing MSR 0x3B. For the
verified Ivy Bridge-E signature 0x306E4 with 20 logical CPUs and no
TSC_ADJUST, the existing upstream legacy TSC rendezvous is used, attaching
on CPU19 rather than CPU0. Other unsupported legacy CPUs are refused.
Modern TSC_ADJUST-capable CPUs retain the upstream supported path.

No non-monotonic panic checks, PCI checks or kernel byte patterns are removed.
This patch is an unverified target boot trial, not a claim that a particular
panic has been diagnosed or that macOS boot/sleep stability is proven.

CI compiles the capability policy and an x86_64 release kext. No EFI,
machine serials, credentials, raw firmware tables or private keys are published.
