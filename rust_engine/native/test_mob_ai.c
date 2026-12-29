#include "mob_ai.h"
#include "boat.h"

#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <math.h>

static void test_wander(void)
{
    uint32_t value;

    for (value = 0U; value < 100U; ++value) {
        assert(survive_mob_decide(INT32_MIN, INT32_MAX, 0U, value) ==
               (int32_t)(value % 9U));
        assert(survive_mob_decide(INT32_MAX, INT32_MIN, 0U, value) ==
               (int32_t)(value % 9U));
    }
    assert(survive_mob_decide(0, 0, 0U, UINT32_MAX) == (int32_t)(UINT32_MAX % 9U));
}

static void test_flee(void)
{
    assert(survive_mob_decide(0, 0, 1U, 4U) == SURVIVE_MOB_STAY);
    assert(survive_mob_decide(1, 0, 1U, 0U) == SURVIVE_MOB_LEFT);
    assert(survive_mob_decide(-1, 0, 1U, 0U) == SURVIVE_MOB_RIGHT);
    assert(survive_mob_decide(0, 1, 1U, 0U) == SURVIVE_MOB_UP);
    assert(survive_mob_decide(0, -1, 1U, 0U) == SURVIVE_MOB_DOWN);

    assert(survive_mob_decide(5, -4, 1U, 0U) == SURVIVE_MOB_DOWN_LEFT);
    assert(survive_mob_decide(-4, 5, 1U, 0U) == SURVIVE_MOB_UP_RIGHT);
    assert(survive_mob_decide(-5, 5, 1U, 0U) == SURVIVE_MOB_UP_RIGHT);
    assert(survive_mob_decide(5, -5, 1U, 0U) == SURVIVE_MOB_DOWN_LEFT);

    assert(survive_mob_decide(INT32_MIN, INT32_MAX, 1U, 0U) ==
           SURVIVE_MOB_UP_RIGHT);
    assert(survive_mob_decide(INT32_MAX, INT32_MIN, 1U, 0U) ==
           SURVIVE_MOB_DOWN_LEFT);
    assert(survive_mob_decide(INT32_MIN, INT32_MIN, UINT32_MAX, UINT32_MAX) ==
           SURVIVE_MOB_DOWN_RIGHT);
    assert(survive_mob_decide(INT32_MAX, INT32_MAX, 1U, 0U) ==
           SURVIVE_MOB_UP_LEFT);

    assert(survive_mob_decide(3, -7, 1U, 0U) ==
           survive_mob_decide(3, -7, UINT32_MAX, UINT32_MAX));
    assert(survive_mob_decide(3, -7, 1U, 0U) ==
           survive_mob_decide(3, -7, 1U, 0U));
}

static void test_navigation(void)
{
    uint8_t tiles[SURVIVE_NAV_CELLS];
    double weights[8] = {4, 1, -1, 0, 0, -3, 0, 0};
    unsigned i;
    for (i = 0; i < SURVIVE_NAV_CELLS; ++i) tiles[i] = 1;
    assert(survive_navigation_decide(tiles, 2, 0, weights, 1U << 2, 0) == 2);
    tiles[41] = 0;
    assert(survive_navigation_decide(tiles, 2, 0, weights, 1U << 2, 0) == 0);
    assert(survive_navigation_decide(tiles, 0, 0, weights, 0x1fe, 0) == 0);
    tiles[41] = 1;
    assert(survive_navigation_decide(tiles, INT32_MAX, INT32_MIN, weights, 0x1fe, 0) != 0);
    weights[0] = NAN;
    assert(survive_navigation_decide(tiles, 2, 0, weights, 0x1fe, 0) == 0);
}

static int wall(int x, int y)
{
    return (x == 1 && y >= -2 && y <= 2) ||
           ((y == -2 || y == 2) && x >= -2 && x <= 1);
}

