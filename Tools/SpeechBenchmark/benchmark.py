#!/usr/bin/env python3
"""Local file recognition benchmark. No recordings are uploaded by this runner."""
import argparse
import array
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import random
import shutil
import re
import statistics
import subprocess
import sys
import tempfile
import time
import wave

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]

# Independently specified expected tasks; do not derive these from parser output.
CASES = [
    {"id": "name", "text": "Call Ali tomorrow at three PM", "tasks": [{"title": "call ali", "start": "2026-12-11T15:00"}]},
    {"id": "morning", "text": "Go to the gym tomorrow at seven AM", "tasks": [{"title": "gym", "start": "2026-12-11T07:00"}]},
    {"id": "minutes", "text": "Study tomorrow at ten AM for forty five minutes", "tasks": [{"title": "study", "start": "2026-12-11T10:00", "minutes": 45}]},
    {"id": "half_hour", "text": "Call Chipo tomorrow at four thirty PM", "tasks": [{"title": "call chipo", "start": "2026-12-11T16:30"}]},
    {"id": "noon", "text": "Eat lunch tomorrow at noon", "tasks": [{"title": "lunch", "start": "2026-12-11T12:00"}]},
    {"id": "weekday", "text": "Email the recruiter next Monday at nine AM", "tasks": [{"title": "email", "start": "2026-12-14T09:00"}]},
    {"id": "two_tasks", "text": "Tomorrow study at ten AM for one hour then call Ali at two PM", "tasks": [{"title": "study", "start": "2026-12-11T10:00", "minutes": 60}, {"title": "call ali", "start": "2026-12-11T14:00"}]},
    {"id": "duration", "text": "Read for twenty minutes", "tasks": [{"title": "read", "minutes": 20}]},
    {"id": "explicit_date", "text": "Submit homework on December fifteenth at six PM", "tasks": [{"title": "homework", "start": "2026-12-15T18:00"}]},
    {"id": "natural", "text": "Um tomorrow I need to do homework at eight PM for two hours", "tasks": [{"title": "homework", "start": "2026-12-11T20:00", "minutes": 120}]},
    {"id": "silence", "text": "", "tasks": [], "kind": "silence"},
    {"id": "noise_only", "text": "", "tasks": [], "kind": "noise"},
]


def words(text):
    return re.findall(r"[^\W_]+", text.lower(), re.UNICODE)


def edits(reference, hypothesis):
    previous = list(range(len(hypothesis) + 1))
    for i, token in enumerate(reference, 1):
        current = [i]
        for j, other in enumerate(hypothesis, 1):
            current.append(min(current[-1] + 1, previous[j] + 1, previous[j - 1] + (token != other)))
        previous = current
    return previous[-1]


def task_match(actual, expected):
    if len(actual) != len(expected):
        return False
    for found, wanted in zip(actual, expected):
        # Order matters for a spoken sequence. Titles use whole words, not substrings.
        title = words(found["title"])
        if not set(words(wanted["title"])).issubset(title):
            return False
        if "start" in wanted and (found.get("start") or "")[:16] != wanted["start"]:
            return False
        if "minutes" in wanted and found.get("minutes") != wanted["minutes"]:
            return False
    return True


def score(case, row, tasks):
    if row["status"] not in {"ok", "no_speech"}:
        return {"status": row["status"], "error": row.get("error"), "taskPass": None}
    transcript = "" if row["status"] == "no_speech" else row["transcript"]
    ref, hyp = words(case["text"]), words(transcript)
    return {"status": "ok", "transcript": transcript, "recognitionOutcome": row["status"], "seconds": row.get("seconds"),
            "wordEdits": edits(ref, hyp), "referenceWords": len(ref),
            "wer": edits(ref, hyp) / len(ref) if ref else None,
            "unexpectedSpeech": bool(hyp) if not ref else None,
            "taskPass": task_match(tasks, case["tasks"]), "tasks": tasks}


def run(command, **kwargs):
    result = subprocess.run([str(x) for x in command], text=True, capture_output=True, **kwargs)
    if result.returncode:
        raise RuntimeError(f"{command[0]} exited {result.returncode}: {result.stderr[-2000:]}")
    return result


