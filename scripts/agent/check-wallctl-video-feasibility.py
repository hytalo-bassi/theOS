#!/usr/bin/env python3
"""Feasibility probes for wallctl-renderer video support (Milestone 4).

This script is investigation-only. It does not modify the renderer. It
generates small local fixtures, exercises the FFmpeg CLI/ffprobe pipeline, and
records the measurements used by the Milestone 4 decision report.

Modes:
  options    Decoder/build/runtime inventory.
  pipeline   Raw RGBA, PTS alignment, looping, EOS and error handling.
  timing     Paced playback, pause/resume and no-catch-up behaviour.
  footprint  CPU/RSS measurements for 720p, 1080p and 4K software decode.
  vaapi      VA-API availability probe and optional package inventory.
  decision   Report and no-implementation check.
  all        Run every mode.
"""

from __future__ import annotations

import argparse
import fcntl
import glob
import hashlib
import json
import os
import re
import select
import shutil
import subprocess
import sys
import time
from pathlib import Path

F_SETPIPE_SZ = 1031
PIPE_SIZE = 1 << 20


def die(message: str) -> "NoReturn":
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def run(cmd: list[str], timeout: float = 120.0) -> subprocess.CompletedProcess:
    return subprocess.run(
        cmd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout,
    )


def require_tool(name: str) -> str:
    path = shutil.which(name)
    if path is None:
        die(f"required tool '{name}' is not installed")
    return path


def write_artifact(artifacts: str | None, name: str, value: object) -> None:
    if not artifacts:
        return
    directory = Path(artifacts)
    directory.mkdir(parents=True, exist_ok=True)
    (directory / name).write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def fixture_dir(cache: str) -> Path:
    path = Path(cache)
    path.mkdir(parents=True, exist_ok=True)
    return path


def ensure_fixture(cache: str, name: str, args: list[str]) -> Path:
    path = fixture_dir(cache) / name
    if path.is_file() and path.stat().st_size > 0:
        return path
    ffmpeg = require_tool("ffmpeg")
    cmd = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"] + args
    result = run(cmd, timeout=300.0)
    if result.returncode != 0:
        die(f"fixture generation failed for {name}: {result.stderr.strip()}")
    if not path.is_file() or path.stat().st_size == 0:
        die(f"fixture generation produced no file: {path}")
    return path


def fixtures(cache: str) -> dict[str, Path]:
    return {
        "720": ensure_fixture(
            cache,
            "clip720.mp4",
            [
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=1280x720:rate=30",
                "-t",
                "10",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-pix_fmt",
                "yuv420p",
                "-g",
                "60",
                "-bf",
                "3",
            ],
        ),
        "vfr": ensure_fixture(
            cache,
            "clip_vfr.mp4",
            [
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=1280x720:rate=30",
                "-t",
                "10",
                "-vf",
                "select='not(mod(n,2))'",
                "-fps_mode",
                "vfr",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-pix_fmt",
                "yuv420p",
                "-g",
                "60",
                "-bf",
                "3",
            ],
        ),
        "1080": ensure_fixture(
            cache,
            "clip1080.mp4",
            [
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=1920x1080:rate=30",
                "-t",
                "10",
                "-c:v",
                "libx264",
                "-preset",
                "veryfast",
                "-pix_fmt",
                "yuv420p",
                "-g",
                "60",
                "-bf",
                "3",
            ],
        ),
        "4k": ensure_fixture(
            cache,
            "clip4k.mp4",
            [
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=3840x2160:rate=30",
                "-t",
                "2",
                "-c:v",
                "libx264",
                "-preset",
                "ultrafast",
                "-crf",
                "30",
                "-pix_fmt",
                "yuv420p",
                "-g",
                "60",
                "-bf",
                "0",
            ],
        ),
    }


def ffprobe_frames(path: Path) -> list[float]:
    ffprobe = require_tool("ffprobe")
    result = run(
        [
            ffprobe,
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_frames",
            "-show_entries",
            "frame=best_effort_timestamp_time,pts_time",
            "-of",
            "json",
            str(path),
        ]
    )
    if result.returncode != 0:
        die(f"ffprobe failed for {path}: {result.stderr.strip()}")
    payload = json.loads(result.stdout)
    values = []
    for frame in payload.get("frames", []):
        value = frame.get("best_effort_timestamp_time")
        if value in (None, "N/A"):
            value = frame.get("pts_time")
        if value in (None, "N/A"):
            die(f"ffprobe found a frame without a timestamp in {path}")
        values.append(float(value))
    return values


