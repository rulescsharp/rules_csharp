import copy
import os
import unittest
from unittest import mock

import rerun_unstarted as rr

CAPACITY = "The job was not acquired by Runner of type hosted even after multiple attempts"


def job(id, name, conclusion, steps=0):
    return {"id": id, "name": name, "conclusion": conclusion, "steps": [{}] * steps}


class RerunTest(unittest.TestCase):
    def setUp(self):
        self.run = {
            "id": 10, "status": "completed", "conclusion": "failure", "run_attempt": 1,
            "head_branch": "main", "head_sha": "abc", "event": "push", "workflow_id": 5,
            "head_repository": {"full_name": "owner/repo"},
        }
        self.jobs = [
            job(1, "Test (ubuntu-latest)", "success", 10),
            job(2, "Test (macos-latest)", "cancelled"),
            job(3, "Reproducible outputs across OSes", "skipped"),
        ]
        self.annotations = {2: [{"message": CAPACITY}], 4: [{"message": CAPACITY}]}
        self.head = "abc"
        self.newer = []
        self.posts = []

    def api(self, path, method="GET"):
        prefix = "repos/owner/repo/"
        self.assertTrue(path.startswith(prefix), path)
        p = path[len(prefix):]
        if method == "POST":
            self.posts.append(p)
            return None
        if p == "actions/runs/10":
            return copy.deepcopy(self.run)
        if p.startswith("git/ref/heads/"):
            return None if self.head is None else {"object": {"sha": self.head}}
        if p.startswith("actions/workflows/5/runs?"):
            return {"workflow_runs": self.newer}
        if p.startswith("actions/runs/10/attempts/"):
            return {"jobs": self.jobs}
        if p.startswith("check-runs/"):
            return self.annotations.get(int(p.split("/")[1]), [])
        raise AssertionError(p)

    def execute(self, attempt=1):
        env = {"GITHUB_REPOSITORY": "owner/repo", "RUN_ID": "10", "RUN_ATTEMPT": str(attempt)}
        with mock.patch.dict(os.environ, env), mock.patch.object(rr, "api", self.api):
            rr.main()
        return self.posts

    def test_capacity_cancellation(self):
        self.jobs.append(job(4, "Reproducible outputs (macos-latest)", "cancelled"))
        self.assertEqual(self.execute(), ["actions/runs/10/rerun-failed-jobs"])

    def test_real_failure_is_not_retried(self):
        self.jobs.append(job(5, "Test (windows-latest)", "failure", 10))
        self.assertEqual(self.execute(), ["actions/jobs/2/rerun"])

    def test_no_retry(self):
        cases = {
            "superseded": lambda: setattr(self, "head", "def"),
            "deleted branch": lambda: setattr(self, "head", None),
            "newer run": lambda: self.newer.append(dict(self.run, id=11)),
            "manual cancellation": lambda: self.annotations.update({2: []}),
            "cancelled run": lambda: self.run.update(conclusion="cancelled"),
            "started job": lambda: self.jobs[1].update(steps=[{}]),
            "already rerun": lambda: self.run.update(run_attempt=2),
            "in progress": lambda: self.run.update(status="in_progress"),
            "successful run": lambda: self.run.update(conclusion="success"),
            "test failure": lambda: self.jobs[1].update(conclusion="failure", steps=[{}]),
        }
        for name, change in cases.items():
            with self.subTest(name):
                self.setUp()
                change()
                self.assertEqual(self.execute(), [])

    def test_attempt_limit(self):
        self.run["run_attempt"] = 3
        self.assertEqual(self.execute(attempt=3), [])


if __name__ == "__main__":
    unittest.main()
