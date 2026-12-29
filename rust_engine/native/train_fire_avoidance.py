#!/usr/bin/env python3
"""Train a small shared linear fire-avoidance ranker for hostile mobs.

Hostile mobs are hostile to the player, so they must leave the lit area of a
campfire or the player's torch. The model scores the eight legal step
directions from geometric features; the C policy (survive_hostile_fire_decide
in rust_engine/native/mob_ai.c) applies the ready weights and smooths the
behaviour (strict light class, hysteresis) to keep movement calm. Feature
layout and tie-breaking must match the C code.
"""
import fcntl
import hashlib
import json
import os
import random
import secrets
import stat
import sys

DIRECTIONS = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1),
              (-1, -1), (1, -1), (-1, 1), (1, 1)]
OPPOSITE = {0: 0, 1: 2, 2: 1, 3: 4, 4: 3, 5: 8, 8: 5, 6: 7, 7: 6}
FEATURES = 8


def sign(value):
    return (value > 0) - (value < 0)


def features(dx, dy, radius, prev_dir, direction):
    """Geometric features of one step; higher is better after training."""
    mx, my = DIRECTIONS[direction]
    before_cheb = max(abs(dx), abs(dy))
    after_x, after_y = dx - mx, dy - my
    after_cheb = max(abs(after_x), abs(after_y))
    before_manh = abs(dx) + abs(dy)
    after_manh = abs(after_x) + abs(after_y)
    still_lit = after_cheb <= radius
    leaves_lit = after_cheb > radius and before_cheb <= radius
    return (after_cheb - before_cheb,
            after_manh - before_manh,
            1 if still_lit else 0,
            1 if leaves_lit else 0,
            -(mx * sign(dx) + my * sign(dy)),
            1 if mx and my else 0,
            1 if prev_dir and direction == prev_dir else 0,
            1 if prev_dir and direction == OPPOSITE[prev_dir] else 0)


def oracle_utility(dx, dy, radius, prev_dir, direction):
    """Teacher rule: leave the light, then keep calm and steady steps."""
    f = features(dx, dy, radius, prev_dir, direction)
    return 100 * f[0] + 12 * f[1] - 30 * f[2] + 25 * f[3] + 3 * f[4] - 2 * f[5] + 6 * f[6] - 5 * f[7]


def examples(seed=27183, count=1400):
    rng = random.Random(seed)
    result = []
    for _ in range(count):
        dx = rng.randint(-6, 6)
        dy = rng.randint(-6, 6)
        if dx == 0 and dy == 0:
            dx = rng.choice([-1, 1])
        radius = rng.choice([3, 4, 5])
        prev_dir = rng.randint(0, 8)
        mask = rng.randint(1, 255)
        candidates = []
        for direction in range(1, 9):
            if not (mask & (1 << (direction - 1))):
                continue
            candidates.append((features(dx, dy, radius, prev_dir, direction),
                               oracle_utility(dx, dy, radius, prev_dir, direction)))
        if candidates:
            best = max(score for _, score in candidates)
            result.append((candidates, best))
    return result


def train():
    data = examples()
    rng = random.Random(1031)
    weights = [0.0] * FEATURES
    total = [0.0] * FEATURES
    steps = 0
    for _ in range(12):
        rng.shuffle(data)
        for candidates, best in data:
            def score(vector):
                return sum(a * b for a, b in zip(weights, vector))

            predicted = max(candidates, key=lambda pair: score(pair[0]))
            if predicted[1] != best:
                target = max((p for p in candidates if p[1] == best), key=lambda p: score(p[0]))
                for i in range(FEATURES):
                    weights[i] += target[0][i] - predicted[0][i]
            for i in range(FEATURES):
                total[i] += weights[i]
            steps += 1
    return [round(v / steps, 6) for v in total]


def run(cache_dir):
    # Refuse shared or redirected cache directories and lock files.
    os.makedirs(cache_dir, mode=0o700, exist_ok=True)
    st = os.lstat(cache_dir)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077:
        raise ValueError("fire avoidance cache directory must be private and owned by the user")
    digest = hashlib.sha256(open(__file__, "rb").read()).hexdigest()
    lock = os.open(os.path.join(cache_dir, "training.lock"),
                   os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        path = os.path.join(cache_dir, "model.json")
        try:
            fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
            with os.fdopen(fd, "r", encoding="utf-8") as src:
                if not stat.S_ISREG(os.fstat(src.fileno()).st_mode):
                    raise ValueError("model is not a regular file")
                text = src.read(4097)
            if len(text) > 4096:
                raise ValueError("model too large")
            model = json.loads(text)
            w = model["weights"]
            if (model["source_sha256"] == digest and isinstance(w, list)
                    and len(w) == FEATURES
                    and all(type(v) in (float, int) and abs(v) <= 10000 for v in w)):
                return
        except (OSError, ValueError, KeyError, TypeError):
            pass
        weights = train()
        if hashlib.sha256(open(__file__, "rb").read()).hexdigest() != digest:
            raise RuntimeError("training script changed during training")
        payload = json.dumps({"source_sha256": digest, "weights": weights}, allow_nan=False)
        name = os.path.join(cache_dir, ".model-" + secrets.token_hex(16))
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
    finally:
        os.close(lock)


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2 or not os.path.isabs(sys.argv[1]):
            raise ValueError("expected an absolute cache directory")
        try:
            os.nice(10)
        except OSError:
            pass
        run(sys.argv[1])
    except Exception as error:
        print("Fire avoidance training failed: " + str(error), file=sys.stderr)
        sys.exit(1)
