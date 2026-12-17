#!/usr/bin/env python3
"""Tests for bin/taperecorder. Run: python3 tests/test_taperecorder.py

Covers trim (byte-exact boundaries, --unique, --clear-dir atomicity) and
record against a fake parec (mixing, peak timestamps, source loss and
take salvage, the length limit, missing parec, bad arguments), and that
audio is owner-only from the first write.
Everything happens in a temp directory; nothing touches the real cache.
"""

import array
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TR = str(ROOT / "bin" / "taperecorder")
PY = sys.executable
D = Path(tempfile.mkdtemp(prefix="taperecorder-test-"))
(D / "fakebin").mkdir()
(D / "emptybin").mkdir()

FAKE = '''#!/usr/bin/env python3
import os, struct, sys, time
args = sys.argv[1:]
dev = next((a.split("=", 1)[1] for a in args if a.startswith("--device=")), "")
name = next((a.split("=", 1)[1] for a in args if a.startswith("--stream-name=")), "")
mic = "SOURCE" in dev
mode = os.environ.get("FAKE_MIC" if mic else "FAKE_SYS", "run")
val = -5000 if mic else 10000
if mode == "dieNow":
    sys.stderr.write("fake: %s unavailable\\n" % name)
    sys.exit(0)
die_after = float(mode.split(":", 1)[1]) if mode.startswith("die:") else None
chunk = struct.pack("<hh", val, val) * 4096
out = sys.stdout.buffer
t0 = time.time()
while True:
    out.write(chunk); out.flush()
    if die_after is not None and time.time() - t0 > die_after:
        sys.stderr.write("fake: %s unavailable\\n" % name)
        sys.exit(0)
    time.sleep(0.02)
'''
fake = D / "fakebin" / "parec"
fake.write_text(FAKE)
fake.chmod(0o755)

fails = []


def check(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + ((" " + str(extra)) if extra else ""))
    if not cond:
        fails.append(name)


def run(args, env=None):
    e = dict(os.environ)
    e.update(env or {})
    return subprocess.run([PY, TR] + args, capture_output=True, text=True, env=e, timeout=30)


def frame_at(path, index):
    with wave.open(str(path)) as w:
        w.setpos(index)
        a = array.array("h")
        a.frombytes(w.readframes(1))
        return list(a), w.getnframes()


# --- trim -----------------------------------------------------------------

src = D / "src.wav"
frames = array.array("h", bytes(48000 * 2 * 4))
for off, v in ((0, 11111), (1, 22222)):
    frames[24000 * 2 + off] = v
    frames[(48000 + 11999) * 2 + off] = v + 1
