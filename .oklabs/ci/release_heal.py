#!/usr/bin/env python3
"""Decide how to heal a failed oklabs-release run (used by oklabs-release-heal.yml).

Pure decision logic: the workflow fetches the facts with `gh`, this script reads them
and prints one JSON object; the workflow then acts on it. Nothing here calls the network.

  release_heal.py --run run.json --jobs jobs.json --log failed.log --runs runs.json
                  [--max-attempts 3]

  run.json   GET repos/{repo}/actions/runs/{id}
  jobs.json  GET repos/{repo}/actions/runs/{id}/attempts/{attempt}/jobs
  failed.log `gh run view {id} --attempt {attempt} --log-failed` (may be empty)
  runs.json  GET repos/{repo}/actions/workflows/oklabs-release.yml/runs?branch=main

Output keys: action (rerun | verify | none), kind (transient | code | unknown |
superseded | published | exhausted | ignored), reason (one human line), failed
("job / step" of the first failure), evidence (the log line that decided it, or "").

Safety rules, in order:
  * only a run that ended in `failure` is healed (a cancel is a human decision);
  * a run superseded by a newer push on another commit is left alone (that run releases);
  * once `Publish release` succeeded nothing is rebuilt: a failed download check becomes a
    no-build `oklabs-verify-release` dispatch, anything else after publish is left alone;
  * a re-run happens only for a known transient failure and at most until max-attempts;
  * a known code/notary verdict is never re-run, an unknown failure is never re-run.
"""
from __future__ import annotations

import argparse
import json
import re
import sys

PUBLISH_STEP = "Publish release"
VERIFY_STEP = "Verify published release downloads"

# Real verdicts: re-running cannot change them. Checked before the transient list.
HARD_PATTERNS = [
    r"\.swift:\d+:\d+: error:",
    r"ended with status '(Invalid|Rejected)'",
    r"\*\* (ARCHIVE|BUILD|TEST) FAILED \*\*",
    r"Test Case .* failed",
    r"with \d+ failures? \(",
    r"error: (fork contract|upstream changed fork-owned path)",
    r"cannot read upstream version",
    r"expected exactly one VoiceInk Release configuration",
    r"code object is not signed at all",
    r"The signature of the binary is invalid",
    r"FAILED \(failures=\d+",
]

# Runner / network / Apple-service blips: the same commit passes on a re-run.
TRANSIENT_PATTERNS = [
    r"NSURLErrorDomain Code=-10(01|04|05|09)\b",
    r"The Internet connection appears to be offline",
    r"The network connection was lost",
    r"The request timed out",
    r"CloudKit's response is inconsistent",
    r"notarization of .* ended with status ''",
    r"notarytool submit failed",
    r"Resource busy",
    r"Could not resolve host",
    r"Connection (reset|refused|timed out)",
    r"Operation timed out",
    r"TLS handshake timeout",
    r"\b(HTTP|status|Error:?) ?(500|502|503|504)\b",
    r"(Bad Gateway|Service Unavailable|Gateway Time-?out)",
    r"lost communication with the server",
    r"runner has received a shutdown signal",
    r"has exceeded the maximum execution time",
    r"API rate limit exceeded",
    r"fatal: unable to access 'https://",
    r"Failed to download action",
    r"Unable to download metal toolchain",
]

_TS = re.compile(r"^(?:[^\t]*\t){2}\S+Z ?")


def _clean(line: str) -> str:
    """Drop the `job<TAB>step<TAB>timestamp` prefix of `gh run view --log-failed`."""
    return _TS.sub("", line).strip()[:300]


def match(log: str, patterns: list[str]) -> str:
    for line in log.splitlines():
        for pat in patterns:
            if re.search(pat, line):
                return _clean(line)
    return ""


def first_failure(jobs: list[dict]) -> tuple[str, dict | None, dict | None]:
    for job in jobs:
        if job.get("conclusion") not in ("failure", "timed_out"):
            continue
        for step in job.get("steps") or []:
            if step.get("conclusion") in ("failure", "timed_out"):
                return f"{job.get('name')} / {step.get('name')}", job, step
        return f"{job.get('name')}", job, None
    return "", None, None


def step_conclusion(jobs: list[dict], name: str) -> str:
    for job in jobs:
        for step in job.get("steps") or []:
            if step.get("name") == name:
                return step.get("conclusion") or ""
    return ""


def superseded_by(run: dict, runs: list[dict]) -> dict | None:
    for other in runs:
        if other.get("id") == run.get("id") or other.get("event") != "push":
            continue
        if other.get("head_sha") == run.get("head_sha"):
            continue
        if (other.get("created_at") or "") > (run.get("created_at") or ""):
            return other
    return None


def decide(run: dict, jobs: list[dict], log: str, runs: list[dict], max_attempts: int = 3) -> dict:
    failed, job, _step = first_failure(jobs)
    out = {"action": "none", "kind": "ignored", "reason": "", "failed": failed, "evidence": ""}

    if run.get("conclusion") != "failure":
        out["reason"] = f"run conclusion is {run.get('conclusion')!r}, only failures are healed"
        return out
    if not job:
        out["reason"] = "no failed job found"
        return out
    if job.get("name", "").startswith("Telegram"):
        out["reason"] = "only a Telegram job failed; nothing to rebuild"
        return out

    newer = superseded_by(run, runs)
    if newer:
        out.update(kind="superseded",
                   reason=f"newer push {str(newer.get('head_sha'))[:7]} has its own release run {newer.get('id')}")
        return out

    if step_conclusion(jobs, PUBLISH_STEP) == "success":
        if step_conclusion(jobs, VERIFY_STEP) in ("failure", "timed_out"):
            out.update(action="verify", kind="published",
                       reason="release was published; only the download check failed, re-checking without a rebuild")
        else:
            out.update(kind="published", reason="release was published; a later step failed, nothing to rebuild")
        return out

    hard = match(log, HARD_PATTERNS)
    if hard:
        out.update(kind="code", evidence=hard,
                   reason="a real build/test/notary verdict; a re-run cannot fix it, the code needs a fix")
        return out

    transient = match(log, TRANSIENT_PATTERNS)
    if not transient and not log.strip():
        transient = "(the failed job left no log: runner or service failure)"
    if not transient:
        out.update(kind="unknown", evidence=_last_error(log),
                   reason="failure is not in the known transient list; left for a human")
        return out

    attempt = int(run.get("run_attempt") or 1)
    if attempt >= max_attempts:
        out.update(kind="exhausted", evidence=transient,
                   reason=f"transient failure again on attempt {attempt}/{max_attempts}; stopping re-runs")
        return out
    out.update(action="rerun", kind="transient", evidence=transient,
               reason=f"transient failure; re-running failed jobs (attempt {attempt + 1}/{max_attempts})")
    return out


def _last_error(log: str) -> str:
    lines = [l for l in log.splitlines() if re.search(r"(?i)\berror\b|exit code", l)]
    return _clean(lines[-1]) if lines else ""


def _load(path: str):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--jobs", required=True)
    ap.add_argument("--log", required=True)
    ap.add_argument("--runs", required=True)
    ap.add_argument("--max-attempts", type=int, default=3)
    a = ap.parse_args(argv)
    run = _load(a.run)
    jobs = _load(a.jobs).get("jobs", [])
    runs = _load(a.runs).get("workflow_runs", [])
    with open(a.log, encoding="utf-8", errors="replace") as fh:
        log = fh.read()
    print(json.dumps(decide(run, jobs, log, runs, a.max_attempts), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
