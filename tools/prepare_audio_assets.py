#!/usr/bin/env python3
"""Cut, layer, normalise and encode the provisional combat sounds into assets/audio/.

Usage (from the project folder):
    python3 -I tools/fetch_audio_assets.py scratchpad/raw_assets      # once
    python3 -I tools/prepare_audio_assets.py scratchpad/raw_assets    # rewrites assets/audio/**.wav
    godot --headless --path . --import

Needs ffmpeg and numpy + scipy. The recipe table below is the single source of truth: every
file under assets/audio/ comes from one entry, and game/data/audio/*.tres lists the same files.

Per layer, before mixing: the silence (or hiss) before the onset is cut (LEAD_TRIM_DB below the
layer's own peak), so the strike of a layer lands where the recipe says; a layer may also carry
fades on its cut edges and a spectral noise reduction measured on a noise-only part of its file.

Normalisation: every file is brought to the same loudness (TARGET_LUFS, a K-weighted RMS
over the active part of the sound, like BS.1770 but without the 400 ms window, which a 0.1 s
swish cannot fill), unless the peak would pass PEAK_LIMIT_DB: then the peak wins. Relative
levels between roles (footstep vs impact vs voice) are set in the UnitSoundSet resources,
not in the files.
"""
import os
import subprocess
import sys

import numpy as np
from scipy import signal

SR = 48000
TARGET_LUFS = -20.0
PEAK_LIMIT_DB = -1.0
# Per layer: samples quieter than this (relative to the layer's peak) at the head are cut, keeping a short pre-roll.
LEAD_TRIM_DB = -40.0
LEAD_PREROLL_MS = 4.0
# Spectral noise reduction (breathing): over-subtraction factor and the gain floor (linear).
DENOISE_OVERSUB = 5.0
DENOISE_FLOOR = 0.015
DENOISE_NFFT = 2048
OUT_DIR = "assets/audio"
OUT_RATE = 44100

KI = "kenney_impact_sounds/Audio/"
KR = "kenney_rpg_audio/Audio/"
RPG = "oga_rpg_sound_pack/RPG Sound Pack/"
SW = "oga_swishes/swishes/"
FANT = "oga_fantozzi_footsteps/Fantozzi-footsteps/flac/Fantozzi-"
TOWEL = "oga_wet_towel/wet_towel_on_floor/wet_towel_on_floor-"
VOC = "oga_vocal_strain/slightscream-"
YELL = "oga_male_yelling/yelling sounds/"
DEATH = "oga_death_pain_grunts/death_pain_grunts.wav"
DEAD = "oga_male_dead_voice/enemy_dead/enemy_dead_"
BREATH = "oga_breathing_tired/breathing_tired.wav"
BREAK = "oga_breaking_falling/bfh1_"
CLASH = "oga_sword_clashes/sword_clash."
# Breathing Tired: the three breaths and a hiss-only part of the same file (see build_recipes).
BREATH_CUTS = [(0.12, 0.55), (1.32, 1.70), (2.47, 2.95)]
BREATH_NOISE = (0.6, 1.3)
BREATH_NOISE_CHECK = (1.75, 2.40)  # another hiss-only part, to measure what the reduction leaves


def L(path: str, gain: float = 0.0, offset_ms: float = 0.0, speed: float = 1.0, seg: tuple | None = None,
        fade_ms: tuple = (0.0, 0.0), noise: tuple | None = None) -> dict:
    """One layer of a recipe: a file, a gain (dB), a delay, a playback speed, an optional [start, end] in s,
    fades (in, out; ms) applied to the cut edges, and an optional [start, end] in s of a noise-only part
    of the file: it becomes the profile of a spectral noise reduction run on the whole file before the cut."""
    return {"path": path, "gain": gain, "offset": offset_ms, "speed": speed, "seg": seg, "fade": fade_ms, "noise": noise}


