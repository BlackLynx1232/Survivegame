"""Shared offline-training machinery for the mob AI weight models.

Only the *training* of the two models lives in Python:

* ``train_navigation.py`` fits the compass/Dijkstra navigation ranker,
  ``train_fire_avoidance.py`` fits the fire-avoidance ranker;
* both build their own features/examples, then reuse the averaged perceptron,
  the private cache directory, the ``flock`` lock, the atomic model replace and
  the source digest implemented here;
* the C policies in ``rust_engine/native/mob_ai.c`` consume the stored weights
  and the Rust engine never calls Python while the game runs.

The cache is invalidated when *any* Python source participating in training
changes: ``source_digest`` hashes the trainer script followed by this module.
The Ruby worker (``lib/mob_navigation.rb``) computes the very same digest, so a
valid cached model is installed without starting Python at all.
"""
import fcntl
import hashlib
import json
import os
import random
import secrets
import stat
import sys

FEATURES = 8
EPOCHS = 12
MAX_MODEL_BYTES = 4096


def source_digest(script_path):
    """SHA-256 of the trainer script followed by this shared module."""
    digest = hashlib.sha256()
    for path in (script_path, os.path.abspath(__file__)):
        with open(path, "rb") as handle:
            digest.update(handle.read())
    return digest.hexdigest()


def _score(weights, vector):
    return sum(a * b for a, b in zip(weights, vector))


def perceptron(examples, features=FEATURES, seed=0, epochs=EPOCHS):
    """Averaged perceptron over ranked candidate lists.

    ``examples`` is a list of ``(candidates, best_cost)`` pairs where every
    candidate is ``(feature_vector, cost)``. Returns the rounded average
    weights; the result is deterministic for a fixed seed and input order.
    """
    rng = random.Random(seed)
    weights = [0.0] * features
    total = [0.0] * features
    steps = 0
    for _ in range(epochs):
        rng.shuffle(examples)
        for candidates, best in examples:
            predicted = max(candidates, key=lambda pair: _score(weights, pair[0]))
            if predicted[1] != best:
                target = max((pair for pair in candidates if pair[1] == best),
                             key=lambda pair: _score(weights, pair[0]))
                for i in range(features):
                    weights[i] += target[0][i] - predicted[0][i]
            for i in range(features):
                total[i] += weights[i]
            steps += 1
    return [round(value / steps, 6) for value in total]


def _cached_weights(path, digest, features):
    """Weights from a valid cache entry, or None when the model must be trained."""
    try:
        flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
        fd = os.open(path, flags)
        with os.fdopen(fd, "r", encoding="utf-8") as src:
            if not stat.S_ISREG(os.fstat(src.fileno()).st_mode):
                raise ValueError("model is not a regular file")
            text = src.read(MAX_MODEL_BYTES + 1)
        if len(text) > MAX_MODEL_BYTES:
            raise ValueError("model too large")
        model = json.loads(text)
        weights = model["weights"]
        if (model["source_sha256"] == digest and isinstance(weights, list)
                and len(weights) == features
                and all(type(value) in (float, int) and abs(value) <= 10000
                        for value in weights)):
            return weights
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def _store(path, payload):
    """Writes the model through a private temporary file and an atomic rename."""
    name = os.path.join(os.path.dirname(path), ".model-" + secrets.token_hex(16))
    fd = os.open(name, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as dst:
            dst.write(payload)
            dst.flush()
            os.fsync(dst.fileno())
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def run(script_path, cache_dir, label, train, features=FEATURES):
    """Trains and caches the model, or returns immediately on a valid cache.

    The cache directory must be private and owned by the current user; the
    lock serialises concurrent game starts, so only one process trains.
    """
    os.makedirs(cache_dir, mode=0o700, exist_ok=True)
    info = os.lstat(cache_dir)
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ValueError(label + " cache directory must be private and owned by the user")
    digest = source_digest(script_path)
    lock = os.open(os.path.join(cache_dir, "training.lock"),
                   os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        path = os.path.join(cache_dir, "model.json")
        if _cached_weights(path, digest, features) is not None:
            return False
        weights = train()
        if source_digest(script_path) != digest:
            raise RuntimeError("training script changed during training")
        payload = json.dumps({"source_sha256": digest, "weights": weights}, allow_nan=False)
        _store(path, payload)
        return True
    finally:
        os.close(lock)


def main(argv, label, run_training):
    """Command line entry shared by both trainers (``python3 -I trainer.py cache``)."""
    try:
        if len(argv) != 2 or not os.path.isabs(argv[1]):
            raise ValueError("expected an absolute cache directory")
        try:
            os.nice(10)
        except OSError:
            pass
        run_training(argv[1])
    except Exception as error:
        print(label + " training failed: " + str(error), file=sys.stderr)
        sys.exit(1)