static void test_navigation_around_u_wall(void)
{
    static const int dx[] = {0, -1, 1, 0, 0, -1, 1, -1, 1};
    static const int dy[] = {0, 0, 0, -1, 1, -1, -1, 1, 1};
    double weights[8] = {5.83, 4.40, -0.40, -0.79, -0.43, -13.12, 0.83, -0.63};
    int x = 0, y = 0, step;
    for (step = 0; step < 20 && !(x == 3 && y == 0); ++step) {
        uint8_t tiles[SURVIVE_NAV_CELLS];
        int lx, ly, d;
        for (ly = -4; ly <= 4; ++ly)
            for (lx = -4; lx <= 4; ++lx)
                tiles[(ly+4)*9+lx+4] = wall(x+lx, y+ly) ? 0 : 1;
        d = survive_navigation_decide(tiles, 3-x, -y, weights, 0x1fe, (uint32_t)step);
        assert(d >= 1 && d <= 8);
        x += dx[d]; y += dy[d];
        assert(!wall(x, y));
    }
    assert(x == 3 && y == 0);
}

static void test_navigation_cost_and_model_tiebreak(void)
{
    uint8_t tiles[SURVIVE_NAV_CELLS];
    double weights[8] = {0, 0, 0, 1, 0, 0, 0, 0};
    int d;
    unsigned i;
    for (i = 0; i < SURVIVE_NAV_CELLS; ++i) tiles[i] = 1;
    tiles[41] = 2;
    d = survive_navigation_decide(tiles, 2, 0, weights, 0x1fe, 0);
    assert(d != 2);
    tiles[41] = 0;
    tiles[(4-2)*9+6] = 0; /* Distinguish the two equal detours' front vision. */
    weights[3] = 10;
    d = survive_navigation_decide(tiles, 2, 0, weights, 0x1fe, 0);
    assert(d == 8);
    weights[3] = -10;
    d = survive_navigation_decide(tiles, 2, 0, weights, 0x1fe, 0);
    assert(d == 6);
}

static void test_hostile_fire(void)
{
    double weights[8] = {4.97494, 1.007917, -0.98881, 0.0, 1.007917, 1.010298, 0.999524, -0.99619};
    double zero[8] = {0, 0, 0, 0, 0, 0, 0, 0};
    double bad[8] = {NAN, 0, 0, 0, 0, 0, 0, 0};
    int32_t d;

    /* Костёр слева (threat - mob = (-2, 0)), радиус 4: моб уходит из света. */
    d = survive_hostile_fire_decide(-2, 0, 4, 0, 0x1feU, weights, 0);
    assert(d == SURVIVE_MOB_UP_RIGHT);
    d = survive_hostile_fire_decide(-2, 0, 4, 0, 0x1feU & ~(1U << SURVIVE_MOB_UP_RIGHT), weights, 0);
    assert(d == SURVIVE_MOB_RIGHT || d == SURVIVE_MOB_DOWN_RIGHT);

    /* Гистерезис: прошлое направление того же класса света сохраняется. */
    assert(survive_hostile_fire_decide(-2, 0, 4, SURVIVE_MOB_RIGHT, 0x1feU, weights, 0) ==
           SURVIVE_MOB_RIGHT);
    assert(survive_hostile_fire_decide(-2, 0, 4, SURVIVE_MOB_RIGHT, 0x1feU, weights, 7) ==
           SURVIVE_MOB_RIGHT);

    /* На границе радиуса выбирается шаг, выводящий из зоны света. */
    d = survive_hostile_fire_decide(-4, 0, 4, 0, 0x1feU, weights, 0);
    assert(d == SURVIVE_MOB_UP_RIGHT || d == SURVIVE_MOB_RIGHT || d == SURVIVE_MOB_DOWN_RIGHT);

    /* Нулевая модель не ломает правило света: C всё равно уводит из зоны. */
    d = survive_hostile_fire_decide(-4, 0, 4, 0, 0x1feU, zero, 0);
    assert(d == SURVIVE_MOB_UP_RIGHT || d == SURVIVE_MOB_RIGHT || d == SURVIVE_MOB_DOWN_RIGHT);

    /* Нет ходов или мусорные веса — 0 (Rust оставляет моба на месте). */
    assert(survive_hostile_fire_decide(-2, 0, 4, 0, 0U, weights, 0) == 0);
    assert(survive_hostile_fire_decide(-2, 0, 4, 0, 0x1feU, NULL, 0) == 0);
    assert(survive_hostile_fire_decide(-2, 0, 4, 0, 0x1feU, bad, 0) == 0);

    /* Крайние координаты не переполняют расчёты, радиус ограничивается. */
    d = survive_hostile_fire_decide(INT32_MIN, INT32_MAX, 1000, 0, 0x1feU, weights, 0);
    assert(d >= 1 && d <= 8);
    d = survive_hostile_fire_decide(0, 0, -5, 0, 0x1feU, weights, 0);
    assert(d >= 1 && d <= 8);
}

