import unittest
import tempfile
from pathlib import Path
from benchmark import edits, words, score, task_match, summarize, read_audio, write_audio


class ScoringTests(unittest.TestCase):
    def test_empty_audio_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "empty.wav"
            write_audio(path, [])
            with self.assertRaisesRegex(ValueError, "Empty audio"):
                read_audio(path)

    def test_explicit_no_speech_is_valid_only_as_empty_transcript(self):
        row = {"status": "no_speech", "transcript": "", "seconds": .1}
        silence = score({"text": "", "tasks": []}, row, [])
        self.assertTrue(silence["taskPass"])
        self.assertFalse(silence["unexpectedSpeech"])
        speech = score({"text": "call ali", "tasks": [{"title": "call ali"}]}, row, [])
        self.assertFalse(speech["taskPass"])
        self.assertEqual(speech["wer"], 1)
        self.assertEqual(summarize([silence, speech])["completed"], 2)

    def test_word_errors_include_insertions_deletions_and_substitutions(self):
        self.assertEqual(edits(words("call ali tomorrow"), words("Call Ali tomorrow!")), 0)
        self.assertEqual(edits(words("call ali tomorrow"), words("call chipo")), 2)
        self.assertEqual(edits([], words("invented words")), 2)

    def test_wrong_date_time_duration_or_extra_task_fails(self):
        wanted = [{"title": "call ali", "start": "2026-12-11T15:00", "minutes": 20}]
        good = {"title": "Call Ali", "start": "2026-12-11T15:00:00-06:00", "minutes": 20}
        self.assertTrue(task_match([good], wanted))
        for override in [{"start": "2026-12-12T15:00"}, {"start": "2026-12-11T03:00"},
                         {"minutes": 30}, {"title": "call alicia"}]:
            self.assertFalse(task_match([dict(good, **override)], wanted))
        self.assertFalse(task_match([good, good], wanted))

    def test_unavailable_is_not_success_or_zero_error_rate(self):
        row = score({"text": "call ali", "tasks": []}, {"status": "unavailable", "error": "denied"}, [])
        self.assertIsNone(row["taskPass"])
        summary = summarize([row])
        self.assertEqual(summary["completed"], 0)
        self.assertIsNone(summary["wordErrorRate"])

    def test_silence_hallucination_is_measured_even_if_parser_discards_it(self):
        row = score({"text": "", "tasks": []}, {"status": "ok", "transcript": "Thank you", "seconds": 1}, [])
        self.assertTrue(row["unexpectedSpeech"])
        self.assertEqual(summarize([row])["silenceFalsePositives"], 1)

    def test_aggregate_wer_is_weighted_by_reference_length(self):
        rows = [score({"text": "one two three", "tasks": []}, {"status": "ok", "transcript": "one two", "seconds": 2}, []),
                score({"text": "four", "tasks": []}, {"status": "ok", "transcript": "five", "seconds": 4}, [])]
        self.assertEqual(summarize(rows)["wordErrorRate"], .5)
        self.assertEqual(summarize(rows)["medianSeconds"], 3)


if __name__ == "__main__":
    unittest.main()
