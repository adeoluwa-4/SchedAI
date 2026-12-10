# Local speech comparison for SchedAI

Runs the same audio through Apple Speech with `requiresOnDeviceRecognition = true` and open-source Whisper through WhisperKit. No speech is uploaded. Model/dependency downloads need network access. This is an isolated developer tool; it does not change the app's voice engine or Xcode project.

## Run

From the repository root on an Apple Silicon Mac with Xcode installed:

```sh
python3 -m unittest discover -s Tools/SpeechBenchmark -v
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path Tools/SpeechBenchmark --scratch-path /tmp/schedai-speech-build -c release
python3 Tools/SpeechBenchmark/benchmark.py --binary /tmp/schedai-speech-build/release/SpeechBench
```

The harness creates an ad-hoc signed temporary Mac app with a native NSApplication lifecycle and launches the Apple half through LaunchServices, so its speech permission request has a named app host. Apple input audio, the manifest, result files, and launch logs are staged beside the temporary app, avoiding an additional Desktop folder access request. The harness copies results and diagnostics back afterward. macOS may ask for Speech Recognition permission for SchedAI Speech Benchmark. Grant it to obtain Apple results. Microphone permission is unnecessary because these tests read files. Unsupported on-device Apple recognition is reported as unavailable; there is no cloud fallback. WhisperKit downloads the requested Core ML model into `artifacts/models` and may cache tokenizer assets through its own SDK cache. `tiny.en` is the initial small-model baseline, not a claim about every Whisper model. Try `--model base.en` or `--model small.en` for separate comparisons; larger models cost more download/storage and compute.

Defaults: 28 files covering 10 scheduling phrases in two system voices, six deterministic white-noise variants at 10 dB SNR, silence, and noise only. Each engine processes every file twice. Each repetition starts a new process and separately records model setup time; median file time includes first inference but excludes model setup. These are completed-file tests, not live streaming or microphone tests.

The report is written even if recognition fails. A nonzero exit means incomplete recognition, a scheduling mismatch, invented speech on silence, or a parser baseline failure. A successful run can therefore still return nonzero when it uncovers app defects. Engine errors and missing permission are not zero-error recognition results.

Outputs under ignored `artifacts/`:

- `results.md`: readable summary and perfect-text parser failures
- `results.json`: every transcript, timing, task result, setup metadata, and error
- `manifest.json`: audio paths, expected text/tasks, source labels, audio SHA-256 hashes
- `apple-*.json`, `whisper-*.json`, `*.log`: raw engine output and diagnostics
- `apple-*.json.stderr`, `*.stdout`, `*.state`: native launch identity, privacy-key presence, and last runner state
- `audio/`: generated fixtures, identical for both engines

For parser-only checks, omit `--binary`. Both speech engines will correctly show unavailable. Run `--help` for repeat count, output directory, model, and timeout options. Engine timeout defaults to 600 seconds per entire engine repetition, including model download; Apple also has a 30-second per-file timeout.

## What is scored

The actual `TaskItem`, `SchedulingPreferenceStore`, and `OfflineNLP` sources are compiled into a separate parser probe. Reference time is December 10, 2026, 9 AM in America/Chicago. The probe creates no calendar events and changes no app preferences. Baselines feed expected text through the parser first, exposing parser defects independently of transcription.

Task expectations are authored independently: task count and sequence, required title words, dates/times, and explicitly specified durations. Unspecified fields are not asserted. This is an offline-parser integration check, not verification of the app's Apple Intelligence or hosted parsing paths. Word error rate uses edit distance, ignores punctuation/case, and intentionally does not equate `3` with `three`; use scheduling accuracy alongside it. Silence is scored separately for invented words, even if the parser discards them. Apple's explicit `kAFAssistantErrorDomain` code 1110 (no speech detected) is preserved as `no_speech` and scored as an empty transcript: correct for silence/noise, incorrect for a spoken command. Authorization, timeout, and other engine errors remain failures.

The scoring unit tests also reject empty audio fixtures. They check wrong names/dates/times/durations, extra tasks, insertions/deletions/substitutions, unavailable engines, silence hallucinations, explicit no-speech responses on both empty and spoken input, and weighted WER. These validate the judge; they do not demonstrate speech quality.

## Add natural speech

Use `--manifest /absolute/path/cases.json` to replace synthetic fixtures with consented recordings. No real recordings are included in the repository. Input must be mono, 16-bit PCM, 16 kHz WAV. Paths may be absolute or relative to the manifest. Every case needs a unique `id`, `audio`, `text`, `source`, and independently authored `tasks`:

```json
[
  {
    "id": "speaker1_call",
    "audio": "speaker1_call.wav",
    "source": "consented real speech",
    "text": "Call Ali tomorrow at three PM",
    "tasks": [{"title": "call ali", "start": "2026-12-11T15:00"}]
  }
]
```

A scheduled start expectation uses local `YYYY-MM-DDTHH:MM`; duration is `minutes`. For silence use empty `text` and `tasks: []`. Keep reports containing personal audio/transcripts private; generated audio, logs, and model files are ignored by Git.

## Limits

Synthetic voices and added white noise are repeatable smoke tests. They do not establish accuracy for real accents, hesitation, room noise, or distant microphones. Repeats establish consistency only for these files. Compare real speech before making a product decision.

Both engines run locally on this Mac. This does not establish iPhone speed, storage, memory, thermal behavior, battery use, or live partial transcription quality. An iPhone test host and physical-device profiling remain necessary before adopting Whisper in the shipping iOS app. Do not pick a winner from incomplete engine coverage or this synthetic corpus alone.

WhisperKit is pinned to version 0.18.0 with transitive revisions in Package.resolved. Sources: https://github.com/argmaxinc/argmax-oss-swift/tree/v0.18.0 and https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition.
