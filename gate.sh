#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# gate.sh — Fail-closed verification gate for drakestapleton/omega-auto

set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
LOCK_FILE="$REPO_ROOT/OMEGA_CORE.lock"
BUILD_DIR="$REPO_ROOT/build"
WORK_DIR="$REPO_ROOT/work"
OMC_BIN="${OMC_BIN:-/home/antigravity/drakestapleton/omega-mv/seed/out/omc}"

mkdir -p "$BUILD_DIR" "$WORK_DIR"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

verify_lock() {
    lock_path="$1"
    omc_path="$2"
    [ -f "$lock_path" ] || return 1
    [ -x "$omc_path" ] || return 1
    want_sha=$(awk -F= '/^OMC_SHA256=/{print $2}' "$lock_path")
    want_abi=$(awk -F= '/^ABI_VERSION=/{print $2}' "$lock_path")
    [ -n "$want_sha" ] || return 1
    [ "$want_abi" = "OMEGA_ABI_2.0" ] || return 1
    got_sha=$(sha256sum "$omc_path" | awk '{print $1}')
    [ "$got_sha" = "$want_sha" ] || return 1
    return 0
}

# 1. Host architecture detection & pinned omc SHA-256 verification
ARCH=$(uname -m)
case "$ARCH" in
    x86_64|amd64)
        command -v qemu-aarch64-static >/dev/null 2>&1 || fail "qemu-aarch64-static required on x86_64"
        OMC_RUN="qemu-aarch64-static $OMC_BIN"
        HOST_IS_X86=1
        ;;
    aarch64|arm64)
        OMC_RUN="$OMC_BIN"
        HOST_IS_X86=0
        ;;
    *)
        fail "unsupported host architecture: $ARCH"
        ;;
esac

verify_lock "$LOCK_FILE" "$OMC_BIN" || fail "omc SHA-256 or ABI mismatch against OMEGA_CORE.lock"
echo "PASS lock_verify omc_sha256=$(awk -F= '/^OMC_SHA256=/{print $2}' "$LOCK_FILE") arch=$ARCH"

# Negative control: tampered lock MUST fail closed
sed 's/^OMC_SHA256=.*/OMC_SHA256=0000000000000000000000000000000000000000000000000000000000000000/' \
    "$LOCK_FILE" > "$WORK_DIR/tampered.lock"
if verify_lock "$WORK_DIR/tampered.lock" "$OMC_BIN"; then
    fail "tampered OMEGA_CORE.lock was NOT refused"
fi
echo "PASS neg_control_tampered_lock_refused"

# 2. Deterministic 2x compilation of om/omega_auto_brain.om for BOTH AArch64 and target x86linux
BRAIN_SRC="$REPO_ROOT/om/omega_auto_brain.om"

compile_a64() {
    out="$1"
    $OMC_RUN < "$BRAIN_SRC" > "$out" 2> "$WORK_DIR/a64.err" \
        || fail "AArch64 omc compile failed: $(cat "$WORK_DIR/a64.err")"
    chmod +x "$out"
}

compile_x86() {
    out="$1"
    { printf 'target x86linux\n'; cat "$BRAIN_SRC"; } | $OMC_RUN > "$out" 2> "$WORK_DIR/x86.err" \
        || fail "x86linux omc compile failed: $(cat "$WORK_DIR/x86.err")"
    chmod +x "$out"
}

compile_a64 "$BUILD_DIR/omega_auto_brain.a64"
compile_a64 "$WORK_DIR/omega_auto_brain.a64.2"
cmp -s "$BUILD_DIR/omega_auto_brain.a64" "$WORK_DIR/omega_auto_brain.a64.2" \
    || fail "AArch64 deterministic 2x compile mismatch"
A64_SHA=$(sha256sum "$BUILD_DIR/omega_auto_brain.a64" | awk '{print $1}')
echo "PASS deterministic_2x_aarch64 sha256=$A64_SHA"

compile_x86 "$BUILD_DIR/omega_auto_brain.x86"
compile_x86 "$WORK_DIR/omega_auto_brain.x86.2"
cmp -s "$BUILD_DIR/omega_auto_brain.x86" "$WORK_DIR/omega_auto_brain.x86.2" \
    || fail "x86linux deterministic 2x compile mismatch"
X86_SHA=$(sha256sum "$BUILD_DIR/omega_auto_brain.x86" | awk '{print $1}')
echo "PASS deterministic_2x_x86linux sha256=$X86_SHA"

if [ "$HOST_IS_X86" = "1" ]; then
    HOST_BRAIN="$BUILD_DIR/omega_auto_brain.x86"
else
    HOST_BRAIN="$BUILD_DIR/omega_auto_brain.a64"
fi

# 3. Native selftest + cross-arch parity
"$HOST_BRAIN" selftest > "$WORK_DIR/selftest_native.out" \
    || fail "native omega_auto_brain selftest failed"
