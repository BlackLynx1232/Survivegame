#!/usr/bin/env python3
"""Train a small shared linear action ranker from local Dijkstra examples."""
import fcntl
import hashlib
import heapq
import json
import os
import random
import secrets
import stat
import sys

DIRECTIONS = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1),
              (-1, -1), (1, -1), (-1, 1), (1, 1)]


def features(tiles, goal, direction):
    x, y = DIRECTIONS[direction]
    gx, gy = goal
    at = lambda x, y: tiles[(y + 2) * 5 + x + 2]
    return (max(abs(gx), abs(gy)) - max(abs(gx-x), abs(gy-y)),
            abs(gx) + abs(gy) - abs(gx-x) - abs(gy-y),
            int(bool(x) and bool(y)), int(bool(at(2*x, 2*y))),
            int(bool(at(-y, x))) + int(bool(at(y, -x))),
            at(x, y) - 1)


def examples(seed=39117, count=1400):
    rng = random.Random(seed)
    result = []
    for _ in range(count):
        tiles = [0 if rng.random() < 0.26 else (2 if rng.random() < 0.15 else 1)
                 for _ in range(25)]
        tiles[12] = 1
        goal = rng.choice([p for p in ((x, y) for y in range(-2, 3)
                                       for x in range(-2, 3)) if p != (0, 0)])
        tiles[(goal[1]+2)*5+goal[0]+2] = 1
        dist = {goal: 0}
        queue = [(0, goal)]
        while queue:
            cost, (x, y) = heapq.heappop(queue)
            if cost != dist[(x, y)]:
                continue
            for dx, dy in DIRECTIONS[1:]:
                px, py = x-dx, y-dy
                if not (-2 <= px <= 2 and -2 <= py <= 2) or not tiles[(py+2)*5+px+2]:
                    continue
                step = (14 if dx and dy else 10) + 8*(tiles[(y+2)*5+x+2]-1)
                new = cost + step
                if new < dist.get((px, py), 10000):
                    dist[(px, py)] = new
                    heapq.heappush(queue, (new, (px, py)))
        candidates = []
        for d, (x, y) in enumerate(DIRECTIONS[1:], 1):
            if (x, y) in dist and tiles[(y+2)*5+x+2]:
                cost = dist[(x, y)] + (14 if x and y else 10) + 8*(tiles[(y+2)*5+x+2]-1)
                candidates.append((features(tiles, goal, d), cost))
        if candidates:
            best = min(cost for _, cost in candidates)
            result.append((candidates, best))
    return result


def train():
    data = examples()
    rng = random.Random(819)
    weights = [0.0] * 6
    total = [0.0] * 6
    steps = 0
    for _ in range(12):
        rng.shuffle(data)
        for candidates, best in data:
            score = lambda f: sum(a*b for a, b in zip(weights, f))
            predicted = max(candidates, key=lambda pair: score(pair[0]))
            if predicted[1] != best:
                target = max((p for p in candidates if p[1] == best), key=lambda p: score(p[0]))
                for i in range(6):
                    weights[i] += target[0][i] - predicted[0][i]
            for i in range(6):
                total[i] += weights[i]
            steps += 1
    return [round(v / steps, 6) for v in total]


def run(cache_dir):
    # Refuse shared or redirected cache directories and lock files.
    os.makedirs(cache_dir, mode=0o700, exist_ok=True)
    st = os.lstat(cache_dir)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.getuid() or st.st_mode & 0o077:
        raise ValueError("navigation cache directory must be private and owned by the user")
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
            if (model["source_sha256"] == digest and isinstance(w, list) and len(w) == 6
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
        print("Navigation training failed: " + str(error), file=sys.stderr)
        sys.exit(1)
