#ifndef SURVIVE_MOB_AI_H
#define SURVIVE_MOB_AI_H

#include <stdint.h>

enum survive_mob_direction {
    SURVIVE_MOB_STAY = 0,
    SURVIVE_MOB_LEFT = 1,
    SURVIVE_MOB_RIGHT = 2,
    SURVIVE_MOB_UP = 3,
    SURVIVE_MOB_DOWN = 4,
    SURVIVE_MOB_UP_LEFT = 5,
    SURVIVE_MOB_UP_RIGHT = 6,
    SURVIVE_MOB_DOWN_LEFT = 7,
    SURVIVE_MOB_DOWN_RIGHT = 8
};

/*
 * dx_player and dy_player are the player's coordinates minus the animal's;
 * positive x points right and positive y points down. When scared is nonzero,
 * flee away on both axes where possible, or stay if both displacements are
 * zero. The caller tracks fear and checks terrain. Otherwise choose any of
 * the eight directions or stay.
 */
int32_t survive_mob_decide(int32_t dx_player, int32_t dy_player,
                           uint32_t scared, uint32_t random_value);

/* A frightened animal never grazes; terrain eligibility is checked by Rust. */
int32_t survive_mob_graze(uint32_t scared, uint32_t random_value);

/*
 * Available directions are bits 1..8 of passable, checked by the engine.
 * Returns a direction, 0 to wait, or 9 to attack an adjacent player.
 * random_value breaks ties deterministically.
 */
int32_t survive_hostile_decide(int32_t dx_player, int32_t dy_player,
                               uint32_t passable, uint32_t random_value);

/*
 * 9x9 row-major local vision centered on the mob: 0 blocked, 1 normal,
 * 2 costly terrain. Dijkstra explores at most 81 tiles and selects the
 * reachable tile closest to the goal (on the boundary for distant goals),
 * then the least-cost route; the eight
 * trained weights rank equal-cost first steps. The passable mask applies to
 * the first step, allowing callers to enforce additional flee constraints.
 * The goal is a signed displacement and may be outside the vision window.
 * This is bounded local planning, not a guarantee of global reachability.
 */
#define SURVIVE_NAV_RADIUS 4
#define SURVIVE_NAV_SIZE 9
#define SURVIVE_NAV_CELLS 81
int32_t survive_navigation_decide(const uint8_t *tiles, int32_t goal_x,
                                  int32_t goal_y, const double *weights,
                                  uint32_t passable, uint32_t random_value);

/*
 * Fire avoidance for a hostile mob. dx and dy are the nearest fire/light
 * source minus the mob coordinates (lit campfire or the torch-carrying
 * player), radius is the lit/fear radius in Chebyshev tiles, prev_dir is the
 * direction the mob moved on the previous tick (0 when none). Legal
 * directions are bits 1..8 of passable; weights are the Python-trained
 * eight-feature model (see train_fire_avoidance.py). Returns a direction
 * 1..8, or 0 when no legal step exists or the weights are invalid.
 *
 * The C policy applies the trained model and smooths it: leaving the lit
 * zone and staying outside it take priority over raw scores, and hysteresis
 * keeps the previous direction while its light class and radial gain are not
 * worse than the best candidate, so the mob escapes steadily instead of
 * dithering.
 */
int32_t survive_hostile_fire_decide(int32_t dx, int32_t dy, int32_t radius,
                                    int32_t prev_dir, uint32_t passable,
                                    const double *weights, uint32_t random_value);

/*
 * Fast-forward mob movement while the player sleeps in a tent. tiles is a 9x9
 * row-major local map centred on the mob (0 blocked, nonzero free), dx_player
 * and dy_player are the player minus mob coordinates, steps is the skipped
 * tick count (clamped to SURVIVE_SLEEP_MAX_STEPS), seed keeps the walk
 * deterministic per mob and pursue makes hostile mobs approach the player
 * (animals just wander). The whole skipped night is simulated inside one C
 * call instead of per-tick engine work, and the returned destination is a
 * local cell 0..80 (41 = centre means the mob stayed); Rust applies it as a
 * teleport, so the frame budget does not depend on the slept duration.
 */
#define SURVIVE_SLEEP_CENTER 40
#define SURVIVE_SLEEP_MAX_STEPS 4096U
int32_t survive_mob_sleep_shift(const uint8_t *tiles, int32_t dx_player, int32_t dy_player,
                                uint32_t steps, uint32_t seed, uint32_t pursue);

#endif