def write_audio(path, samples, rate=16000):
    with wave.open(str(path), "wb") as stream:
        stream.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        values = array.array("h", (max(-32768, min(32767, round(x))) for x in samples))
        if sys.byteorder != "little":
            values.byteswap()
        stream.writeframes(values.tobytes())


def read_audio(path):
    with wave.open(str(path), "rb") as stream:
        if (stream.getnchannels(), stream.getsampwidth(), stream.getframerate()) != (1, 2, 16000):
            raise ValueError("Fixtures must be mono 16-bit 16 kHz WAV")
        if stream.getnframes() == 0:
            raise ValueError(f"Empty audio fixture: {path}; regenerate with macOS speech synthesis access")
        values = array.array("h", stream.readframes(stream.getnframes()))
        if sys.byteorder != "little":
            values.byteswap()
        return values


def generate(directory):
    directory.mkdir(parents=True, exist_ok=True)
    cases = []
    for base in CASES:
        print("Generating fixture:", base["id"], flush=True)
        voices = ["Samantha", "Daniel"] if base["text"] else [None]
        for voice in voices:
            case = dict(base, id=base["id"] + ("_" + voice.lower() if voice else ""), source="synthetic")
            path = directory / (case["id"] + ".wav")
            if voice:
                run(["/usr/bin/say", "-v", voice, "-r", "165", "-o", path,
                     "--file-format=WAVE", "--data-format=LEI16@16000", base["text"]], timeout=45)
            else:
                rng = random.Random(42)
                write_audio(path, (rng.uniform(-1000, 1000) if base.get("kind") == "noise" else 0 for _ in range(48000)))
            read_audio(path)
            case["audio"] = str(path.resolve())
            cases.append(case)
            if voice and base["id"] in {"name", "half_hour", "two_tasks"}:
                values = read_audio(path)
                rms = math.sqrt(sum(float(x) ** 2 for x in values) / max(1, len(values)))
                rng = random.Random(42)
                # Deterministic white noise at 10 dB SNR, without altering the speech rate.
                deviation = rms / (10 ** (10 / 20))
                noisy = dict(case, id=case["id"] + "_noise10db", condition="white noise 10 dB SNR")
                noisy_path = directory / (noisy["id"] + ".wav")
                write_audio(noisy_path, (x + rng.gauss(0, deviation) for x in values))
                noisy["audio"] = str(noisy_path.resolve())
                cases.append(noisy)
    return cases


def parse_texts(probe, texts):
    return json.loads(run([probe], input=json.dumps(texts), timeout=60).stdout)


