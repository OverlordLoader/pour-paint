"""Build the existing game and capture a real iOS Simulator startup.

No signing material, Apple upload, purchases, or deployment is used. The .app
artifact runs on a compatible Mac simulator, not on an iPhone or Windows.
"""
import json
import os
import platform
import plistlib
import shutil
import signal
import subprocess
import time
from pathlib import Path

OUTPUT = Path("simulator-output")


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)


def capture(device_id, path):
    """Screenshot, then rotate to the app's landscape orientation.

    The simulator boots in portrait, and a landscape-only app renders
    rotated 90 degrees CCW inside the portrait framebuffer — so a raw
    simctl capture is a sideways 750x1334 file. Rotating the capture 90
    degrees CCW (sips -r -90) yields the true 1334x750 landscape frame
    the player sees holding the phone sideways. The pixels are the real
    render; only the file orientation is corrected.
    """
    run("xcrun", "simctl", "io", device_id, "screenshot", str(path))
    run("sips", "-r", "-90", str(path))
    with path.open("rb") as file:
        header = file.read(33)
    width = int.from_bytes(header[16:20], "big")
    height = int.from_bytes(header[20:24], "big")
    if (width, height) != (1334, 750):
        raise RuntimeError(f"Landscape screenshot {path} came out {width}x{height}")


def unique_colours(path):
    """Distinct RGB colours in a PNG. Pillow is REQUIRED
    (r8 Codex P2): silently returning None dropped the colour
    check and left size alone, so a >100 KB near-blank frame
    could pass. Missing Pillow fails CI loudly instead."""
    try:
        from PIL import Image
    except ImportError as error:
        raise RuntimeError(
            "Pillow is required for blank-capture colour checks"
        ) from error
    with Image.open(path) as image:
        colours = image.convert("RGB").getcolors(maxcolors=1 << 24)
    return len(colours) if colours is not None else 1 << 24


def capture_settled(device_id, path, wait=5, attempts=2):
    """Capture, retaking while the frame still looks blank.

    A cold launch on the loaded Intel runner can exceed the wait
    before the app's first frame: the shot comes back as a
    near-uniform dark frame (~20 KB, exactly 1 unique colour in
    CI 48824945185's level-1.png) instead of a render (250+ KB).
    Retake up to ``attempts`` tries with ``wait`` seconds between
    attempts — and RAISE if the final attempt is still blank
    (r3): a blank capture must fail CI, never ship as evidence.
    Blank (r4, r7 Claude D-5) = <=1000 unique colours OR under
    100 KB — BOTH checks, supplementing not replacing: r3's
    PIL path replaced the size check with <=1 colour, so a
    20 KB two-colour near-blank frame passed. Real renders
    are 200 KB+; non-modal renders are 195k+ colours, but
    modal captures collapse to ~7.6-8k colours (win.png
    7,632, result-modal 8,082 — r8 Claude N-4), so the true
    margin over the 1000 floor is ~7.6x and the semantic
    state polling is load-bearing for modal screens.
    """
    for attempt in range(attempts):
        capture(device_id, path)
        colours = unique_colours(path)
        size = path.stat().st_size
        blank = size < 100_000 or colours <= 1000
        detail = f"{colours} unique colour(s), {size} bytes"
        print(f"capture {path.name}: {detail}")
        if not blank:
            return
        if attempt == attempts - 1:
            raise RuntimeError(
                f"Blank capture {path} after {attempts} attempt(s): {detail}")
        time.sleep(wait)


def assert_capture_state(container, name, args, expected):
    """Semantic state assertion for a capture (Dec 11 evidence
    integrity): the app writes smoke-state.json on render/commit/
    done/freeze; the capture must show the state it claims — band
    and chip counts, matched prefix, frozen/won — not merely exist
    at the right size after a fixed wait. Launch arguments are
    echoed in the file so a stale state cannot pass."""
    state_file = container / "Documents/smoke-state.json"
    if not state_file.exists():
        raise RuntimeError(f"{name}: no smoke-state.json written")
    state = json.loads(state_file.read_text())
    for arg in args:
        if arg not in state.get("arguments", []):
            raise RuntimeError(f"{name}: stale smoke state, missing {arg}: {state}")
    for key, want in expected.items():
        got = state.get(key)
        if got != want:
            raise RuntimeError(f"{name}: state {key}={got!r}, expected {want!r}: {state}")
    return state


