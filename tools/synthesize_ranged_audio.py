#!/usr/bin/env python3
"""Synthesises the provisional sounds of the bow and the crossbow and writes game/data/audio/ranged_sounds.tres.

Usage (from the project folder):  python3 -I tools/synthesize_ranged_audio.py
Then: godot --headless --path . --import

No sample comes from outside: every sound is computed here from noise and sine waves (fixed seeds, so a rebuild gives the
same files), which is why they carry no third-party licence (assets/LICENSES.md). They stand in until recorded sounds are
chosen. Mono, 16 bits, 44.1 kHz, loudness near the other sounds of the project (about -20 LUFS).
"""
import wave
import numpy as np
from scipy import signal

RATE = 44100
OUT = "assets/audio/ranged"
TRES = "game/data/audio/ranged_sounds.tres"
IMPACT, VOICE, FOOTSTEP, FOLEY = 0, 1, 2, 3


def t_axis(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def env_exp(t, decay):
    return np.exp(-t / decay)


def bandpass(x, low, high, order=2):
    sos = signal.butter(order, [low, high], btype="band", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def lowpass(x, cutoff, order=2):
    sos = signal.butter(order, cutoff, btype="low", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def highpass(x, cutoff, order=2):
    sos = signal.butter(order, cutoff, btype="high", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def fade(x, ms=4.0):
    n = int(ms * RATE / 1000.0)
    if n > 0 and len(x) > 2 * n:
        ramp = np.linspace(0.0, 1.0, n)
        x[:n] *= ramp
        x[-n:] *= ramp[::-1]
    return x


def normalise(x, rms_target=0.09, peak_limit=0.92):
    active = np.abs(x) > 0.05 * np.max(np.abs(x))
    rms = np.sqrt(np.mean(x[active] ** 2)) if np.any(active) else 1.0
    x = x * (rms_target / max(rms, 1e-9))
    peak = np.max(np.abs(x))
    if peak > peak_limit:
        x = x * (peak_limit / peak)
    return x


def write(path, x):
    x = fade(np.asarray(x, dtype=np.float64))
    data = (np.clip(normalise(x), -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


def creak(seed, seconds=1.7):
    """Wood and sinew under load: slow stick-slip squeaks rising in pitch with the draw."""
    rng = np.random.default_rng(seed)
    t = t_axis(seconds)
    noise = bandpass(rng.standard_normal(len(t)), 180, 900)
    squeak = np.zeros_like(t)
    base = rng.uniform(260, 420)
    for burst in range(int(seconds * 7)):
        centre = rng.uniform(0.05, seconds - 0.1)
        length = rng.uniform(0.05, 0.16)
        f0 = base * (1.0 + 0.9 * centre / seconds) * rng.uniform(0.8, 1.25)
        mask = (t > centre) & (t < centre + length)
        tt = t[mask] - centre
        sweep = f0 * (1.0 + rng.uniform(-0.1, 0.25) * tt / length)
        phase = 2 * np.pi * np.cumsum(sweep) / RATE
        squeak[mask] += 0.35 * np.sin(phase) * np.sin(np.pi * tt / length) ** 2
    slow = 0.5 + 0.5 * np.sin(2 * np.pi * rng.uniform(1.5, 3.0) * t + rng.uniform(0, 6))
    return 0.55 * noise * slow * (0.4 + 0.6 * t / seconds) + squeak


def snap(seed):
    """The string leaves the fingers: a sharp slap, the limbs' thump and the string's twang dying away."""
    rng = np.random.default_rng(seed)
    t = t_axis(0.5)
    slap = highpass(rng.standard_normal(len(t)), 1500) * env_exp(t, 0.006)
    thump = np.sin(2 * np.pi * rng.uniform(95, 130) * t) * env_exp(t, 0.045)
    f = rng.uniform(240, 330)
    twang = np.sin(2 * np.pi * f * t * (1.0 + 0.02 * np.exp(-t / 0.05))) * env_exp(t, 0.16)
    twang += 0.4 * np.sin(2 * np.pi * 2.01 * f * t) * env_exp(t, 0.09)
    return 1.0 * slap + 0.9 * thump + 0.55 * twang


def whistle(seed):
    """An arrow in the air: narrow band noise, loudest in the middle, dropping a little in pitch."""
    rng = np.random.default_rng(seed)
    seconds = 1.1
    t = t_axis(seconds)
    noise = rng.standard_normal(len(t))
    out = np.zeros_like(t)
    centre = np.linspace(rng.uniform(3400, 3900), rng.uniform(2300, 2700), len(t))
    # a slowly moving band, made of overlapping fixed bands
    for lo in range(0, 6):
        c = 2300 + lo * 340
        band = bandpass(noise, c * 0.93, c * 1.07)
        weight = np.exp(-((centre - c) / 420.0) ** 2)
        out += band * weight
    shape = np.sin(np.pi * t / seconds) ** 1.5
    return out * shape


def thud(seed, low, decay, noise_cut, noise_level, seconds=0.35):
    rng = np.random.default_rng(seed)
    t = t_axis(seconds)
    body = np.sin(2 * np.pi * low * t * (1.0 + 0.3 * np.exp(-t / 0.02))) * env_exp(t, decay)
    grit = lowpass(rng.standard_normal(len(t)), noise_cut) * env_exp(t, decay * 0.5)
    return body + noise_level * grit


def knock(seed):
    """Wood: a short knock with two hollow resonances."""
    rng = np.random.default_rng(seed)
    t = t_axis(0.4)
    f = rng.uniform(190, 260)
    x = np.sin(2 * np.pi * f * t) * env_exp(t, 0.05) + 0.6 * np.sin(2 * np.pi * 1.74 * f * t) * env_exp(t, 0.035)
    x += 0.4 * lowpass(rng.standard_normal(len(t)), 3500) * env_exp(t, 0.008)
    return x


def ring(seed):
    """Metal: a dull strike with ringing partials."""
    rng = np.random.default_rng(seed)
    t = t_axis(0.7)
    x = 0.5 * highpass(rng.standard_normal(len(t)), 2000) * env_exp(t, 0.004)
    f = rng.uniform(900, 1300)
    for ratio, level, decay in [(1.0, 1.0, 0.18), (2.32, 0.7, 0.12), (3.9, 0.45, 0.08), (5.4, 0.3, 0.05)]:
        x += level * np.sin(2 * np.pi * f * ratio * t + rng.uniform(0, 6)) * env_exp(t, decay)
    return x


def crossbow_shot(seed):
    rng = np.random.default_rng(seed)
    t = t_axis(0.55)
    click = highpass(rng.standard_normal(len(t)), 2500) * env_exp(t, 0.003)
    slap = bandpass(rng.standard_normal(len(t)), 500, 4000) * env_exp(t, 0.02)
    thump = np.sin(2 * np.pi * rng.uniform(70, 95) * t) * env_exp(t, 0.07)
    f = rng.uniform(150, 190)
    twang = np.sin(2 * np.pi * f * t * (1.0 + 0.04 * np.exp(-t / 0.08))) * env_exp(t, 0.2)
    return 0.8 * click + 0.7 * slap + 1.0 * thump + 0.7 * twang


def crossbow_reload(seed, seconds=4.0):
    """A windlass: a ratchet clicking while a handle creaks round, the pawl slowing as the string comes back."""
    rng = np.random.default_rng(seed)
    t = t_axis(seconds)
    out = np.zeros_like(t)
    clicks = 0
    position = 0.12
    while position < seconds - 0.2:
        period = 0.2 - 0.07 * (position / seconds)
        n = int(position * RATE)
        length = int(0.03 * RATE)
        tt = np.arange(length) / RATE
        tick = (highpass(rng.standard_normal(length), 1800) * env_exp(tt, 0.004) * rng.uniform(0.6, 1.0)
                + 0.5 * np.sin(2 * np.pi * rng.uniform(900, 1300) * tt) * env_exp(tt, 0.006))
        out[n:n + length] += tick[: len(out) - n]
        position += period * rng.uniform(0.92, 1.08)
        clicks += 1
    out += 0.12 * creak(seed + 100, seconds)[: len(out)] * (0.3 + 0.7 * t / seconds)
    return out


def final_click(seed):
    rng = np.random.default_rng(seed)
    t = t_axis(0.22)
    x = highpass(rng.standard_normal(len(t)), 1500) * env_exp(t, 0.005)
    x += 0.7 * np.sin(2 * np.pi * rng.uniform(1500, 1900) * t) * env_exp(t, 0.012)
    x += 0.6 * np.sin(2 * np.pi * 140 * t) * env_exp(t, 0.03)
    return x


# role: (field, files, category, volume_db, max_distance, priority, random_pitch, random_volume_db, unit_size, maker)
ROLES = [
    ("draw_creak", "bow_draw", 3, FOLEY, -6.0, 26.0, 35.0, 1.05, 2.0, 5.0, creak),
    ("loose_snap", "bow_loose", 3, IMPACT, -3.0, 60.0, 62.0, 1.06, 2.0, 9.0, snap),
    ("whistle", "arrow_whistle", 3, FOLEY, -10.0, 45.0, 25.0, 1.05, 2.5, 7.0, whistle),
    ("hit_ground", "arrow_ground", 3, IMPACT, -4.0, 45.0, 40.0, 1.07, 2.0, 7.0, lambda s: thud(s, 75, 0.06, 900, 0.5, 0.3)),
    ("hit_body", "arrow_body", 3, IMPACT, -4.0, 45.0, 45.0, 1.07, 2.0, 7.0, lambda s: thud(s, 105, 0.04, 1800, 0.8, 0.25)),
    ("hit_wood", "arrow_wood", 3, IMPACT, -3.0, 50.0, 50.0, 1.07, 2.0, 8.0, knock),
    ("hit_metal", "arrow_metal", 3, IMPACT, -5.0, 55.0, 55.0, 1.06, 2.0, 9.0, ring),
    ("crossbow_shot", "crossbow_shot", 3, IMPACT, -2.0, 65.0, 66.0, 1.05, 2.0, 10.0, crossbow_shot),
    ("crossbow_reload", "crossbow_reload", 2, FOLEY, -9.0, 24.0, 30.0, 1.03, 1.5, 5.0, crossbow_reload),
    ("crossbow_ready", "crossbow_ready", 3, FOLEY, -6.0, 26.0, 30.0, 1.05, 2.0, 5.0, final_click),
]


def main():
    import os
    os.makedirs(OUT, exist_ok=True)
    resources = []
    roles = []
    ids = 0
    for field, prefix, count, category, volume, max_distance, priority, pitch, rvol, size, maker in ROLES:
        files = []
        for i in range(count):
            path = f"{OUT}/{prefix}_{i + 1:02d}.wav"
            write(path, maker(1000 * (ROLES.index((field, prefix, count, category, volume, max_distance, priority, pitch, rvol, size, maker)) + 1) + i))
            files.append(path)
        roles.append((field, files, category, volume, max_distance, priority, pitch, rvol, size))
    lines = ['[gd_resource type="Resource" script_class="RangedSoundSet" format=3]', '',
             '[ext_resource type="Script" path="res://game/audio/sound_role.gd" id="role_script"]',
             '[ext_resource type="Script" path="res://game/audio/ranged_sound_set.gd" id="set_script"]']
    n = 0
    for field, files, *_ in roles:
        for path in files:
            lines.append(f'[ext_resource type="AudioStream" path="res://{path}" id="s{n:03d}"]')
            n += 1
    lines.append('')
    n = 0
    for index, (field, files, category, volume, max_distance, priority, pitch, rvol, size) in enumerate(roles, start=1):
        lines += [f'[sub_resource type="AudioStreamRandomizer" id="rnd{index:03d}"]', 'playback_mode = 1',
                  f'random_pitch = {pitch}', f'random_volume_offset_db = {rvol}', f'streams_count = {len(files)}']
        for i in range(len(files)):
            lines += [f'stream_{i}/stream = ExtResource("s{n:03d}")', f'stream_{i}/weight = 1.0']
            n += 1
        lines += ['', f'[sub_resource type="Resource" id="role{index:03d}"]', 'script = ExtResource("role_script")',
                  f'stream = SubResource("rnd{index:03d}")', f'category = {category}', f'volume_db = {volume}',
                  f'max_distance = {max_distance}', f'priority = {priority}', f'unit_size = {size}', '']
    lines += ['[resource]', 'script = ExtResource("set_script")']
    for index, (field, *_rest) in enumerate(roles, start=1):
        lines.append(f'{field} = SubResource("role{index:03d}")')
    # the non-role settings, all written
    lines += ['whistle_delay_ticks = 4', 'whistle_min_speed = 25.0', 'creak_min_tension = 0.05',
              'loose_height_offset = 0.0', 'world_hit_min_speed = 4.0', 'local_loose_db = 3.0', 'local_creak_db = 3.0']
    open(TRES, "w").write("\n".join(lines) + "\n")
    print("wrote", sum(len(r[1]) for r in roles), "files and", TRES)


if __name__ == "__main__":
    main()
