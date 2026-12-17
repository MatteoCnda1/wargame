#!/usr/bin/env python3
"""Cut, loop, filter, normalise and encode the ambience of the maps into assets/ambience/ (docs/ASSET_PIPELINE.md 6.2).

Usage (from the project folder):
    python3 -I tools/fetch_audio_assets.py scratchpad/raw_assets       # once (the ambience sources are in SOURCES)
    python3 -I tools/prepare_ambience_audio.py scratchpad/raw_assets   # rewrites assets/ambience/**
    godot --headless --path . --import
Options: --beds-only rewrites the six beds and nothing else.

Needs ffmpeg (libvorbis) and numpy + scipy. Two kinds of output:
  * beds and followers (OGG, looping): wind (body, gust, hiss), the leaves of a canopy, the river (calm and rapids).
    Each is a stretch of a long recording, filtered, and made loopable with an equal-power crossfade of its tail into its head.
  * bird calls (WAV, mono): one clip per call, found in long recordings by their energy in the bird band (no hand-picking:
    the thresholds below decide), cleaned by spectral subtraction of the quiet stretch before the call, then sorted into
    low / mid / high songbirds by their spectral centroid. Crow caws are the alarm calls of the take-off. The wing clatter
    of the take-off is synthesised here (noise bursts, fixed seeds): it has no third-party licence.
Every clip is brought to -20 LUFS (the project's reference, as prepare_audio_assets.py), unless the true peak would pass
-1 dBFS: the levels between roles are in game/data/audio/ambience_sounds.tres and ambience_battle_01.tres, not in the files.
None of this was auditioned by the script: it prints numbers (duration, loudness, spectral centroid) for a check, and the
developer's ear has the last word (REVUE_HUMAINE.md of the lot).
"""
import os
import subprocess
import sys

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prepare_audio_assets as base  # noqa: E402  (the loudness and noise-reduction helpers of the combat sounds)

SR = base.SR  # 48000: the helpers' filters are designed for it
OUT_RATE = 44100
OUT_DIR = "assets/ambience"
TARGET_LUFS = -20.0
PEAK_LIMIT_DB = -1.0

PARK_WIND = "oga_park_wind/park_ambience_wind.wav"
PARK_RIVER = "oga_park_river/park_ambience_river.wav"
PARK_BIRDS = "oga_park_birds/park_ambience_birds.wav"
STORM = "oga_storm_arwen/storm_arwen_2022.flac"
WIND_SYNTH = "oga_wind_synth/wind1.wav"
AMBIENT_BIRDS = "oga_ambient_birds/birds-isaiah658_0.ogg"
CROWS = "oga_crows/Crows.ogg"
CROW_CAW = "oga_crow_caw/crow_caw.wav"
BIRDS_CRICKETS = "oga_birds_crickets/birdsCrickets/"

# name -> recipe. seg: seconds of the source; band: (high-pass Hz, low-pass Hz) applied before the loop; speed < 1 slows
# the recording down (a deeper, calmer flow); stereo keeps two channels (beds that fill the head).
BEDS: dict[str, dict] = {
    "wind/body": {"src": PARK_WIND, "seg": (40, 104), "hp": 35, "lp": 2500, "stereo": True,
                  "note": "steady wind in an open field (low rumble)"},
    "wind/gust": {"src": STORM, "seg": (30, 94), "hp": 110, "lp": 4500, "stereo": True,
                  "note": "strong wind, mid band: the swell of a gust"},
    "wind/hiss": {"src": WIND_SYNTH, "seg": (0, 60), "hp": 1800, "lp": 9000, "stereo": False,
                  "note": "synthesised wind, only its high band: grass and small leaves"},
    "forest/canopy": {"src": STORM, "seg": (100, 160), "hp": 600, "lp": 6500, "stereo": False,
                      "note": "wind in the trees, mid and high band"},
    "river/calm": {"src": PARK_RIVER, "seg": (2, 62), "hp": 60, "lp": 1500, "speed": 0.85, "stereo": False,
                   "note": "deep calm flow: the stream slowed and low-passed"},
    "river/rapids": {"src": PARK_RIVER, "seg": (242, 302), "hp": 250, "lp": 9000, "stereo": False,
                     "note": "white water over a step"},
}
LOOP_CROSSFADE = 3.0

