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

struct fire_metrics {
    double score;
    int64_t gain_cheb;
    int64_t gain_manh;
    int still_lit;
    int leaves_lit;
    int same;
    int orth;
    int direction;
};

static int fire_opposite(int direction)
{
    switch (direction) {
        case 1: return 2;
        case 2: return 1;
        case 3: return 4;
        case 4: return 3;
        case 5: return 8;
        case 8: return 5;
        case 6: return 7;
        case 7: return 6;
        default: return 0;
    }
}

/* Feature layout matches rust_engine/native/train_fire_avoidance.py. */
static struct fire_metrics fire_evaluate(int32_t dx, int32_t dy, int32_t radius,
                                         int32_t prev_dir, int direction,
                                         const double *weights)
{
    struct fire_metrics out;
    int mx = nav_dx[direction], my = nav_dy[direction];
    int64_t tx = dx, ty = dy;
    int64_t adx = tx < 0 ? -tx : tx;
    int64_t ady = ty < 0 ? -ty : ty;
    int64_t after_x = tx - mx, after_y = ty - my;
    int64_t aax = after_x < 0 ? -after_x : after_x;
    int64_t aay = after_y < 0 ? -after_y : after_y;
    int64_t before_cheb = adx > ady ? adx : ady;
    int64_t after_cheb = aax > aay ? aax : aay;
    int64_t before_manh = adx + ady;
    int64_t after_manh = aax + aay;
    int sx = (tx > 0) - (tx < 0);
    int sy = (ty > 0) - (ty < 0);
    double features[8];
    out.direction = direction;
    out.gain_cheb = after_cheb - before_cheb;
    out.gain_manh = after_manh - before_manh;
    out.still_lit = after_cheb <= radius;
    out.leaves_lit = after_cheb > radius && before_cheb <= radius;
    out.same = prev_dir != 0 && direction == prev_dir;
    out.orth = !(mx != 0 && my != 0);
    features[0] = (double)out.gain_cheb;
    features[1] = (double)out.gain_manh;
    features[2] = out.still_lit ? 1.0 : 0.0;
    features[3] = out.leaves_lit ? 1.0 : 0.0;
    features[4] = (double)(-(mx * sx + my * sy));
    features[5] = (mx != 0 && my != 0) ? 1.0 : 0.0;
    features[6] = out.same ? 1.0 : 0.0;
    features[7] = (prev_dir != 0 && direction == fire_opposite(prev_dir)) ? 1.0 : 0.0;
    out.score = weights[0] * features[0] + weights[1] * features[1] +
                weights[2] * features[2] + weights[3] * features[3] +
                weights[4] * features[4] + weights[5] * features[5] +
                weights[6] * features[6] + weights[7] * features[7];
    return out;
}

/* Порядок сравнения кандидатов: уход из света, класс света, модель, ровность. */
static int fire_better(const struct fire_metrics *a, const struct fire_metrics *b,
                       int must_escape, int offset)
{
    int a_escape = a->gain_cheb > 0, b_escape = b->gain_cheb > 0;
    int ra, rb;
    if (must_escape && a_escape != b_escape) return a_escape;
    if (a->still_lit != b->still_lit) return !a->still_lit;
    if (a->leaves_lit != b->leaves_lit) return a->leaves_lit;
    if (a->score != b->score) return a->score > b->score;
    if (a->gain_cheb != b->gain_cheb) return a->gain_cheb > b->gain_cheb;
    if (a->gain_manh != b->gain_manh) return a->gain_manh > b->gain_manh;
    if (a->same != b->same) return a->same;
    if (a->orth != b->orth) return a->orth;
    ra = (a->direction - 1 + 8 - offset) & 7;
    rb = (b->direction - 1 + 8 - offset) & 7;
    return ra < rb;
}