def wait_for_smoke_state(container, name, args, expected, timeout=45):
    """Poll smoke-state.json until it matches ``expected`` (r4).

    The result-modal capture raced the 2.4s win celebration
    under a fixed 16s wait and shipped confetti with no modal
    (r7 Codex/Claude P2). Polling the semantic state the app
    writes when the modal actually presents removes the race;
    on timeout the last seen state is reported, not hidden.
    """
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        state_file = container / "Documents/smoke-state.json"
        if state_file.exists():
            try:
                last = json.loads(state_file.read_text())
            except (ValueError, OSError):
                last = None
            if last is not None and all(
                    arg in last.get("arguments", []) for arg in args) and all(
                    last.get(key) == want for key, want in expected.items()):
                return last
        time.sleep(1)
    raise RuntimeError(
        f"{name}: smoke state never reached {expected} "
        f"within {timeout}s; last={last}")


def start_recording(device_id, path):
    """Start a simctl screen recording in the background.

    Best effort: returns the Popen object, or None when recording is
    unavailable — a missing recording must never fail the run.
    """
    try:
        return subprocess.Popen(
            ["xcrun", "simctl", "io", device_id, "recordVideo", str(path)],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    except Exception as error:  # noqa: BLE001 - best effort only
        print(f"gameplay recording unavailable: {error}")
        return None


def stop_recording(proc, path):
    """Stop a recording started by start_recording (SIGINT finalizes
    the file). Returns True when a non-trivial file exists."""
    if proc is None:
        return False
    try:
        proc.send_signal(signal.SIGINT)
        proc.wait(timeout=10)
    except Exception:  # noqa: BLE001 - fall back to kill
        try:
            proc.kill()
        except Exception:
            pass
    return path.exists() and path.stat().st_size > 100_000


def ffprobe_duration(path):
    """Duration in seconds of a video file, or None when ffprobe is
    unavailable or the file is unreadable."""
    try:
        out = subprocess.check_output(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "csv=p=0", str(path)], text=True, timeout=30).strip()
        return float(out)
    except Exception:  # noqa: BLE001 - best effort only
        return None


def rotate_to_landscape(raw_path, final_path):
    """Rotate a portrait simctl recording to the landscape orientation
    the player sees (the same 90 deg CCW correction as the screenshots'
    `sips -r -90`). Returns True on success. ffmpeg is the only tool
    needed. When it is missing, do NOT burn time on a brew install
    (round 2's runner had no ffmpeg and the install did not help) —
    return False at once and let the caller deliver the raw portrait
    recording as the evidence of record. A missing rotation never
    fails the run."""
    if shutil.which("ffmpeg") is None:
        return False
    try:
        subprocess.run([
            "ffmpeg", "-y", "-v", "error", "-i", str(raw_path),
            "-vf", "transpose=2", "-c:v", "libx264", "-pix_fmt", "yuv420p",
            "-crf", "20", "-preset", "veryfast", "-an", str(final_path),
        ], check=True, timeout=300)
        return final_path.exists() and final_path.stat().st_size > 100_000
    except Exception:  # noqa: BLE001 - best effort only
        return False