def build_recipes() -> dict[str, list[dict]]:
    r: dict[str, list[dict]] = {}

    # --- Footsteps ---------------------------------------------------------------------------
    for i in range(5):
        r[f"step/grass_{i + 1:02d}"] = [L(f"{KI}footstep_grass_{i:03d}.ogg")]
    for i, name in enumerate(["L1", "R1", "L2", "R2", "L3", "R3"]):
        # SandL3 stops in the middle of a grain train (no decay): cut it before the last grains and fade out.
        seg, fade = ((0.0, 0.22), (0.0, 40.0)) if name == "L3" else (None, (0.0, 0.0))
        r[f"step/earth_{i + 1:02d}"] = [L(f"{FANT}Sand{name}.flac", seg=seg, fade_ms=fade)]
        r[f"step/stone_{i + 1:02d}"] = [L(f"{FANT}Stone{name}.flac")]

    # --- Gear rustle (one per step on armoured units, jumps, landings) -----------------------------
    for i, name in enumerate(["cloth1", "cloth2", "cloth3"]):
        r[f"foley/rustle_cloth_{i + 1:02d}"] = [L(f"{KR}{name}.ogg")]
    for i, name in enumerate(["chainmail1", "chainmail2", "armor-light"]):
        r[f"foley/rustle_mail_{i + 1:02d}"] = [L(f"{RPG}inventory/{name}.wav")]
    for i, name in enumerate(["metal-small1", "metal-small2", "metal-small3"]):
        r[f"foley/rustle_plate_{i + 1:02d}"] = [L(f"{RPG}inventory/{name}.wav")]

    # --- Weapon swings: the swishes are 0.1 s long, so they are slowed down (lower and longer) ----
    for i, (name, speed) in enumerate([("swish-10", 0.6), ("swish-11", 0.6), ("swish-12", 0.55), ("swish-13", 0.55)]):
        r[f"swing/light_{i + 1:02d}"] = [L(f"{SW}{name}.wav", speed=speed)]
    r["swing/light_05"] = [L(f"{RPG}battle/swing3.wav", speed=0.6)]
    for i, (name, speed) in enumerate([("swish-7", 0.38), ("swish-9", 0.38), ("swish-3", 0.4), ("swish-8", 0.36)]):
        r[f"swing/heavy_{i + 1:02d}"] = [L(f"{SW}{name}.wav", speed=speed), L(f"{RPG}battle/swing.wav", gain=-9.0, offset_ms=10.0, speed=0.45)]

    # --- Impacts, by target material and damage type -----------------------------------------------
    for i in range(3):
        n = f"{i + 1:02d}"
        r[f"impact/flesh_slash_{n}"] = [L(f"{KI}impactSoft_medium_{i:03d}.ogg"), L(f"{KR}chop.ogg", gain=-7.0)]
        r[f"impact/flesh_blunt_{n}"] = [L(f"{KI}impactPunch_heavy_{i:03d}.ogg")]
        r[f"impact/flesh_pierce_{n}"] = [L(f"{KI}impactPunch_medium_{i:03d}.ogg"), L(f"{KR}drawKnife3.ogg", gain=-12.0)]
        r[f"impact/cloth_slash_{n}"] = [L(f"{KI}impactSoft_medium_{i + 1:03d}.ogg"), L(f"{RPG}inventory/cloth-heavy.wav", gain=-3.0)]
        r[f"impact/cloth_blunt_{n}"] = [L(f"{KI}impactPunch_medium_{i + 1:03d}.ogg"), L(f"{KI}impactSoft_heavy_{i:03d}.ogg", gain=-3.0)]
        r[f"impact/cloth_pierce_{n}"] = [L(f"{KI}impactSoft_medium_{(i + 3) % 5:03d}.ogg"), L(f"{RPG}inventory/cloth.wav", gain=-6.0)]
        mail_rustle = f"{RPG}inventory/chainmail{1 + i % 2}.wav"
        r[f"impact/mail_slash_{n}"] = [L(f"{KI}impactMetal_light_{i:03d}.ogg"), L(mail_rustle, gain=-4.0)]
        r[f"impact/mail_blunt_{n}"] = [L(f"{KI}impactMetal_medium_{i:03d}.ogg"), L(f"{KI}impactSoft_heavy_{i:03d}.ogg", gain=-8.0)]
        r[f"impact/mail_pierce_{n}"] = [L(f"{KI}impactMetal_light_{i + 2:03d}.ogg", gain=-3.0), L(mail_rustle, gain=-8.0)]
        r[f"impact/plate_slash_{n}"] = [L(f"{KI}impactPlate_light_{i:03d}.ogg"), L(f"{KI}impactMetal_light_{i:03d}.ogg", gain=-8.0)]
        r[f"impact/plate_blunt_{n}"] = [L(f"{KI}impactPlate_heavy_{i:03d}.ogg")]
        r[f"impact/plate_pierce_{n}"] = [L(f"{KI}impactPlate_medium_{i:03d}.ogg"), L(f"{RPG}inventory/metal-small{i + 1}.wav", gain=-6.0)]
        # The killing blow: a deep thud added on top of the normal impact.
        r[f"impact/kill_{n}"] = [L(f"{KI}impactSoft_heavy_{i:03d}.ogg"), L(f"{KI}impactPunch_heavy_004.ogg", gain=-3.0, offset_ms=15.0)]
    for i in range(4):
        n = f"{i + 1:02d}"
        r[f"impact/block_wood_{n}"] = [L(f"{KI}impactWood_heavy_{i:03d}.ogg"), L(f"{KI}impactMetal_light_{i:03d}.ogg", gain=-14.0)]
        r[f"impact/block_metal_{n}"] = [L(f"{CLASH}{[1, 3, 4, 9][i]}.ogg"), L(f"{KI}impactMetal_heavy_{i:03d}.ogg", gain=-10.0)]
    for i in range(2):
        r[f"impact/block_break_{i + 1:02d}"] = [L(f"{KI}impactPlank_medium_{i:03d}.ogg"), L(f"{BREAK}wood_breaking_{i + 1:02d}.ogg", gain=-2.0, offset_ms=20.0)]

    # --- Body: falls and landings ------------------------------------------------------------------
    for i in range(2):
        n = f"{i + 1:02d}"
        r[f"body/fall_flesh_{n}"] = [L(f"{TOWEL}{i + 1:02d}.flac"), L(f"{KI}impactSoft_heavy_{i:03d}.ogg", gain=-4.0)]
        r[f"body/fall_mail_{n}"] = [L(f"{TOWEL}{i + 3:02d}.flac"), L(f"{RPG}inventory/chainmail{i + 1}.wav", gain=-2.0, offset_ms=30.0), L(f"{KI}impactMetal_light_{i:03d}.ogg", gain=-12.0)]
        r[f"body/fall_plate_{n}"] = [L(f"{TOWEL}{i + 5:02d}.flac"), L(f"{KI}impactPlate_heavy_{i:03d}.ogg", gain=-3.0), L(f"{RPG}inventory/metal-small{i + 1}.wav", gain=-8.0, offset_ms=60.0)]
        r[f"body/land_hard_{n}"] = [L(f"oga_jump_landing_{i + 1}/jump_landing_{i + 1}.wav", speed=0.9), L(f"{KI}impactSoft_heavy_{i + 2:03d}.ogg", gain=-2.0)]
    for i in range(3):
        r[f"body/land_{i + 1:02d}"] = [L(f"oga_jump_landing_{i + 1}/jump_landing_{i + 1}.wav")]

    # --- Voice (all male, mono) -----------------------------------------------------------------------
    for i, name in enumerate(["3grunt3", "3grunt4", "3grunt5"]):
        r[f"voice/effort_light_{i + 1:02d}"] = [L(f"{YELL}{name}.wav")]
    for i, name in enumerate(["3grunt1", "3grunt2", "3grunt6"]):
        r[f"voice/effort_heavy_{i + 1:02d}"] = [L(f"{YELL}{name}.wav")]
    for i, num in enumerate([11, 12, 8]):
        r[f"voice/jump_{i + 1:02d}"] = [L(f"{VOC}{num:02d}.flac")]
    pain_cuts = [("v", 4), ("v", 5), ("v", 9), ("d", (8.36, 9.09)), ("d", (31.52, 32.48)), ("d", (38.83, 39.47))]
    for i, (kind, ref) in enumerate(pain_cuts):
        layer = L(f"{VOC}{ref:02d}.flac") if kind == "v" else L(DEATH, seg=ref)
        r[f"voice/pain_{i + 1:02d}"] = [layer]
    death_cuts = [(3.96, 6.08), (10.11, 12.13), (14.46, 16.07), (20.36, 21.85)]
    for i, seg in enumerate(death_cuts):
        r[f"voice/death_{i + 1:02d}"] = [L(DEATH, seg=seg)]
    for i, num in enumerate([32, 33]):
        r[f"voice/death_{len(death_cuts) + i + 1:02d}"] = [L(f"{DEAD}{num:02d}.wav")]
    # The source is very quiet (peak -23 dBFS) and its three breaths sit 8-13 dB above a stationary hiss
    # (0.6-1.3 s is hiss only): noise reduction, then a tight cut with 50 ms fades.
    for i, seg in enumerate(BREATH_CUTS):
        r[f"voice/breath_{i + 1:02d}"] = [L(BREATH, seg=seg, fade_ms=(50.0, 50.0), noise=BREATH_NOISE)]
    return r


