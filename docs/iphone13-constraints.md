# iPhone 13 Hardware & iOS Constraints

## Target Hardware Specifications (Apple iPhone 13)

- **SoC:** Apple A15 Bionic (TSMC 5nm N5P)
- **CPU:** 6 cores (2x Avalanche P-cores up to 3.23 GHz + 4x Blizzard E-cores up to 2.02 GHz); **no hardware AArch32 EL0**
- **GPU:** 4-core Apple8 GPU (supports Metal 4 on iOS 26+; **no BC/RGTC/BPTC texture compression**)
- **Physical RAM:** 4 GB LPDDR4X
- **Cooling:** Passive smartphone chassis (~70–75% sustained performance under heavy load)

## Jetsam & Memory Budget Constraints

On 4 GB A15 iOS devices, iOS enforces a per-process Jetsam footprint limit ($L \approx 2,867\text{ MiB}$ measured on 4 GB A15 hardware in `imxieyi/Kernarium`), and `com.apple.developer.kernel.increased-memory-limit` does not raise this ceiling on $\le 4\text{ GiB}$ devices.

Using Kernarium's unified budget formula:

$$B = \max(L - A - G - E(v, G) - S,\; 352\text{ MiB})$$

with $A = 64\text{ MiB}$, $E_{\text{rest}} = 320\text{ MiB}$, $S = 149\text{ MiB}$:
- **$G = 1,536\text{ MiB}$ (1.5 GiB)** leaves **$B = 501\text{ MiB}$** for Metal/KosmicKrisp at 6 vCPUs (and **$B = 525\text{ MiB}$** at 4 vCPUs).
- **$G = 2,048\text{ MiB}$ (2.0 GiB)** pushes committed memory past $L$, collapsing $B$ to the $352\text{ MiB}$ floor (`short_of_floor = true`) and risking Jetsam termination.

Therefore, **1,536 MiB is the default and recommended guest RAM ceiling on iPhone 13**.

## iOS Platform Rules

1. **No Hypervisor.framework:** Third-party iOS apps cannot use hardware virtualization. User-Mode Linux (`6.18 LTS` native ARM64) + data-only Gadget Engine + `UmlArm64Aot.framework` achieves native kernel + pre-translated system execution without jailbreak or JIT.
2. **Optional JIT Only:** On iOS 17–26+ (TXM), `MAP_JIT` requires local debugger attachment (`get-task-allow` + StikDebug + LocalDevVPN). Because multi-process Android workloads thrash JIT arenas on 4 GB devices, the Gadget Engine + AOT remains the primary execution path.
3. **Lock-Free Persistence:** iOS terminates suspended apps holding POSIX `flock` file locks. Disks and shader caches must operate lock-free, and backgrounding must flush, `quiesce`, hold the GPU `RequestGate`, and hibernate wired guest RAM.
4. **iOS 26.0+ Floor:** KosmicKrisp requires Metal 4 (`MTLGPUFamily.metal4`), setting `IPHONEOS_DEPLOYMENT_TARGET = 26.0`.
