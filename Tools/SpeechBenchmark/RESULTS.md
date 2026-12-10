# SchedAI speech comparison after Apple host fix

Run: December 10, 2026. Local Apple Silicon Mac. Apple en-US on-device recognition versus WhisperKit 0.18.0 Core ML tiny.en. This supersedes the earlier report with unavailable Apple results.

## Launch and authorization fix

- Apple now runs through a native NSApplication lifecycle in its own signed app bundle, launched through LaunchServices. Direct command-line authorization previously attributed the request to the Codex host.
- The harness stages Apple audio, manifest, outputs, and native stdout/stderr in a temporary directory. The app no longer needs to read or write the project Desktop folder; results are copied back by the harness.
- Launch logs confirm the app bundle identifier `com.schedai.speechbenchmark`, the speech usage description, and the expected argument count. Both fresh Apple processes successfully passed authorization and produced results.
- Apple code 1110 in kAFAssistantErrorDomain is recorded as `no_speech` with an empty transcript. It passes a silent/noise negative control and fails a spoken command. Permission, timeout, and other errors remain failures.
- Previous output, state, and launch logs are cleared before each repetition, preventing stale diagnostics.

## Checks

- Release build: passed with Xcode 27.
- Automated scoring/fixture checks: 7 tests passed, including no-speech handling on empty and spoken input.
- Final full comparison: both engines completed 56/56 attempts, with no infrastructure failures.
- Input: the same 28 audio files, verified by matching SHA-256 hashes against the saved corpus. Two repetitions per engine, each in a fresh process.
- Corpus: 10 scheduling phrases in two synthetic voices, six added white-noise variants at 10 dB SNR, silence, and noise only.
- Offline parser baseline with perfect expected text: 22/28 passed. The benchmark returns exit 1 because quality checks and parser expectations fail, despite both engines completing.

## Results

| Engine | Completed | Correct scheduling outcomes | Spoken-command outcomes | Raw word error rate | Median file processing | Invented text on negative controls |
| --- | --- | --- | --- | --- | --- | --- |
| Apple on-device | 56/56 | 40/56 (71.4%) | 38/52 | 22.9% | 0.110 seconds | 2/4 |
| Whisper tiny.en | 56/56 | 34/56 (60.7%) | 34/52 | 43.1% | 0.055 seconds | 4/4 |

Scheduling outcomes include the actual OfflineNLP parser; they are not a pure recognition score. Titles match required whole words; task count/order, explicit local date/time, and specified duration must match. Unspecified fields are not asserted.

Raw word error rate penalizes equivalent formatting such as `three PM` versus `3pm`; do not interpret the difference as a semantic-error percentage. File processing times exclude setup and measure batch files on this Mac, not live microphone response on iPhone.

Both engines returned identical transcripts across their two repetitions for all 28 files. This demonstrates repeatability for this corpus, not statistical confidence across human speakers.

## Examples from the first repetition

