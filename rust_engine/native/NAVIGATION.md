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
layout; the Python script digest in the cache invalidates old six-feature
models automatically and retrains on the next opened world.

This is bounded, stateless local planning, not global pathfinding. Walls larger
than the snapshot, blocked boundaries, moving obstacles or changing goals can
still cause oscillation or prevent progress. The trained ranker does not
override shorter routes and does not guarantee a globally optimal route.
