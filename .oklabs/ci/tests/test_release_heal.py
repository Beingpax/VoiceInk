"""Decision table of release_heal.py (oklabs-release-heal.yml), no network."""
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "release_heal.py"
spec = importlib.util.spec_from_file_location("release_heal", SCRIPT)
heal = importlib.util.module_from_spec(spec)
spec.loader.exec_module(heal)

P = "Build, sign, notarize, release\tNotarize, staple, package\t2026-12-01T19:01:39.3538250Z "
# Tail of the real failure in run 46710134289 (stapler validate offline on the runner).
OFFLINE_LOG = (
    P + "notarization of notarization-app.zip: Accepted\n"
    + P + "The staple and validate action worked!\n"
    + P + 'error is Error Domain=NSURLErrorDomain Code=-1009 "The Internet connection appears to be offline."\n'
    + P + "CloudKit's response is inconsistent with expections: (null)\n"
    + P + "The validate action failed! Error 68.\n"
    + P + "##[error]Process completed with exit code 68.\n"
)


def steps(*pairs):
    return [{"name": n, "conclusion": c} for n, c in pairs]


def release_jobs(failed_step="Notarize, staple, package", publish="skipped", verify="skipped"):
    rel = steps(("Checkout", "success"), ("Archive and export (Developer ID)", "success"))
    if failed_step:
        rel += steps((failed_step, "failure"))
    rel += steps(("Publish release", publish), ("Verify published release downloads", verify))
    return [
        {"name": "Tests / swift test", "conclusion": "success", "steps": []},
        {"name": "Build, sign, notarize, release", "conclusion": "failure", "steps": rel},
        {"name": "Telegram (failure)", "conclusion": "success", "steps": []},
    ]


RUN = {"id": 1, "conclusion": "failure", "run_attempt": 1, "event": "push",
       "head_sha": "c96bd73", "created_at": "2026-12-01T18:02:37Z"}


class DecideTests(unittest.TestCase):
    def test_offline_runner_is_rerun(self):
        d = heal.decide(RUN, release_jobs(), OFFLINE_LOG, [RUN])
        self.assertEqual((d["action"], d["kind"]), ("rerun", "transient"))
        self.assertIn("-1009", d["evidence"])
        self.assertNotIn("\t", d["evidence"])
        self.assertEqual(d["failed"], "Build, sign, notarize, release / Notarize, staple, package")

    def test_attempt_cap(self):
        d = heal.decide(dict(RUN, run_attempt=3), release_jobs(), OFFLINE_LOG, [RUN])
        self.assertEqual((d["action"], d["kind"]), ("none", "exhausted"))

    def test_swift_error_is_code(self):
        log = P + "/x/Foo.swift:12:3: error: cannot find 'bar' in scope\n" + P + "Resource busy\n"
        d = heal.decide(RUN, release_jobs("Archive and export (Developer ID)"), log, [RUN])
        self.assertEqual((d["action"], d["kind"]), ("none", "code"))

    def test_notary_invalid_is_code_even_with_network_noise(self):
        log = P + "The request timed out\n" + P + "error: notarization of VoiceInk-oklabs.dmg ended with status 'Invalid'\n"
        d = heal.decide(RUN, release_jobs(), log, [RUN])
        self.assertEqual(d["kind"], "code")

    def test_empty_notary_status_is_transient(self):
        log = P + "error: notarization of VoiceInk-oklabs.dmg ended with status ''\n"
        self.assertEqual(heal.decide(RUN, release_jobs(), log, [RUN])["action"], "rerun")

    def test_unknown_is_left_for_human(self):
        log = P + "something odd happened\n" + P + "##[error]Process completed with exit code 2.\n"
        d = heal.decide(RUN, release_jobs(), log, [RUN])
        self.assertEqual((d["action"], d["kind"]), ("none", "unknown"))
        self.assertIn("exit code 2", d["evidence"])

    def test_no_log_counts_as_runner_failure(self):
        self.assertEqual(heal.decide(RUN, release_jobs(), "", [RUN])["action"], "rerun")

    def test_never_rebuild_after_publish(self):
        jobs = release_jobs(None, publish="success", verify="failure")
        d = heal.decide(RUN, jobs, P + "HTTP 504\n", [RUN])
        self.assertEqual((d["action"], d["kind"]), ("verify", "published"))
        jobs = release_jobs("Telegram (new build)", publish="success", verify="success")
        self.assertEqual(heal.decide(RUN, jobs, OFFLINE_LOG, [RUN])["action"], "none")

    def test_superseded_by_newer_push(self):
        newer = dict(RUN, id=2, head_sha="deadbee", created_at="2026-12-01T19:30:00Z")
        d = heal.decide(RUN, release_jobs(), OFFLINE_LOG, [newer, RUN])
        self.assertEqual((d["action"], d["kind"]), ("none", "superseded"))
        older = dict(newer, created_at="2026-11-30T10:00:00Z")
        self.assertEqual(heal.decide(RUN, release_jobs(), OFFLINE_LOG, [older])["action"], "rerun")

    def test_cancel_is_not_healed(self):
        self.assertEqual(heal.decide(dict(RUN, conclusion="cancelled"), release_jobs(), OFFLINE_LOG, [])["action"], "none")

    def test_cli_roundtrip(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            (t / "run.json").write_text(json.dumps(RUN))
            (t / "jobs.json").write_text(json.dumps({"jobs": release_jobs()}))
            (t / "runs.json").write_text(json.dumps({"workflow_runs": [RUN]}))
            (t / "failed.log").write_text(OFFLINE_LOG)
            out = subprocess.run(
                [sys.executable, str(SCRIPT), "--run", str(t / "run.json"), "--jobs", str(t / "jobs.json"),
                 "--log", str(t / "failed.log"), "--runs", str(t / "runs.json")],
                check=True, capture_output=True, text=True).stdout
            self.assertEqual(json.loads(out)["action"], "rerun")


if __name__ == "__main__":
    unittest.main()