# Detection of the bird calls.
BAND = (2000, 9000)
CROW_BAND = (400, 3500)
# The crow recording is a loud close-up: its calls stand less above its own floor.
CROW_MIN_SNR_DB = 8.0
MIN_SNR_DB = 13.0
MERGE_GAP = 0.22
MIN_DUR, MAX_DUR = 0.22, 2.6
PICK_SEPARATION = 2.5
PRE, POST = 0.10, 0.18
WING_SEEDS = (11, 23, 37, 41)


def decode(rel: str, raw_dir: str, channels: int = 1, seg: tuple | None = None) -> np.ndarray:
    path = os.path.join(raw_dir, "audio", rel)
    cmd = ["ffmpeg", "-v", "error", "-i", path]
    if seg is not None:
        cmd += ["-ss", str(seg[0]), "-t", str(seg[1] - seg[0])]
    cmd += ["-ac", str(channels), "-ar", str(SR), "-f", "f32le", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    return x.reshape(-1, channels) if channels > 1 else x


def band_filter(x: np.ndarray, low: float | None, high: float | None, order: int = 4) -> np.ndarray:
    if low and high:
        sos = signal.butter(order, [low, high], "bandpass", fs=SR, output="sos")
    elif low:
        sos = signal.butter(order, low, "highpass", fs=SR, output="sos")
    else:
        sos = signal.butter(order, high, "lowpass", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def make_loop(x: np.ndarray, crossfade: float) -> np.ndarray:
    """A seamless loop: the tail fades into the head (equal power, for noise-like material) and is dropped from the end."""
    n = int(crossfade * SR)
    t = np.linspace(0.0, np.pi / 2.0, n)
    if x.ndim == 2:
        fade_out, fade_in = np.cos(t)[:, None], np.sin(t)[:, None]
    else:
        fade_out, fade_in = np.cos(t), np.sin(t)
    mixed = x[-n:] * fade_out + x[:n] * fade_in
    return np.concatenate([mixed, x[n:-n]])


def balance_channels(x: np.ndarray) -> np.ndarray:
    """A stereo bed with both channels at the same loudness (the louder one of a recording tilts the wind to one ear)."""
    if x.ndim != 2:
        return x
    rms = np.sqrt((x ** 2).mean(axis=0))
    return x * (np.sqrt(rms[0] * rms[1]) / rms)[None, :]


def loudness_gain_db(x: np.ndarray) -> float:
    """Gain (dB) that brings x to the target loudness (measured on the mono mix) without any channel passing the peak limit:
    the peak is read channel by channel, not on the mix, which hides the peak of one channel."""
    mono = x.mean(axis=1) if x.ndim == 2 else x
    gain = TARGET_LUFS - base.active_lufs(mono)
    channels = [x[:, c] for c in range(x.shape[1])] if x.ndim == 2 else [x]
    peak = max(base.true_peak_db(c) for c in channels) + gain
    if peak > PEAK_LIMIT_DB:
        gain -= peak - PEAK_LIMIT_DB
    return gain


def decoded_peak_db(path: str) -> float:
    """Highest sample (dBFS) of the file as the game reads it, over all its channels (an encoder can overshoot the input)."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return float(20 * np.log10(max(np.abs(np.frombuffer(raw, dtype=np.float32)).max(), 1e-9)))


def encode_ogg(x: np.ndarray, dest: str) -> None:
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    channels = x.shape[1] if x.ndim == 2 else 1
    pcm = np.clip(x, -1.0, 1.0).astype("<f4").tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(channels), "-i", "-",
                    "-ar", str(OUT_RATE), "-c:a", "libvorbis", "-q:a", "5", dest], input=pcm, check=True)


def encode_wav(x: np.ndarray, dest: str) -> None:
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-",
                    "-ar", str(OUT_RATE), "-c:a", "pcm_s16le", dest], input=pcm, check=True)


def centroid(x: np.ndarray) -> float:
    f, p = signal.welch(x, SR, nperseg=2048)
    keep = (f >= 800) & (f <= 12000)
    return float((f[keep] * p[keep]).sum() / (p[keep].sum() + 1e-20))


def build_beds(raw_dir: str, wanted: set) -> None:
    print(f"{'bed':20s} {'dur s':>6s} {'ch':>3s} {'LUFS':>7s} {'peak dB':>8s}  note")
    for name, recipe in BEDS.items():
        channels = 2 if recipe["stereo"] else 1
        x = decode(recipe["src"], raw_dir, channels, recipe["seg"])
        if recipe.get("speed", 1.0) != 1.0:
            x = signal.resample(x, int(len(x) / recipe["speed"]), axis=0)
        x = band_filter(x, recipe["hp"], None, 2)
        x = band_filter(x, None, recipe["lp"], 4)
        x = balance_channels(make_loop(x, LOOP_CROSSFADE))
        gain = loudness_gain_db(x)
        dest = os.path.join(OUT_DIR, name + ".ogg")
        # The Vorbis encoder can overshoot its input by a fraction of a dB: lower the gain until the decoded file stays under the limit.
        for _ in range(4):
            y = x * 10 ** (gain / 20)
            encode_ogg(y, dest)
            overshoot = decoded_peak_db(dest) - PEAK_LIMIT_DB
            if overshoot <= 0.0:
                break
            gain -= overshoot + 0.05
        x = y
        wanted.add(os.path.normpath(dest))
        mono = x.mean(axis=1) if x.ndim == 2 else x
        rms = np.sqrt((x ** 2).mean(axis=0)) if x.ndim == 2 else np.array([1.0, 1.0])
        print(f"{name:20s} {len(x) / SR:6.1f} {channels:3d} {base.active_lufs(mono):7.1f} {decoded_peak_db(dest):8.1f}  "
              f"L/R {20 * np.log10(rms[0] / rms[1]):+.2f} dB  {recipe['note']}")


# --- Bird calls ---------------------------------------------------------------------------------

def detect_calls(x: np.ndarray, band: tuple, min_snr: float = MIN_SNR_DB) -> list[dict]:
    """Calls found by their energy in `band` over a rolling noise floor. Returns the candidates with their measures."""
    filtered = band_filter(x, band[0], band[1], 4)
    env = np.abs(signal.hilbert(filtered))
    hop = int(0.01 * SR)
    frames = len(env) // hop
    env = env[:frames * hop].reshape(frames, hop).mean(axis=1)
    db = 20 * np.log10(env + 1e-9)
    from scipy.ndimage import percentile_filter, uniform_filter1d
    floor = percentile_filter(uniform_filter1d(db, 5), 20, size=401, mode="nearest")
    snr = db - floor
    active = snr > min_snr
    runs = []
    start = None
    for i, a in enumerate(active):
        if a and start is None:
            start = i
        elif not a and start is not None:
            runs.append([start, i])
            start = None
    if start is not None:
        runs.append([start, frames])
    merged: list[list[int]] = []
    for a, b in runs:
        if merged and (a - merged[-1][1]) * 0.01 < MERGE_GAP:
            merged[-1][1] = b
        else:
            merged.append([a, b])
    out = []
    for k, (a, b) in enumerate(merged):
        dur = (b - a) * 0.01
        if dur < MIN_DUR or dur > MAX_DUR:
            continue
        gap_before = (a - merged[k - 1][1]) * 0.01 if k > 0 else 9.0
        gap_after = (merged[k + 1][0] - b) * 0.01 if k + 1 < len(merged) else 9.0
        out.append({"a": a * 0.01, "b": b * 0.01, "dur": dur, "snr": float(snr[a:b].max()),
                    "isolation": min(gap_before, gap_after), "floor": float(floor[a:b].mean())})
    return out


def clip_call(x: np.ndarray, call: dict) -> np.ndarray:
    """The call with a little silence around it, cleaned: the quiet stretch before it gives the noise profile."""
    a = max(int((call["a"] - PRE) * SR), 0)
    b = min(int((call["b"] + POST) * SR), len(x))
    clip = x[a:b].copy()
    noise_end = int((call["a"] - 0.05) * SR)
    noise_start = noise_end - int(0.45 * SR)
    if noise_start >= 0 and noise_end - noise_start > int(0.3 * SR):
        clip = base.reduce_noise(x, x[noise_start:noise_end])[a:b].copy()
    clip = band_filter(clip, 900, None, 2)
    n_in, n_out = int(0.008 * SR), int(0.06 * SR)
    clip[:n_in] *= np.linspace(0.0, 1.0, n_in)
    clip[-n_out:] *= np.linspace(1.0, 0.0, n_out)
    return clip


def pick_calls(calls: list[dict], count: int, separation: float = PICK_SEPARATION) -> list[dict]:
    """The clearest calls (signal over noise, and alone), at least PICK_SEPARATION s apart."""
    ranked = sorted(calls, key=lambda c: c["snr"] + min(c["isolation"], 1.5) * 6.0, reverse=True)
    chosen: list[dict] = []
    for call in ranked:
        if all(abs(call["a"] - other["a"]) >= separation for other in chosen):
            chosen.append(call)
        if len(chosen) >= count:
            break
    return sorted(chosen, key=lambda c: c["a"])


def build_birds(raw_dir: str, wanted: set) -> None:
    clips: list[tuple[str, np.ndarray, float]] = []  # (origin, clip, centroid)
    for origin, rel, count in (("park", PARK_BIRDS, 10), ("ambient", AMBIENT_BIRDS, 8)):
        x = decode(rel, raw_dir, 1)
        found = detect_calls(x, BAND)
        for call in pick_calls(found, count):
            clip = clip_call(x, call)
            clips.append((f"{origin}@{call['a']:.1f}s snr {call['snr']:.0f} dB", clip, centroid(clip)))
    for name in ("bird.wav", "bird2.wav"):
        x = decode(BIRDS_CRICKETS + name, raw_dir, 1)
        x = band_filter(x, 900, None, 2)
        n_in, n_out = int(0.006 * SR), int(0.05 * SR)
        x = np.concatenate([x, np.zeros(int(0.1 * SR))])
        x[:n_in] *= np.linspace(0.0, 1.0, n_in)
        x[-n_out:] *= np.linspace(1.0, 0.0, n_out)
        clips.append((name, x, centroid(x)))
    clips.sort(key=lambda c: c[2])
    third = max(len(clips) // 3, 1)
    groups = {"songbird_low": clips[:third], "songbird_mid": clips[third:2 * third], "songbird_high": clips[2 * third:]}
    print(f"\n{'bird clip':26s} {'origin':28s} {'dur s':>6s} {'LUFS':>7s} {'peak dB':>8s} {'centroid Hz':>11s}")
    for group, members in groups.items():
        for k, (origin, clip, cen) in enumerate(members):
            gain = loudness_gain_db(clip)
            clip = clip * 10 ** (gain / 20)
            name = f"birds/{group}_{k:02d}.wav"
            dest = os.path.join(OUT_DIR, name)
            encode_wav(clip, dest)
            wanted.add(os.path.normpath(dest))
            print(f"{name:26s} {origin:28s} {len(clip) / SR:6.2f} {base.active_lufs(clip) + 0:7.1f} {base.true_peak_db(clip):8.1f} {cen:11.0f}")
    # Alarm calls: the crows.
    crow_clips: list[tuple[str, np.ndarray]] = []
    x = decode(CROWS, raw_dir, 1)
    for call in pick_calls(detect_calls(x, CROW_BAND, CROW_MIN_SNR_DB), 4, 0.9):
        crow_clips.append((f"crows@{call['a']:.1f}s", clip_call_crow(x, call)))
    x = decode(CROW_CAW, raw_dir, 1)
    crow_clips.append(("crow_caw", clip_call_crow(x, {"a": 0.05, "b": len(x) / SR - 0.05})))
    for k, (origin, clip) in enumerate(crow_clips):
        gain = loudness_gain_db(clip)
        clip = clip * 10 ** (gain / 20)
        name = f"birds/crow_{k:02d}.wav"
        dest = os.path.join(OUT_DIR, name)
        encode_wav(clip, dest)
        wanted.add(os.path.normpath(dest))
        print(f"{name:26s} {origin:28s} {len(clip) / SR:6.2f} {base.active_lufs(clip):7.1f} {base.true_peak_db(clip):8.1f}")


def clip_call_crow(x: np.ndarray, call: dict) -> np.ndarray:
    a = max(int((call["a"] - 0.05) * SR), 0)
    b = min(int((call["b"] + 0.15) * SR), len(x))
    clip = band_filter(x[a:b].copy(), 250, None, 2)
    n_in, n_out = int(0.006 * SR), int(0.08 * SR)
    clip[:n_in] *= np.linspace(0.0, 1.0, n_in)
    clip[-n_out:] *= np.linspace(1.0, 0.0, n_out)
    return clip


# --- The take-off -------------------------------------------------------------------------------

def wing_clatter(seed: int) -> np.ndarray:
    """A bird (or two) taking off: a train of wing beats, fast at first then slower, each a short burst of filtered noise
    with a softer feather tick. Synthesised, no recording."""
    rng = np.random.default_rng(seed)
    duration = 1.25
    out = np.zeros(int(duration * SR))
    for bird in range(1 + int(rng.integers(0, 2))):
        t = rng.uniform(0.0, 0.12)
        rate = rng.uniform(11.0, 15.0)
        level = rng.uniform(0.7, 1.0)
        while t < duration - 0.1:
            n = int(rng.uniform(0.028, 0.045) * SR)
            noise = rng.standard_normal(n)
            beat = band_filter(noise, 450, 2600, 2) + 0.35 * band_filter(rng.standard_normal(n), 2800, 7000, 2)
            env = np.minimum(np.arange(n) / (0.004 * SR), 1.0) * np.exp(-np.arange(n) / (0.012 * SR))
            start = int(t * SR)
            out[start:start + n] += beat * env * level * rng.uniform(0.75, 1.1)
            t += 1.0 / rate
            rate *= 0.965
            level *= 0.985
    out *= np.hanning(len(out)) ** 0.35
    return out


def build_wings(wanted: set) -> None:
    print(f"\n{'wing clatter':26s} {'dur s':>6s} {'LUFS':>7s} {'peak dB':>8s}")
    for k, seed in enumerate(WING_SEEDS):
        clip = band_filter(wing_clatter(seed), 300, None, 2)
        clip = clip * 10 ** (loudness_gain_db(clip) / 20)
        name = f"flight/wing_clatter_{k:02d}.wav"
        dest = os.path.join(OUT_DIR, name)
        encode_wav(clip, dest)
        wanted.add(os.path.normpath(dest))
        print(f"{name:26s} {len(clip) / SR:6.2f} {base.active_lufs(clip):7.1f} {base.true_peak_db(clip):8.1f}")


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        print(__doc__)
        return 2
    raw_dir = os.path.abspath(args[0])
    wanted: set = set()
    build_beds(raw_dir, wanted)
    if "--beds-only" in sys.argv:
        return 0
    build_birds(raw_dir, wanted)
    build_wings(wanted)
    for folder, _, files in os.walk(OUT_DIR):
        for file in files:
            path = os.path.normpath(os.path.join(folder, file))
            if file.endswith((".ogg", ".wav")) and path not in wanted:
                os.remove(path)
                print("removed", path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