grep -q "OMEGA_AUTO_BRAIN_SELFTEST PASS" "$WORK_DIR/selftest_native.out" \
    || fail "selftest missing OMEGA_AUTO_BRAIN_SELFTEST PASS"
echo "PASS brain_selftest_native"

if [ "$HOST_IS_X86" = "1" ]; then
    qemu-aarch64-static "$BUILD_DIR/omega_auto_brain.a64" selftest > "$WORK_DIR/selftest_a64.out" \
        || fail "AArch64 qemu selftest failed"
    cmp -s "$WORK_DIR/selftest_native.out" "$WORK_DIR/selftest_a64.out" \
        || fail "AArch64 vs x86_64 selftest stdout mismatch"
    echo "PASS cross_arch_selftest_parity"
fi

# 4. Real 150-GOP (5-minute 4K60 68 Mbps) alloc-stdin + negative controls + portable mirror parity
python3 - "$HOST_BRAIN" "$REPO_ROOT/omega-auto" <<'PY' || fail "150-GOP alloc-stdin or negative control failed"
import subprocess, sys

brain = sys.argv[1]
weights = [10 if (i % 10) < 4 else (60 if (i % 10) < 8 else 200) for i in range(150)]
payload = " ".join(str(w) for w in weights) + "\n"

r = subprocess.run([brain, "alloc-stdin", "68000", "8000", "110000"], input=payload, capture_output=True, text=True)
assert r.returncode == 0, f"alloc-stdin failed rc={r.returncode} err={r.stderr}"
alloc = [int(x) for x in r.stdout.split()]
assert len(alloc) == 150, f"expected 150 allocs, got {len(alloc)}"
assert sum(alloc) == 150 * 68000, f"sum conservation failed: {sum(alloc)}"
assert min(alloc) >= 8000 and max(alloc) <= 110000, f"bounds violated: {min(alloc)}..{max(alloc)}"
assert alloc[0] < 20000 and alloc[9] == 110000, f"convex spread wrong: ui={alloc[0]} combat={alloc[9]}"

# Verify 1:1 exact parity with the portable Python mirror embedded inside omega-auto
cli_src = open(sys.argv[2], "r", encoding="utf-8").read()
py_body = cli_src.split("<<'__OMEGA_AUTO_PY__'\n", 1)[1].rsplit("\n__OMEGA_AUTO_PY__", 1)[0]
ns = {"__name__": "omega_auto_mirror_check"}
exec(compile(py_body, sys.argv[2], "exec"), ns)
mirror_alloc = ns["solve_waterfill_py"](weights, 68000, 8000, 110000)
assert mirror_alloc == alloc, f"pure-OM vs portable Python mirror mismatch!"

# Negative controls: all MUST refuse with exit code 2
neg_cases = [
    ([brain, "alloc", "5000", "8000", "110000", "10", "20"], None),
    ([brain, "alloc", "120000", "8000", "110000", "10", "20"], None),
    ([brain, "alloc", "68000", "0", "110000", "10", "20"], None),
    ([brain, "alloc-stdin", "68000", "8000", "110000"], "-5 10\n"),
    ([brain, "alloc-stdin", "68000", "8000", "110000"], "10 badtoken\n"),
    ([brain, "alloc-stdin", "68000", "8000", "110000"], ""),
    ([brain, "alloc-stdin", "68000", "8000", "110000"], " ".join(["1"] * 1025) + "\n"),
]
for cmd, inp in neg_cases:
    nr = subprocess.run(cmd, input=inp, capture_output=True, text=True)
    assert nr.returncode == 2, f"neg control {cmd} returned {nr.returncode} instead of 2"
    assert "REFUSED" in nr.stderr, f"neg control {cmd} missing REFUSED diagnostic"

print(f"PASS brain_150gop_4k60_and_neg_controls sum={sum(alloc)} ui={alloc[0]} combat={alloc[9]}")
PY

# 5. Syntax checks & CLI subcommands (probe, game, stream)
sh -n "$REPO_ROOT/omega-auto" || fail "omega-auto POSIX sh syntax check failed"
sh -n "$REPO_ROOT/gate.sh" || fail "gate.sh POSIX sh syntax check failed"
[ -s "$REPO_ROOT/omega-auto.ps1" ] || fail "omega-auto.ps1 missing or empty"

OMEGA_BRAIN_BIN="$HOST_BRAIN" "$REPO_ROOT/omega-auto" probe > "$WORK_DIR/probe.out" \
    || fail "omega-auto probe failed"
grep -q "BRAIN_MODE          : PURE_OM_NATIVE" "$WORK_DIR/probe.out" \
    || fail "probe did not use PURE_OM_NATIVE brain"
grep -q "hw_writes=0" "$WORK_DIR/probe.out" \
    || fail "probe missing read-only hw_writes=0 marker"

OMEGA_BRAIN_BIN="$HOST_BRAIN" "$REPO_ROOT/omega-auto" game > "$WORK_DIR/game.out" \
    || fail "omega-auto game failed"