# --- Signal helpers -----------------------------------------------------------------------------

def decode(path: str) -> np.ndarray:
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
            capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).astype(np.float64)


def source_path(raw_dir: str, rel: str) -> str:
    return os.path.join(raw_dir, "audio", rel)


_K_SHELF = ([1.53512485958697, -2.69169618940638, 1.19839281085285], [1.0, -1.69065929318241, 0.73248077421585])
_K_HIPASS = ([1.0, -2.0, 1.0], [1.0, -1.99004745483398, 0.99007225036621])


def k_weight(x: np.ndarray) -> np.ndarray:
    return signal.lfilter(*_K_HIPASS, signal.lfilter(*_K_SHELF, x))


def active_lufs(x: np.ndarray) -> float:
    """K-weighted mean square over the active part (smoothed envelope within 25 dB of its maximum)."""
    k = k_weight(x)
    win = int(0.02 * SR)
    env = np.sqrt(np.convolve(k * k, np.ones(win) / win, mode="same")) + 1e-12
    mask = env > env.max() * 10 ** (-25 / 20)
    return 10 * np.log10(np.mean((k * k)[mask]) + 1e-20) - 0.691


def true_peak_db(x: np.ndarray) -> float:
    return 20 * np.log10(np.max(np.abs(signal.resample_poly(x, 4, 1))) + 1e-12)


