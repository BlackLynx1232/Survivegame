# Mob navigation

The Python trainer learns a six-feature first-step ranker on seeded 5×5
synthetic maps with Dijkstra labels. Rust supplies the C planner with a 9×9
snapshot of active world tiles: water, entities, boats, campfires, the player
and inactive or out-of-bounds tiles are blocked. Current walkable terrain has
uniform cost; the C interface also supports costlier tiles.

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
If the model is unavailable or the planner cannot propose a legal move, the
existing policy remains in effect; Rust rechecks the final destination.

This is bounded, stateless local planning, not global pathfinding. Walls larger
than the snapshot, blocked boundaries, moving obstacles or changing goals can
still cause oscillation or prevent progress. The trained ranker does not
override shorter routes and does not guarantee a globally optimal route.
