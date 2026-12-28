#!/usr/bin/env python3
"""生成 Malcom's Cafe 的语音与音效资源。

- 语音：用 macOS `say` 合成慢速英文，裁掉首尾静音后归一化，写到 assets/audio。
- 音效：用正弦波叠加合成，避免依赖任何外部素材库。
用法：python3 tools/gen_audio.py
"""

import array
import json
import math
import os
import subprocess
import tempfile
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "audio")
CONTENT = os.path.join(ROOT, "data", "cafe_content.json")

VOICE = "Samantha"
RATE = 132  # 语速明显放慢，方便 4 岁孩子跟读
SAMPLE_RATE = 22050

FEEDBACK = {
    "fb_welcome": "Welcome to Malcom's Cafe!",
    "fb_thankyou": "Thank you! Here you are.",
    "fb_greatjob": "Great job! See you tomorrow.",
}


def ensure_dir():
    os.makedirs(OUT_DIR, exist_ok=True)


def read_wav(path):
    with wave.open(path, "rb") as handle:
        if handle.getnchannels() != 1:
            raise ValueError("只支持单声道: " + path)
        frames = handle.readframes(handle.getnframes())
        samples = array.array("h")
        samples.frombytes(frames)
        return samples, handle.getframerate()


def write_wav(path, samples, rate=SAMPLE_RATE):
    with wave.open(path, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(rate)
        handle.writeframes(samples.tobytes())


def trim_and_normalize(samples, rate):
    if len(samples) == 0:
        return samples
    peak = max(abs(value) for value in samples)
    if peak == 0:
        return samples
    threshold = max(120, int(peak * 0.02))
    start = 0
    while start < len(samples) and abs(samples[start]) < threshold:
        start += 1
    end = len(samples) - 1
    while end > start and abs(samples[end]) < threshold:
        end -= 1
    pad = int(rate * 0.06)
    start = max(0, start - pad)
    end = min(len(samples) - 1, end + pad)
    trimmed = samples[start : end + 1]

    peak = max(abs(value) for value in trimmed) or 1
    gain = 22000.0 / peak
    out = array.array("h", [max(-32000, min(32000, int(value * gain))) for value in trimmed])
    return out


def synth_say(text, out_name):
    with tempfile.TemporaryDirectory() as workdir:
        raw = os.path.join(workdir, "raw.wav")
        subprocess.run(
            ["say", "-v", VOICE, "-r", str(RATE), f"--data-format=LEI16@{SAMPLE_RATE}", "-o", raw, text],
            check=True,
        )
        samples, rate = read_wav(raw)
        cleaned = trim_and_normalize(samples, rate)
        target = os.path.join(OUT_DIR, out_name + ".wav")
        write_wav(target, cleaned, rate)
        print(f"voice  {out_name}.wav  {len(cleaned) / rate:.2f}s  <- {text}")


def tone(freq, duration, sample_rate=SAMPLE_RATE, volume=0.5, decay=True, glide_to=None):
    total = int(duration * sample_rate)
    out = array.array("h")
    phase = 0.0
    for index in range(total):
        progress = index / max(1, total - 1)
        current = freq if glide_to is None else freq + (glide_to - freq) * progress
        phase += 2.0 * math.pi * current / sample_rate
        envelope = 1.0
        if decay:
            envelope = max(0.0, 1.0 - progress) ** 1.6
        if index < 80:
            envelope *= index / 80.0
        out.append(int(math.sin(phase) * 32000 * volume * envelope))
    return out


def silence(duration, sample_rate=SAMPLE_RATE):
    return array.array("h", [0] * int(duration * sample_rate))


def concat(parts):
    out = array.array("h")
    for part in parts:
        out.extend(part)
    return out


def build_sfx():
    sfx = {
        "sfx_click": concat([tone(880, 0.05, volume=0.22)]),
        "sfx_correct": concat([
            tone(523.25, 0.11, volume=0.34),
            tone(659.25, 0.11, volume=0.34),
            tone(783.99, 0.20, volume=0.34),
        ]),
        "sfx_wrong": concat([
            tone(392.00, 0.16, volume=0.22, glide_to=311.13),
            silence(0.03),
        ]),
        "sfx_unlock": concat([
            tone(523.25, 0.09, volume=0.30),
            tone(659.25, 0.09, volume=0.30),
            tone(783.99, 0.09, volume=0.30),
            tone(1046.50, 0.26, volume=0.32),
        ]),
    }
    for name, samples in sfx.items():
        path = os.path.join(OUT_DIR, name + ".wav")
        write_wav(path, samples)
        print(f"sfx    {name}.wav  {len(samples) / SAMPLE_RATE:.2f}s")


def main():
    ensure_dir()
    with open(CONTENT, encoding="utf-8") as handle:
        content = json.load(handle)
    for item in content["items"]:
        synth_say(item["word"], "w_" + item["id"])
        synth_say(item["sentence"], "q_" + item["id"])
    for key, text in FEEDBACK.items():
        synth_say(text, key)
    build_sfx()
    print("done ->", OUT_DIR)


if __name__ == "__main__":
    main()
