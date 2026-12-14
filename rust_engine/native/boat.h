#ifndef SURVIVE_BOAT_H
#define SURVIVE_BOAT_H

#include <stdint.h>

int32_t survive_boat_can_move(int32_t dx, int32_t dy, uint32_t has_oar,
                             uint32_t water, uint32_t occupied);

#endif
