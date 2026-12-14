#include "mob_ai.h"

int32_t survive_mob_graze(uint32_t scared, uint32_t random_value)
{
    return scared == 0U && random_value % 12U == 0U ? 1 : 0;
}

int32_t survive_mob_decide(int32_t dx_player, int32_t dy_player,
                           uint32_t scared, uint32_t random_value)
{
    int64_t dx;
    int64_t dy;
    if (scared == 0U) {
        return (int32_t)(random_value % 9U);
    }

    dx = (int64_t)dx_player;
    dy = (int64_t)dy_player;
    if (dx == 0 && dy == 0) {
        return SURVIVE_MOB_STAY;
    }
    if (dx == 0) return dy > 0 ? SURVIVE_MOB_UP : SURVIVE_MOB_DOWN;
    if (dy == 0) return dx > 0 ? SURVIVE_MOB_LEFT : SURVIVE_MOB_RIGHT;
    if (dy > 0) return dx > 0 ? SURVIVE_MOB_UP_LEFT : SURVIVE_MOB_UP_RIGHT;
    return dx > 0 ? SURVIVE_MOB_DOWN_LEFT : SURVIVE_MOB_DOWN_RIGHT;
}

int32_t survive_hostile_decide(int32_t dx_player, int32_t dy_player,
                               uint32_t passable, uint32_t random_value)
{
    static const int32_t dx[] = {0, -1, 1, 0, 0, -1, 1, -1, 1};
    static const int32_t dy[] = {0, 0, 0, -1, 1, -1, -1, 1, 1};
    int64_t px = dx_player;
    int64_t py = dy_player;
    int64_t ax = px < 0 ? -px : px;
    int64_t ay = py < 0 ? -py : py;
    int64_t best = INT64_MAX;
    int32_t result = SURVIVE_MOB_STAY;
    uint32_t i;
    if (ax + ay == 1) return 9;
    if (ax + ay == 0) return SURVIVE_MOB_STAY;
    for (i = 0; i < 8; ++i) {
        int32_t direction = (int32_t)((i + random_value % 8U) % 8U + 1U);
        int64_t x = px - dx[direction];
        int64_t y = py - dy[direction];
        int64_t distance;
        if ((passable & (1U << (uint32_t)direction)) == 0U) continue;
        if (x < 0) x = -x;
        if (y < 0) y = -y;
        distance = (x > y ? x : y) * 2 + x + y;
        if (distance < best) {
            best = distance;
            result = direction;
        }
    }
    return result;
}
