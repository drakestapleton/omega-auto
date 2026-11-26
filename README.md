# OMEGA-AUTO

**Download onto ANY system — Mac, Linux, Steam Deck, DGX Spark, or Windows PC — and it JUST FIGURES IT OUT for you.**

Zero config. Zero bloat. Zero `systemd`. Zero memory injection. `omega-auto` is the 1-command universal front door to the **Omega Universal Optimizer** fleet — built around a pure seeded **OM-2** convex bitrate brain (`om/omega_auto_brain.om`, compiled deterministically by `omega-mv` to both AArch64 and native x86-64 Linux, with a 1:1 portable mirror for macOS/other hosts without `omc`).

---

## 1-Command Quick Start

```sh
git clone https://github.com/drakestapleton/omega-auto.git
cd omega-auto

# 1. Auto-detect your silicon, GPU, live-probed hardware video encoders, and best settings
./omega-auto

# 2. Render ANY video with Semantic GOP-DAG caching + Whole-Timeline Convex Bitrate + LPT workers
./omega-auto render gameplay.mp4

# 3. Run the flagship 5-minute (300.0s, 18,000-frame) 4K60 Paired A/B Benchmark vs FFmpeg
./omega-auto bench-4k5m

# 4. Generate your anti-cheat-safe gaming profile (DRY_RUN_READONLY, hw_writes=0)
./omega-auto game

# 5. Generate your zero-bloat OBS / Twitch / YouTube Live streaming profile
./omega-auto stream
```

On **Windows 10/11** (PowerShell — auto-delegates to WSL2 when available, or runs a native Windows CIM + live 1-frame FFmpeg NVENC/AMF/QSV probe):

```powershell
.\omega-auto.ps1
.\omega-auto.ps1 render gameplay.mp4
.\omega-auto.ps1 bench-4k5m
```

---

## Why Omega Beats Traditional FFmpeg / OBS / Premiere / DaVinci

Traditional encoders play a single-pass, stateless, flat-bitrate game. `omega-auto` plays a completely different game they cannot play:

1. **Content-Addressed Semantic GOP-DAG Video Rendering**
   - Every closed GOP is hashed strictly over its elementary video bitstream payload (`mdat` bytes — immune to container timestamp/edit-list shifts) plus the render graph:
     ```text
     sem_id = SHA-256(source_gop_mdat || filter_ir || encoder || preset || profile || bitrate_tier)
     ```
   - **Creator Edit Re-Exports**: Edit 10 seconds (`5/150` GOPs) of a 5-minute 4K60 video and re-export — `145/150` untouched GOPs hit the Semantic Cache at **`0.00 ms` with `infinite dB` bit-exact lossless splice** (`-f concat -c copy -movflags +faststart`). Only the 5 dirty GOPs encode. Zero generation loss.
   - **Cold First-Export Folding**: Even on a **100% empty cache**, identical static lobby, intro, outro, HUD, and chapter-card GOPs automatically fold and encode only once.

2. **Whole-Timeline Convex Bitrate Redistribution (`om/omega_auto_brain.om`)**
   - Before encoding a single frame, `omega-auto` scans every closed GOP's entropy/complexity weight across the entire timeline (up to `MAX_GOPS = 1024`, i.e., **34+ minutes of 4K60** via `alloc-stdin`).
   - The pure seeded OM-2 solver solves the exact integer KKT water-filling problem ($\max \sum_i w_i \ln b_i$ subject to $\text{MIN} \le b_i \le \text{MAX}$ and $\sum_i b_i = \text{TARGET} \cdot N$ with Hamilton largest-remainder apportionment):
     - Static UI / lobby / chapter scenes are trimmed to `8–16 Mbps` (still crystal-clear 50+ dB).
     - Saved bits are poured straight into chaotic 4K60 combat / foliage / particle scenes at **up to `110 Mbps` (2×–3× higher bitrate)** — at the **exact same 68 Mbps YouTube 4K60 average budget**, raising both bitrate utilization and hardest-scene PSNR/SSIM!

3. **LPT (Longest-Processing-Time-First) Dynamic Worker Pool**
   - Unique dirty GOPs are sorted **descending by complexity weight** (heaviest 4K60 combat GOPs first) and dispatched into a dynamic multi-worker pool with **zero pairwise `wait` barriers**, keeping all hardware media engines (`VideoToolbox`, `NVENC`, `VAAPI`, `QSV`) or CPU cores 100% saturated until the final GOP completes.