grep -q "hw_writes=0" "$WORK_DIR/game.out" || fail "game missing hw_writes=0"

OMEGA_BRAIN_BIN="$HOST_BRAIN" "$REPO_ROOT/omega-auto" stream > "$WORK_DIR/stream.out" \
    || fail "omega-auto stream failed"
grep -q "hw_writes=0" "$WORK_DIR/stream.out" || fail "stream missing hw_writes=0"
echo "PASS cli_probe_game_stream_readonly"

# 6. Fast end-to-end render test (4-second real synthetic MP4: cold -> 100% warm lossless splice -> partial edit)
python3 - "$REPO_ROOT/omega-auto" "$HOST_BRAIN" "$WORK_DIR" <<'PY' || fail "end-to-end render test failed"
import json, os, shutil, subprocess, sys

cli, brain, work = sys.argv[1], sys.argv[2], sys.argv[3]
rdir = os.path.join(work, "e2e_render")
if os.path.isdir(rdir):
    shutil.rmtree(rdir)
os.makedirs(rdir, exist_ok=True)
cache = os.path.join(rdir, "cache")

env = dict(os.environ)
env["OMEGA_BRAIN_BIN"] = brain

c_static = os.path.join(rdir, "static.mp4")
c_motion = os.path.join(rdir, "motion.mp4")
c_edit   = os.path.join(rdir, "edit.mp4")

for filt, dst in [
    ("color=c=0x102030:s=320x180:r=30:d=2", c_static),
    ("testsrc2=s=320x180:r=30:d=2",         c_motion),
    ("testsrc2=s=320x180:r=30:d=2,hue=H=2", c_edit),
]:
    subprocess.run([
        "ffmpeg", "-y", "-hide_banner", "-v", "error",
        "-f", "lavfi", "-i", filt,
        "-c:v", "libx264", "-preset", "ultrafast",
        "-g", "60", "-keyint_min", "60", "-sc_threshold", "0",
        "-pix_fmt", "yuv420p", dst,
    ], check=True)

def concat_two(a, b, out_p):
    lst = out_p + ".txt"
    with open(lst, "w") as f:
        f.write(f"file '{a}'\nfile '{b}'\n")
    subprocess.run([
        "ffmpeg", "-y", "-hide_banner", "-v", "error",
        "-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", out_p,
    ], check=True)

src_4s = os.path.join(rdir, "src_4s.mp4")
edit_4s = os.path.join(rdir, "edit_4s.mp4")
concat_two(c_static, c_motion, src_4s)
concat_two(c_static, c_edit, edit_4s)

# 6a. Cold render (2 GOPs: 0 cache hits, 2 dirty encoded)
j_cold = os.path.join(rdir, "cold.json")
out_cold = os.path.join(rdir, "out_cold.mp4")
subprocess.run([
    cli, "render", src_4s, out_cold,
    "--preset", "ultrafast", "--cache-dir", cache, "--json-out", j_cold,
], env=env, check=True, stdout=subprocess.DEVNULL)
rc = json.load(open(j_cold))
assert rc["total_gops"] == 2 and rc["cache_hits"] == 0 and rc["dirty_encoded"] == 2, rc
assert rc["output_width"] == 320 and rc["output_height"] == 180, rc
assert rc["min_alloc_kbps"] < rc["max_alloc_kbps"], f"convex allocator did not differentiate GOPs: {rc}"

# 6b. Warm re-render (identical input: 2/2 = 100% cache hit, 0 dirty encoded!)
j_warm = os.path.join(rdir, "warm.json")
out_warm = os.path.join(rdir, "out_warm.mp4")
subprocess.run([
    cli, "render", src_4s, out_warm,
    "--preset", "ultrafast", "--cache-dir", cache, "--json-out", j_warm,
], env=env, check=True, stdout=subprocess.DEVNULL)
rw = json.load(open(j_warm))
assert rw["total_gops"] == 2 and rw["cache_hits"] == 2 and rw["dirty_encoded"] == 0, rw

# 6c. Partial edit re-render (1 of 2 GOPs changed: 1 cache hit, 1 dirty encoded!)
j_edit = os.path.join(rdir, "edit.json")
out_edit = os.path.join(rdir, "out_edit.mp4")
subprocess.run([
    cli, "render", edit_4s, out_edit,
    "--preset", "ultrafast", "--cache-dir", cache, "--json-out", j_edit,
], env=env, check=True, stdout=subprocess.DEVNULL)
re_d = json.load(open(j_edit))
assert re_d["total_gops"] == 2 and re_d["cache_hits"] == 1 and re_d["dirty_encoded"] == 1, re_d

print(
    f"PASS e2e_render_cold_warm_edit cold={rc['wall_sec']:.2f}s warm={rw['wall_sec']:.2f}s "
    f"(100% hit) edit_hits={re_d['cache_hits']}/{re_d['total_gops']}"
)
PY

echo "OMEGA-AUTO GATE PASS"