def record_gameplay_clip(device_id):
    """Best-effort gameplay clip (Package C acceptance): run the
    dedicated recording UI test with simctl recordVideo around it,
    rotate to landscape, ffprobe the result. Never raises — returns a
    proof dict for evidence.json.

    The test signals the start/end of its pour -> match -> blend
    sequence with marker files in /tmp/pp-gameplay-recording, so the
    clip covers the sequence itself (~15-20s) and not the xcodebuild /
    test-runner launch overhead. If the markers never appear, fall back
    to time-based recording rather than losing the clip.
    """
    marker_dir = Path("/tmp/pp-gameplay-recording")
    raw = OUTPUT / "gameplay-raw.mp4"
    final = OUTPUT / "gameplay.mp4"
    result = {"file": "gameplay.mp4", "status": "failed"}
    try:
        marker_dir.mkdir(parents=True, exist_ok=True)
        for marker in ("start", "stop"):
            try:
                (marker_dir / marker).unlink()
            except FileNotFoundError:
                pass
        with (OUTPUT / "recording-test.log").open("w") as log:
            test_proc = subprocess.Popen([
                "xcodebuild", "test-without-building",
                "-project", "PourPaint.xcodeproj", "-scheme", "PourPaintUITests",
                "-configuration", "Debug",
                "-destination", f"platform=iOS Simulator,id={device_id}",
                "-derivedDataPath", ".ai/tmp/simulator-build",
                "-only-testing", "PourPaintUITests/GameplayUITests/testGameplayRecording",
                "CODE_SIGNING_ALLOWED=NO",
            ], stdout=log, stderr=subprocess.STDOUT)
        recorder = None
        recorder_stopped = False
        try:
            deadline = time.monotonic() + 90
            while time.monotonic() < deadline:
                if (marker_dir / "start").exists():
                    break
                if test_proc.poll() is not None:
                    break
                time.sleep(0.5)
            if test_proc.poll() is None:
                recorder = start_recording(device_id, raw)
                deadline = time.monotonic() + 120
                while time.monotonic() < deadline:
                    if (marker_dir / "stop").exists():
                        break
                    if test_proc.poll() is not None:
                        break
                    time.sleep(0.5)
                # Stop the recorder NOW, while the settled screen is
                # still up: waiting for the test process to exit first
                # lets xcodebuild terminate the app on camera, so the
                # clip ends on the SpringBoard (first attempt's ending).
                if recorder is not None:
                    result["recorded"] = stop_recording(recorder, raw)
                    recorder_stopped = True
            try:
                test_proc.wait(timeout=180)
            except subprocess.TimeoutExpired:
                test_proc.kill()
                try:
                    test_proc.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    pass
            result["test_exit"] = test_proc.returncode
        finally:
            if recorder is not None and not recorder_stopped:
                result["recorded"] = stop_recording(recorder, raw)
        if result.get("recorded") and raw.exists():
            if rotate_to_landscape(raw, final):
                # Keep the raw portrait recording alongside the rotated
                # clip: it is the diagnostic for frame-count / timing
                # questions (the first attempt's raw was deleted).
                result["status"] = "recorded"
                result["rotation"] = "transpose-2 (90 deg CCW, as screenshots)"
            else:
                raw.rename(final)
                result["status"] = "recorded-unrotated"
                result["rotation"] = "unavailable (no ffmpeg)"
            seconds = ffprobe_duration(final)
            if seconds is not None:
                result["seconds"] = round(seconds, 2)
    except Exception as error:  # noqa: BLE001 - best effort only
        result["error"] = str(error)
    return result


