#!/usr/bin/env python3
"""Render the workout narration with Kokoro-82M (local, free) into SevenMinute/Resources/Voice.

Each workout gets its own voice. Keep EXERCISES in sync with Workout/WorkoutDefs.swift; any phrase the
app needs that isn't rendered here falls back to the iPhone's built-in voice.

    ~/Documents/Zenful/.venv/bin/python ios/tools/generate_voice.py            # all clips
    ~/Documents/Zenful/.venv/bin/python ios/tools/generate_voice.py --preview  # one sample per voice
Needs ffmpeg on PATH.
"""
import argparse, json, os, re, subprocess, sys, tempfile
import numpy as np
import soundfile as sf

RATE = 24000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "SevenMinute", "Resources", "Voice")

# workout id -> (Kokoro voice, speed, exercise names in order, max rounds)
WORKOUTS = {
    "classic": ("am_michael", 1.0, [
        "Jumping jacks", "Wall sit", "Push-ups", "Abdominal crunches", "Step-ups onto a chair", "Squats",
        "Triceps dips on a chair", "Plank", "High knees", "Lunges", "Push-ups with rotation", "Side plank"], 5),
    "isometric": ("af_heart", 0.92, ["Wall sit", "Handgrip squeeze", "Plank"], 1),
}
SWITCH = ["Switch sides.", "Switch hands."]


def phrases(names, rounds):
    p = ["Resume.", "Paused.", "Workout complete. Great job!", "One.", "Two.", "Three.", "Halfway.",
         "Ten seconds.", "Go!", *SWITCH]
    for n in names:
        p += [f"Get ready. First up: {n}.", f"{n}. Go!", f"Next: {n}.", f"Rest. Next up: {n}."]
    for r in range(2, rounds + 1):
        p.append(f"Round {r - 1} complete. Take a break. Round {r} starts with {names[0]}.")
    return list(dict.fromkeys(p))


def render(pipe, text, voice, speed):
    parts = []
    for res in pipe(text, voice=voice, speed=speed, split_pattern=r"(?<=[.!?])\s+"):
        if res.audio is not None:
            parts.append(res.audio.numpy())
            parts.append(np.zeros(int(RATE * 0.12), dtype=np.float32))
    return np.concatenate(parts[:-1])


def encode(audio, path):
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as t:
        wav = t.name
    sf.write(wav, audio, RATE, subtype="PCM_16")
    trim = "silenceremove=start_periods=1:start_threshold=-55dB:start_silence=0.03"
    af = f"{trim},areverse,{trim},areverse,loudnorm=I=-18:TP=-2:LRA=9,aresample=24000"
    try:
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-af", af, "-ac", "1",
                        "-c:a", "aac", "-b:a", "64k", path], check=True)
    finally:
        os.unlink(wav)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true")
    args = ap.parse_args()
    from kokoro import KPipeline
    pipe = KPipeline(lang_code="a", repo_id="hexgrad/Kokoro-82M")
    os.makedirs(OUT, exist_ok=True)
    manifest = {}
    for wid, (voice, speed, names, rounds) in WORKOUTS.items():
        manifest[wid] = {}
        for i, text in enumerate(phrases(names, rounds)):
            name = f"{wid}_{i:03d}.m4a"
            manifest[wid][text] = name
            path = os.path.join(OUT, name)
            if args.preview and i > 0:
                continue
            if not os.path.exists(path):
                encode(render(pipe, text, voice, speed), path)
            print(wid, voice, name, text, flush=True)
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(manifest, f, indent=1, sort_keys=True)


if __name__ == "__main__":
    sys.exit(main())