def reduce_noise(x: np.ndarray, noise: np.ndarray) -> np.ndarray:
    """Spectral subtraction: the mean power spectrum of `noise` (over-subtracted) is removed from every frame."""
    hop = DENOISE_NFFT // 4
    _, _, spectrum = signal.stft(x, SR, nperseg=DENOISE_NFFT, noverlap=DENOISE_NFFT - hop)
    _, _, noise_spectrum = signal.stft(noise, SR, nperseg=DENOISE_NFFT, noverlap=DENOISE_NFFT - hop)
    profile = np.mean(np.abs(noise_spectrum) ** 2, axis=1)
    power = np.abs(spectrum) ** 2
    gain = np.sqrt(np.maximum(1.0 - DENOISE_OVERSUB * profile[:, None] / (power + 1e-20), DENOISE_FLOOR ** 2))
    gain = signal.convolve2d(gain, np.ones((3, 3)) / 9.0, mode="same", boundary="symm")
    _, y = signal.istft(spectrum * gain, SR, nperseg=DENOISE_NFFT, noverlap=DENOISE_NFFT - hop)
    return y[:len(x)]


def trim_lead(x: np.ndarray) -> np.ndarray:
    """Cuts what comes before the onset: the first sample above LEAD_TRIM_DB under the layer's peak."""
    peak = np.max(np.abs(x))
    if peak <= 0.0:
        return x
    onset = int(np.argmax(np.abs(x) > peak * 10 ** (LEAD_TRIM_DB / 20)))
    return x[max(0, onset - int(LEAD_PREROLL_MS * SR / 1000)):]