def main():
    OUTPUT.mkdir(exist_ok=True)
    # Evidence provenance (r5 D4): stamp the PR head commit the
    # captures were built from, not GITHUB_SHA (the synthetic PR
    # merge commit, which is not in the repository). Fall back to
    # the local HEAD, then "local". Tree hash ties PNGs to content
    # even if the commit is later rebased.
    def git_out(*args):
        try:
            return run("git", *args).strip()
        except Exception:  # noqa: BLE001 - provenance is best effort
            return None
    revision = (os.environ.get("HEAD_SHA") or git_out("rev-parse", "HEAD")
                or "local")
    proof = {"status": "started", "scope": "native compile, simulator screens and scene integration",
             "signing": False, "purchases_tested": False, "full_playtest": False,
             "revision": revision,
             "tree": git_out("rev-parse", "HEAD^{tree}"),
             "run_id": os.environ.get("GITHUB_RUN_ID")}
    proof["runner_architecture"] = platform.machine()
    device_id = None
    try:
        proof["xcode"] = run("xcodebuild", "-version").strip()
        with (OUTPUT / "build.log").open("w") as log:
            subprocess.run([
                "xcodebuild", "-project", "PourPaint.xcodeproj", "-scheme", "PourPaint",
                "-configuration", "Debug", "-sdk", "iphonesimulator",
                "-destination", "generic/platform=iOS Simulator", "-derivedDataPath",
                ".ai/tmp/simulator-build", "-jobs", "2", "CODE_SIGNING_ALLOWED=NO",
                "ONLY_ACTIVE_ARCH=NO", "build",
            ], stdout=log, stderr=subprocess.STDOUT, check=True, timeout=1000)
        app = Path(".ai/tmp/simulator-build/Build/Products/Debug-iphonesimulator/PourPaint.app")
        with (app / "Info.plist").open("rb") as file:
            bundle = plistlib.load(file)["CFBundleIdentifier"]
        if bundle != "app.pourpaint.game":
            raise RuntimeError("Unexpected application identity")
        architectures = run("lipo", "-archs", str(app / "PourPaint")).split()
        proof["simulator_architectures"] = architectures
        if not {"arm64", "x86_64"}.issubset(architectures):
            raise RuntimeError(f"Missing universal simulator architecture: {architectures}")
        run("ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(app), str(OUTPUT / "PourPaint-Simulator.zip"))
        devices = json.loads(run("xcrun", "simctl", "list", "devices", "available", "--json"))
        candidates = [d for runtime, entries in devices["devices"].items() if "iOS" in runtime
                      for d in entries if d.get("isAvailable") and d["name"].startswith("iPhone")]
        if not candidates:
            raise RuntimeError("No installed iPhone simulator runtime")
        device = next((d for d in candidates if "SE" in d["name"]), candidates[0])
        device_id = device["udid"]
        if device["state"] != "Booted":
            run("xcrun", "simctl", "boot", device_id)
        run("xcrun", "simctl", "bootstatus", device_id, "-b")
        run("xcrun", "simctl", "install", device_id, str(app))
        container = Path(run("xcrun", "simctl", "get_app_container", device_id, bundle, "data").strip())
        proof["launch"] = run("xcrun", "simctl", "launch", device_id, bundle).strip()
        time.sleep(8)
        capture_settled(device_id, OUTPUT / "startup.png")
        proof["gameplay_screens"] = []
        # Package B: level 47 (index 46) is the 2-row tray proof — a
        # verified 6-supply level from the deterministic generator, so
        # the tray must render two rows of three.
        for level in [0, 46, 49]:
            run("xcrun", "simctl", "terminate", device_id, bundle)
            launch = run("xcrun", "simctl", "launch", device_id, bundle,
                         "--smoke-level", str(level), "--smoke-fresh").strip()
            time.sleep(5)
            if bundle not in run("xcrun", "simctl", "spawn", device_id, "launchctl", "list"):
                raise RuntimeError("Game exited before gameplay screenshot")
            filename = f"level-{level + 1}.png"
            # Level 50 came back as a blank dark frame once (19,890
            # bytes): the capture fired before the first frame. Retry
            # until non-blank, up to 3 attempts.
            capture_settled(device_id, OUTPUT / filename, attempts=3)
            proof["gameplay_screens"].append({"level": level + 1, "launch": launch,
                                              "screenshot": filename, "process_alive": True})
        # Design-review gate: the mid-pour shot. Level 50 auto-pours its
        # first three target bands and FREEZES the third mid-pour
        # (Dec 10 color lane: the freeze is pre-commit and snapped to
        # the pour midpoint — two bands settled, the third incoming at
        # half height, HUD still reading 2/6), so the still is a
        # deterministic state, not a wall-clock race. 10s covers cold
        # start on the loaded Intel runner + the 0.6s start delay +
        # two pours + the frozen third.
        run("xcrun", "simctl", "terminate", device_id, bundle)
        # Stale-state guard (r5 D5): unlink the previous capture's
        # smoke-state.json so assert_capture_state can never pass on
        # a leftover file if this launch fails to write one.
        stale = container / "Documents/smoke-state.json"
        if stale.exists():
            stale.unlink()
        launch = run("xcrun", "simctl", "launch", device_id, bundle,
                     "--smoke-level", "49", "--smoke-pour", "--smoke-fresh").strip()
        time.sleep(10)
        if bundle not in run("xcrun", "simctl", "spawn", device_id, "launchctl", "list"):
            raise RuntimeError("Game exited before pour screenshot")
        # r4: poll the frozen-pour state before capturing — on a
        # loaded runner the scene had not drawn after the fixed
        # 10s (grey SpriteKit frame, canvas empty, run
        # 48881519050) and the capture raced the state it claims.
        wait_for_smoke_state(
            container, "pour.png", ["--smoke-pour"],
            {"displayedBands": 2, "displayedPours": 2,
             "matchedPrefix": 2, "frozen": True, "won": False},
            timeout=60)
        capture_settled(device_id, OUTPUT / "pour.png")
        # State assertion: 2 settled bands + 3rd incoming frozen
        # pre-commit, 2 chips/pours displayed, 2 matched.
        pour_state = assert_capture_state(
            container, "pour.png", ["--smoke-pour"],
            {"displayedBands": 2, "displayedPours": 2, "matchedPrefix": 2,
             "frozen": True, "won": False})
        proof["gameplay_screens"].append({"level": 50, "launch": launch,
                                          "screenshot": "pour.png", "process_alive": True,
                                          "state": pour_state})
        # Package A retention screens: daily, reward track, shop, endless.
        proof["retention_screens"] = []
        retention = [
            ("daily", ["--smoke-daily"], "daily.png"),
            ("rewards", ["--smoke-rewards"], "rewards.png"),
            ("shop", ["--smoke-shop"], "shop.png"),
            ("endless", ["--smoke-unlock-all", "--smoke-endless"], "endless.png"),
            ("endless-game", ["--smoke-unlock-all", "--smoke-endless-game"], "endless-game.png"),
            # Package B: Artist Stats screen + the challenge HUD (level 15
            # is a challenge level; hearts start full on a fresh sim).
            ("stats", ["--smoke-stats"], "stats.png"),
            ("challenge-15", ["--smoke-level", "14"], "challenge-15.png"),
        ]
        for name, args, filename in retention:
            run("xcrun", "simctl", "terminate", device_id, bundle)
            launch = run("xcrun", "simctl", "launch", device_id, bundle, *args).strip()
            # Cold start on the loaded Intel runner can exceed 5s (the
            # startup shot waits 8s for the same reason); three retention
            # shots came back as a near-uniform dark frame (~28 KB) because
            # the app was still launching. Wait 8s, then capture_settled
            # (r4: these seven shots used raw capture() with a size
            # retry that accepted the final frame unchecked — a
            # permanently blank frame shipped as evidence).
            time.sleep(8)
            if bundle not in run("xcrun", "simctl", "spawn", device_id, "launchctl", "list"):
                raise RuntimeError(f"Game exited before {name} screenshot")
            capture_settled(device_id, OUTPUT / filename, attempts=3)
            proof["retention_screens"].append({"screen": name, "launch": launch,
                                               "screenshot": filename, "process_alive": True})
        # V2 pour visuals: Mix Lab fixtures (blend mid-swirl, 8-source
        # density, inventory), the settled 3/6 Level 50, and the solved
        # Level 50 result. Terminal-state waits are generous (Dec 10
        # color lane evidence integrity): the previous 8s/14s waits
        # raced cold start on the loaded runner and produced captures
        # that did not show the state their verdicts described.
        # Settled/reference-settled wait 10s, the solves 16s (0.6s
        # start delay + six pours + the 2.4s win celebration). The
        # REFERENCE pour freezes pre-commit at the midpoint: 3 bands
        # settled, the 4th incoming — the locked concept's state.
        # result.png suppresses the win modal (--smoke-hide-result)
        # so the completed beaker is unobscured; result-modal.png is
        # the same solve with the modal up.
        proof["v2_screens"] = []
        v2 = [
            ("blend", ["--smoke-blend"], "blend.png", 8),
            # Package C — settled blend: the real swirl runs to completion
            # (Sky ×1 + Lemon ×1 → two settled Lime bands, history
            # "Swirled → Lime ×2 in the beaker", supplies Empty).
            ("blend-settled", ["--smoke-blend-settled"], "blend-settled-green.png", 8),
            ("density", ["--smoke-density"], "density.png", 8),
            ("inventory", ["--smoke-inventory"], "inventory.png", 8),
            ("settled-50", ["--smoke-level", "49", "--smoke-settled", "--smoke-fresh"], "settled.png", 10),
            ("reference-pour", ["--smoke-level", "49", "--smoke-reference", "--smoke-pour", "--smoke-fresh"], "reference-pour.png", 10),
            ("reference-settled", ["--smoke-level", "49", "--smoke-reference", "--smoke-settled", "--smoke-fresh"], "reference-settled.png", 10),
            ("result-50", ["--smoke-level", "49", "--smoke-solve", "--smoke-fresh", "--smoke-hide-result"], "result.png", 16),
            ("result-modal-50", ["--smoke-level", "49", "--smoke-solve", "--smoke-fresh"], "result-modal.png", 16),
        ]
        # Expected semantic state per capture (Dec 11): reference
        # pour = concept state (3 settled + 4th incoming frozen,
        # 3 chips, 3 matched, DEBUG reference target disclosed in
        # the state file); settled = 3/6 matched 3; result pair =
        # won, 6/6, matched 6.
        v2_expected = {
            "settled-50": {"displayedBands": 3, "displayedPours": 3,
                           "matchedPrefix": 3, "won": False},
            "reference-pour": {"target": [4, 0, 3, 4, 5, 2],
                               "displayedBands": 3, "displayedPours": 3,
                               "matchedPrefix": 3, "frozen": True, "won": False},
            "reference-settled": {"target": [4, 0, 3, 4, 5, 2],
                                  "displayedBands": 3, "displayedPours": 3,
                                  "matchedPrefix": 3, "won": False},
            "result-50": {"displayedBands": 6, "matchedPrefix": 6,
                          "won": True, "resultModalVisible": False},
            "result-modal-50": {"displayedBands": 6, "matchedPrefix": 6,
                                "won": True, "resultModalVisible": True},
        }
        for name, args, filename, wait in v2:
            # No recording here: the old gameplay recording (simctl
            # recordVideo around the passive blend-settled launch)
            # truncated at ~4s — simctl only writes frames while the
            # framebuffer changes, so a mostly-static launch yields a
            # ~4s file. The clip now comes from the dedicated recording
            # UI test at the end of the run (record_gameplay_clip),
            # which keeps the screen changing for the whole 15–20s.
            run("xcrun", "simctl", "terminate", device_id, bundle)
            stale = container / "Documents/smoke-state.json"
            if stale.exists():
                stale.unlink()
            launch = run("xcrun", "simctl", "launch", device_id, bundle, *args).strip()
            time.sleep(wait)
            if bundle not in run("xcrun", "simctl", "spawn", device_id, "launchctl", "list"):
                raise RuntimeError(f"Game exited before {name} screenshot")
            # r4: state-asserted captures poll the semantic
            # state instead of trusting the fixed wait —
            # result-modal-50 must not fire until the modal is
            # actually presented, and a loaded runner can lag
            # the settled/reference states the same way.
            if name in v2_expected:
                wait_for_smoke_state(container, filename, args,
                                     v2_expected[name], timeout=60)
            capture_settled(device_id, OUTPUT / filename, attempts=3)
            entry = {"screen": name, "launch": launch,
                     "screenshot": filename, "process_alive": True}
            if name in v2_expected:
                entry["state"] = assert_capture_state(
                    container, filename, args, v2_expected[name])
            proof["v2_screens"].append(entry)
        # Package C: starter-grant pricing in both states (fresh = free
        # grant on the HUD; --smoke-pricing-paid = grant exhausted, coin
        # prices back), weekly race / Codex / achievements screens, and
        # the daily share card. The paid capture runs AFTER the free one
        # — the exhausted grant persists in the simulator's retention
        # file for the rest of this run, and no later capture depends on
        # the grant.
        proof["package_c_screens"] = []
        package_c = [
            ("pricing-free", ["--smoke-level", "0", "--smoke-fresh"], "pricing-free.png", 8),
            ("pricing-paid", ["--smoke-level", "0", "--smoke-fresh", "--smoke-pricing-paid"], "pricing-paid.png", 8),
            ("weekly-race", ["--smoke-weekly-race"], "weekly-race.png", 8),
            ("codex", ["--smoke-codex"], "codex.png", 8),
            ("achievements", ["--smoke-achievements"], "achievements.png", 8),
            ("daily-share", ["--smoke-daily", "--smoke-daily-done"], "daily-share.png", 8),
        ]
        for name, args, filename, wait in package_c:
            run("xcrun", "simctl", "terminate", device_id, bundle)
            launch = run("xcrun", "simctl", "launch", device_id, bundle, *args).strip()
            time.sleep(wait)
            if bundle not in run("xcrun", "simctl", "spawn", device_id, "launchctl", "list"):
                raise RuntimeError(f"Game exited before {name} screenshot")
            capture_settled(device_id, OUTPUT / filename, attempts=3)
            proof["package_c_screens"].append({"screen": name, "launch": launch,
                                               "screenshot": filename, "process_alive": True})
        run("xcrun", "simctl", "terminate", device_id, bundle)
        container = Path(run("xcrun", "simctl", "get_app_container", device_id, bundle, "data").strip())
        result_file = container / "Documents/scene-regression.json"
        # Stale-result guard (r5 D5): a leftover scene-regression.json
        # from an earlier launch must not satisfy the wait below.
        if result_file.exists():
            result_file.unlink()
        run("xcrun", "simctl", "launch", device_id, bundle,
            "--smoke-level", "0", "--scene-regression")
        deadline = time.monotonic() + 180  # color checks regrade 10 pigments; 55s timed out Dec 11
        while not result_file.exists() and time.monotonic() < deadline:
            time.sleep(1)
        result = json.loads(result_file.read_text())
        (OUTPUT / "scene-regression.json").write_text(json.dumps(result, indent=2))
        # The liquid probe is also written on its own file right after the
        # first pour settles, so it survives even if the final report's
        # JSON write fails — copy it best-effort, never fail the run here.
        probe_file = container / "Documents/liquid-probe.json"
        if probe_file.exists():
            (OUTPUT / "liquid-probe.json").write_text(probe_file.read_text())
        # r4: win.png was the last raw capture() evidence site —
        # no blank check at all (r7 D-5). Settled like the rest.
        capture_settled(device_id, OUTPUT / "win.png", attempts=3)
        proof["scene_integration"] = result
        proof.update(status="scene_integration_passed", bundle_id=bundle, simulator=device["name"])
        subprocess.run(["python3", "scripts/prepare-ui-tests.py"], check=True)
        with (OUTPUT / "ui-tests.log").open("w") as log:
            subprocess.run([
                "xcodebuild", "test", "-project", "PourPaint.xcodeproj",
                "-scheme", "PourPaintUITests", "-configuration", "Debug",
                "-destination", f"platform=iOS Simulator,id={device_id}",
                "-derivedDataPath", ".ai/tmp/simulator-build", "-jobs", "2",
                "-parallel-testing-enabled", "NO", "-maximum-concurrent-test-simulator-destinations", "1",
                "-resultBundlePath", str(OUTPUT / "Gameplay.xcresult"),
                "CODE_SIGNING_ALLOWED=NO",
            ], stdout=log, stderr=subprocess.STDOUT, check=True, timeout=1200)
        # Timeout is 1200s, not 600: the cold build-for-test alone takes
        # ~8 min, and the 9 UI tests take ~60-70s each (~10 min), so the
        # suite needs ~18 min. The 600s cap killed a healthy run mid-suite
        # (run 48444681934: first test passed in 69s, second was 52s in
        # when the cap fired). The 45-min workflow timeout still bounds
        # the whole job.
        proof.update(status="native_regressions_passed", ui_journey="passed")
        if result.get("status") != "passed":
            raise RuntimeError(f"Scene integration failed: {result}")
        # Gameplay recording (Package C acceptance, best effort — never
        # fails the run): the dedicated recording UI test, recorded with
        # simctl and rotated to landscape. See record_gameplay_clip.
        proof["gameplay_recording"] = record_gameplay_clip(device_id)
        (OUTPUT / "INSTALL.txt").write_text(
            "Requires a Mac with Xcode and a compatible iOS Simulator. Unzip PourPaint-Simulator.zip.\n"
            "Boot an iPhone simulator, then run: xcrun simctl install booted /absolute/path/PourPaint.app\n"
            "Launch: xcrun simctl launch booted app.pourpaint.game\n"
            "This is NOT an iPhone IPA, TestFlight build, or full gameplay acceptance.\n", encoding="utf-8")
    except Exception as error:
        proof.update(status="failed", error=str(error))
        raise
    finally:
        result_bundle = OUTPUT / "Gameplay.xcresult"
        if result_bundle.exists():
            try:
                with (OUTPUT / "screenshot-export.log").open("w") as log:
                    exported = subprocess.run([
                        "xcrun", "xcresulttool", "export", "attachments", "--path", str(result_bundle),
                        "--output-path", str(OUTPUT / "ui-screens"),
                    ], stdout=log, stderr=subprocess.STDOUT, check=False, timeout=60)
                proof["ui_attachment_exported"] = exported.returncode == 0
            except (OSError, subprocess.TimeoutExpired) as error:
                proof["ui_attachment_export_error"] = str(error)
        (OUTPUT / "evidence.json").write_text(json.dumps(proof, indent=2), encoding="utf-8")
        if device_id:
            subprocess.run(["xcrun", "simctl", "shutdown", device_id], check=False, capture_output=True)


if __name__ == "__main__":
    main()