| Case | Apple transcript | Whisper transcript | Scheduling outcome |
| --- | --- | --- | --- |
| name_samantha | Call Ali tomorrow at 3 PM | Call Ali tomorrow at 3pm. | Apple pass; Whisper pass |
| name_samantha_noise10db | Call Ali tomorrow at 3 PM | I'll eat tomorrow at 3pm. | Apple pass; Whisper fail |
| name_daniel | Call our lead tomorrow at 3 PM | Cooler leader tomorrow at 3pm. | Apple fail; Whisper fail |
| name_daniel_noise10db | Call Alita Morrow at 3 PM | Cool our lead tomorrow at 3pm. | Apple fail; Whisper fail |
| morning_samantha | Go to the gym tomorrow at 7 AM | Go to the gym tomorrow at 7am. | Apple pass; Whisper pass |
| morning_daniel | Go to the gym tomorrow at 7 AM | Go to the gym tomorrow at 7am. | Apple pass; Whisper pass |
| minutes_samantha | Study tomorrow at 10 AM for 45 minutes | Study tomorrow at 10am for 45 minutes. | Apple pass; Whisper pass |
| minutes_daniel | Study tomorrow at 10 AM for 45 minutes | Study tomorrow at 10am for 45 minutes. | Apple pass; Whisper pass |
| half_hour_samantha | Call Chipo tomorrow at 4:30 PM | Call Chipo tomorrow at 4.30pm. | Apple pass; Whisper fail |
| half_hour_samantha_noise10db | Call Chico tomorrow at 4:30 PM | call Chico tomorrow at 4.30pm. | Apple fail; Whisper fail |
| half_hour_daniel | Call cheapo tomorrow at 4:30 PM | called sheepo tomorrow at 4.30pm. | Apple fail; Whisper fail |
| half_hour_daniel_noise10db | Call cheapo tomorrow at 4:30 PM | called Chief Other Morrow and 430 PM. | Apple fail; Whisper fail |
| noon_samantha | Eat lunch tomorrow at noon | Eat lunch tomorrow at noon. | Apple pass; Whisper pass |
| noon_daniel | Eat lunch tomorrow at noon | eat lunch tomorrow at noon. | Apple pass; Whisper pass |
| weekday_samantha | Email the recruiter next Monday at 9 AM | Email the recruiter next Monday at 9am. | Apple pass; Whisper pass |
| weekday_daniel | Email the recruiter next Monday at 9 AM | Email the recruiter next Monday at 9am. | Apple pass; Whisper pass |
| two_tasks_samantha | Tomorrow study at 10 AM for one hour then call Ali at 2 PM | Tomorrow study at 10am for one hour then call Ali at 2pm. | Apple pass; Whisper pass |
| two_tasks_samantha_noise10db | Tomorrow study at 10 AM for one hour then call Ali at 2 PM | Tomorrow's study of 10 am for one hour then call Ali a 2 p.m. | Apple pass; Whisper pass |
| two_tasks_daniel | Tomorrow study at 10 AM for one hour then call Allie at 2 PM | tomorrow study at 10 a.m. for one hour then call Alia 2 p.m. | Apple fail; Whisper fail |
| two_tasks_daniel_noise10db | Tomorrow study at 10 AM for one hour then call Al at 2 PM | Tomorrow's study at 10 a.m. for one hour then call Alia 2 p.m. | Apple fail; Whisper fail |
| duration_samantha | Read for 20 minutes | Read for 20 minutes. | Apple pass; Whisper pass |
| duration_daniel | Read for 20 minutes | Read for 20 minutes. | Apple pass; Whisper pass |
| explicit_date_samantha | Submit homework on December 15 at 6 PM | Submit homework on December 15 at 6pm. | Apple pass; Whisper pass |
| explicit_date_daniel | Submit homework on December 15 at 6 PM | Submit homework on December 15 at 6pm. | Apple pass; Whisper pass |
| natural_samantha | I'm tomorrow I need to do homework at 8 PM for two hours | I'm tomorrow I need to do homework at 8pm for 2 hours. | Apple pass; Whisper pass |
| natural_daniel | Come tomorrow I need to do homework at 8 PM for two hours | I'm tomorrow I need to do homework at 8pm for 2 hours. | Apple pass; Whisper pass |
| silence | No | you | Apple fail; Whisper fail |
| noise_only | (empty; no speech detected) | (water running) | Apple pass; Whisper fail |

Apple preserves `Call Ali` in the noisy Samantha clip where Whisper produces `I’ll eat`. Apple emits `4:30 PM`, which the parser handles; Whisper emits `4.30pm`, which the parser incorrectly schedules at 4 PM. That latter failure is an interaction with the parser, not a failure to recognize the spoken time.

Neither engine is safe to trust automatically on silence: Apple returns `No` and Whisper returns `you` on both silence repetitions. Apple correctly rejects the white-noise-only file as no speech; Whisper returns `(water running)`.

## Remaining parser issues

| Perfect expected text | Expected | Actual offline parser |
| --- | --- | --- |
| forty five minutes | 45 minutes | 5 minutes |
| twenty minutes | 20 minutes | Default 30 minutes |
| December fifteenth | December 15 | December 10, the fixed reference day |

Each case appears in two voices, explaining six baseline failures. Numeric recognizer output avoids some of these failures. These parser defects remain outside this launch/authorization fix.

## Recommendation and limits

Keep Apple as the default for SchedAI. It produced more correct scheduling outcomes on this corpus and fewer false positives on negative controls. Whisper tiny.en processed files faster on this Mac, but this does not establish iPhone responsiveness or a quality advantage. Larger Whisper models were not tested.

Both engines still need a tested no-speech policy and review before creating tasks from uncertain input. This synthetic corpus does not establish performance for real accents, natural hesitation, distant microphones, or realistic room noise. Physical iPhone latency, memory, heat, battery, and live partial transcription remain unmeasured.

## Reproduce

See [README.md](README.md). The completed rerun used:

```sh
python3 -m unittest discover -s Tools/SpeechBenchmark -v
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path Tools/SpeechBenchmark --scratch-path /tmp/schedai-speech-build -c release
python3 Tools/SpeechBenchmark/benchmark.py --binary /tmp/schedai-speech-build/release/SpeechBench --manifest Tools/SpeechBenchmark/artifacts/manifest.json --repeats 2 --engine-timeout 300
```

Raw transcripts, parsed tasks, timings, setup metadata, hashes, and launch diagnostics are retained in ignored `artifacts/`. If the saved fixture manifest is unavailable, omit `--manifest` to generate a new synthetic corpus. No production voice-engine changes or calendar writes were made.