def render_layer(raw_dir: str, layer: dict) -> np.ndarray:
    x = decode(source_path(raw_dir, layer["path"]))
    if layer["noise"] is not None:
        a, b = layer["noise"]
        x = reduce_noise(x, x[int(a * SR):int(b * SR)])
    if layer["seg"] is not None:
        a, b = layer["seg"]
        x = x[int(a * SR):int(b * SR)].copy()
    fade_in, fade_out = (int(ms * SR / 1000) for ms in layer["fade"])
    if fade_in > 0:
        x[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    if fade_out > 0:
        x[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)
    x = trim_lead(x)
    if layer["speed"] != 1.0:
        x = signal.resample(x, int(len(x) / layer["speed"]))
    return x * 10 ** (layer["gain"] / 20)


def noise_gap_db(raw_dir: str, layer: dict, final: np.ndarray, gain_db: float) -> float:
    """Level of the loudest 50 ms of `final` over the RMS of a hiss-only part of the source put through the
    same chain (noise reduction, gain): how far the background sits under the breath."""
    x = decode(source_path(raw_dir, layer["path"]))
    a, b = layer["noise"]
    hiss = reduce_noise(x, x[int(a * SR):int(b * SR)])
    a, b = BREATH_NOISE_CHECK
    hiss = hiss[int(a * SR):int(b * SR)] * 10 ** ((layer["gain"] + gain_db) / 20)
    win = int(0.05 * SR)
    loudest = max(np.sqrt(np.mean(final[i:i + win] ** 2)) for i in range(0, len(final) - win, win // 2))
    return 20 * np.log10(loudest / (np.sqrt(np.mean(hiss ** 2)) + 1e-12))


def mix(raw_dir: str, layers: list[dict]) -> np.ndarray:
    parts = [(render_layer(raw_dir, layer), int(layer["offset"] * SR / 1000)) for layer in layers]
    out = np.zeros(max(len(p) + o for p, o in parts))
    for part, offset in parts:
        out[offset:offset + len(part)] += part
    return out


def trim_and_clean(x: np.ndarray) -> np.ndarray:
    x = signal.sosfilt(signal.butter(2, 70, "highpass", fs=SR, output="sos"), x)
    peak = np.max(np.abs(x)) + 1e-12
    loud = np.where(np.abs(x) > peak * 10 ** (-48 / 20))[0]
    start = max(0, loud[0] - int(0.004 * SR))
    end = min(len(x), loud[-1] + int(0.03 * SR))
    x = x[start:end].copy()
    fade_in = min(int(0.003 * SR), len(x) // 4)
    fade_out = min(int(0.02 * SR), len(x) // 4)
    x[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    x[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)
    return x


def encode_wav(x: np.ndarray, dest: str) -> None:
    """16-bit mono WAV at OUT_RATE. Not Ogg: starting an Ogg Vorbis playback costs ~300 us of CPU
    in Godot (decoder set-up), a WAV costs under 1 us, and 150 soldiers start many sounds per tick."""
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    pcm = (np.clip(x, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-",
            "-ar", str(OUT_RATE), "-c:a", "pcm_s16le", dest], input=pcm, check=True)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    raw_dir = os.path.abspath(sys.argv[1])
    recipes = build_recipes()
    wanted = set()
    print(f"{'file':32s} {'dur s':>6s} {'LUFS':>7s} {'peak dB':>8s}")
    for name, layers in recipes.items():
        x = trim_and_clean(mix(raw_dir, layers))
        loudness = active_lufs(x)
        gain_db = TARGET_LUFS - loudness
        peak = true_peak_db(x) + gain_db
        limited = peak > PEAK_LIMIT_DB
        if limited:
            gain_db -= peak - PEAK_LIMIT_DB
        x = x * 10 ** (gain_db / 20)
        dest = os.path.join(OUT_DIR, name + ".wav")
        encode_wav(x, dest)
        wanted.add(os.path.normpath(dest))
        note = "  (peak-limited)" if limited else ""
        if layers[0]["noise"] is not None:
            note += f"  (breath {noise_gap_db(raw_dir, layers[0], x, gain_db):.1f} dB over the residual hiss)"
        print(f"{name:32s} {len(x) / SR:6.2f} {loudness + gain_db:7.1f} {true_peak_db(x):8.1f}{note}")
    # Remove files that no recipe produces any more (the .import files are cleaned by Godot).
    for folder, _, files in os.walk(OUT_DIR):
        for file in files:
            path = os.path.normpath(os.path.join(folder, file))
            if file.endswith((".ogg", ".wav")) and path not in wanted:
                os.remove(path)
                print("removed", path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
