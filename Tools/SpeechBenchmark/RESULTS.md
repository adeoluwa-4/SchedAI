# SchedAI speech benchmark results

Run: December 10, 2026. Apple Silicon Mac; WhisperKit 0.18.0, Core ML tiny.en. This is local Mac inference, not physical iPhone testing.

## Checks

- Release Swift package build: passed with Xcode 27.
- Scoring and fixture validation: 6 tests passed.
- Corpus: 28 synthetic WAV files, each attempted twice per engine. Includes two system voices, six 10 dB white-noise variants, silence and noise only.
- Offline parser on independently specified expected text/tasks: 22/28 passed.

## Recognition results

| Engine | Completed | Correct scheduling outcomes | Median file processing | Silence/noise-only invented text |
| --- | --- | --- | --- | --- |
| Apple Speech, on-device required | 0/56; unavailable | Unavailable | Unavailable | Unavailable |
| Whisper tiny.en, local Core ML | 56/56 | 34/56 | 0.050 seconds | 4/4 |

Whisper raw word error rate: 43.1%. This score penalizes formatting differences such as `three PM` versus `3pm`, so it is not a semantic error rate. Scheduling scores include the actual offline parser, not just the recognizer.

Apple did not produce result files in the final packaged-app run. Earlier LaunchServices attempts timed out. A direct signed-bundle diagnostic reached the Apple authorization request, then aborted with exit -6. A macOS TCC diagnostic observed during this investigation reports a missing speech usage description; the benchmark itself contains that description both in its app bundle and embedded executable. The responsible host/launch issue remains unresolved. No Apple accuracy or latency conclusion can be drawn.

The final diagnostic run used a 35-second engine bound; earlier 120-second Apple attempts also failed. Missing results are not passes, zero word error rate, or evidence that Whisper is superior.

## Failures with perfect input text

| Phrase | Expected | Actual offline parser |
| --- | --- | --- |
| forty five minutes | 45 minutes | 5 minutes; title retains forty |
| twenty minutes | 20 minutes | Default 30 minutes |
| December fifteenth | December 15 | December 10, the reference day |

Each phrase occurs in both voices, accounting for six parser-baseline failures. These are findings, not fixes in this change. Numeric transcripts sometimes avoid these existing parser problems.

## Whisper examples from the first repetition

| Case | Actual transcript | Scheduling check |
| --- | --- | --- |
| name_samantha | Call Ali tomorrow at 3pm. | Pass |
| name_samantha_noise10db | I'll eat tomorrow at 3pm. | Fail |
| name_daniel | Cooler leader tomorrow at 3pm. | Fail |
| name_daniel_noise10db | Cool our lead tomorrow at 3pm. | Fail |
| morning_samantha | Go to the gym tomorrow at 7am. | Pass |
| morning_daniel | Go to the gym tomorrow at 7am. | Pass |
| minutes_samantha | Study tomorrow at 10am for 45 minutes. | Pass |
| minutes_daniel | Study tomorrow at 10am for 45 minutes. | Pass |
| half_hour_samantha | Call Chipo tomorrow at 4.30pm. | Fail |
| half_hour_samantha_noise10db | call Chico tomorrow at 4.30pm. | Fail |
| half_hour_daniel | called sheepo tomorrow at 4.30pm. | Fail |
| half_hour_daniel_noise10db | called Chief Other Morrow and 430 PM. | Fail |
| noon_samantha | Eat lunch tomorrow at noon. | Pass |
| noon_daniel | eat lunch tomorrow at noon. | Pass |
| weekday_samantha | Email the recruiter next Monday at 9am. | Pass |
| weekday_daniel | Email the recruiter next Monday at 9am. | Pass |
| two_tasks_samantha | Tomorrow study at 10am for one hour then call Ali at 2pm. | Pass |
| two_tasks_samantha_noise10db | Tomorrow's study of 10 am for one hour then call Ali a 2 p.m. | Pass |
| two_tasks_daniel | tomorrow study at 10 a.m. for one hour then call Alia 2 p.m. | Fail |
| two_tasks_daniel_noise10db | Tomorrow's study at 10 a.m. for one hour then call Alia 2 p.m. | Fail |
| duration_samantha | Read for 20 minutes. | Pass |
| duration_daniel | Read for 20 minutes. | Pass |
| explicit_date_samantha | Submit homework on December 15 at 6pm. | Pass |
| explicit_date_daniel | Submit homework on December 15 at 6pm. | Pass |
| natural_samantha | I'm tomorrow I need to do homework at 8pm for 2 hours. | Pass |
| natural_daniel | I'm tomorrow I need to do homework at 8pm for 2 hours. | Pass |
| silence | you | Fail |
| noise_only | (water running) | Fail |

## Decision

Keep Apple as the production default while the Apple test-host issue is resolved and real speech is evaluated. This small Whisper configuration is not ready to replace it based on these results: names need improvement, and silence/noise needs a tested voice-activity or rejection policy. Failure of an end-to-end scheduling check may originate in transcription or parsing; inspect the stored transcript and parsed tasks.

Mac file processing times do not establish iPhone latency, battery use, memory, thermal behavior, or live partial-transcript quality. Synthetic voices do not establish performance on human accents or hesitation. A physical iPhone test host and natural-speech corpus remain outstanding.

## Reproduce

See [README.md](README.md) for build commands and fixture format. The default run performs two repetitions and reports errors instead of claiming incomplete engines passed. Local raw results, logs, fixtures, hashes and model setup metadata are in ignored `artifacts/`; only this synthetic summary is committed.

```sh
python3 -m unittest discover -s Tools/SpeechBenchmark -v
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path Tools/SpeechBenchmark --scratch-path /tmp/schedai-speech-build -c release
python3 Tools/SpeechBenchmark/benchmark.py --binary /tmp/schedai-speech-build/release/SpeechBench
```
