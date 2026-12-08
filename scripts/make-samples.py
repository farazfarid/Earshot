#!/usr/bin/env python3
"""Builds before/after listening samples for the mic chain (developer tool, needs numpy).

Speech comes from macOS `say` (synthetic voice, so the test is repeatable and contains no real person);
noise is synthesized. Every scenario is processed with `pulsetool process` using the real C chain.
Writes docs/samples/*.wav and docs/samples/REPORT.md with measured levels.
Usage: scripts/make-samples.py [pulsetool path]
"""
import os, subprocess, sys, tempfile, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "samples")
TOOL = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, ".build", "release", "pulsetool")
FS = 48000
rng = np.random.default_rng(7)
os.makedirs(OUT, exist_ok=True)

def write(path, x):
    x = np.clip(x, -1, 1)
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(3); w.setframerate(FS)
        i = (x * 8388607).astype(np.int32)
        b = np.stack([(i & 0xFF), (i >> 8) & 0xFF, (i >> 16) & 0xFF], axis=1).astype(np.uint8)
        w.writeframes(b.tobytes())

def read(path):
    with wave.open(path, "rb") as w:
        n, sw = w.getnframes(), w.getsampwidth()
        raw = np.frombuffer(w.readframes(n), dtype=np.uint8)
    if sw == 3:
        b = raw.reshape(-1, 3).astype(np.int32)
        i = b[:, 0] | (b[:, 1] << 8) | (b[:, 2] << 16)
        i = np.where(i & 0x800000, i - (1 << 24), i)
        return i / 8388608.0
    return np.frombuffer(raw.tobytes(), dtype=np.int16) / 32768.0

def say(text, voice="Anna", rate=175):
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "s.wav")
        subprocess.run(["say", "-v", voice, "-r", str(rate), "-o", p, f"--data-format=LEI16@{FS}", text], check=True)
        return read(p)

def rms_db(x): return 10 * np.log10(np.mean(x ** 2) + 1e-20)
def set_rms(x, db): return x * 10 ** ((db - rms_db(x)) / 20)

def pink(n):
    # Voss-McCartney-ish via FFT shaping (1/f power)
    X = np.fft.rfft(rng.standard_normal(n))
    f = np.arange(len(X)); f[0] = 1
    return np.fft.irfft(X / np.sqrt(f), n)

def fan(n):
    x = pink(n)
    # broadband "air" + a low blade tone with slight wobble
    t = np.arange(n) / FS
    x += 0.4 * np.sin(2 * np.pi * 118 * t + 0.3 * np.sin(2 * np.pi * 0.7 * t)) * np.std(x)
    return x

def hum(n):
    t = np.arange(n) / FS
    return sum(a * np.sin(2 * np.pi * 50 * k * t) for k, a in [(1, 1.0), (2, 0.5), (3, 0.3), (5, 0.15)])

def keyboard(n):
    x = np.zeros(n)
    pos = 0
    while pos < n - 4000:
        pos += int(rng.uniform(0.08, 0.35) * FS)
        if pos >= n - 4000: break
        L = int(0.012 * FS)
        burst = rng.standard_normal(L) * np.exp(-np.arange(L) / (0.002 * FS))
        burst = np.convolve(burst, [1, -0.6], "same")          # click-like, bright
        x[pos:pos + L] += burst * rng.uniform(0.5, 1.0)
    return x

def babble(n):
    voices = [("Albert", "The match starts in five minutes, did everyone get the invite?"),
              ("Anna", "Ich hole mir noch schnell einen Tee aus der Küche, bin gleich zurück."),
              ("Albert", "No, I think the second option is cheaper if we order today.")]
    x = np.zeros(n)
    for i, (v, t) in enumerate(voices):
        s = say(t, v, 190)
        s = np.tile(s, int(np.ceil(n / len(s)) + 1))
        off = int(i * 0.7 * FS)
        x += s[off:off + n]
    return x

def pad(x, before=1.0, after=1.0):
    return np.concatenate([np.zeros(int(before * FS)), x, np.zeros(int(after * FS))])

sentence = ("Hallo zusammen, könnt ihr mich gut hören? Ich teste gerade das neue Mikrofon am Mac. "
            "Wir treffen uns in fünf Minuten in der Lobby, dann starten wir die nächste Runde.")
sibilant = ("Sechs süße Saxophonisten spielen sieben schnelle Stücke, sogar sonntags sitzen sie stets im Sessel.")

speech = pad(say(sentence))
sib = pad(say(sibilant, rate=165))
# Make the synthetic voice brighter, like a close boom mic with strong sibilance.
spec = np.fft.rfft(sib); f = np.fft.rfftfreq(len(sib), 1 / FS)
spec *= 1 + 2.0 * np.exp(-((f - 7000) / 1800) ** 2)
sib = np.fft.irfft(spec, len(sib))

scenes = {
    "1-ventilator":   (set_rms(speech, -24), set_rms(fan(len(speech)), -44) + set_rms(hum(len(speech)), -52)),
    "2-tastatur":     (set_rms(speech, -24), set_rms(keyboard(len(speech)), -34) + set_rms(pink(len(speech)), -62)),
    "3-leise-sprecher": (set_rms(speech, -40), set_rms(pink(len(speech)), -64)),
    "4-zischlaute":   (set_rms(sib, -22), set_rms(pink(len(sib)), -66)),
    "5-stimmengewirr": (set_rms(speech, -24), set_rms(babble(len(speech)), -40)),
}

def measure(x, masks):
    voice_mask, pause_mask = masks
    pause = x[pause_mask]; voice = x[voice_mask]
    return rms_db(voice), rms_db(pause), 20 * np.log10(np.max(np.abs(x)) + 1e-12)

lines = ["# Mic chain – before/after", "",
         "Synthetic test: German TTS voice (macOS `say`, Anna) + synthesized noise, 48 kHz mono, 24-bit.",
         "Processed by the real C chain (`pulsetool process`), latency-compensated.",
         "Voice = RMS while the clean voice is active, Pause = RMS where the voice is silent (lower = less noise).",
         "Voice − pause is the audible signal-to-noise ratio; higher is better.", "",
         "| Scene | Version | Voice dBFS | Pause dBFS | Voice − pause | Peak dBFS |", "|---|---|---:|---:|---:|---:|"]
for name, (v, n) in scenes.items():
    x = v + n
    env = np.convolve(np.abs(v), np.ones(int(0.03 * FS)) / int(0.03 * FS), "same")
    # 30 ms windows: "voice" = clean voice within 15 dB of its RMS, "pause" = clean voice > 45 dB below
    # (so tails of words are in neither class).
    mask = (env > 10 ** ((rms_db(v) - 15) / 20), env < 10 ** ((rms_db(v) - 45) / 20))
    raw = os.path.join(OUT, f"{name}-vorher.wav")
    write(raw, x)
    rows = [("vorher (roh)", x)]
    for preset in ["calls", "party"]:
        out = os.path.join(OUT, f"{name}-nachher-{preset}.wav")
        subprocess.run([TOOL, "process", raw, out, "--preset", preset], check=True, stdout=subprocess.DEVNULL)
        rows.append((f"nachher ({preset})", read(out)))
    for label, y in rows:
        vo, pa, pk = measure(y[:len(v)], mask)
        lines.append(f"| {name} | {label} | {vo:.1f} | {pa:.1f} | {vo - pa:.1f} dB | {pk:.1f} |")
    print(name, "done")
open(os.path.join(OUT, "REPORT.md"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
