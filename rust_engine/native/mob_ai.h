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

#endif