def ffprobe_stream(path: Path) -> dict:
    ffprobe = require_tool("ffprobe")
    result = run(
        [
            ffprobe,
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_streams",
            "-of",
            "json",
            str(path),
        ]
    )
    if result.returncode != 0:
        die(f"ffprobe stream probe failed for {path}: {result.stderr.strip()}")
    streams = json.loads(result.stdout).get("streams", [])
    if len(streams) != 1:
        die(f"expected exactly one video stream in {path}, got {len(streams)}")
    return streams[0]


def showinfo_pts(path: Path) -> list[float]:
    ffmpeg = require_tool("ffmpeg")
    result = run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "info",
            "-i",
            str(path),
            "-vf",
            "showinfo",
            "-f",
            "null",
            "-",
        ],
        timeout=120.0,
    )
    if result.returncode != 0:
        die(f"ffmpeg showinfo failed for {path}: {result.stderr.strip()}")
    return [float(m.group(1)) for m in re.finditer(r"pts_time:([0-9.]+)", result.stderr)]


class FrameReader:
    """Read raw frames from ffmpeg with a nonblocking pipe."""

    def __init__(self, cmd: list[str], frame_size: int, pipe_size: int = PIPE_SIZE):
        self.frame_size = frame_size
        self.process = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            bufsize=0,
        )
        if self.process.stdout is None:
            die("ffmpeg stdout was not piped")
        self.fd = self.process.stdout.fileno()
        try:
            fcntl.fcntl(self.fd, F_SETPIPE_SZ, pipe_size)
        except OSError:
            pass
        os.set_blocking(self.fd, False)

    def read_frame(self, timeout: float = 10.0) -> bytes | None:
        buffer = bytearray()
        deadline = time.time() + timeout
        while len(buffer) < self.frame_size:
            remaining = deadline - time.time()
            if remaining <= 0:
                return None
            ready, _, _ = select.select([self.fd], [], [], remaining)
            if not ready:
                return None
            try:
                chunk = os.read(self.fd, min(1 << 20, self.frame_size - len(buffer)))
            except BlockingIOError:
                continue
            if not chunk:
                return None
            buffer.extend(chunk)
        return bytes(buffer)

    def finish(self) -> tuple[int, str]:
        if self.process.stdout is not None:
            self.process.stdout.close()
        if self.process.returncode is None:
            self.process.wait()
        stderr = ""
        if self.process.stderr is not None:
            stderr = self.process.stderr.read().decode("utf-8", "replace")
            self.process.stderr.close()
        assert self.process.returncode is not None
        return self.process.returncode, stderr

    def close(self) -> tuple[int, str]:
        if self.process.poll() is None:
            self.process.kill()
        return self.finish()


def frame_command(path: Path, width: int, height: int, loop: bool, pix: str = "rgba") -> list[str]:
    ffmpeg = require_tool("ffmpeg")
    cmd = [
        ffmpeg,
        "-hide_banner",
        "-loglevel",
        "error",
        "-nostdin",
        "-threads",
        "1",
    ]
    if loop:
        cmd += ["-stream_loop", "-1"]
    cmd += ["-i", str(path), "-threads", "1", "-map", "0:v:0", "-an"]
    cmd += ["-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", pix, "-"]
    return cmd


def cpu_seconds(pid: int) -> float:
    fields = Path(f"/proc/{pid}/stat").read_text().split()
    return (int(fields[13]) + int(fields[14])) / os.sysconf("SC_CLK_TCK")


def rss_kib(pid: int) -> int:
    for line in Path(f"/proc/{pid}/status").read_text().splitlines():
        if line.startswith("VmRSS:"):
            return int(line.split()[1])
    return 0