static void test_mob_sleep_shift(void)
{
    uint8_t open[SURVIVE_NAV_CELLS];
    uint8_t boxed[SURVIVE_NAV_CELLS];
    unsigned i;
    int32_t d, again;
    for (i = 0; i < SURVIVE_NAV_CELLS; ++i) {
        open[i] = 1;
        boxed[i] = 0;
    }
    boxed[SURVIVE_SLEEP_CENTER] = 1;

    /* Без шагов моб остаётся на месте. */
    assert(survive_mob_sleep_shift(open, 3, 0, 0U, 7U, 1U) == SURVIVE_SLEEP_CENTER);
    assert(survive_mob_sleep_shift(NULL, 3, 0, 10U, 7U, 1U) == SURVIVE_SLEEP_CENTER);
    /* В замкнутой клетке сдвинуться некуда. */
    assert(survive_mob_sleep_shift(boxed, 3, 0, 200U, 7U, 1U) == SURVIVE_SLEEP_CENTER);

    /* Детерминированно и всегда в пределах 9x9, даже при огромном числе шагов. */
    d = survive_mob_sleep_shift(open, 3, 2, 120U, 99U, 0U);
    again = survive_mob_sleep_shift(open, 3, 2, 120U, 99U, 0U);
    assert(d == again);
    assert(d >= 0 && d < SURVIVE_NAV_CELLS);
    d = survive_mob_sleep_shift(open, 2, 0, UINT32_MAX, 5U, 1U);
    assert(d >= 0 && d < SURVIVE_NAV_CELLS);
    /* Преследование тянет моба к игроку, блуждание — нет. */
    d = survive_mob_sleep_shift(open, 4, 0, 40U, 11U, 1U);
    assert(d % 9 - 4 >= 1);
    boxed[SURVIVE_SLEEP_CENTER + 1] = 1;
    assert(survive_mob_sleep_shift(boxed, 1, 0, 20U, 3U, 1U) == SURVIVE_SLEEP_CENTER + 1);
}

int main(void)
{
    test_wander();
    test_flee();
    test_navigation();
    test_navigation_around_u_wall();
    test_navigation_cost_and_model_tiebreak();
    test_hostile_fire();
    test_mob_sleep_shift();
    assert(survive_mob_graze(0U, 0U) == 1);
    assert(survive_mob_graze(0U, 12U) == 1);
    assert(survive_mob_graze(0U, 1U) == 0);
    assert(survive_mob_graze(1U, 0U) == 0);
    assert(survive_mob_graze(UINT32_MAX, UINT32_MAX) == 0);
    assert(survive_boat_can_move(1, 0, 1, 1, 0) == 1);
    assert(survive_boat_can_move(1, 1, 1, 1, 0) == 1);
    assert(survive_boat_can_move(1, 0, 0, 1, 0) == 0);
    assert(survive_boat_can_move(1, 0, 1, 0, 0) == 0);
    assert(survive_boat_can_move(1, 0, 1, 1, 1) == 0);
    assert(survive_boat_can_move(INT32_MIN, 0, 1, 1, 0) == 0);
    return 0;
}
