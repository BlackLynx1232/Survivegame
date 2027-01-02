import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "rust_engine/native/train_fire_avoidance.py"
SHARED = ROOT / "rust_engine/native/mob_learning.py"
FIRE = runpy.run_path(str(SCRIPT))


def source_digest(script, shared):
    """Same digest as mob_learning.source_digest: trainer, then shared module."""
    return hashlib.sha256(Path(script).read_bytes() + Path(shared).read_bytes()).hexdigest()


class FireAvoidanceTrainingTest(unittest.TestCase):
    def test_learns_reproducibly_and_beats_distance_baseline(self):
        weights = FIRE["train"]()
        self.assertEqual(weights, FIRE["train"]())
        self.assertNotEqual(weights, [0] * 8)
        examples = FIRE["examples"](777, 800)

        def accuracy(w):
            return sum(max(candidates, key=lambda p: sum(a * b for a, b in zip(w, p[0])))[1] == best
                       for candidates, best in examples)

        self.assertGreater(accuracy(weights), accuracy([1, 0, 0, 0, 0, 0, 0, 0]))
        self.assertGreater(accuracy(weights), accuracy([0] * 8))

    def test_trained_weights_match_rust_defaults(self):
        text = (ROOT / "rust_engine/src/game/mod.rs").read_text(encoding="utf-8")
        match = re.search(r"DEFAULT_FIRE_WEIGHTS: \[f64; 8\] =\s*\[([^\]]+)\]", text)
        self.assertIsNotNone(match)
        defaults = [float(value) for value in match.group(1).split(",")]
        self.assertEqual(defaults, FIRE["train"]())

    def test_cache_reuse_invalidation_and_concurrent_trainers(self):
        fixture = ROOT / "rust_engine" / "target" / ("fire-fixture-" + str(os.getpid()))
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
            self.assertEqual(len(json.loads(first)["weights"]), 8)
            mtime = path.stat().st_mtime_ns
            subprocess.run(cmd, check=True, timeout=30)
            self.assertEqual(path.stat().st_mtime_ns, mtime)
            script.write_bytes(script.read_bytes() + b"\n# changed fire trainer\n")
            subprocess.run(cmd, check=True, timeout=30)
            second = json.loads(path.read_bytes())
            self.assertNotEqual(second["source_sha256"], json.loads(first)["source_sha256"])
            self.assertEqual(second["source_sha256"], source_digest(script, shared))
        finally:
            shutil.rmtree(fixture)


if __name__ == "__main__":
    unittest.main()