int32_t survive_hostile_fire_decide(int32_t dx, int32_t dy, int32_t radius,
                                    int32_t prev_dir, uint32_t passable,
                                    const double *weights, uint32_t random_value)
{
    struct fire_metrics best, current, previous;
    int have_best = 0, have_prev = 0, must_escape, offset;
    int64_t ax = (int64_t)dx < 0 ? -(int64_t)dx : (int64_t)dx;
    int64_t ay = (int64_t)dy < 0 ? -(int64_t)dy : (int64_t)dy;
    int64_t before_cheb;
    unsigned i;
    if (!weights) return 0;
    for (i = 0; i < 8; ++i)
        if (!isfinite(weights[i]) || fabs(weights[i]) > 10000.0) return 0;
    passable &= 0x1feU;
    if (passable == 0U) return 0;
    if (radius < 0) radius = 0;
    if (radius > 64) radius = 64;
    if (prev_dir < 1 || prev_dir > 8) prev_dir = 0;
    before_cheb = ax > ay ? ax : ay;
    must_escape = before_cheb <= radius;
    /* Без прошлого направления первичный выбор детерминированно сдвигается
       random_value, дальше гистерезис держит выбранное направление. */
    offset = prev_dir == 0 ? (int)(random_value % 8U) : 0;
    for (i = 1U; i <= 8U; ++i) {
        int direction = (int)(((i - 1U) + (unsigned)offset) % 8U) + 1;
        if ((passable & (1U << (uint32_t)direction)) == 0U) continue;
        current = fire_evaluate(dx, dy, radius, prev_dir, direction, weights);
        if (direction == prev_dir) {
            previous = current;
            have_prev = 1;
        }
        if (!have_best || fire_better(&current, &best, must_escape, offset)) {
            best = current;
            have_best = 1;
        }
    }
    if (!have_best) return 0;
    /* Сглаживание модели: если прошлое направление не хуже по свету и
       радиальному выигрышу, держим его, чтобы не было хаотичных рывков. */
    if (have_prev && previous.still_lit == best.still_lit &&
        previous.leaves_lit >= best.leaves_lit &&
        previous.gain_cheb >= best.gain_cheb) {
        return prev_dir;
    }
    return best.direction;
}

static uint32_t sleep_random(uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x ? x : 1U;
    return *state;
}

int32_t survive_mob_sleep_shift(const uint8_t *tiles, int32_t dx_player, int32_t dy_player,
                                uint32_t steps, uint32_t seed, uint32_t pursue)
{
    uint32_t state = seed ? seed : 1U;
    int lx = 0, ly = 0;
    uint32_t step;
    if (!tiles) return SURVIVE_SLEEP_CENTER;
    if (steps > SURVIVE_SLEEP_MAX_STEPS) steps = SURVIVE_SLEEP_MAX_STEPS;
    for (step = 0; step < steps; ++step) {
        uint32_t rnd = sleep_random(&state);
        int moved = 0;
        if (pursue && rnd % 4U != 0U) {
            int64_t best_distance = INT64_MAX;
            int best = 0;
            unsigned i;
            for (i = 1; i <= 8; ++i) {
                int direction = (int)(((i - 1U) + (rnd >> 8)) % 8U) + 1U;
                int nx = lx + nav_dx[direction], ny = ly + nav_dy[direction];
                int64_t adx, ady, distance;
                if (nx < -4 || nx > 4 || ny < -4 || ny > 4 ||
                    !tiles[(ny + 4) * 9 + nx + 4]) continue;
                adx = (int64_t)dx_player - nx;
                ady = (int64_t)dy_player - ny;
                if (adx < 0) adx = -adx;
                if (ady < 0) ady = -ady;
                distance = (adx > ady ? adx : ady) * 2 + adx + ady;
                if (distance < best_distance) {
                    best_distance = distance;
                    best = direction;
                }
            }
            if (best) {
                lx += nav_dx[best];
                ly += nav_dy[best];
                moved = 1;
            }
        }
        if (!moved) {
            unsigned tries;
            for (tries = 0; tries < 8; ++tries) {
                int direction = (int)(sleep_random(&state) % 8U) + 1;
                int nx = lx + nav_dx[direction], ny = ly + nav_dy[direction];
                if (nx >= -4 && nx <= 4 && ny >= -4 && ny <= 4 &&
                    tiles[(ny + 4) * 9 + nx + 4]) {
                    lx = nx;
                    ly = ny;
                    break;
                }
            }
        }
    }
    return (int32_t)((ly + 4) * 9 + lx + 4);
}