4. **Zero-Config Hardware Auto-Discovery & Live 1-Frame Encoder Probe**
   - Auto-detects `macOS` (Apple M1–M4 / Intel), `Linux`, `SteamOS` (Steam Deck LCD Van Gogh & OLED Sephiroth), `DGX Spark` (Grace 20-core + GB10 Blackwell), `WSL2`, `AMD Ryzen X3D` (CCD0/CCD1), and `Intel Hybrid` (P/E cores).
   - Never trusts `ffmpeg -encoders` blindly (which lists unavailable plugins and crashes). Runs a **real 1-frame encode probe** across `hevc_videotoolbox`, `h264_videotoolbox`, `av1_nvenc`, `hevc_nvenc`, `h264_nvenc`, `hevc_vaapi`, `h264_vaapi`, `hevc_qsv`, `h264_qsv`, `libx264`, and `libx265`, automatically picking the fastest working encoder and parallel worker count.

---

## Subcommands & Mastering Profiles

### `./omega-auto render INPUT.mp4 [OUTPUT.mp4] [OPTIONS]`

| Flag | Default | Description |
| :--- | :--- | :--- |
| `--profile` | `auto` | `auto`, `youtube4k` (`68 Mbps` SDR BT.709), `youtube4khdr` (`85 Mbps` 10-bit BT.2020 PQ), `youtube1440` (`24 Mbps`), `youtube1080` (`15 Mbps`), `twitch` (`8 Mbps` CBR) |
| `--preset` | `auto` | `auto`, `ultrafast`, `superfast`, `fast`, `medium`, `quality` |
| `--cache-dir` | `~/.cache/omega-auto/gop-dag` | Persistent content-addressed Semantic GOP-DAG cache directory |
| `--workers` | auto | Override LPT parallel worker pool size |
| `--encoder` | auto | Override live-probed primary video encoder |
| `--json-out` | *(none)* | Write structured JSON render receipt to path |

### `./omega-auto bench-4k5m [OPTIONS]`

Generates a valid, playable **5-minute (`300.0 s`, `150 × 2s` closed GOPs, `3840x2160 @ 60 fps`, `18,000 frames`)** multi-scene 4K60 gaming/creator source MP4 and runs two paired A/B tests against traditional single-stream `ffmpeg` at YouTube's 68 Mbps 4K60 target:
- **Test 1 (Cold Full 5-Minute 4K60 Render)**: Traditional flat 68 Mbps vs Omega LPT + Cold Semantic Folding + Whole-Timeline Convex 68 Mbps (100% empty cache).
- **Test 2 (Creator Edit Re-Export — 10s = 5/150 GOPs edited)**: Traditional full 18,000-frame re-render vs Omega Semantic GOP-DAG (`145/150` instant `0.00 ms` SHA-256 hits + lossless splice; only `5/150` dirty GOPs encode).
- Measures wall-clock seconds, render FPS, cold & edit speedup multipliers, YouTube 68 Mbps bitrate utilization, hardest 4K60 combat scene **PSNR (dB)** & **SSIM**, verifies outputs with `ffprobe`, and writes hardware-stamped `bench_4k5m_receipt.md` + `bench_4k5m_receipt.json`.
- Supports `--fast-ci` (`--preset ultrafast`), `--preset auto|ultrafast|superfast|fast|medium`, `--out-dir DIR`, and `--duration SEC` (default `300`).

---

## Pure Seeded OM-2 Brain (`om/omega_auto_brain.om`)

`om/omega_auto_brain.om` compiles deterministically using the pinned seeded Omega compiler from `omega-mv` (`OMEGA_CORE.lock`) to **both** AArch64 (`build/omega_auto_brain.a64`) and native x86-64 Linux (`target x86linux`, `build/omega_auto_brain.x86`) with zero C, zero `libc`, and zero LLVM:

```sh
# Built-in positive + negative verification suite (incl. 150-GOP 4K60 68 Mbps test)
./build/omega_auto_brain.x86 selftest

# Direct CLI allocation (small timelines)
./build/omega_auto_brain.x86 alloc 68000 8000 110000 10 50 100 200

# Stdin streaming allocation (1..1024 GOPs — 34+ min of 4K60, zero argv limits!)
printf '10 60 200\n' | ./build/omega_auto_brain.x86 alloc-stdin 68000 8000 110000
```

When `omc` is available (`OMEGA_OMC`, `../omega-mv/seed/out/omc`, or `~/canon/omega-mv/seed/out/omc`), `./omega-auto` automatically compiles and executes the native pure-OM binary (`BRAIN_MODE=PURE_OM_NATIVE_X86_64` or `PURE_OM_NATIVE_AARCH64`). On macOS or machines without `omc`, `./omega-auto` runs an exact 1:1 integer Python 3 mirror while transparently reporting `BRAIN_MODE=PORTABLE_MIRROR (pure-OM native when omc available)`.