def paced_play(
    path: Path,
    width: int,
    height: int,
    seconds: float,
    pause_after: float | None = None,
    pause_seconds: float = 0.0,
    pix: str = "rgba",
) -> dict:
    pts = ffprobe_frames(path)
    if not pts:
        die(f"no timestamps in {path}")
    origin = pts[0]
    bytes_per_pixel = 4 if pix == "rgba" else 3
    frame_size = width * height * bytes_per_pixel
    reader = FrameReader(frame_command(path, width, height, loop=False, pix=pix), frame_size)
    times: list[float] = []
    resume_index: int | None = None
    pause_cpu = 0.0
    pause_gap = 0.0
    shift = 0.0
    started = time.time()
    try:
        for index, pts_value in enumerate(pts):
            relative = pts_value - origin
            if relative > seconds:
                break
            if pause_after is not None and resume_index is None and relative >= pause_after:
                before = cpu_seconds(reader.process.pid)
                time.sleep(pause_seconds)
                after = cpu_seconds(reader.process.pid)
                pause_cpu = after - before
                shift = pause_seconds
                resume_index = index
            target = relative + shift
            while True:
                now = time.time() - started
                if now >= target:
                    break
                time.sleep(min(0.002, target - now))
            frame = reader.read_frame()
            if frame is None:
                break
            now = time.time() - started
            times.append(now)
            if resume_index is not None and index == resume_index:
                pause_gap = now - (times[-2] if len(times) > 1 else 0.0)
    finally:
        reader.close()
    gaps = [times[i + 1] - times[i] for i in range(len(times) - 1)]
    post = []
    if resume_index is not None:
        post = [
            times[i + 1] - times[i]
            for i in range(resume_index, len(times) - 1)
        ]
    def max_burst(values: list[float]) -> int:
        burst = 0
        for start in values:
            burst = max(burst, sum(1 for value in values if start <= value < start + 0.020))
        return burst

    post_times = [
        value
        for index, value in enumerate(times)
        if resume_index is not None and index >= resume_index
    ]
    return {
        "frames": len(times),
        "seconds": seconds,
        "pause_cpu_seconds": round(pause_cpu, 3),
        "pause_gap_seconds": round(pause_gap, 3),
        "max_gap_seconds": round(max(gaps) if gaps else 0.0, 4),
        "post_resume_max_gap_seconds": round(max(post) if post else 0.0, 4),
        "burst_max_frames_20ms": max_burst(times),
        "post_resume_burst_max_frames_20ms": max_burst(post_times),
    }


def decode_measure(path: Path, frames: int, repeats: int = 1) -> dict:
    ffmpeg = require_tool("ffmpeg")
    cmd = [
        ffmpeg,
        "-hide_banner",
        "-loglevel",
        "error",
        "-nostdin",
        "-threads",
        "1",
        "-i",
        str(path),
        "-threads",
        "1",
        "-map",
        "0:v:0",
        "-an",
        "-fps_mode",
        "passthrough",
        "-f",
        "rawvideo",
        "-pix_fmt",
        "rgba",
        "-",
    ]
    best = None
    for _ in range(repeats):
        started = time.time()
        process = subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        _, status, usage = os.wait4(process.pid, 0)
        process.returncode = os.waitstatus_to_exitcode(status)
        wall = time.time() - started
        cpu = usage.ru_utime + usage.ru_stime
        result = {
            "cpu_seconds": cpu,
            "wall_seconds": wall,
            "per_frame_ms": cpu / frames * 1000.0,
            "maxrss_kib": usage.ru_maxrss,
            "exit_status": process.returncode,
        }
        if best is None or result["cpu_seconds"] < best["cpu_seconds"]:
            best = result
    assert best is not None
    return best