def summarize(observations):
    good = [r for r in observations if r["status"] == "ok"]
    speech = [r for r in good if r["referenceWords"]]
    silent = [r for r in good if not r["referenceWords"]]
    durations = [r["seconds"] for r in good if r.get("seconds") is not None]
    return {"completed": len(good), "attempted": len(observations),
            "taskPasses": sum(r["taskPass"] for r in good),
            "wordErrorRate": sum(r["wordEdits"] for r in speech) / sum(r["referenceWords"] for r in speech) if speech else None,
            "silenceCompleted": len(silent), "silenceFalsePositives": sum(r["unexpectedSpeech"] for r in silent),
            "medianSeconds": statistics.median(durations) if durations else None}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, help="Built SpeechBench executable; omit for parser-only checks")
    parser.add_argument("--output", type=Path, default=HERE / "artifacts")
    parser.add_argument("--manifest", type=Path, help="JSON cases with audio, text, tasks, id, source; otherwise generate synthetic speech")
    parser.add_argument("--model", default="tiny.en")
    parser.add_argument("--repeats", type=int, default=2)
    parser.add_argument("--engine-timeout", type=int, default=600)
    args = parser.parse_args()
    if args.engine_timeout < 10:
        parser.error("--engine-timeout must be at least 10 seconds")
    if args.repeats < 1:
        parser.error("--repeats must be positive")
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    for previous in [out / "results.json", out / "results.md"]:
        previous.unlink(missing_ok=True)
    env = dict(os.environ, DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer",
               CLANG_MODULE_CACHE_PATH=str(out / "clang-cache"), TZ="America/Chicago")
    probe = out / "ParserProbe"
    run(["/usr/bin/xcrun", "swiftc", ROOT / "SchedAI/TaskItem.swift", ROOT / "SchedAI/SchedulingPreferenceStore.swift",
         ROOT / "SchedAI/OfflineNLP.swift", HERE / "ParserProbe.swift", "-o", probe], env=env, timeout=180)
    if args.manifest:
        cases = json.loads(args.manifest.read_text())
        for case in cases:
            audio = Path(case["audio"])
            case["audio"] = str((args.manifest.parent / audio).resolve() if not audio.is_absolute() else audio)
            read_audio(case["audio"])
    else:
        cases = generate(out / "audio")
    if not cases or len({c["id"] for c in cases}) != len(cases):
        raise ValueError("Manifest must contain unique case IDs")
    for case in cases:
        case["audioSHA256"] = hashlib.sha256(Path(case["audio"]).read_bytes()).hexdigest()
    manifest = out / "manifest.json"
    manifest.write_text(json.dumps(cases, indent=2) + "\n")
    baseline = parse_texts(probe, [c["text"] for c in cases])
    report = {"platform": platform.platform(), "scope": "macOS local file recognition; not iPhone performance or live microphone streaming",
              "model": args.model, "repeats": args.repeats, "fixtureCount": len(cases),
              "parserBaseline": [{"id": c["id"], "pass": task_match(tasks, c["tasks"]), "tasks": tasks}
                                 for c, tasks in zip(cases, baseline)], "engines": {}}
    binary = args.binary.resolve() if args.binary else None
    if binary:
        # LaunchServices assigns privacy requests to this bundle instead of the Codex host.
        bundle_directory = tempfile.TemporaryDirectory(prefix="schedai-speech-app-")
        app = Path(bundle_directory.name) / "SchedAISpeechBenchmark.app"
        contents = app / "Contents"
        (contents / "MacOS").mkdir(parents=True, exist_ok=True)
        shutil.copyfile(binary, contents / "MacOS/SpeechBench")
        (contents / "MacOS/SpeechBench").chmod(0o755)
        shutil.copyfile(HERE / "Info.plist", contents / "Info.plist")
        run(["/usr/bin/xattr", "-cr", app], timeout=30)
        run(["/usr/bin/codesign", "--force", "--sign", "-", app], timeout=30)
    if binary:
        apple_work = Path(bundle_directory.name) / "work"
        apple_work.mkdir()
        staged_cases = []
        for index, case in enumerate(cases):
            audio = apple_work / f"clip-{index}.wav"
            shutil.copyfile(case["audio"], audio)
            staged_cases.append(dict(case, audio=str(audio)))
        apple_manifest = apple_work / "manifest.json"
        apple_manifest.write_text(json.dumps(staged_cases))
    for engine in ["apple", "whisper"]:
        observed, runs = [], []
        for repetition in range(args.repeats):
            print(f"Running {engine}, repetition {repetition + 1}/{args.repeats}", flush=True)
            raw = out / f"{engine}-{repetition}.json"
            log_path = out / f"{engine}-{repetition}.log"
            log_path.write_text("")
            # Never mistake previous results or launch diagnostics for this run.
            for suffix in ["", ".state", ".stdout", ".stderr"]:
                Path(str(raw) + suffix).unlink(missing_ok=True)
            if args.binary:
                engine_raw = apple_work / raw.name if engine == "apple" else raw
                if engine == "apple":
                    command = ["/usr/bin/open", "-W", "-n", "--stdout", str(engine_raw) + ".stdout",
                               "--stderr", str(engine_raw) + ".stderr", app, "--args", engine,
                               apple_manifest, engine_raw, args.model, apple_work / "unused-models", args.engine_timeout - 5]
                else:
                    command = [binary, engine, manifest, raw, args.model, out / "models", args.engine_timeout - 5]
                try:
                    completed = subprocess.run([str(x) for x in command], text=True, capture_output=True,
                                               timeout=args.engine_timeout, env=env)
                    log_path.write_text(completed.stdout + completed.stderr)
                    if completed.returncode:
                        raise RuntimeError(f"Engine exited {completed.returncode}; see {engine}-{repetition}.log")
                    result = json.loads(engine_raw.read_text())
                    rows = result["rows"]
                    if len(rows) != len(cases) or {r["id"] for r in rows} != {c["id"] for c in cases}:
                        raise ValueError("Engine returned missing or duplicate cases")
                    runs.append({k: v for k, v in result.items() if k != "rows"})
                except (subprocess.TimeoutExpired, RuntimeError, OSError, ValueError) as error:
                    detail = str(error)
                    engine_state = Path(str(engine_raw) + ".state")
                    if engine_state.exists():
                        detail += "; last runner state: " + engine_state.read_text()
                    log_path.write_text(log_path.read_text() + "\n" + detail + "\n")
                    rows = [{"id": c["id"], "status": "unavailable", "error": detail} for c in cases]
                finally:
                    if engine == "apple":
                        for suffix in ["", ".state", ".stdout", ".stderr"]:
                            staged = Path(str(engine_raw) + suffix)
                            if staged.exists():
                                shutil.copyfile(staged, Path(str(raw) + suffix))
            else:
                rows = [{"id": c["id"], "status": "unavailable", "error": "No recognition binary supplied"} for c in cases]
            by_id = {r["id"]: r for r in rows}
            tasks = parse_texts(probe, [by_id[c["id"]].get("transcript") or "" for c in cases])
            for case, parsed in zip(cases, tasks):
                observed.append(dict(score(case, by_id[case["id"]], parsed), id=case["id"], repetition=repetition))
        report["engines"][engine] = {"summary": summarize(observed), "runs": runs, "observations": observed}
    (out / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    lines = ["# SchedAI speech comparison", "", report["scope"], "",
             f"Fixtures: {len(cases)}. Repeats: {args.repeats}. Whisper model: {args.model}.",
             f"Parser on expected text: {sum(x['pass'] for x in report['parserBaseline'])}/{len(cases)} passed.", "",
             "| Engine | Completed | Correct tasks | Word error rate | Median file processing | Silence false positives |",
             "| --- | --- | --- | --- | --- | --- |"]
    error_notes = []
    for engine, data in report["engines"].items():
        s = data["summary"]
        wer = f"{s['wordErrorRate']:.1%}" if s["wordErrorRate"] is not None else "unavailable"
        latency = f"{s['medianSeconds']:.2f}s" if s["medianSeconds"] is not None else "unavailable"
        lines.append(f"| {engine} | {s['completed']}/{s['attempted']} | {s['taskPasses']}/{s['completed']} | {wer} | {latency} | {s['silenceFalsePositives']}/{s['silenceCompleted']} |")
        errors = sorted({r["error"] for r in data["observations"] if r.get("error")})
        if errors:
            error_notes.append(f"{engine} errors: " + "; ".join(errors))
    lines.extend(["", *error_notes, "", "## Parser failures on expected text", ""])
    lines.extend(f"- {r['id']}: `{json.dumps(r['tasks'])}`" for r in report["parserBaseline"] if not r["pass"])
    lines.extend(["", "## Interpretation", "", "Unavailable and failed recognition is never counted as a pass. No winner is declared from incomplete coverage.",
                  "Default fixtures are synthetic voices, not evidence about real accents or human hesitation. White noise is not a realistic room recording.",
                  "Word error rate ignores case and punctuation but treats digit/spelled-number differences as errors. Task scores use independent expected fields.",
                  "Titles match required whole words; dates/times, task count/order, and specified durations must match. This is the offline parser, not every app parsing path.",
                  "Times are end-to-end file processing, including first inference, excluding model setup. Repeated runs include model setup metadata separately.",
                  "Mac measurements do not establish iPhone latency, battery use, memory use, or live partial-result quality.", ""])
    (out / "results.md").write_text("\n".join(lines))
    print("\n".join(lines))
    return 0 if all(x["summary"]["completed"] == x["summary"]["attempted"] for x in report["engines"].values()) and all(x["pass"] for x in report["parserBaseline"]) and all(r["taskPass"] and not r["unexpectedSpeech"] for x in report["engines"].values() for r in x["observations"] if r["status"] == "ok") else 1


if __name__ == "__main__":
    sys.exit(main())
