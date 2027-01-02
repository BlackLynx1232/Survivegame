# Mob navigation

The Python trainer learns an eight-feature first-step ranker on seeded 9×9
synthetic maps with Dijkstra labels. Rust supplies the C planner with a 9×9
snapshot of active world tiles: water, entities, boats, campfires, the player
and inactive or out-of-bounds tiles are blocked. Current walkable terrain has
uniform cost; the C interface also supports costlier tiles.

Features beyond goal progress, diagonal steps, lookahead and side clearance:
openness of the destination cell's eight neighbours (less wall-hugging and
dead-end entry) and a three-step forward lookahead (prefers corridors that
continue instead of oscillating at corners).

C runs Dijkstra with a fixed maximum of 81 settled nodes and 81² minimum-node
checks per decision. Orthogonal, diagonal and costly-tile step costs are 10,
14 and 8 extra respectively, matching the trainer. The endpoint is the
reachable tile closest to the goal; for a goal outside the snapshot, reachable
boundary tiles are preferred. Among equal-distance endpoints the least-cost
route wins. Learned first-step scores break equal-cost route ties; remaining
ties are resolved deterministically. The planner permits diagonal corner
crossing, matching existing movement rules.

Rust restricts the first step to legal destinations, and frightened animals
may only step farther from the player. Hostile adjacent attacks take priority.
Animals now keep a persistent wander target for several ticks instead of
re-rolling a random direction every tick, so grazing, roaming and fleeing are
less chaotic and more goal-directed. If the trained model is unavailable,
Rust falls back to the built-in trained defaults matching the same feature
layout; the Python source digest in the cache invalidates old six-feature
models automatically and retrains on the next opened world.

This is bounded, stateless local planning, not global pathfinding. Walls larger
than the snapshot, blocked boundaries, moving obstacles or changing goals can
still cause oscillation or prevent progress. The trained ranker does not
override shorter routes and does not guarantee a globally optimal route.

## Fire avoidance model

The second Python trainer (`train_fire_avoidance.py`) learns the hostile
fire-avoidance policy: when a hostile mob is inside the lit/fear radius of a
lit campfire or of the player holding a torch, it must leave the light. The
model is an eight-feature linear ranker over the eight candidate step
directions: Chebyshev distance gain, Manhattan distance gain, whether the
destination stays inside the lit radius, whether the step leaves the lit
radius, how many axes move directly away from the light, diagonal flag,
continuation of the previous direction and reversal of the previous direction.
Training examples are synthetic random scenarios with an oracle teacher
(leave the light, keep calm steady steps) and an averaged perceptron; weights
are cached under `$XDG_CACHE_HOME/survive/fire_avoidance` (private directory,
exclusive lock and source invalidation, all shared with navigation) and loaded
by `lib/fire_avoidance.rb` into the engine via `SurviveEngine.set_fire_model`.

## Shared training module and cache

Both trainers import `mob_learning.py`, which holds the averaged perceptron,
the private cache directory, the `flock` lock, the atomic model replace and
`source_digest` — the SHA-256 of the trainer script followed by
`mob_learning.py`. Editing either Python file invalidates the cached model;
nothing else does.

Python is therefore used once per Python change. The Ruby worker
(`lib/mob_navigation.rb`) computes the same digest and, when the cached model
already matches it (private directory, regular file, eight finite weights), it
installs the weights directly — no Python process is started while the game
runs. Only a missing or stale cache spawns the trainer, which then retrains
under the lock.

The C policy `survive_hostile_fire_decide` (`mob_ai.c`) takes the ready
weights and optimises behaviour to avoid chaotic movement: while the mob is
inside the light it must take a step that increases the distance from the
threat; staying outside the lit zone always beats entering it; the trained
model ranks the remaining candidates; near-equal scores fall back to gain,
orthogonality and deterministic order; and hysteresis keeps the previous
direction (stored per mob as `last_dir` and persisted) while its light class
and radial gain are not worse than the best candidate, so the mob escapes
steadily instead of dithering. If the trained model is unavailable, Rust uses
`DEFAULT_FIRE_WEIGHTS` matching the current trainer output (a Python test
verifies they stay in sync). Outside the lit zone Rust keeps its chase
planner and simply disallows stepping into lit tiles; hostile spawns are also
kept outside lit zones.

## Sleep fast-forward

While the player sleeps in a tent, the engine skips the night in a single
`sleep` action instead of ticking the world frame by frame. Existing animals
and hostiles are relocated by `mob_sleep_shift` (`rust_engine/src/game/ai.rs`),
which simulates the whole skipped duration in one pass over a 9×9 local
passability snapshot (animals wander, hostiles approach the tent, the player
tile stays blocked). It is a game-rule simulation without trained weights, so
it lives in Rust, not in the C AI module. Rust applies the returned
destination as a teleport and updates tile occupancy sequentially, so no mobs
overlap. The cost depends only on the step count clamped to
`SLEEP_SHIFT_MAX_STEPS` (4096), keeping the frame budget untouched; no mobs
spawn during the skipped interval, and after waking the usual dawn rules apply
to hostiles.