def mode_options(root: Path, cache: str, artifacts: str | None) -> None:
    ffmpeg = require_tool("ffmpeg")
    ffprobe = require_tool("ffprobe")
    version = run([ffmpeg, "-version"]).stdout.splitlines()[0]
    probe_version = run([ffprobe, "-version"]).stdout.splitlines()[0]
    print(version)
    print(probe_version)

    package = {}
    if shutil.which("pacman"):
        result = run(["pacman", "-Qi", "ffmpeg"])
        if result.returncode == 0:
            for line in result.stdout.splitlines():
                if line.startswith(("Name", "Version", "Installed Size")):
                    print(line)
                    key, _, value = line.partition(":")
                    package[key.strip()] = value.strip()

    headers = all(
        Path(path).is_file()
        for path in [
            "/usr/include/libavcodec/avcodec.h",
            "/usr/include/libavformat/avformat.h",
            "/usr/include/libswscale/swscale.h",
        ]
    )
    pkg_config = run(
        ["pkg-config", "--exists", "libavcodec", "libavformat", "libavutil", "libswscale"]
    )
    print(f"ffmpeg headers present: {headers}")
    print(f"pkg-config libav* present: {pkg_config.returncode == 0}")

    libclang = sorted(glob.glob("/usr/lib/libclang*")) + sorted(
        glob.glob("/usr/lib64/libclang*")
    )
    print(f"libclang entries: {len(libclang)}")
    for entry in libclang[:5]:
        print(f"  {entry}")

    gst = {}
    if shutil.which("gst-inspect-1.0"):
        for element in ["playbin", "decodebin", "avdec_h264", "vah264dec", "vaapih264dec"]:
            result = run(["gst-inspect-1.0", element], timeout=30.0)
            gst[element] = result.returncode == 0
            print(f"gstreamer {element}: {'present' if gst[element] else 'missing'}")
    else:
        print("gstreamer: gst-inspect-1.0 not installed")

    sidecar_threads = False
    for iter_path in glob.glob(
        os.path.expanduser("~/.cargo/registry/src/*/ffmpeg-sidecar-*/src/iter.rs")
    ):
        text = Path(iter_path).read_text(errors="replace")
        sidecar_threads = "thread::spawn" in text
        break
    print(f"ffmpeg-sidecar cached and uses threads: {sidecar_threads}")

    write_artifact(
        artifacts,
        "options.json",
        {
            "ffmpeg": version,
            "ffprobe": probe_version,
            "ffmpeg_package": package,
            "headers": headers,
            "pkg_config_libav": pkg_config.returncode == 0,
            "libclang": libclang,
            "gstreamer": gst,
            "ffmpeg_sidecar_uses_threads": sidecar_threads,
        },
    )
    print("options-ok")


def mode_pipeline(root: Path, cache: str, artifacts: str | None) -> None:
    paths = fixtures(cache)
    clip = paths["720"]
    vfr = paths["vfr"]

    stream = ffprobe_stream(clip)
    width = int(stream["width"])
    height = int(stream["height"])
    frame_size = width * height * 4
    print(f"source: {width}x{height} frame_bytes={frame_size}")

    for label, path, expected in [("cfr", clip, 300), ("vfr", vfr, 150)]:
        probe = ffprobe_frames(path)
        show = showinfo_pts(path)
        if len(probe) != len(show):
            die(f"{label}: ffprobe/showinfo frame count mismatch {len(probe)} != {len(show)}")
        diff = max(abs(a - b) for a, b in zip(probe, show))
        if diff > 0.001:
            die(f"{label}: ffprobe/showinfo PTS differ by {diff:.6f}s")
        print(f"{label}: frames={len(probe)} max_pts_delta={diff:.9f}s")
        if len(probe) != expected:
            die(f"{label}: expected {expected} frames, got {len(probe)}")

    # Raw RGBA frame shape and alpha channel.
    reader = FrameReader(frame_command(clip, width, height, loop=False), frame_size)
    try:
        first = reader.read_frame()
        if first is None:
            die("raw RGBA: no first frame")
    finally:
        reader.close()
    if len(first) != frame_size:
        die(f"raw RGBA: expected {frame_size} bytes, got {len(first)}")
    alphas = first[3::4]
    if min(alphas) != 255 or max(alphas) != 255:
        die(f"raw RGBA: alpha channel is not opaque ({min(alphas)}..{max(alphas)})")
    print(f"raw rgba: bytes={len(first)} alpha=255")

    # Frame count for CFR and VFR.
    for label, path, expected in [("cfr", clip, 300), ("vfr", vfr, 150)]:
        reader = FrameReader(frame_command(path, width, height, loop=False), frame_size)
        count = 0
        try:
            while reader.read_frame() is not None:
                count += 1
        finally:
            reader.close()
        if count != expected:
            die(f"{label}: raw frame count {count} != {expected}")
        print(f"{label}: raw_frames={count}")

    # Seamless loop: the first frame of loop 2 must match frame 0.
    reader = FrameReader(frame_command(clip, width, height, loop=True), frame_size)
    try:
        hashes = []
        count = 0
        while count < 600:
            frame = reader.read_frame()
            if frame is None:
                break
            if count in (0, 300):
                hashes.append((count, hashlib.sha256(frame).hexdigest()[:16]))
            count += 1
    finally:
        reader.close()
    if len(hashes) != 2 or hashes[0][1] != hashes[1][1]:
        die(f"loop: frame 0/300 hashes differ: {hashes}")
    print(f"loop: frame0=frame300 {hashes[0][1]}")

    # EOS / loop=false holds a complete stream.
    reader = FrameReader(frame_command(clip, width, height, loop=False), frame_size)
    eos_frames = 0
    try:
        while reader.read_frame() is not None:
            eos_frames += 1
        code, stderr = reader.finish()
    finally:
        pass
    if eos_frames != 300 or code != 0:
        die(f"eos: frames={eos_frames} exit={code} stderr={stderr.strip()[:200]}")
    print(f"eos: frames={eos_frames} exit=0")

    # Truncated and corrupt inputs must fail with a clear error.
    truncated = fixture_dir(cache) / "truncated.mp4"
    corrupt = fixture_dir(cache) / "corrupt.mp4"
    truncated.write_bytes(clip.read_bytes()[:500_000])
    corrupt.write_bytes(os.urandom(200_000))
    ffmpeg = require_tool("ffmpeg")
    for label, path in [("truncated", truncated), ("corrupt", corrupt)]:
        result = run(
            [
                ffmpeg,
                "-hide_banner",
                "-loglevel",
                "error",
                "-nostdin",
                "-i",
                str(path),
                "-map",
                "0:v:0",
                "-an",
                "-f",
                "null",
                "-",
            ]
        )
        message = (result.stderr or "").strip()
        if result.returncode == 0:
            die(f"{label}: ffmpeg unexpectedly accepted the file")
        if not any(
            text in message.lower()
            for text in ["invalid data", "moov atom", "error opening input"]
        ):
            die(f"{label}: error is not clear: {message[:300]}")
        print(f"{label}: exit={result.returncode} error={message.splitlines()[0][:100]}")

    write_artifact(
        artifacts,
        "pipeline.json",
        {
            "source": {"width": width, "height": height, "frame_bytes": frame_size},
            "cfr_frames": 300,
            "vfr_frames": 150,
            "loop_frame0_sha256_16": hashes[0][1],
            "loop_frame300_sha256_16": hashes[1][1],
            "eos_frames": eos_frames,
            "alpha": "opaque",
        },
    )
    print("pipeline-ok")


