# Reruns CI jobs that GitHub cancelled because no hosted runner picked them up.
import json
import os
import subprocess
import sys
from urllib.parse import quote

MAX_ATTEMPTS = 3


def api(path, method="GET"):
    p = subprocess.run(["gh", "api", "--method", method, path], capture_output=True, text=True)
    if p.returncode:
        if method == "GET" and "/git/ref/heads/" in path and "HTTP 404" in p.stderr:
            return None
        sys.exit(f"{path}: {p.stderr.strip()}")
    return json.loads(p.stdout) if p.stdout.strip() else None


def all_pages(path, key=None):
    result = []
    page = 1
    while True:
        sep = "&" if "?" in path else "?"
        data = api(f"{path}{sep}per_page=100&page={page}")
        items = data[key] if key else data
        result.extend(items)
        if len(items) < 100:
            return result
        page += 1


def main():
    base = "repos/" + os.environ["GITHUB_REPOSITORY"]
    run_id = int(os.environ["RUN_ID"])
    attempt = int(os.environ["RUN_ATTEMPT"])
    run = api(f"{base}/actions/runs/{run_id}")
    if (run["status"] != "completed" or run["conclusion"] != "failure"
            or run["run_attempt"] != attempt or attempt >= MAX_ATTEMPTS):
        return

    head_repo = (run.get("head_repository") or {}).get("full_name")
    branch = run.get("head_branch")
    if not head_repo or not branch:
        return
    ref = api(f"repos/{head_repo}/git/ref/heads/{quote(branch, safe='/')}")
    if not ref or ref["object"]["sha"] != run["head_sha"]:
        print(f"Run {run_id} is no longer at the head of {branch}, leaving it alone.")
        return
    recent = api(f"{base}/actions/workflows/{run['workflow_id']}/runs?branch={quote(branch, safe='')}&per_page=20")
    for other in recent["workflow_runs"]:
        if (other["id"] > run_id and other["event"] == run["event"]
                and (other.get("head_repository") or {}).get("full_name") == head_repo):
            print(f"Run {run_id} was superseded by run {other['id']}, leaving it alone.")
            return

    jobs = all_pages(f"{base}/actions/runs/{run_id}/attempts/{attempt}/jobs", "jobs")
    retry = []
    other_failures = []
    for job in jobs:
        if job["conclusion"] in ("success", "skipped", "neutral"):
            continue
        if job["conclusion"] == "cancelled" and not job.get("steps"):
            annotations = all_pages(f"{base}/check-runs/{job['id']}/annotations")
            if any(a["message"].startswith("The job was not acquired by Runner") for a in annotations):
                retry.append(job)
                continue
        other_failures.append(job)
    if not retry:
        return

    if other_failures:
        # Keep real failures red. If more than one job needs a runner, the next
        # completed attempt reruns the next one.
        job = retry[0]
        print(f"Rerunning {job['name']} in run {run_id}")
        api(f"{base}/actions/jobs/{job['id']}/rerun", "POST")
    else:
        print(f"Rerunning {', '.join(j['name'] for j in retry)} in run {run_id}")
        api(f"{base}/actions/runs/{run_id}/rerun-failed-jobs", "POST")


if __name__ == "__main__":
    main()