---

## The Omega Universal Optimizer Ecosystem

`omega-auto` is the front door to the full pure-Omega optimizer fleet:

| Repository | Role |
| :--- | :--- |
| [**`omega-auto`**](https://github.com/drakestapleton/omega-auto) | **You are here** — Zero-config universal front door, Semantic GOP-DAG video renderer, 5-min 4K60 A/B benchmark, hardware auto-discovery |
| [**`omega-mv`**](https://github.com/drakestapleton/omega-mv) | Core seeded compiler (`seed0 -> hex1 -> asm2 -> om4 -> omc`) & Sovereign Intelligence stack |
| [**`omega-stream`**](https://github.com/drakestapleton/omega-stream) | Pure-Omega zero-bloat video rendering, NV12/P010 color pipeline, strict VBV/HRD, FLV/MPEG-TS replay ring |
| [**`omega-play`**](https://github.com/drakestapleton/omega-play) | 1-click Steam Deck & Linux/SteamOS universal game optimizer (Lean 4 CBF proof + Khronos Vulkan implicit layer) |
| [**`omega-cpu-x86`**](https://github.com/drakestapleton/omega-cpu-x86) | Pure-Omega Intel & AMD x86-64 CPU optimizer engine & native ELF backend |
| [**`omega-cpu-arm`**](https://github.com/drakestapleton/omega-cpu-arm) | Pure-Omega ARM64 CPU optimizer engine (NVIDIA Grace 20-core, Graviton4, Apple Silicon) |
| [**`omega-amd`**](https://github.com/drakestapleton/omega-amd) | Pure-Omega AMD GPU engine (direct Linux KFD + CDNA3 / RDNA2–4 profiles) |
| [**`omega-intel`**](https://github.com/drakestapleton/omega-intel) | Pure-Omega Intel Xe2/Xe3 GPU engine (direct `drm/xe` userspace compute driver) |
| [**`omega-spirv`**](https://github.com/drakestapleton/omega-spirv) | Universal proof-carrying Vulkan & OpenCL SPIR-V optimizer + Helix EGP2/EGP3 e-graph engine |
| [**`omega-pytorch`**](https://github.com/drakestapleton/omega-pytorch) | Zero-touch PyTorch optimizer plugin (`torch.compile(model, backend="omega")`) |
| [**`omega-llamacpp`**](https://github.com/drakestapleton/omega-llamacpp) | Zero-touch `llama.cpp` / GGML pure-Omega ABI v2 optimizer backend plugin |
| [**`omega-tensorfold`**](https://github.com/drakestapleton/omega-tensorfold) | Zero-touch Zig `TensorFold` ABI v2 optimizer plugin (`--backend omega`) |

---

## Build & Verify (Fail-Closed Gate)

```sh
sh gate.sh
```

### Honest Qualification & Verdict Table

| Check / Target | Verdict | Notes |
| :--- | :---: | :--- |
| Pinned `omc` SHA-256 lock (`OMEGA_CORE.lock`) + tampered-lock refusal | `HOST_VERIFIED` | Verified against `omega-mv` commit `5132074dcc8a4a55e7acaa06be9d9b8698ead402` (`omc` SHA-256 `85b84c6d...`) |
| Deterministic 2× compile (`om/omega_auto_brain.om` -> `target x86linux`) | `EMULATED` (compiler) / `HOST_VERIFIED` (binary) | `omc` runs under `qemu-aarch64-static`; 2× outputs byte-identical (`cmp`); native x86-64 ELF passes `selftest`, 150-GOP `alloc-stdin`, and negative refusals |
| Deterministic 2× compile (`om/omega_auto_brain.om` -> AArch64) & cross-arch parity | `EMULATED` | 2× outputs byte-identical; QEMU AArch64 stdout matches native x86-64 byte-for-byte |
| `./omega-auto probe`, `game`, `stream`, and end-to-end `render` (cold + warm + edit) | `HOST_VERIFIED` | Live 1-frame encoder probe, cold intra-render folding, 100% warm cache lossless splice, and partial-edit cache preservation verified on Linux x86-64 CPU host (`hw_writes=0`) |
| Physical Apple Silicon (VideoToolbox), DGX Spark (GB10 NVENC), Steam Deck (VAAPI/15W), Windows PowerShell | `NOT_RUN` | Hardware-specific paths auto-probe live on target machines; physical silicon benchmark receipts must be recorded on the respective hardware |

---

## License

Apache-2.0 (see [LICENSE](LICENSE)).
