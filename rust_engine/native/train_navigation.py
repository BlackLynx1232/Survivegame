#!/usr/bin/env python3
"""Train a small shared linear action ranker from local Dijkstra examples.

The feature layout and tie-breaking order must match rust_engine/native/mob_ai.c.
Training runs once per Python change: the weights are cached by mob_learning.py,
and the C policy (survive_navigation_decide) consumes them at runtime.
"""
import heapq
import os
import random
import sys

# Изолированный режим (-I) не добавляет каталог скрипта в sys.path, поэтому
# общий модуль обучения подключается явно.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mob_learning

DIRECTIONS = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1),
              (-1, -1), (1, -1), (-1, 1), (1, 1)]
RADIUS = 4
SIZE = 9
CENTER = RADIUS * SIZE + RADIUS
CELLS = SIZE * SIZE
FEATURES = mob_learning.FEATURES
TRAIN_SEED = 819


def tile_at(tiles, x, y):
    if abs(x) > RADIUS or abs(y) > RADIUS:
        return 0
    return tiles[(y + RADIUS) * SIZE + x + RADIUS]


def features(tiles, goal, direction):
    x, y = DIRECTIONS[direction]
    gx = max(-2, min(2, goal[0]))
    gy = max(-2, min(2, goal[1]))
    ax, ay = abs(gx), abs(gy)
    bx, by = abs(gx - x), abs(gy - y)
    openness = sum(1 for dy in (-1, 0, 1) for dx in (-1, 0, 1)
                   if (dx or dy) and tile_at(tiles, x + dx, y + dy))
    return (max(ax, ay) - max(bx, by),
            ax + ay - bx - by,
            int(bool(x) and bool(y)),
            int(bool(tile_at(tiles, 2 * x, 2 * y))),
            int(bool(tile_at(tiles, -y, x))) + int(bool(tile_at(tiles, y, -x))),
            tile_at(tiles, x, y) - 1,
            openness,
            int(bool(tile_at(tiles, 3 * x, 3 * y))))


def examples(seed=39117, count=1400):
    rng = random.Random(seed)
    result = []
    for _ in range(count):
        tiles = [0 if rng.random() < 0.26 else (2 if rng.random() < 0.15 else 1)
                 for _ in range(CELLS)]
        tiles[CENTER] = 1
        goal = rng.choice([p for p in ((x, y) for y in range(-2, 3)
                                       for x in range(-2, 3)) if p != (0, 0)])
        tiles[(goal[1] + RADIUS) * SIZE + goal[0] + RADIUS] = 1
        dist = {goal: 0}
        queue = [(0, goal)]
        while queue:
            cost, (x, y) = heapq.heappop(queue)
            if cost != dist[(x, y)]:
                continue
            for dx, dy in DIRECTIONS[1:]:
                px, py = x - dx, y - dy
                if abs(px) > RADIUS or abs(py) > RADIUS:
                    continue
                tile = tiles[(py + RADIUS) * SIZE + px + RADIUS]
                if not tile:
                    continue
                step = (14 if dx and dy else 10) + 8 * (tile - 1)
                new = cost + step
                if new < dist.get((px, py), 10000):
                    dist[(px, py)] = new
                    heapq.heappush(queue, (new, (px, py)))
        candidates = []
        for d, (x, y) in enumerate(DIRECTIONS[1:], 1):
            tile = tile_at(tiles, x, y)
            if (x, y) in dist and tile:
                cost = dist[(x, y)] + (14 if x and y else 10) + 8 * (tile - 1)
                candidates.append((features(tiles, goal, d), cost))
        if candidates:
            best = min(cost for _, cost in candidates)
            result.append((candidates, best))
    return result


def train():
    return mob_learning.perceptron(examples(), seed=TRAIN_SEED)


def run(cache_dir):
    return mob_learning.run(__file__, cache_dir, "navigation", train)


if __name__ == "__main__":
    mob_learning.main(sys.argv, "Navigation", run)
