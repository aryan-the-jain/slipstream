#!/usr/bin/env python3
"""Does a shorter Whisper audio window make short clips faster without changing the text?

Whisper always encodes a 30 s window (1500 frames), however short the clip.
whisper.cpp can shrink that window (audio_ctx). This runs each clip with the
full window and with a window fitted to the clip, and prints encode time,
total time and whether the text changed.

usage: audio_ctx.py <model.bin> <clip.wav> [<clip.wav> ...]
env:   WHISPER_CLI (default /opt/homebrew/bin/whisper-cli)
       WHISPER_PROMPT (optional prompt, as the app passes)
       MARGINS (extra frames on top of the clip length, default "64,128")
       FLOOR (smallest window to use, in frames, default 0)
"""
import math, os, re, subprocess, sys, wave

CLI = os.environ.get("WHISPER_CLI", "/opt/homebrew/bin/whisper-cli")
PROMPT = os.environ.get("WHISPER_PROMPT", "")
MARGINS = [int(m) for m in os.environ.get("MARGINS", "64,128").split(",")]
FLOOR = int(os.environ.get("FLOOR", "0"))


def seconds(path):
    with wave.open(path) as w:
        return w.getnframes() / w.getframerate()


def run(model, clip, audio_ctx):
    cmd = [CLI, "-m", model, "-f", clip, "-nt", "-bs", "1", "-bo", "1", "-l", "en", "-ac", str(audio_ctx)]
    if PROMPT:
        cmd += ["--prompt", PROMPT]
    out = subprocess.run(cmd, capture_output=True, text=True)
    text = " ".join(out.stdout.split())
    times = {k: float(v) for k, v in re.findall(r"(encode|decode|batchd|prompt) time =\s*([\d.]+) ms", out.stderr)}
    work = sum(times.values()) / 1000
    return text, times.get("encode", 0) / 1000, work


def main():
    model, clips = sys.argv[1], [c for c in sys.argv[2:] if c]
    changed = {m: 0 for m in MARGINS}
    for clip in clips:
        dur = seconds(clip)
        base_text, base_enc, base_work = run(model, clip, 0)
        print(f"\n{os.path.basename(clip)[:8]}  {dur:.1f}s  full window: encode {base_enc:.2f}s, work {base_work:.2f}s")
        print(f"  full: {base_text}")
        for margin in MARGINS:
            ctx = min(1500, max(FLOOR, math.ceil(dur * 50) + margin))
            text, enc, work = run(model, clip, ctx)
            same = text == base_text
            changed[margin] += 0 if same else 1
            print(f"  +{margin} (ctx {ctx}): encode {enc:.2f}s, work {work:.2f}s, {'same text' if same else 'TEXT CHANGED'}")
            if not same:
                print(f"    -> {text}")
    print("\nclips with changed text per margin:", changed, "of", len(clips))


if __name__ == "__main__":
    main()
