"""Time the native CLI on synthetic Markdown. See docs/benchmarks.md."""

import argparse
import ctypes
import json
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

MIB = 1024 * 1024


def peak_mib(process):
    """Read Windows PeakWorkingSetSize before CPython releases the process handle."""
    if sys.platform != "win32" or not hasattr(process, "_handle"):
        return None

    class Counters(ctypes.Structure):
        _fields_ = [
            ("cb", ctypes.c_uint32),
            ("faults", ctypes.c_uint32),
            ("peak_working_set", ctypes.c_size_t),
            ("remaining", ctypes.c_size_t * 7),
        ]

    counters = Counters()
    counters.cb = ctypes.sizeof(counters)
    ok = ctypes.windll.psapi.GetProcessMemoryInfo(
        ctypes.c_void_p(int(process._handle)), ctypes.byref(counters), counters.cb
    )
    return counters.peak_working_set / MIB if ok and counters.peak_working_set else None


def measure(exe, root, args, status):
    with (root / "stdout").open("wb") as out, (root / "stderr").open("wb") as err:
        start = time.perf_counter()
        with subprocess.Popen([exe, *args], cwd=root, stdout=out, stderr=err) as child:
            try:
                code = child.wait(timeout=30)
            except subprocess.TimeoutExpired:
                child.kill()
                raise
            elapsed = (time.perf_counter() - start) * 1000
            memory = peak_mib(child)
    error = (root / "stderr").read_bytes()
    if code != status or error:
        raise RuntimeError((args, code, error[:200]))
    return elapsed, memory, (root / "stdout").read_bytes()


def sample(size):
    paragraphs = ("本段介绍中文文档的写作方法，保留原有代码并检查技术术语。" * 5 + "\n\n") * 3
    sentence = "用github发布3份文档。"
    block = (paragraphs + sentence + "\n\n~~~sh\necho 中文github\n~~~\n\n- 列表中文github\n\n").encode()
    copies, padding = divmod(size, len(block))
    data = block * copies + b"\n" * padding
    return data, data.replace(sentence.encode(), "用 GitHub 发布 3 份文档。".encode()), copies * 5


def trial(exe, root, name, data, expected, count, repetitions):
    source = root / "in.md"
    output = root / "out.md"
    source.write_bytes(data)
    medians, peaks = [], []
    for mode, extra in [("check", ["--json"]), ("fix", [output.name]), ("diff", [])]:
        times = []
        for i in range(repetitions):
            output.unlink(missing_ok=True)
            status = int(mode == "check" and count > 0)
            ms, peak, out = measure(exe, root, [mode, source.name, *extra], status)
            times.append(ms)
            if peak is not None:
                peaks.append(peak)
            assert source.read_bytes() == data, "source modified"
            if mode == "check":
                report = json.loads(out)
                assert report["issue_count"] == len(report["issues"]) == count, name
                assert report["prose_blocks"] > 0, name
            elif mode == "fix":
                assert not out and output.read_bytes() == expected, name
            elif i == 0:
                subprocess.run(
                    ["git", "-c", "core.autocrlf=false", "apply", "--unidiff-zero", "-"],
                    cwd=root, input=out, timeout=30, check=True,
                )
                assert source.read_bytes() == expected, name
                source.write_bytes(data)
        medians.append(f"{statistics.median(times):.2f}")
    if name != "warmup":
        peak = f"{max(peaks):.2f}" if len(peaks) == repetitions * 3 else "-"
        print(name, len(data), count, *medians, peak, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    binary = "main.exe" if sys.platform == "win32" else "main"
    parser.add_argument(
        "exe", nargs="?", type=Path, help="defaults to the native release build",
        default=Path("_build/native/release/build/cmd/main") / binary,
    )
    parser.add_argument("--runs", type=int, default=5, help="timed runs per size and command")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    exe = args.exe.resolve(strict=True)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
        trial(exe, root, "warmup", *sample(10240), 1)
        print("sample bytes issues check_ms fix_ms diff_ms peak_MiB")
        for kib in (10, 100, 1024, 5120):
            trial(exe, root, f"{kib}KiB", *sample(kib * 1024), args.runs)

        # Single-run boundary checks, excluded from the medians above.
        line = "长文" * 174761
        cases = [
            ("long", line + "用github。", line + "用 GitHub。", 2),
            ("dense", "用github。" * 4096, "用 GitHub。" * 4096, 8192),
        ]
        for level in (16, 64, 128, 256):
            prefix = "> " * level + "引用github。\n\n"
            cases.append((f"quote-{level}", prefix + "用github。\n", prefix + "用 GitHub。\n", 2))
        for name, original, fixed, count in cases:
            trial(exe, root, name, original.encode(), fixed.encode(), count, 1)


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without Python -O so validation checks remain enabled")
    main()