with wave.open(str(src), "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(48000)
    w.writeframes(frames.tobytes())

r = run(["trim", str(src), str(D / "out.wav"), "0.5", "1.25"])
res = json.loads(r.stdout)
check("trim exit0 + seconds", r.returncode == 0 and res.get("seconds") == 0.75, r.stdout + r.stderr)
with wave.open(str(D / "out.wav")) as w:
    check("trim header", (w.getnframes(), w.getframerate(), w.getnchannels(), w.getsampwidth())
          == (36000, 48000, 2, 2), w.getparams())
first, _ = frame_at(D / "out.wav", 0)
last, _ = frame_at(D / "out.wav", 35999)
check("trim first/last frames byte-exact", first == [11111, 22222] and last == [11112, 22223], (first, last))

r = run(["trim", str(src), str(D / "out.wav"), "0", "0.5", "--unique"])
check("unique -> out-2", json.loads(r.stdout).get("path") == str(D / "out-2.wav"), r.stdout)
r = run(["trim", str(src), str(D / "out.wav"), "0", "0.5", "--unique"])
check("unique -> out-3", json.loads(r.stdout).get("path") == str(D / "out-3.wav"), r.stdout)

clip = D / "clipdir"
clip.mkdir()
(clip / "sample-old.wav").write_bytes(b"old")
(clip / "keep.txt").write_text("keep")
r = run(["trim", str(src), str(clip / "sample-new.wav"), "0", "0.5", "--clear-dir"])
check("clear-dir on success", r.returncode == 0 and not (clip / "sample-old.wav").exists()
      and (clip / "sample-new.wav").exists() and (clip / "keep.txt").exists(), r.stdout)

(clip / "sample-old.wav").write_bytes(b"old")
r = run(["trim", str(D / "nope.wav"), str(clip / "sample-x.wav"), "0", "1", "--clear-dir"])
check("clear-dir atomic on missing src", r.returncode == 1 and (clip / "sample-old.wav").exists(), r.stdout)
r = run(["trim", str(src), str(clip / "sample-x.wav"), "1.0", "1.0", "--clear-dir"])
check("clear-dir atomic on empty selection", r.returncode == 1 and (clip / "sample-old.wav").exists(), r.stdout)

(clip / "custom-old.wav").write_bytes(b"old")
r = run(["trim", str(src), str(clip / "sample-y.wav"), "0", "0.5", "--clear-dir"])
check("clear-dir removes renamed clips too", r.returncode == 0 and not (clip / "custom-old.wav").exists()
      and not (clip / "sample-old.wav").exists() and (clip / "sample-y.wav").exists(), r.stdout)

r = run(["trim", str(src), str(D / "empty.wav"), "1.0", "1.0"])
res = json.loads(r.stdout)
check("empty selection JSON error, no file",
      r.returncode == 1 and res.get("ok") is False and not (D / "empty.wav").exists(), (r.returncode, r.stdout))

r = run(["trim", str(D / "nope.wav"), str(D / "x.wav"), "0", "1"])
check("missing src JSON error", r.returncode == 1 and json.loads(r.stdout).get("ok") is False, r.stdout)


# --- owner-only audio -------------------------------------------------------

def mode(path):
    return os.stat(path).st_mode & 0o777


def parts(folder):
    return [n for n in os.listdir(folder) if n.endswith(".part")]


check("trimmed clip owner-only", mode(D / "out.wav") == 0o600, oct(mode(D / "out.wav")))
check("no staging files left by trim", parts(D) == [] and parts(clip) == [], (parts(D), parts(clip)))
r = run(["trim", str(src), str(D / "new" / "deeper" / "a.wav"), "0", "0.5"])
check("trim makes a new folder owner-only", r.returncode == 0 and mode(D / "new" / "deeper") == 0o700,
      oct(mode(D / "new" / "deeper")))
mine = D / "chosen"
mine.mkdir()
mine.chmod(0o755)
run(["trim", str(src), str(mine / "a.wav"), "0", "0.5"])
check("a folder the user chose keeps its mode", mode(mine) == 0o755, oct(mode(mine)))
xdg = D / "xdg"
cache = xdg / "clumzeez.taperecorder"
(cache / "clip").mkdir(parents=True)
cache.chmod(0o755)
(cache / "clip").chmod(0o755)
r = run(["trim", str(src), str(cache / "clip" / "a.wav"), "0", "0.5", "--clear-dir"],
        env={"XDG_CACHE_HOME": str(xdg)})
check("the plugin's cache is made owner-only", r.returncode == 0 and mode(cache) == 0o700
      and mode(cache / "clip") == 0o700, (oct(mode(cache)), oct(mode(cache / "clip"))))


# --- record against the fake parec ----------------------------------------

def record(name, flags, env_extra=None, stop_pred=None, timeout=10):
    out_path = D / (name.replace(" ", "_") + ".wav")
    env = {"PATH": str(D / "fakebin") + ":/usr/bin:/bin"}
    env.update(env_extra or {})
    e = dict(os.environ)
    e.update(env)
    p = subprocess.Popen([PY, TR, "record", str(out_path)] + flags,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=e)
    lines = []
    t0 = time.time()
    while time.time() - t0 < timeout:
        line = p.stdout.readline()
        if not line:
            break
        lines.append(line.strip())
        if stop_pred and stop_pred(lines):
            p.send_signal(signal.SIGTERM)
            break
    try:
        p.wait(timeout=6)
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
        check(name + ": exits", False, "timeout")
    err = p.stderr.read()
    rest = p.stdout.read()
    if rest:
        lines += [l.strip() for l in rest.splitlines() if l.strip()]
    return p.returncode, lines, err, out_path


def np_(lines):
    return sum(1 for l in lines if l.startswith("p "))


code, lines, err, out_path = record("mic only", ["--mic"], stop_pred=lambda ls: np_(ls) >= 6)
pframes = [int(l.split()[2]) for l in lines if l.startswith("p ")]
check("mic record done exit0", code == 0 and any(l.startswith("done ") for l in lines), (code, lines[-2:]))
check("mic peak frames step by one block", len(pframes) >= 4 and
      all(b - a == 1920 for a, b in zip(pframes, pframes[1:])), pframes)
vals, _ = frame_at(out_path, 0)
check("mic sample -5000", vals == [-5000, -5000], vals)
check("take owner-only", mode(out_path) == 0o600, oct(mode(out_path)))
check("no staging file left by record", parts(D) == [], parts(D))

code, lines, err, out_path = record("both", ["--system", "--mic"], stop_pred=lambda ls: np_(ls) >= 6)
vals, _ = frame_at(out_path, 0)
check("mixed sample 5000", code == 0 and vals == [5000, 5000], (code, vals))

# One source dies mid-take: an `s` line names it, the take carries on.
def after_loss(ls):
    idx = next((i for i, l in enumerate(ls) if l.startswith("s mic")), -1)
    return idx >= 0 and sum(1 for l in ls[idx:] if l.startswith("p ")) >= 6


code, lines, err, out_path = record(
    "mic dies", ["--system", "--mic"], env_extra={"FAKE_MIC": "die:0.35"},
    stop_pred=after_loss)
slines = [l for l in lines if l.startswith("s ")]
check("source-loss line with reason", any(l.startswith("s mic") and "fake:" in l for l in slines), slines)
check("take carries on after source loss", code == 0 and any(l.startswith("done ") for l in lines), (code, lines[-2:]))
if out_path.exists():
    _, nf = frame_at(out_path, 0)
    lastvals, _ = frame_at(out_path, nf - 1)
    check("after loss only system remains", lastvals == [10000, 10000], lastvals)

# The only source dies after delivering audio: the take is salvaged.
code, lines, err, out_path = record("mic only dies", ["--mic"], env_extra={"FAKE_MIC": "die:0.3"})
check("salvaged take exit0 done", code == 0 and any(l.startswith("done ") for l in lines), (code, lines[-2:]))
check("salvaged take announced", any(l.startswith("s mic") for l in lines), lines)
if out_path.exists():
    vals, nf = frame_at(out_path, 0)
    check("salvaged wav readable", nf > 0 and vals == [-5000, -5000], (nf, vals))
else:
    check("salvaged wav exists", False)

# The only source dies immediately: a clean error naming the reason.
code, lines, err, out_path = record("mic dead", ["--mic"], env_extra={"FAKE_MIC": "dieNow"})
check("dead-at-start exit1 with reason",
      code == 1 and any(l.startswith("e Could not record the microphone") and "fake:" in l for l in lines)
      and not out_path.exists(), (code, lines))

r = run(["record", str(D / "noparec.wav"), "--mic"], env={"PATH": str(D / "emptybin")})
check("missing parec -> e line exit1", r.returncode == 1 and r.stdout.startswith("e parec was not found"),
      (r.returncode, r.stdout, r.stderr[:200]))

r = run(["record", str(D / "bad.wav"), "--max-seconds"])
check("bad --max-seconds clean error", r.returncode == 2 and r.stdout.startswith("e ")
      and "Traceback" not in r.stderr, (r.returncode, r.stdout, r.stderr[:200]))

env = {"PATH": str(D / "fakebin") + ":/usr/bin:/bin"}
p = subprocess.run([PY, TR, "record", str(D / "limited.wav"), "--mic", "--max-seconds", "0.2"],
                   capture_output=True, text=True, env=env, timeout=10)
check("limit line + exit0", "limit" in p.stdout and p.returncode == 0, (p.returncode, p.stdout[-120:]))
if (D / "limited.wav").exists():
    _, nf = frame_at(D / "limited.wav", 0)
    check("limited frames <= 9600", nf <= 9600, nf)

# No cap: the take runs on until told to stop (here, until the disk guard
# trips, asked for more free space than any disk has).
p = subprocess.run([PY, TR, "record", str(D / "nodisk.wav"), "--mic", "--max-seconds", "0",
                    "--min-free-mb", "1e12"], capture_output=True, text=True, env=env, timeout=10)
check("disk guard: limit disk + exit0", "limit disk" in p.stdout and "done" in p.stdout and p.returncode == 0,
      (p.returncode, p.stdout[-160:]))
r = run(["record", str(D / "bad2.wav"), "--min-free-mb"])
check("bad --min-free-mb clean error", r.returncode == 2 and r.stdout.startswith("e "), (r.returncode, r.stdout))
p = subprocess.Popen([PY, TR, "record", str(D / "endless.wav"), "--mic", "--max-seconds", "0"],
                     stdout=subprocess.PIPE, text=True, env=env)
time.sleep(1.2)
p.send_signal(signal.SIGTERM)
out, _ = p.communicate(timeout=10)
check("no cap: runs until stopped, no limit line", "limit" not in out and "done" in out and p.returncode == 0,
      (p.returncode, out[-160:]))

(D / "todel.wav").write_text("x")
r = run(["discard", str(D / "todel.wav"), str(D / "absent.wav")])
check("discard removes, absent ok", r.returncode == 0 and not (D / "todel.wav").exists())

# --- reenter (Hyprland before the Lua config) ------------------------------

HYPRCTL = '''#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
with open(os.environ["FAKE_HYPR_LOG"], "a") as f:
    f.write(json.dumps(args) + "\\n")
if args == ["-j", "activewindow"]:
    print(json.dumps({"class": "Ableton Live 12", "xwayland": os.environ.get("FAKE_XW") == "1"}))
elif args == ["-j", "cursorpos"]:
    print(json.dumps({"x": 640.6, "y": 480.2}))
elif args[:1] == ["--batch"]:
    print("ok\\n\\nok")
else:
    sys.exit(1)
'''
hyprbin = D / "hyprbin"
hyprbin.mkdir()
(hyprbin / "hyprctl").write_text(HYPRCTL)
(hyprbin / "hyprctl").chmod(0o755)


def reenter_run(xwayland, args=("2300", "120")):
    log = D / ("hypr-%s.log" % xwayland)
    log.write_text("")
    r = run(["reenter"] + list(args), env={"PATH": str(hyprbin) + ":/usr/bin:/bin",
                                          "FAKE_HYPR_LOG": str(log), "FAKE_XW": xwayland})
    calls = [json.loads(l) for l in log.read_text().splitlines()]
    return r, calls


r, calls = reenter_run("1")
check("reenter over XWayland: card and straight back", r.returncode == 0 and r.stdout.strip() == "moved"
      and calls[-1] == ["--batch", "dispatch movecursor 2300 120 ; dispatch movecursor 641 480"],
      (r.stdout, calls))
r, calls = reenter_run("0")
check("reenter over a Wayland window leaves the pointer", r.stdout.strip() == "skip"
      and not any(c[:1] == ["--batch"] for c in calls), (r.stdout, calls))
r = run(["reenter", "2300", "120"], env={"PATH": str(D / "emptybin")})
check("reenter without hyprctl fails cleanly", r.returncode == 1 and r.stdout.strip() == "failed"
      and "Traceback" not in r.stderr, (r.returncode, r.stdout, r.stderr[:200]))
r = run(["reenter", "x"])
check("reenter bad args", r.returncode == 2 and r.stdout.strip() == "failed", (r.returncode, r.stdout))

print("\nRESULT:", "ALL PASS" if not fails else f"FAILURES: {fails}")
sys.exit(1 if fails else 0)
