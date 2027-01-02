import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "rust_engine/native/train_navigation.py"
SHARED = ROOT / "rust_engine/native/mob_learning.py"
NAV = runpy.run_path(str(SCRIPT))


def source_digest(script, shared):
    """Same digest as mob_learning.source_digest: trainer, then shared module."""
    return hashlib.sha256(Path(script).read_bytes() + Path(shared).read_bytes()).hexdigest()


class NavigationTrainingTest(unittest.TestCase):
    def test_learns_reproducibly_and_beats_progress_baseline(self):
        weights = NAV["train"]()
        self.assertEqual(weights, NAV["train"]())
        self.assertNotEqual(weights, [0] * 8)
        examples = NAV["examples"](991, 600)

        def accuracy(w):
            return sum(max(candidates, key=lambda p: sum(a*b for a, b in zip(w, p[0])))[1] == best
                       for candidates, best in examples)

        self.assertGreater(accuracy(weights), accuracy([1, 0, 0, 0, 0, 0, 0, 0]))

    def test_cache_reuse_invalidation_and_concurrent_trainers(self):
        # A private, explicitly owned fixture under the build tree, not the user's cache.
        fixture = ROOT / "rust_engine" / "target" / ("navigation-fixture-" + str(os.getpid()))
        fixture.mkdir(mode=0o700)
        try:
            script = fixture / "train.py"
            script.write_bytes(SCRIPT.read_bytes())
            shared = fixture / "mob_learning.py"
            shared.write_bytes(SHARED.read_bytes())
            cache = fixture / "cache"
            cmd = [sys.executable, "-I", str(script), str(cache)]
            processes = [subprocess.Popen(cmd) for _ in range(2)]
            for process in processes:
                self.assertEqual(process.wait(timeout=30), 0)
            path = cache / "model.json"
            first = path.read_bytes()
            self.assertEqual(json.loads(first)["source_sha256"], source_digest(script, shared))
            mtime = path.stat().st_mtime_ns
            subprocess.run(cmd, check=True, timeout=30)
            self.assertEqual(path.stat().st_mtime_ns, mtime)
            # Правка общего модуля обучения тоже сбрасывает кэш весов.
            shared.write_bytes(shared.read_bytes() + b"\n# changed shared module\n")
            subprocess.run(cmd, check=True, timeout=30)
            refreshed = json.loads(path.read_bytes())
            self.assertNotEqual(refreshed["source_sha256"], json.loads(first)["source_sha256"])
            self.assertEqual(refreshed["source_sha256"], source_digest(script, shared))
            script.write_bytes(script.read_bytes() + b"\n# changed trainer\n")
            subprocess.run(cmd, check=True, timeout=30)
            second = json.loads(path.read_bytes())
            self.assertNotEqual(second["source_sha256"], refreshed["source_sha256"])
            self.assertEqual(second["source_sha256"], source_digest(script, shared))
        finally:
            shutil.rmtree(fixture)


if __name__ == "__main__":
    unittest.main()
