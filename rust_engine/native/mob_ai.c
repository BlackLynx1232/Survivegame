#include "mob_ai.h"
#include <math.h>

static const int nav_dx[] = {0, -1, 1, 0, 0, -1, 1, -1, 1};
static const int nav_dy[] = {0, 0, 0, -1, 1, -1, -1, 1, 1};

static int64_t nav_distance(int64_t x, int64_t y)
{
    int64_t ax = x < 0 ? -x : x, ay = y < 0 ? -y : y;
    return 10 * (ax > ay ? ax : ay) + 4 * (ax < ay ? ax : ay);
}

static double nav_score(const uint8_t *tiles, int goal_x, int goal_y,
                        const double *weights, int d)
{
    int x = nav_dx[d], y = nav_dy[d];
    int gx = goal_x < -2 ? -2 : goal_x > 2 ? 2 : goal_x;
    int gy = goal_y < -2 ? -2 : goal_y > 2 ? 2 : goal_y;
    int ax = gx < 0 ? -gx : gx, ay = gy < 0 ? -gy : gy;
    int bx = gx - x < 0 ? x - gx : gx - x;
    int by = gy - y < 0 ? y - gy : gy - y;
    int front = tiles[(4 + 2*y)*9 + 4 + 2*x] != 0;
    int side1 = tiles[(4 + x)*9 + 4 - y] != 0;
    int side2 = tiles[(4 - x)*9 + 4 + y] != 0;
    int front3 = tiles[(4 + 3*y)*9 + 4 + 3*x] != 0;
    int openness = 0, dy, dx;
    for (dy = -1; dy <= 1; ++dy) {
        for (dx = -1; dx <= 1; ++dx) {
            if ((dx || dy) && tiles[(4 + y + dy)*9 + 4 + x + dx] != 0) openness++;
        }
    }
    return weights[0] * ((ax > ay ? ax : ay) - (bx > by ? bx : by))
         + weights[1] * (ax + ay - bx - by)
         + weights[2] * (x != 0 && y != 0)
         + weights[3] * front + weights[4] * (side1 + side2)
         + weights[5] * (tiles[(4+y)*9+4+x] - 1)
         + weights[6] * openness + weights[7] * front3;
}

int32_t survive_navigation_decide(const uint8_t *tiles, int32_t goal_x,
                                  int32_t goal_y, const double *weights,
                                  uint32_t passable, uint32_t random_value)
{
    int cost[SURVIVE_NAV_CELLS], first[SURVIVE_NAV_CELLS], visited[SURVIVE_NAV_CELLS];
    double rank[9];
    int center = SURVIVE_NAV_CELLS / 2, best = center, edge = -1;
    unsigned i, iteration;
    if (!tiles || !weights || (goal_x == 0 && goal_y == 0)) return 0;
    for (i = 0; i < 8; ++i) if (!isfinite(weights[i]) || fabs(weights[i]) > 10000.0) return 0;
    for (i = 0; i < SURVIVE_NAV_CELLS; ++i) {
        if (tiles[i] > 2) return 0;
        cost[i] = INT32_MAX;
        first[i] = 0;
        visited[i] = 0;
    }
    if (tiles[center] == 0) return 0;
    rank[0] = -INFINITY;
    for (i = 1; i <= 8; ++i) rank[i] = nav_score(tiles, goal_x, goal_y, weights, (int)i);
    cost[center] = 0;
    for (iteration = 0; iteration < SURVIVE_NAV_CELLS; ++iteration) {
        int current = -1, x, y;
        for (i = 0; i < SURVIVE_NAV_CELLS; ++i) {
            if (!visited[i] && cost[i] != INT32_MAX &&
                (current < 0 || cost[i] < cost[current] ||
                 (cost[i] == cost[current] && rank[first[i]] > rank[first[current]])))
                current = (int)i;
        }
        if (current < 0) break;
        visited[current] = 1;
        x = current % 9 - 4;
        y = current / 9 - 4;
        {
            int64_t h = nav_distance((int64_t)goal_x - x, (int64_t)goal_y - y);
            int64_t best_h = nav_distance((int64_t)goal_x - (best % 9 - 4),
                                          (int64_t)goal_y - (best / 9 - 4));
            if (h < best_h || (h == best_h &&
                (cost[current] < cost[best] || (cost[current] == cost[best] &&
                 rank[first[current]] > rank[first[best]])))) best = current;
            if (x == -4 || x == 4 || y == -4 || y == 4) {
                int64_t edge_h = edge < 0 ? INT64_MAX :
                    nav_distance((int64_t)goal_x - (edge % 9 - 4),
                                 (int64_t)goal_y - (edge / 9 - 4));
                if (h < edge_h || (h == edge_h &&
                    (cost[current] < cost[edge] || (cost[current] == cost[edge] &&
                     rank[first[current]] > rank[first[edge]])))) edge = current;
            }
        }
        for (i = 0; i < 8; ++i) {
            int d = (int)((i + random_value % 8U) % 8U + 1U);
            int nx = x + nav_dx[d], ny = y + nav_dy[d], next, candidate, initial;
            if (nx < -4 || nx > 4 || ny < -4 || ny > 4) continue;
            next = (ny + 4) * 9 + nx + 4;
            if (!tiles[next] || visited[next] || (current == center && !(passable & (1U << d)))) continue;
            initial = current == center ? d : first[current];
            candidate = cost[current] + (nav_dx[d] && nav_dy[d] ? 14 : 10) + 8 * (tiles[next] - 1);
            if (candidate < cost[next] ||
                (candidate == cost[next] && rank[initial] > rank[first[next]])) {
                cost[next] = candidate;
                first[next] = initial;
            }
        }
    }
    if ((goal_x < -4 || goal_x > 4 || goal_y < -4 || goal_y > 4) && edge >= 0)
        best = edge;
    return first[best];
}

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