def mode_timing(root: Path, cache: str, artifacts: str | None) -> None:
    paths = fixtures(cache)
    clip = paths["720"]
    result = paced_play(
        clip,
        width=1280,
        height=720,
        seconds=5.0,
        pause_after=1.0,
        pause_seconds=2.0,
    )
    print(
        "paced: frames={frames} pause_cpu={pause_cpu_seconds}s "
        "pause_gap={pause_gap_seconds}s post_resume_max_gap={post_resume_max_gap_seconds}s "
        "burst_max={burst_max_frames_20ms} frames/20ms "
        "post_resume_burst_max={post_resume_burst_max_frames_20ms} frames/20ms".format(**result)
    )
    if result["pause_cpu_seconds"] > 0.10:
        die(f"pause: ffmpeg used {result['pause_cpu_seconds']}s CPU while paused")
    if result["pause_gap_seconds"] < 1.5:
        die(f"pause: gap {result['pause_gap_seconds']}s is too short")
    if result["post_resume_max_gap_seconds"] > 0.10:
        die(
            f"resume: max gap {result['post_resume_max_gap_seconds']}s exceeds 100ms"
        )
    if result["post_resume_burst_max_frames_20ms"] > 2:
        die(
            "resume: burst of "
            f"{result['post_resume_burst_max_frames_20ms']} frames in 20ms"
        )
    write_artifact(artifacts, "timing.json", result)
    print("timing-ok")


def mode_footprint(root: Path, cache: str, artifacts: str | None) -> None:
    paths = fixtures(cache)
    measurements = {}
    for label, path, frames, repeats in [
        ("720p", paths["720"], 300, 2),
        ("1080p", paths["1080"], 300, 2),
        ("4k", paths["4k"], 60, 1),
    ]:
        value = decode_measure(path, frames, repeats=repeats)
        measurements[label] = value
        print(
            f"{label}: per_frame={value['per_frame_ms']:.1f}ms "
            f"cpu={value['cpu_seconds']:.2f}s wall={value['wall_seconds']:.2f}s "
            f"maxrss={value['maxrss_kib']}KiB exit={value['exit_status']}"
        )
    paced = {}
    for label, path in [("720p", paths["720"]), ("1080p", paths["1080"])]:
        value = paced_play(path, 1280 if label == "720p" else 1920, 720 if label == "720p" else 1080, seconds=3.0)
        paced[label] = value
        print(
            f"{label} paced: frames={value['frames']} "
            f"max_gap={value['max_gap_seconds']}s burst={value['burst_max_frames_20ms']}"
        )
    if measurements["720p"]["per_frame_ms"] > 25.0:
        die("720p software decode exceeds 25ms/frame")
    if measurements["1080p"]["per_frame_ms"] > 40.0:
        die("1080p software decode exceeds 40ms/frame")
    if measurements["4k"]["per_frame_ms"] < 3.0 * measurements["1080p"]["per_frame_ms"]:
        die("4K is not materially more expensive than 1080p; cap rationale is weak")
    if measurements["4k"]["maxrss_kib"] < 300 * 1024:
        die("4K RSS is unexpectedly small; cap rationale is weak")
    payload = {"decode": measurements, "paced": paced}
    write_artifact(artifacts, "footprint.json", payload)
    print("footprint-ok")


