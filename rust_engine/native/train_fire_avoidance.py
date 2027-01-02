#!/usr/bin/env python3
"""Train a small shared linear fire-avoidance ranker for hostile mobs.

Hostile mobs are hostile to the player, so they must leave the lit area of a
campfire or the player's torch. The model scores the eight legal step
directions from geometric features; the C policy (survive_hostile_fire_decide
in rust_engine/native/mob_ai.c) applies the ready weights and smooths the
behaviour (strict light class, hysteresis) to keep movement calm. Feature layout
and tie-breaking must match the C code.

Training runs once per Python change: the weights are cached by mob_learning.py
and reused by the engine until a Python source changes.
"""
import os
import random
import sys

# Изолированный режим (-I) не добавляет каталог скрипта в sys.path, поэтому
# общий модуль обучения подключается явно.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mob_learning

DIRECTIONS = [(0, 0), (-1, 0), (1, 0), (0, -1), (0, 1),
              (-1, -1), (1, -1), (-1, 1), (1, 1)]
OPPOSITE = {0: 0, 1: 2, 2: 1, 3: 4, 4: 3, 5: 8, 8: 5, 6: 7, 7: 6}
FEATURES = mob_learning.FEATURES
TRAIN_SEED = 1031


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
    return mob_learning.perceptron(examples(), seed=TRAIN_SEED)


def run(cache_dir):
    return mob_learning.run(__file__, cache_dir, "fire avoidance", train)


if __name__ == "__main__":
    mob_learning.main(sys.argv, "Fire avoidance", run)
