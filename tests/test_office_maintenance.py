import os
from pathlib import Path
import sys
import tempfile
import time
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"office"))
from vpcc_office.services.maintenance import collect_plan, apply_plan, DAY


class MaintenanceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.now = time.time()+60*DAY

    def tearDown(self):
        self.temp.cleanup()

    def create(self, name, content=b"diagnostic"):
        path = self.root/name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        return path

    def test_cleanup_only_diagnostics(self):
        log = self.create("CENMAudit/logs/run-old.jsonl")
        protected = [self.create(name) for name in (
            "CENMAudit/signing-journal/old.json", "CENMAudit/progress/old.json",
            "CENMAudit/BaoCao/old.csv", "CENMScan-backup/history/old.json",
            "CENMScan-backup/logs/cenm-check-old.csv", "office/main.py",
            "CENMAudit/temp/browser/cache", "CENMAudit/browsers/engine.exe")]
        test = self.create("tests/results/old-fixture/profile/cache")
        plan = collect_plan(self.root, now=self.now)
        self.assertEqual([p.path for p in plan["candidates"]], [log])
        result = apply_plan(plan)
        self.assertEqual(result["removed"], 1)
        self.assertTrue(all(p.exists() for p in protected))
        self.assertTrue(test.exists())
        result = apply_plan(collect_plan(self.root, include_tests=True, now=self.now))
        self.assertEqual(result["removed"], 1)
        self.assertFalse(test.exists())

    def test_recent_and_changed_files_are_kept(self):
        log = self.create("CENMAudit/logs/run-current.jsonl")
        self.assertEqual(collect_plan(self.root)["candidates"], [])
        plan = collect_plan(self.root, now=self.now)
        log.write_bytes(b"now writing new data")
        result = apply_plan(plan)
        self.assertEqual(result["removed"], 0)
        self.assertEqual(result["skipped"], 1)
        self.assertTrue(log.exists())

    def test_budget_uses_oldest_and_protects_recent(self):
        from vpcc_office.services.maintenance import Candidate, _evict
        old = Candidate(Path("old"), self.root, 100, 0, 0, self.now-10*DAY, "logs")
        newer = Candidate(Path("newer"), self.root, 100, 0, 0, self.now-3*DAY, "logs")
        recent = Candidate(Path("active"), self.root, 100, 0, 0, self.now-10, "logs")
        self.assertEqual(_evict([newer, recent, old], 30, 200, self.now), [old])
        self.assertEqual(_evict([recent], 30, 1, self.now), [])


if __name__ == "__main__":
    unittest.main()