def mode_vaapi(root: Path, cache: str, artifacts: str | None) -> None:
    ffmpeg = require_tool("ffmpeg")
    result = run(
        [
            ffmpeg,
            "-hide_banner",
            "-loglevel",
            "error",
            "-init_hw_device",
            "vaapi=va:/dev/dri/renderD128",
            "-f",
            "lavfi",
            "-i",
            "testsrc2=size=320x240:rate=1",
            "-t",
            "1",
            "-f",
            "null",
            "-",
        ]
    )
    available = result.returncode == 0
    message = (result.stderr or "").strip().splitlines()
    if available:
        print("vaapi: available on /dev/dri/renderD128")
    else:
        first = message[0] if message else "no error output"
        print(f"vaapi: unavailable ({first[:160]})")

    packages = {}
    if shutil.which("pacman"):
        for name in ["intel-media-driver", "libva-intel-driver", "libva-utils"]:
            info = run(["pacman", "-Si", name])
            if info.returncode == 0:
                fields = {}
                for line in info.stdout.splitlines():
                    if line.startswith(("Name", "Version", "Installed Size")):
                        key, _, value = line.partition(":")
                        fields[key.strip()] = value.strip()
                packages[name] = fields
                print(f"optional {name}: {fields.get('Installed Size', 'unknown')}")

    write_artifact(
        artifacts,
        "vaapi.json",
        {"available": available, "error": message[:3], "packages": packages},
    )
    print("vaapi-ok")


def mode_decision(root: Path, cache: str, artifacts: str | None) -> None:
    report = (
        root
        / "docs/evidence/task-20261201-wallctl-video-feasibility/FEASIBILITY.md"
    )
    if not report.is_file():
        die(f"report is missing: {report}")
    text = report.read_text()
    required = [
        "## Decision",
        "## Dependencies",
        "## Pipeline",
        "## Footprint",
        "## VA-API",
        "## Risks",
        "## Approval",
    ]
    for heading in required:
        if heading not in text:
            die(f"report is missing section: {heading}")
    video_module = root / "wallctl-renderer/src/video.rs"
    if video_module.exists():
        die(f"video module exists; this task must not implement Milestone 5: {video_module}")
    manifest = (root / "wallctl-renderer/Cargo.toml").read_text()
    for forbidden in ["ffmpeg", "gstreamer", "video-rs", "mpv"]:
        if forbidden in manifest:
            die(f"renderer manifest already contains {forbidden}; investigate before M5")
    print(f"report: {report}")
    print("renderer changes: none (no video module or video dependency)")
    write_artifact(
        artifacts,
        "decision.json",
        {
            "report": str(report),
            "sections": required,
            "video_module": False,
            "renderer_manifest_has_video_dependency": False,
        },
    )
    print("decision-ok")


MODES = {
    "options": mode_options,
    "pipeline": mode_pipeline,
    "timing": mode_timing,
    "footprint": mode_footprint,
    "vaapi": mode_vaapi,
    "decision": mode_decision,
}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", required=True)
    parser.add_argument("--cache", required=True)
    parser.add_argument("--mode", default="all")
    parser.add_argument("--artifacts", default=None)
    args = parser.parse_args()
    root = Path(args.root).resolve()
    modes = list(MODES) if args.mode == "all" else [args.mode]
    for mode in modes:
        if mode not in MODES:
            die(f"unknown mode: {mode}")
        MODES[mode](root, args.cache, args.artifacts)


if __name__ == "__main__":
    main()
