#include "boat.h"

int32_t survive_boat_can_move(int32_t dx, int32_t dy, uint32_t has_oar,
                             uint32_t water, uint32_t occupied)
{
    if (has_oar != 1U || water != 1U || occupied != 0U) return 0;
    return dx >= -1 && dx <= 1 && dy >= -1 && dy <= 1 &&
           (dx != 0 || dy != 0);
}
